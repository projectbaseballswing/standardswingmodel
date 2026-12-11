"""API 요청/응답 스키마. 필드 이름과 단위를 고정해서 이후 LLM 피드백 입력으로도 그대로 쓴다."""

from __future__ import annotations

from datetime import datetime
from typing import Any, Dict, List, Literal, Optional

from pydantic import BaseModel, Field

Level = Literal["good", "caution", "warning"]
# 값을 얼마나 믿을 수 있는지. 영상 품질과 기준 데이터 표본 수로 정한다.
Reliability = Literal["high", "medium", "low"]
Direction = Literal["similar", "higher", "lower"]
JobStatus = Literal["queued", "processing", "done", "failed"]


# ----------------------------------------------------------------------
# 공통
# ----------------------------------------------------------------------
class Quality(BaseModel):
    source_fps: Optional[float] = None
    feature_fps: Optional[float] = None
    n_frames: Optional[int] = None
    impact_frame_in_video: Optional[int] = None
    pad_left_frames: int = Field(0, description="임팩트 전 60프레임을 채우려고 반복한 프레임 수")
    pad_right_frames: int = Field(0, description="임팩트 후 20프레임을 채우려고 반복한 프레임 수")
    max_missing_gap: Optional[int] = Field(None, description="타자 bbox 최대 연속 결측 프레임 수")
    nan_ratio: Optional[float] = None
    joint_visibility: Dict[str, float] = Field(default_factory=dict)
    depth_scale: Optional[float] = Field(
        None, description="이미지 z -> 월드 z 배율. 프로 영상은 0.27~0.35. 0.25~0.36 을 벗어나면 깊이를 쓰는 항목(팔꿈치 각도, 어깨/골반 회전)을 빼고 분석")
    warnings: List[str] = Field(default_factory=list)


# ----------------------------------------------------------------------
# 종합 피드백
# ----------------------------------------------------------------------
class GroupScore(BaseModel):
    key: str = Field(description="lead_arm / rear_arm / torso / lead_leg / rear_leg")
    name: str = Field(description="화면 표시용 이름. 좌우타에 맞춰 좌/우로 변환됨")
    available: bool = True
    reliability: Reliability = Field("medium", description="피처가 하나뿐이거나 검출이 불안정한 부위는 낮다")
    feature_count: int = Field(0, description="이 부위를 이루는 피처 수")
    distance: Optional[float] = None
    score: Optional[float] = None


class ScoreContribution(BaseModel):
    key: str = Field(description="lead_arm / rear_arm / torso / lead_leg / rear_leg")
    name: str = Field(description="화면 표시용 부위 이름. 좌우타에 맞춰 변환됨")
    reliability: Reliability = Field("medium", description="낮으면 화면에서 흐리게(참고용) 표시. 비중 계산에는 포함")
    score: Optional[float] = Field(None, description="그 부위 점수(0~100). 막대 색/상태 판정용")
    share: float = Field(description="자세 계산의 표준화 차이 제곱합 중 부위의 상대 비중(0~1). 표시 부위 내 합은 반올림 오차를 제외하면 1. 종합점수 감점량이 아님")


class WorstSegment(BaseModel):
    start_frame: int
    end_frame: int
    phase: str
    distance: float


class Issue(BaseModel):
    type: Literal["joint_angle"]
    joint: str
    joint_name: str
    phase: str
    phase_name: str
    user: Optional[float] = None
    reference: Optional[float] = None
    diff: Optional[float] = None
    z_score: Optional[float] = None
    direction: Direction
    direction_text: Optional[str] = Field(None, description="화면용 방향 문구. 예) '기준보다 더 펴져 있어요'")
    level: Level


class RotationCheck(BaseModel):
    key: str = Field(description="hip_opens / shoulder_opens / plant_separation / separation_releases")
    name: str
    passed: Optional[bool] = Field(None, description="측정하지 못하면 null")
    value: Optional[float] = Field(None, description="착지->임팩트 회전량, 또는 착지 때 꼬임(도)")
    unit: str = "deg"
    affects_score: bool = Field(description="true 인 확인(골반, 어깨)이 모두 실패하면 자세 점수에 상한이 걸린다")
    pro_pass_rate: float = Field(description="프로 스윙 중 통과한 비율")
    message: str = Field(description="화면용 문장")


class OverallFeedback(BaseModel):
    model_version: str = Field(description="비교 모델 버전. 값의 의미가 바뀌면 올라간다")
    available: bool = Field(True, description="이 피드백을 계산할 수 있었는지")
    reliability: Reliability = Field("medium", description="값의 신뢰도")
    score: Optional[float] = Field(None, description="0~100. 0.2.1 부터 자세 점수 70% + 속도 점수 30%. 평균적인 프로가 80점")
    posture_score: Optional[float] = Field(None, description="자세만 본 점수. 프로 선수 스윙이 기준과 보통 떨어진 거리를 80점으로 환산")
    speed_score: Optional[float] = Field(None, description="최대 손 속도 점수. 프로 중앙값 80점, 상위 10% 100점")
    posture_capped: bool = Field(False, description="골반과 어깨가 모두 돌지 않아 자세 점수에 상한(40점)이 걸렸는지")
    rotation_checks: List[RotationCheck] = Field(default_factory=list, description="착지->임팩트 몸통 회전 확인")
    distance: Optional[float] = Field(None, description="기준 템플릿과의 거리")
    typical_pro_distance: Optional[float] = Field(None, description="80점에 해당하는 거리")
    group_scores: List[GroupScore]
    score_contributions: List[ScoreContribution] = Field(
        default_factory=list, description="자세 계산에 사용한 표준화 차이의 부위별 상대 비중. 저신뢰 부위도 포함하며 코칭 우선순위가 아님. 과거 기록은 없을 수 있음")
    worst_segment: Optional[WorstSegment] = None
    frame_distances: List[Optional[float]] = Field(
        description="기준 시간축 지점별 거리. 0.1 은 80프레임, 0.2 는 구간 4개 × 20등분")
    top_issues: List[Issue] = Field(default_factory=list, description="기준과 가장 많이 벌어진 항목")
    top_strengths: List[Issue] = Field(default_factory=list, description="기준에 가장 가까운 항목")
    quality: Quality


# ----------------------------------------------------------------------
# 관절별 피드백
# ----------------------------------------------------------------------
class JointPhaseStat(BaseModel):
    phase: str
    phase_name: str
    available: bool = Field(True, description="이 구간이 영상에 담겨 비교할 수 있었는지")
    user_mean: Optional[float] = None
    reference_mean: Optional[float] = None
    reference_std: Optional[float] = None
    diff: Optional[float] = Field(None, description="user_mean - reference_mean")
    z_score: Optional[float] = Field(None, description="기준 스윙들의 편차 대비 차이")
    direction: Direction
    direction_text: Optional[str] = Field(None, description="화면용 방향 문구. 예) '기준보다 더 펴져 있어요'")
    level: Level


class JointImpact(BaseModel):
    user: Optional[float] = None
    reference: Optional[float] = None
    diff: Optional[float] = None
    z_score: Optional[float] = None
    level: Level


class RangeOfMotion(BaseModel):
    user: Optional[float] = None
    reference: Optional[float] = None
    diff: Optional[float] = None


class JointSeries(BaseModel):
    user: List[Optional[float]]
    reference: List[Optional[float]]
    reference_std: List[Optional[float]]


class JointFeedback(BaseModel):
    key: str
    name: str
    body_part: str = Field(description="lead_arm / rear_arm / torso / lead_leg / rear_leg")
    body_part_name: str = Field("", description="화면 표시용 부위 이름. 좌우타에 맞춰 좌/우로 변환됨")
    description: str
    unit: str = Field(description="deg(각도) 또는 body(몸 크기 대비 길이)")
    direction_labels: Optional[Dict[str, str]] = Field(
        None, description="higher / lower 일 때 '기준보다' 뒤에 붙일 말. 예) {'higher': '더 펴져 있어요'}")
    available: bool = Field(True, description="이 관절을 비교할 수 있었는지")
    reliability: Reliability = "medium"
    contribution: Optional[float] = Field(
        None, description="같은 부위 내 표시 피처의 표준화 차이 상대 비중(0~1). 저신뢰 피처는 null이며 분모에서도 제외. 종합점수 감점량이 아님")
    level: Level
    worst_phase: Optional[str] = Field(None, description="가장 많이 벌어진 구간. available=false 면 null")
    impact: Optional[JointImpact] = None
    range_of_motion: Optional[RangeOfMotion] = None
    phases: List[JointPhaseStat]
    series: Optional[JointSeries] = None


class JointsFeedback(BaseModel):
    joints: List[JointFeedback]


# ----------------------------------------------------------------------
# 구간별 피드백
# ----------------------------------------------------------------------
class PhaseDeviation(BaseModel):
    joint: str
    joint_name: str
    diff: Optional[float] = None
    z_score: Optional[float] = None
    direction: Direction
    direction_text: Optional[str] = Field(None, description="화면용 방향 문구. 예) '기준보다 더 펴져 있어요'")
    level: Level


class PhaseFeedback(BaseModel):
    key: str = Field(description="구간 키. 구간 구성은 모델 버전에 따라 늘어날 수 있다")
    name: str
    available: bool = Field(True, description="이 구간이 영상에 담겨 분석할 수 있었는지")
    reliability: Reliability = "medium"
    unavailable_reason: Optional[str] = Field(None, description="available=false 일 때 이유")
    reference_frames: Optional[List[int]] = Field(None, description="[시작, 끝) 기준 프레임")
    user_frames: Optional[List[int]] = Field(None, description="[시작, 끝) 사용자 프레임")
    reference_duration_ms: Optional[float] = None
    user_duration_ms: Optional[float] = None
    tempo_ratio: Optional[float] = Field(None, description="user/reference. 1보다 크면 기준보다 느림")
    tempo_level: Optional[Level] = None
    distance: Optional[float] = None
    score: Optional[float] = None
    top_deviations: List[PhaseDeviation]
    warnings: List[str]


class Rhythm(BaseModel):
    description: str
    user: Optional[float] = None
    reference: Optional[float] = None


class PhasesFeedback(BaseModel):
    model_version: str
    impact_frame: int
    user_fps: float
    reference_fps: float
    rhythm: Rhythm
    phases: List[PhaseFeedback]
    events: Dict[str, object] = Field(
        default_factory=dict,
        description="이벤트별 프레임과 임팩트 기준 시점(ms). 0.2 부터 제공",
    )


# ----------------------------------------------------------------------
# 속도 (다음 모델 버전에서 값이 채워진다. 지금은 available=false)
# ----------------------------------------------------------------------
class SpeedMetric(BaseModel):
    key: str = Field(description="예: swing_time, peak_hand_speed, hip_rotation_speed")
    name: str
    unit: str
    available: bool = False
    reliability: Reliability = "low"
    user: Optional[float] = None
    reference: Optional[float] = None
    reference_std: Optional[float] = None
    diff: Optional[float] = None
    z_score: Optional[float] = None
    level: Optional[Level] = None


class SpeedFeedback(BaseModel):
    model_version: str
    available: bool = False
    metrics: List[SpeedMetric] = Field(default_factory=list)


# ----------------------------------------------------------------------
# 분석 작업
# ----------------------------------------------------------------------
class CoachFeedback(BaseModel):
    """'AI 코치의 한마디'를 문제→원인→교정→추천훈련 4단으로 펼친 것."""

    problem: str = Field(description="무엇이 아쉬운지")
    cause: str = Field(description="왜 그런지")
    fix: str = Field(description="어떻게 고치면 되는지")
    drill: str = Field(description="추천 훈련(드릴)")


class PartCoaching(BaseModel):
    key: str = Field(description="부위 key (예: front_arm)")
    summary: str
    keep_points: List[str] = Field(default_factory=list)
    improve_points: List[str] = Field(default_factory=list)
    # 이 부위의 4단 코칭. LLM 코칭일 때만, 옛 응답·폴백엔 없을 수 있다.
    coach_feedback: Optional[CoachFeedback] = None


class JointCoaching(BaseModel):
    key: str = Field(description="관절(피처) key (예: lead_elbow_angle)")
    comment: str


class PhaseCoaching(BaseModel):
    key: str = Field(description="구간 key (예: stride/transition/swing/follow)")
    card_line: str = Field(description="구간 카드용 짧은 한 줄(상태 중심)")
    comment: str = Field(description="구간 상세 서술(수치·top_deviation 근거)")
    tip: str = Field(description="구간 개선 실천 팁 한 문장")


class Coaching(BaseModel):
    """LLM(OpenAI)이 만든 코칭 문장. 생성에 실패하면 응답에서 통째로 빠진다."""

    overall_summary: str
    overall_coach: str
    # LLM 코칭일 때만 채워진다. 규칙 기반 폴백/옛 캐시에는 없을 수 있다.
    coach_feedback: Optional[CoachFeedback] = None
    parts: List[PartCoaching] = Field(default_factory=list)
    # coaching_scope='full' 일 때만 채워진다. overall 이면 빈 리스트.
    joints: List[JointCoaching] = Field(default_factory=list)
    phases: List[PhaseCoaching] = Field(default_factory=list)
    # 종합(overall+parts)을 먼저 주고 관절·구간(joints/phases)을 뒤이어 채울 때의 상태.
    # 'pending'=생성 중, 'done'=완료, 'failed'=실패. None 이면 확장 코칭을 애초에 안 만든다.
    extended_status: Optional[str] = Field(
        None, description="관절·구간 서술 생성 상태: pending/done/failed. 종합을 먼저 보여줄 때 pending."
    )


class CoachingReviewStatus(BaseModel):
    """Public status only; private candidates/reviewer notes never leave the API."""

    status: Literal["approved", "review_required", "blocked", "generation_failed"]
    source: Literal["openai", "rules"]
    display_allowed: bool = False
    reason: str


class AnalysisReport(BaseModel):
    model_version: str
    analysis_contract: Optional[Dict[str, Any]] = Field(
        None, description='새 분석의 기준 모델·점수 계산 식별 정보. 과거 기록에 현재 값을 소급하지 않는다.',
    )
    overall: OverallFeedback
    joints: List[JointFeedback]
    phases: PhasesFeedback
    speed: SpeedFeedback
    coaching: Optional[Coaching] = Field(
        None, description="LLM 코칭 문장. 없으면 프론트가 규칙 기반으로 채운다."
    )
    coaching_review: Optional[CoachingReviewStatus] = None
    phase_frames: Dict[str, List[int]] = Field(
        default_factory=dict,
        description="구간별 프레임 경계 {phase: [start, end]}. 재생 프레임→구간 매핑용(마네킹 품질 색코딩).",
    )


class AnalysisError(BaseModel):
    code: str
    message: str


class AnalysisCreated(BaseModel):
    analysis_id: str
    status: JobStatus


class Analysis(BaseModel):
    analysis_id: str
    video_status: Literal['available', 'deleting', 'deleted', 'unavailable'] = 'unavailable'
    user_id: Optional[str] = None
    recorded_at: Optional[datetime] = None
    status: JobStatus
    stage: Optional[str] = Field(None, description="처리 중인 단계")
    created_at: datetime
    finished_at: Optional[datetime] = None
    input: Dict[str, object] = Field(default_factory=dict)
    error: Optional[AnalysisError] = None
    result: Optional[AnalysisReport] = None


class SwingListItem(BaseModel):
    analysis_id: str
    video_status: Literal['available', 'deleting', 'deleted', 'unavailable'] = 'unavailable'
    recorded_at: datetime = Field(description="표시 시각. 촬영 시각이 없으면 서버에 등록된 시각을 사용")
    status: JobStatus
    score: Optional[float] = Field(None, description="분석이 done인 경우의 종합 점수. 미완료/실패/미제공이면 null")
    thumbnail_url: Optional[str] = Field(None, description="영상 첫 프레임 썸네일 서명 URL. 썸네일이 없으면(옛 기록 등) null")


class SwingListResponse(BaseModel):
    user_id: str
    year_month: Optional[str] = Field(None, description="요청한 YYYY-MM. 전체 조회 시 null")
    count: int
    items: List[SwingListItem]


class ComparisonPart(BaseModel):
    """부위별 이전 대비. 이전 리포트에 같은 부위가 없으면 previous_score/delta는 null."""

    key: str
    previous_score: Optional[float] = None
    delta: Optional[float] = Field(None, description="이번 점수 − 이전 점수")


class ComparisonPhase(BaseModel):
    """구간별 이전 대비 점수. 이전에 같은 구간이 없으면 previous_score/delta는 null."""

    key: str
    previous_score: Optional[float] = None
    current_score: Optional[float] = None
    delta: Optional[float] = Field(None, description="이번 구간 점수 − 이전 구간 점수")


class ComparisonJoint(BaseModel):
    """관절별 '기준(프로)과의 차이' 이전 대비.

    gap_narrowed = |이전 차이| − |이번 차이|. +면 프로에 더 가까워짐(개선), −면 멀어짐(악화).
    그래프용 시계열은 무거우므로 이 응답에 넣지 않는다 — 프론트가 previous_analysis_id로
    GET /analyses/{id}?include_series=true 를 불러 이전 series를 받아 겹쳐 그린다.
    """

    key: str
    body_part: Optional[str] = None
    previous_diff: Optional[float] = None
    current_diff: Optional[float] = None
    gap_narrowed: Optional[float] = None


class ComparisonResponse(BaseModel):
    """현재 분석을 같은 회원의 직전 분석과 비교한 결과.

    직전 분석이 없으면(첫 스윙) has_previous=false이고 나머지는 비어 있다.
    delta는 참고용으로 내려주며, 프론트는 previous_score로 반복 피드백을 그린다.
    """

    has_previous: bool
    comparable: bool = False
    comparison_reason: str = 'comparison_metadata_missing'
    previous_analysis_id: Optional[str] = None
    previous_recorded_at: Optional[datetime] = None
    overall_previous_score: Optional[float] = None
    overall_delta: Optional[float] = None
    parts: List[ComparisonPart] = Field(default_factory=list)
    phases: List[ComparisonPhase] = Field(default_factory=list)
    joints: List[ComparisonJoint] = Field(default_factory=list)
    coaching: Optional[Coaching] = Field(
        None,
        description="이전 대비 LLM 코칭. 키 없음/실패 시 null → 프론트는 규칙 기반 폴백.",
    )
    coaching_review: Optional[CoachingReviewStatus] = None


class VideoURL(BaseModel):
    analysis_id: str
    url: str
    expires_in: int = Field(description="발급 시점 기준 유효기간(초). 만료 시 다시 조회")


class VideoDeleted(BaseModel):
    analysis_id: str
    video_status: Literal['deleted'] = 'deleted'
    already_deleted: bool


class Health(BaseModel):
    status: Literal["ok"]
    model_version: str
    mock: bool = Field(False, description="목업 모드 여부. true 면 고정된 샘플 응답을 돌려준다")
    template_path: str
    video_pipeline_loaded: bool


# ----------------------------------------------------------------------
# 기준 동작 (시각화용, 점수와 무관)
# ----------------------------------------------------------------------
Point3 = List[float]  # [x, y, z]


class MotionBone(BaseModel):
    name: str
    length: float = Field(description="표준 체형의 뼈 길이 (몸통 길이 = 1). 기준 스켈레톤은 늘 이 길이")


class ReferencePose(BaseModel):
    joints: List[List[Point3]] = Field(description="[시점][관절] = [x, y, z]. 관절 순서는 joint_names")
    root: List[Point3] = Field(description="[시점] 임팩트 순간 골반 중심 기준 골반 중심 위치 (프로 중앙값)")
    spread_deg: List[List[float]] = Field(
        description="[시점][뼈] 프로들 사이에서 뼈 방향이 퍼진 정도(도, 중앙값). 클수록 프로마다 다른 부분. 뼈 순서는 bones"
    )
    swings_used: int


class UserPose(BaseModel):
    start_frame: int
    end_frame: int
    frames: List[float] = Field(description="[시점] 분석 영상의 프레임 번호 (소수 = 두 프레임 사이). /pose-3d 프레임 번호와 같다")
    timestamps_s: List[float] = Field(description="[시점] frames / fps (초)")
    joints: List[List[Point3]] = Field(description="[시점][관절] 사용자 실제 좌표. 뼈 길이는 사용자 체형 그대로")
    root: Optional[List[Point3]] = Field(None, description="[시점] 임팩트 순간 골반 중심 기준 골반 중심 위치. 임팩트를 못 찾으면 null")


class ImprovedPose(BaseModel):
    joints: List[List[Point3]] = Field(description="[시점][관절] VAE 개선 자세. 사용자 뼈 길이(체형)로 조립, 좌표는 user 와 같다")
    change_deg: List[List[float]] = Field(description="[시점][뼈] 사용자 자세에서 바뀐 각도(도). 뼈 순서는 bones 와 같다")
    applied: List[float] = Field(description="[시점] 개선 적용 정도. 0 = 사용자 자세 그대로, 1 = 프로다운 자세로 고침")


class ImprovementChange(BaseModel):
    phase: str
    phase_name: str
    bone: str
    bone_name: str
    max_change_deg: float = Field(description="이 구간에서 이 뼈가 가장 많이 바뀐 각도(도)")
    at_point: int = Field(description="가장 많이 바뀐 시점 번호 (progress 번호)")


class Improvement(BaseModel):
    version: str
    largest_changes: List[ImprovementChange] = Field(description="많이 바뀐 순서로 (구간, 뼈) 최대 5개. 고칠 곳이 없으면 빈 목록")


class MotionPhase(BaseModel):
    key: str
    name: str
    start_event: str
    end_event: str
    progress: List[float] = Field(description="[시점] 구간 진행률 0~1. 기준과 사용자가 같은 시점끼리 대응")
    reference: Optional[ReferencePose] = None
    user: Optional[UserPose] = Field(None, description="사용자 영상에 이 구간이 없으면 null (예: 앞발 들기가 잘린 영상)")
    improved: Optional[ImprovedPose] = Field(
        None, description="VAE 개선 자세: 사용자 스윙을 프로다운 스윙으로 옮긴 자세. 사용자 구간이 없거나 모델이 없으면 null")


class ReferenceMotionResponse(BaseModel):
    """프로 대표 스켈레톤과, 같은 좌표·같은 시점으로 맞춘 사용자 스켈레톤.

    점수에는 쓰지 않는다. 기준 스켈레톤은 특정 선수가 아니라 프로 스윙들의 뼈 방향 중 가장 많이 몰린 방향을
    표준 체형에 이어 붙여 만든 자세다. 좌표 규칙은 coordinate_convention, 자세한 설명은 docs/reference-motion-api.md.
    """

    analysis_id: str
    version: str
    method: str
    reference_model_version: Optional[str] = None
    handedness: Optional[str] = Field(None, description="right/left. 좌타는 좌표가 좌우반전(우타 기준)되어 있다")
    coordinate_convention: Dict[str, str]
    joint_names: List[str]
    draw_edges: List[List[int]] = Field(description="화면에 그릴 선 (joint_names 번호 쌍)")
    bones: List[MotionBone]
    fps: Optional[float] = None
    frame_count: Optional[int] = None
    events: Dict[str, Optional[int]] = Field(default_factory=dict, description="이벤트 프레임 번호")
    phases: List[MotionPhase]
    improvement: Optional[Improvement] = Field(None, description="개선 자세 요약. 모델 파일(feedback/pose_vae.npz)이 없으면 null")
