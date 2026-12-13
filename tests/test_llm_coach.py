"""llm_coach 의 입력 압축과 실패 폴백을 네트워크 없이 검증한다."""

from __future__ import annotations

import json
from pathlib import Path

import copy

from feedback.llm_coach import (
    GOOD_SCORE,
    build_comparison_input,
    build_llm_input,
    generate_coaching,
    generate_comparison_coaching,
    generate_extended_coaching,
)

FIXTURE = Path(__file__).resolve().parent.parent / "api" / "fixtures" / "analysis_sample.json"


def _report() -> dict:
    return json.loads(FIXTURE.read_text(encoding="utf-8"))


def _worse_previous(current: dict) -> dict:
    """현재보다 점수가 낮고 기준과 더 벌어진 '직전' 리포트를 만든다 → 현재가 '개선'으로 나와야 한다."""
    from tests.test_report_contract import contract
    current['analysis_contract']=contract(current['model_version'])
    prev = copy.deepcopy(current)
    prev["overall"]["score"] = (current["overall"]["score"] or 0) - 10
    for g in prev["overall"].get("group_scores") or []:
        if isinstance(g.get("score"), (int, float)):
            g["score"] = g["score"] - 8
    for j in prev.get("joints") or []:
        impact = j.get("impact") or {}
        if isinstance(impact.get("diff"), (int, float)):
            impact["diff"] = impact["diff"] * 2  # 기준과 더 벌어짐
    for p in (prev.get("phases") or {}).get("phases") or []:
        if isinstance(p.get("score"), (int, float)):
            p["score"] = p["score"] - 10
    return prev


def test_build_llm_input_summarizes_parts():
    payload = build_llm_input(_report())

    assert payload["overall_score"] is not None
    assert payload["parts"], "믿을 만한 부위가 하나 이상 있어야 한다"

    for part in payload["parts"]:
        assert part["key"]
        assert part["status"] in ("잘함", "개선필요")
        # status 는 GOOD_SCORE 기준과 일치해야 한다.
        if part["score"] is not None:
            expected = "잘함" if part["score"] >= GOOD_SCORE else "개선필요"
            assert part["status"] == expected


def test_build_llm_input_drops_low_reliability():
    report = _report()
    # 모든 부위를 신뢰도 low 로 만들면 추려낸 부위가 없어야 한다.
    for group in report["overall"]["group_scores"]:
        group["reliability"] = "low"

    assert build_llm_input(report)["parts"] == []


def test_generate_coaching_without_key_returns_none():
    # 키가 없으면 네트워크를 타지 않고 바로 None.
    assert generate_coaching(_report(), api_key="", model="gpt-6-luna") is None


def test_generate_coaching_no_parts_returns_none():
    report = _report()
    report["overall"]["group_scores"] = []
    report["joints"] = []
    # 믿을 부위가 없으면 키가 있어도 LLM 을 부르지 않는다.
    assert generate_coaching(report, api_key="fake-key", model="gpt-6-luna") is None


# ---------------------------------------------------------------------------
# scope='full' (관절/구간까지) — 유료 전환 후 켤 휴면 기능. 네트워크 없이 입력/스키마만 검증.
# ---------------------------------------------------------------------------
def test_overall_scope_omits_joints_and_phases():
    payload = build_llm_input(_report(), scope="overall")
    assert "joints" not in payload
    assert "phases" not in payload


def test_full_scope_includes_joints_and_phases():
    payload = build_llm_input(_report(), scope="full")

    assert payload["joints"], "믿을 만한 관절이 하나 이상 있어야 한다"
    assert payload["phases"], "분석된 구간이 하나 이상 있어야 한다"

    # 관절은 key 를 반드시 포함해야 출력과 매핑된다.
    for joint in payload["joints"]:
        assert joint["key"]
    for phase in payload["phases"]:
        assert phase["key"]


def test_full_scope_joints_match_reliable_parts():
    payload = build_llm_input(_report(), scope="full")
    part_keys = {p["key"] for p in payload["parts"]}
    # 관절은 추려진 부위(신뢰도 ok)에 속한 것만 들어간다.
    for joint in payload["joints"]:
        assert joint["body_part"] in part_keys


def test_full_scope_drops_low_reliability_phases():
    report = _report()
    for phase in report["phases"]["phases"]:
        phase["reliability"] = "low"
    assert build_llm_input(report, scope="full")["phases"] == []


def test_coaching_full_schema_shape():
    # 확장 스키마가 joints/phases 를 요구하는지 확인 (Gemini response_schema 로 쓰임).
    from feedback.llm_coach import CoachingFull

    fields = CoachingFull.model_fields
    assert "joints" in fields
    assert "phases" in fields
    assert "overall_summary" in fields  # 기본 필드 상속


# ---------------------------------------------------------------------------
# generate_extended_coaching: 종합을 먼저 보여준 뒤 관절·구간만 따로 생성(비동기 2단계).
# ---------------------------------------------------------------------------
def test_extended_coaching_schema_has_only_joints_and_phases():
    # 종합을 다시 만들지 않도록, 확장 전용 스키마는 joints/phases 만 요구한다.
    from feedback.llm_coach import ExtendedCoaching

    fields = ExtendedCoaching.model_fields
    assert set(fields) == {"joints", "phases"}


def test_generate_extended_coaching_without_key_returns_none():
    # 키가 없으면 네트워크를 타지 않고 바로 None.
    assert generate_extended_coaching(_report(), api_key="", model="gpt-6-luna") is None


def test_generate_extended_coaching_no_joints_or_phases_returns_none():
    report = _report()
    report["joints"] = []
    report["phases"]["phases"] = []
    # 믿을 관절·구간이 없으면 키가 있어도 LLM 을 부르지 않는다.
    assert generate_extended_coaching(report, api_key="fake-key", model="gpt-6-luna") is None


def test_phase_coaching_has_card_line_comment_tip():
    # 구간 코칭은 카드 짧은 줄 + 상세 서술 + 실천 팁 3종을 요구한다(목업 1:1).
    from feedback.llm_coach import PhaseCoaching

    fields = PhaseCoaching.model_fields
    assert {"key", "card_line", "comment", "tip"} <= set(fields)


# ---------------------------------------------------------------------------
# 비교(이전 대비) 코칭 — 네트워크 없이 입력/단락만 검증
# ---------------------------------------------------------------------------
def test_comparison_input_part_deltas_and_status():
    current = _report()
    prev = _worse_previous(current)
    payload = build_comparison_input(current, prev, scope="overall")

    assert payload["overall"]["delta"] == 10.0  # 현재가 10점 높음
    assert payload["parts"], "비교할 부위가 있어야 한다"
    for part in payload["parts"]:
        assert part["previous_score"] is not None
        assert part["delta"] == round(part["current_score"] - part["previous_score"], 1)
        # 이전이 8점 낮으므로 전부 '개선'(delta>2).
        assert part["status"] == "개선"
    # overall scope 는 관절/구간을 넣지 않는다.
    assert "joints" not in payload and "phases" not in payload


def test_comparison_input_full_includes_joints_and_phases():
    current = _report()
    prev = _worse_previous(current)
    payload = build_comparison_input(current, prev, scope="full")

    assert payload["joints"], "관절 비교가 있어야 한다"
    assert payload["phases"], "구간 비교가 있어야 한다"
    # 이전 diff를 2배로 벌려놨으니 현재가 프로에 더 가까움 → gap_narrowed > 0.
    # 현재 차이가 0 이면 2배로 벌려도 0 이라 개선 폭도 0 이다. 그런 관절은 뺀다.
    narrowed = [j["gap_narrowed"] for j in payload["joints"]
                if j["gap_narrowed"] is not None and j["current_diff"]]
    assert narrowed and all(v > 0 for v in narrowed)
    # 구간 점수는 이전이 10점 낮으므로 '개선'.
    for ph in payload["phases"]:
        if ph["delta"] is not None:
            assert ph["status"] == "개선"
    # 구간마다 '가장 벌어진 관절'(top_deviation)이 입력에 실려야 부위를 콕 집어 말할 수 있다.
    assert any(ph.get("top_deviation") for ph in payload["phases"])
    for ph in payload["phases"]:
        top = ph.get("top_deviation")
        if top is not None:
            assert top["name"] and "diff" in top and "direction" in top


def test_comparison_input_missing_previous_part_gives_null_delta():
    current = _report()
    prev = _worse_previous(current)
    # 이전에서 한 부위를 통째로 제거 → 그 부위는 previous_score/delta null, status 비교불가.
    prev["overall"]["group_scores"] = [
        g for g in prev["overall"]["group_scores"] if g.get("key") != "torso"
    ]
    payload = build_comparison_input(current, prev, scope="overall")
    torso = next((p for p in payload["parts"] if p["key"] == "torso"), None)
    if torso is not None:  # torso 가 현재 신뢰도 ok일 때만 검증
        assert torso["previous_score"] is None
        assert torso["delta"] is None
        assert torso["status"] == "비교불가"


def test_generate_comparison_coaching_without_key_returns_none():
    current = _report()
    assert generate_comparison_coaching(
        current, _worse_previous(current), api_key="", model="gpt-6-luna"
    ) is None


def test_phase_input_carries_related_deviations_and_continuity():
    """구간 코칭이 '수치 읊기'를 넘도록 보조 차이와 앞 구간 연결 근거를 함께 넘긴다."""
    from feedback.coaching_compact import compact_coaching_input, expand_coaching_input
    from feedback.coaching_evidence import PHASE_ORDER, RELATED_DEVIATIONS
    from tests.test_report_contract import contract

    report = _report()
    report["analysis_contract"] = contract(report["model_version"])
    payload = build_llm_input(report, scope="full")
    issues = {(o["phase"], o["joint"]): o for o in payload["observations"] if o["level"] != "good"}
    keys = [ph["key"] for ph in payload["phases"]]
    assert any(ph["related_deviations"] for ph in payload["phases"])
    for ph in payload["phases"]:
        related = ph["related_deviations"]
        assert len(related) <= RELATED_DEVIATIONS
        assert all(o["phase"] == ph["key"] and o["level"] != "good" for o in related)
        top = ph["top_deviation"]
        if top is None:
            assert related == [] and ph["continued_from_previous_phase"] == []
            continue
        # 보조 항목은 top 보다 크지 않고 top 과 다른 관절이다.
        assert all(abs(o["z_score"]) <= abs(top["z_score"]) and o["joint"] != top["joint"] for o in related)
        prev = ph["previous_phase"]
        index = PHASE_ORDER.index(ph["key"])
        assert prev is None or (prev in keys and PHASE_ORDER.index(prev) == index - 1)
        shown = {o["joint"]: o for o in [top, *related]}
        for joint in ph["continued_from_previous_phase"]:
            assert joint in shown and prev is not None
            assert issues[(prev, joint)]["direction"] == shown[joint]["direction"]
    assert payload["phases"][0]["continued_from_previous_phase"] == []
    # 압축 입력에서도 근거 ID 참조로 손실 없이 왕복한다.
    assert expand_coaching_input(compact_coaching_input(payload)) == payload


def test_spelling_fix_applies_to_nested_text_only():
    from feedback.llm_coach import _fix_spelling

    raw = {"phases": [{"key": "swing", "comment": "뒷쪽 엉덩이가 내려가요. 앞발을 내딛을 때", "tip": "내딛어 보세요"}], "n": 1}
    fixed = _fix_spelling(raw)
    assert fixed["phases"][0]["comment"] == "뒤쪽 엉덩이가 내려가요. 앞발을 내디딜 때"
    assert fixed["phases"][0]["tip"] == "내디뎌 보세요"
    assert fixed["phases"][0]["key"] == "swing" and fixed["n"] == 1
    assert _fix_spelling("팔꿈치の 굽힘") == "팔꿈치의 굽힘"
    assert _fix_spelling("자세가 이어진 때문일 수 있어요.") == "자세가 이어진 것 때문일 수 있어요."
    # 이미 올바른 표현은 건드리지 않는다.
    for ok in ("이어졌기 때문일 수 있어요.", "그 때문에", "이어진 것 때문일 수 있어요."):
        assert _fix_spelling(ok) == ok


def test_joint_flow_describes_reference_and_user_changes():
    """기준 흐름은 코드가 몸의 말로 계산하고, 잡음 수준 차이는 같은 흐름으로 본다."""
    from feedback.coaching_evidence import joint_flow
    from feedback.reference_guide import JOINT_GUIDE

    def row(phase, reference, user):
        return {"phase": phase, "reference": reference, "user": user}

    # 꼬임: 착지 후 준비에서 가장 커졌다가(값이 작아짐) 풀린다. 선수도 같은 흐름.
    rows = [row("stride", -4.4, -1.4), row("transition", -8.8, -11.7),
            row("swing", -1.4, -0.4), row("follow", 13.5, 12.7)]
    flow = joint_flow("hip_shoulder_separation", "deg", rows)
    guide = JOINT_GUIDE["hip_shoulder_separation"]
    assert [s[3] for s in flow["steps"]] == ["same", "same", "same"]
    assert flow["steps"][1][:3] == ["transition", "swing", guide["up"]]  # 꼬임이 풀림
    assert flow["extremes"][guide["min"]] == "transition"
    assert flow["extremes_differ"] == {}

    # 같은 방향인데 선수가 훨씬 덜 열리면 less, 반대 방향이면 different(선수 변화 포함).
    rows = [row("swing", 15.9, 10.9), row("follow", 53.1, 20.0)]
    assert joint_flow("hip_turn", "deg", rows)["steps"][0][3] == "less"
    rows = [row("swing", 1.6, 1.4), row("follow", 1.2, 1.6)]
    step = joint_flow("lead_ankle_x_from_hip", "body", rows)["steps"][0]
    assert step[3] == "different" and step[4] == JOINT_GUIDE["lead_ankle_x_from_hip"]["up"]
    # 측정이 빠진 구간은 건너뛰어 잇지 않는다.
    rows = [row("stride", 0.0, 0.0), row("swing", 1.0, 1.0)]
    assert joint_flow("hand_y_from_shoulder", "body", rows)["steps"] == []


def test_every_feature_has_a_guide_entry():
    from feedback.coaching_evidence import FEATURE_PART
    from feedback.reference_guide import JOINT_GUIDE

    assert set(JOINT_GUIDE) == set(FEATURE_PART)
    for entry in JOINT_GUIDE.values():
        assert {"role", "up", "down", "max", "min"} <= set(entry)
