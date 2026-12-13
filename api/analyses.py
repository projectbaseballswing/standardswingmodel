"""스윙 피드백 라우터.

앱 조립은 api/main.py 에서 합니다. 여기서는 /api 아래에 붙는 라우터와,
서버 시작 시 템플릿·작업 큐를 준비하는 lifespan 만 제공합니다.
"""

from __future__ import annotations

import io
import os
import tempfile
import logging
from datetime import datetime, timezone
import json
import hashlib
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Literal

import numpy as np
from fastapi import APIRouter, Depends, FastAPI, File, Form, HTTPException, Query, Request, UploadFile, status
from fastapi.concurrency import run_in_threadpool
from sqlalchemy.orm import Session

from api import schemas
from api.jobs import Job, JobManager
from api.database import Swing, User, get_db
from api.video_deletion import delete_original_video, locked_swing, video_status
from api.settings import settings
from api.auth import analysis_access
from api.storage import StorageError, StorageObjectNotFound, create_storage
from api.video_validation import video_type, validate_video_header
from feedback.compare import MODEL_VERSION
from feedback.features import to_template_features
from feedback.pipeline import SwingPipeline
from feedback.reference import ReferenceStore
from feedback.coaching_review import context_for, public_result

FIXTURE_PATH = Path(__file__).resolve().parent / "fixtures" / "analysis_sample.json"

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/api", dependencies=[Depends(analysis_access)])


def _mock_report() -> dict:
    """목업 모드에서 돌려주는 고정 응답. 실제 분석 결과를 저장해 둔 것이다."""
    return json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))


@asynccontextmanager
async def lifespan(app: FastAPI):
    """기준 템플릿과 작업 큐를 서버 시작 시 한 번 준비한다."""
    store = None if settings.mock else ReferenceStore(settings.template_path)
    app.state.store = store
    app.state.storage = None
    jobs = JobManager(
        store,
        pipeline_factory=lambda: SwingPipeline(
            settings.yolo_weights, settings.pose_model, target_fps=settings.reference_fps
        ),
        reference_fps=settings.reference_fps,
        worker_id=settings.worker_id,
        openai_api_key=settings.openai_api_key,
        openai_model=settings.openai_model,
        openai_reasoning_effort=settings.openai_reasoning_effort,
        coaching_scope=settings.coaching_scope,
        pose_storage_factory=lambda: create_storage(),
        coaching_enabled=settings.coaching_enabled,
        coaching_auto_approve=settings.coaching_auto_approve,
    )
    app.state.jobs = jobs
    try:
        await run_in_threadpool(jobs.recover_interrupted)
        yield
    finally:
        await run_in_threadpool(jobs.shutdown)
        if app.state.storage is not None:
            app.state.storage.close()


def _jobs(request: Request) -> JobManager:
    return request.app.state.jobs


def _store(request: Request) -> ReferenceStore:
    return request.app.state.store


def _storage(request: Request):
    if request.app.state.storage is None:
        try:
            request.app.state.storage = create_storage()
        except StorageError as exc:
            raise HTTPException(503, str(exc)) from None
    return request.app.state.storage


def _to_analysis(job: Job) -> schemas.Analysis:
    return schemas.Analysis(
        analysis_id=job.analysis_id,
        status=job.status,
        stage=job.stage,
        created_at=job.created_at,
        finished_at=job.finished_at,
        input=job.input,
        error=job.error,
        result=public_result(job.result, context=context_for(job.analysis_id, job.user_id)),
        user_id=job.user_id,
        recorded_at=job.recorded_at,
    )


def _finished_result(request: Request, analysis_id: str) -> dict:
    job = _jobs(request).get(analysis_id)
    if job is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "분석 결과를 찾을 수 없습니다.")
    if job.status == "failed":
        raise HTTPException(422, job.error)
    if job.status != "done":
        raise HTTPException(status.HTTP_409_CONFLICT, f"아직 분석 중입니다 (status={job.status}, stage={job.stage}).")
    return public_result(job.result, context=context_for(job.analysis_id, job.user_id))


def _strip_series(joints: list) -> list:
    return [{key: value for key, value in joint.items() if key != "series"} for joint in joints]


# ----------------------------------------------------------------------
# 공통
# ----------------------------------------------------------------------
@router.get("/health", response_model=schemas.Health, tags=["common"])
def health(request: Request):
    if settings.mock:
        # 목업은 고정 응답을 돌려주므로, 그 응답에 적힌 버전을 그대로 알린다.
        return schemas.Health(status="ok", model_version=_mock_report().get("model_version", MODEL_VERSION),
                              mock=True, template_path="(mock)", video_pipeline_loaded=False)
    return schemas.Health(
        status="ok",
        # 기준 모델 파일이 있으면 0.2, 없으면 0.1 로 돈다. 실제로 쓰이는 쪽을 알린다.
        model_version=_jobs(request).model_version,
        mock=False,
        template_path=str(_store(request).path),
        video_pipeline_loaded=_jobs(request).pipeline_loaded,
    )


# ----------------------------------------------------------------------
# 분석 요청
# ----------------------------------------------------------------------
@router.post(
    "/analyses",
    response_model=schemas.AnalysisCreated,
    status_code=status.HTTP_202_ACCEPTED,
    tags=["analyses"],
)
async def create_analysis(
    request: Request,
    video: UploadFile = File(..., description="스윙 영상 (mp4, mov 등)"),
    handedness: Literal["right", "left"] = Form(..., description="우타(right) / 좌타(left)"),
    user_id: str | None = Form(None, description="이전 클라이언트 호환 필드. 인증 토큰 소유자와 같아야 함"),
    recorded_at: datetime | None = Form(None, description="촬영 시각 ISO 8601, 시간대 포함. 생략하면 업로드 시각"),
    db: Session = Depends(get_db),
):
    """영상을 업로드하면 분석 작업을 등록합니다. 결과는 GET /api/analyses/{analysis_id} 로 조회합니다."""
    suffix, content_type = video_type(video.filename or "", video.content_type)
    if user_id is not None and user_id != request.state.user_id:
        raise HTTPException(403, "업로드 소유자는 인증된 사용자와 일치해야 합니다.")
    user_id = request.state.user_id
    if recorded_at is not None and recorded_at.tzinfo is None:
        raise HTTPException(422, "recorded_at에 시간대(Z 또는 +09:00 등)를 포함하세요.")
    storage = _storage(request)
    fd, video_path = tempfile.mkstemp(suffix=suffix, prefix="swing_")
    job, handed_to_worker = None, False
    try:
        size = 0
        digest = hashlib.sha256()
        with os.fdopen(fd, "wb") as out:
            while chunk := await video.read(1024 * 1024):
                size += len(chunk)
                digest.update(chunk)
                if size > settings.max_upload_mb * 1024 * 1024:
                    raise HTTPException(413, f"영상은 {settings.max_upload_mb}MB 이하여야 합니다.")
                await run_in_threadpool(out.write, chunk)
        if size == 0:
            raise HTTPException(422, "빈 영상 파일은 업로드할 수 없습니다.")
        await run_in_threadpool(validate_video_header, video_path, suffix)
        info = {"type": "video", "filename": video.filename, "handedness": handedness, "suffix": suffix,
                "source_sha256":digest.hexdigest()}
        if settings.mock:
            info["mock"] = True
        job = await run_in_threadpool(
            _jobs(request).create_video_job, info, user_id=user_id,
            recorded_at=(recorded_at or datetime.now(timezone.utc)).astimezone(timezone.utc),
            storage_bucket=storage.bucket, video_size_bytes=size, content_type=content_type,
        )
        # 업로드 전에 경로를 DB에 기록한다. 전송 중 연결이 끊겨도 대상 파일을 추적할 수 있다.
        await run_in_threadpool(storage.upload, job.video_storage_path, video_path, job.content_type)
        if settings.mock:
            await run_in_threadpool(_jobs(request).complete_mock, job, _mock_report())
        else:
            await run_in_threadpool(_jobs(request).submit_video, job, video_path, handedness == "left")
            handed_to_worker = True
        return schemas.AnalysisCreated(analysis_id=job.analysis_id, status="queued")
    except StorageError as exc:
        await run_in_threadpool(_jobs(request).fail, job, "STORAGE_UPLOAD_FAILED", str(exc))
        raise HTTPException(502, {"analysis_id": job.analysis_id, "code": "STORAGE_UPLOAD_FAILED",
                                  "message": str(exc)}) from None
    except HTTPException:
        raise
    except Exception:
        if job is not None:
            try:
                await run_in_threadpool(_jobs(request).fail, job, "INTERNAL_ERROR", "업로드 작업을 완료하지 못했습니다.")
            except Exception:
                logger.error("analysis %s state could not be saved; recover on restart", job.analysis_id)
        raise
    finally:
        await video.close()
        if not handed_to_worker:
            Path(video_path).unlink(missing_ok=True)


@router.post(
    "/analyses/features",
    response_model=schemas.Analysis,
    tags=["dev"],
    include_in_schema=False,  # 사용자용 경로가 아니라 개발/테스트 전용
)
async def create_analysis_from_features(
    request: Request,
    features: UploadFile = File(..., description="(80, 64) 또는 (80, 67) 스윙 피처 .npy"),
    fps: float = Form(30.0, gt=0, description="피처를 만든 영상의 fps"),
):
    """[개발 전용] 이미 추출한 피처(.npy)로 바로 비교한다. 사용자는 영상만 올리므로 앱에서는 쓰지 않는다.

    이 경로는 구버전(0.1) 비교를 쓴다. 입력이 이미 80프레임으로 잘린 피처라서
    0.2 에 필요한 프레임별 관절 좌표를 복원할 수 없기 때문이다.
    """
    try:
        array = np.load(io.BytesIO(await features.read()), allow_pickle=False)
        array = to_template_features(array)
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc

    job = await run_in_threadpool(
        _jobs(request).compare_features,
        array,
        fps,
        {"type": "features", "filename": features.filename, "fps": fps},
        _mock_report() if settings.mock else None,
        user_id=request.state.user_id,
    )
    return _to_analysis(job)


# ----------------------------------------------------------------------
# 결과 조회
# ----------------------------------------------------------------------
@router.get("/analyses/{analysis_id}", response_model=schemas.Analysis, tags=["analyses"])
def get_analysis(
    request: Request,
    analysis_id: str,
    include_series: bool = Query(False, description="관절 각도 80프레임 시계열 포함"),
    db: Session = Depends(get_db),
):
    """작업 상태와 전체 결과(종합 + 관절별 + 구간별 + 속도)."""
    job = _jobs(request).get(analysis_id)
    if job is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "분석 결과를 찾을 수 없습니다.")
    analysis = _to_analysis(job)
    db.expire_all()
    analysis.video_status = video_status(db.get(Swing, analysis_id))
    if analysis.result is not None and not include_series:
        for joint in analysis.result.joints:
            joint.series = None
    return analysis


@router.get("/analyses/{analysis_id}/video", response_model=schemas.VideoURL, tags=["analyses"])
def get_video(request: Request, analysis_id: str, db: Session = Depends(get_db)):
    """저장된 원본 영상의 임시 URL. 만료되면 이 API를 다시 호출한다."""
    job = locked_swing(db, analysis_id, request.state.user_id)
    if job.video_deleted_at is not None:
        raise HTTPException(410, "원본 영상이 삭제되었습니다.", headers={'Cache-Control': 'no-store'})
    if job.video_delete_requested_at is not None:
        raise HTTPException(409, "원본 영상 삭제가 진행 중입니다. 삭제를 다시 요청해 완료해주세요.", headers={'Cache-Control': 'no-store'})
    if job is None or job.video_storage_path is None:
        raise HTTPException(404, "저장된 영상 정보를 찾을 수 없습니다.")
    if job.stage == "uploading":
        raise HTTPException(409, "영상 업로드 중입니다.")
    storage = _storage(request)
    try:
        url = storage.signed_url(job.storage_bucket, job.video_storage_path)
        if url.startswith('/api/local-video?'):
            url = str(request.base_url).rstrip('/') + url
    except StorageObjectNotFound as exc:
        raise HTTPException(404, str(exc)) from None
    except StorageError as exc:
        raise HTTPException(502, str(exc)) from None
    return schemas.VideoURL(analysis_id=analysis_id, url=url, expires_in=storage.expires_in)


@router.delete("/analyses/{analysis_id}/video", response_model=schemas.VideoDeleted, tags=["analyses"])
def delete_video(request: Request, analysis_id: str, db: Session = Depends(get_db)):
    """본인 원본 영상만 삭제. 동일 요청으로 미완료 삭제를 안전하게 재시도한다."""
    return delete_original_video(db, analysis_id, request.state.user_id, lambda: _storage(request))


@router.get("/analyses/{analysis_id}/overall", response_model=schemas.OverallFeedback, tags=["feedback"])
def get_overall(request: Request, analysis_id: str):
    """종합 피드백: 전체 유사도 점수, 그룹별 점수, 가장 어긋난 구간, 주요 문제점."""
    return _finished_result(request, analysis_id)["overall"]


@router.get("/analyses/{analysis_id}/joints", response_model=schemas.JointsFeedback, tags=["feedback"])
def get_joints(
    request: Request,
    analysis_id: str,
    include_series: bool = Query(False, description="80프레임 시계열 포함"),
):
    """관절별 피드백: 부위별 각도를 구간 평균, 임팩트 순간, 움직임 폭으로 비교."""
    joints = _finished_result(request, analysis_id)["joints"]
    return {"joints": joints if include_series else _strip_series(joints)}


@router.get("/analyses/{analysis_id}/phases", response_model=schemas.PhasesFeedback, tags=["feedback"])
def get_phases(request: Request, analysis_id: str):
    """구간별 피드백: 구간별 길이(템포), 유사도, 크게 다른 관절.

    구간 구성은 모델 버전에 따라 달라지므로 배열 순서대로 그리고, key 로 구분하세요.
    """
    return _finished_result(request, analysis_id)["phases"]


@router.get("/analyses/{analysis_id}/speed", response_model=schemas.SpeedFeedback, tags=["feedback"])
def get_speed(request: Request, analysis_id: str):
    """속도 피드백: 스윙 시간, 최대 손 속도, 회전 속도, 꼬임 순서.

    현재 모델(0.1)에서는 값이 비어 있고 available=false 입니다. 다음 버전에서 채워집니다.
    """
    return _finished_result(request, analysis_id)["speed"]


@router.get("/analyses/{analysis_id}/coaching", response_model=schemas.Coaching, tags=["feedback"])
def get_coaching(request: Request, analysis_id: str):
    """LLM(OpenAI) 코칭 문장: 전체 요약·핵심 코칭·부위별 유지/개선 포인트.

    생성에 실패했거나 OpenAI 키가 없으면 404 입니다. 프론트는 이때 규칙 기반 문장을 씁니다.
    """
    coaching = _finished_result(request, analysis_id).get("coaching")
    if coaching is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "LLM 코칭 문장이 없습니다.")
    return coaching


@router.get("/analyses/{analysis_id}/reference-motion", response_model=schemas.ReferenceMotionResponse, tags=["feedback"])
def get_reference_motion(request: Request, analysis_id: str):
    """프로 대표 스켈레톤 + 같은 좌표로 맞춘 사용자 스켈레톤 (시각화용, 점수와 무관).

    구간마다 진행률 0~1 을 20개 시점으로 나눠, 같은 시점끼리 겹쳐 그리면 된다.
    이 기능 이전에 분석한 스윙에는 사용자 스켈레톤이 저장돼 있지 않아 404 입니다.
    """
    from feedback.reference_motion import load_reference_motion, motion_response

    result = _finished_result(request, analysis_id)
    stored = result.get("motion") if isinstance(result, dict) else None
    if not stored:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "이 분석에는 기준 동작 비교 데이터가 없습니다. 새 영상 분석이 필요합니다.")
    motion = load_reference_motion()
    if motion is None:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "기준 동작 파일(data/reference_motion.npz)이 없습니다.")
    job = _jobs(request).get(analysis_id)
    handedness = (job.input or {}).get("handedness") if job is not None else None
    return motion_response(analysis_id, stored, motion, handedness=handedness, improved=_improved_motion(stored))


def _improved_motion(stored: dict):
    """VAE 개선 자세. 모델 파일이 없거나 계산에 실패하면 None (나머지 응답은 그대로)."""
    try:
        from feedback.pose_vae import improved_motion, load_pose_vae

        model = load_pose_vae()
        return None if model is None else improved_motion(model, stored.get("phases") or {})
    except Exception:
        logger.warning("improved motion skipped", exc_info=True)
        return None
