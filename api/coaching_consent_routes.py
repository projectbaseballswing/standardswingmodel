"""Self-service opt-in. Never a coaching generation or approval endpoint."""
from datetime import datetime, timezone
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from pydantic import BaseModel, ConfigDict, Field, StrictBool
from sqlalchemy import select
from sqlalchemy.orm import Session

from api.auth import current_user
from api.database import CoachingConsentEvent, User, get_db, utcnow
from api.coaching_consent import LLM_COACHING_CONSENT_VERSION, add_consent_event, has_coaching_consent

router = APIRouter()


class ConsentRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    consent: StrictBool
    notice_version: str | None = Field(default=None, max_length=32)


class ConsentResponse(BaseModel):
    consent: bool
    state: Literal["granted", "not_granted", "renewal_required"]
    consented_at: datetime | None
    consent_version: str | None
    current_version: str = LLM_COACHING_CONSENT_VERSION


def status(user):
    active = has_coaching_consent(user)
    time = user.llm_coaching_consented_at
    if time is not None and time.tzinfo is None:
        time = time.replace(tzinfo=timezone.utc)
    return ConsentResponse(consent=active,
        state="granted" if active else "renewal_required" if user.llm_coaching_consent else "not_granted",
        consented_at=time, consent_version=user.llm_coaching_consent_version)


def no_target_parameters(request):
    # Identity is always derived from the bearer session, never a supplied ID.
    if request.query_params:
        raise HTTPException(400, "동의 정보는 로그인한 본인 계정으로만 조회·변경할 수 있습니다.")


@router.get("/api/me/coaching-consent", response_model=ConsentResponse)
def get_consent(request: Request, response: Response, user=Depends(current_user)):
    no_target_parameters(request)
    response.headers["Cache-Control"] = "no-store"
    return status(user)


@router.put("/api/me/coaching-consent", response_model=ConsentResponse)
def update_consent(body: ConsentRequest, request: Request, response: Response,
                   user=Depends(current_user), db: Session = Depends(get_db)):
    no_target_parameters(request)
    if body.consent and body.notice_version != LLM_COACHING_CONSENT_VERSION:
        raise HTTPException(422, "동의 안내문이 변경되었습니다. 최신 내용을 확인한 후 다시 동의해주세요.")
    # Serialize profile transitions in PostgreSQL and refresh the auth snapshot.
    row = db.scalar(select(User).where(User.user_id == user.user_id)
                    .with_for_update().execution_options(populate_existing=True))
    if row is None:
        raise HTTPException(401, "다시 로그인해주세요.")
    if (body.consent and has_coaching_consent(row)) or (not body.consent and not row.llm_coaching_consent):
        response.headers["Cache-Control"] = "no-store"
        return status(row)  # Repeated requests do not rewrite the grant time.
    has_history = db.scalar(select(CoachingConsentEvent.id)
                            .where(CoachingConsentEvent.user_id == row.user_id).limit(1))
    if not has_history and row.llm_coaching_consented_at is not None:
        # Preserve pre-0006 signup records, without inventing an event time.
        add_consent_event(db, row, consent=True, source="prior_record",
            recorded_at=row.llm_coaching_consented_at, version=row.llm_coaching_consent_version)
    now = utcnow()
    row.llm_coaching_consent = body.consent
    if body.consent:
        row.llm_coaching_consented_at = now
        row.llm_coaching_consent_version = LLM_COACHING_CONSENT_VERSION
    # Withdrawal keeps the previous grant fields; each new grant is in history.
    add_consent_event(db, row, consent=body.consent, source="profile", recorded_at=now,
        version=LLM_COACHING_CONSENT_VERSION if body.consent else row.llm_coaching_consent_version)
    db.commit()
    response.headers["Cache-Control"] = "no-store"
    return status(row)
