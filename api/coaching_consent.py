"""Versioned signup opt-in. Consent never enables generation or approves text."""

LLM_COACHING_CONSENT_VERSION = "2026-12-03-v1"


def has_coaching_consent(user) -> bool:
    return (
        user is not None
        and user.llm_coaching_consent is True
        and user.llm_coaching_consent_version == LLM_COACHING_CONSENT_VERSION
        and user.llm_coaching_consented_at is not None
    )


def add_consent_event(db, user, *, consent, source, recorded_at, version):
    from uuid import uuid4
    from api.database import CoachingConsentEvent
    db.add(CoachingConsentEvent(id=uuid4().hex, user_id=user.user_id,
        consent=consent, source=source, recorded_at=recorded_at, notice_version=version))
