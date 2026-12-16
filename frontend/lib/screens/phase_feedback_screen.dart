import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../data/feedback_repository.dart';
import '../models/feedback.dart';
import '../theme/app_theme.dart';
import '../widgets/coaching_pending_note.dart';
import '../widgets/coaching_status_note.dart';
import '../widgets/feedback_metrics.dart';
import '../widgets/swing_video.dart';

/// 구간별 피드백 화면.
///
/// 종합 피드백에서 "구간별 피드백 보기" 를 누르면 들어온다.
/// 관절별 분석이 "어느 부위" 라면, 이 화면은 "스윙의 어느 타이밍(구간)" 이
/// 어떻게 측정했는지 보여준다. 들어오면 첫 구간이 기본 선택되고, 구간 카드를
/// 누르면 그 구간의 상세가 아래에 나온다.
///
/// 새 업로드와 과거 기록 모두 서버 구간 점수를 사용한다. 이전 비교는 만들지 않는다.
/// 포즈 그림은 사용자 영상이 아니라 피그마의 구간별 대표 일러스트다.
class PhaseFeedbackScreen extends StatefulWidget {
  const PhaseFeedbackScreen({
    super.key,
    required this.feedback,
    this.videoBuilder,
  });

  /// 종합 피드백. 이 값을 구간별로 펼쳐서 보여준다.
  final OverallFeedback feedback;

  /// 테스트에서 영상 위젯을 바꿔 끼울 때 쓴다. 없으면 [SwingVideo].
  final Widget Function()? videoBuilder;

  @override
  State<PhaseFeedbackScreen> createState() => _PhaseFeedbackScreenState();
}

class _PhaseFeedbackScreenState extends State<PhaseFeedbackScreen> {
  late final FeedbackRepository _repo;
  late OverallFeedback _feedback;
  List<AnalysisPhase> get _phases => _feedback.phases;
  String? _selectedKey;
  int get _selected {
    final index = _phases.indexWhere((p) => p.key == _selectedKey);
    return index < 0 ? 0 : index;
  }

  bool get _coachingPending => _feedback.coaching?.isExtendedPending ?? false;

  void _select(int index) => setState(() => _selectedKey = _phases[index].key);

  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _repo = FeedbackRepository();
    _feedback = widget.feedback;
    // 구간 코칭이 아직 생성 중(pending)이면, 완성될 때까지 조용히 재조회해 채운다.
    if (_coachingPending) _refreshWhilePending();
  }

  @override
  void didUpdateWidget(PhaseFeedbackScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.feedback, widget.feedback)) {
      setState(() => _feedback = widget.feedback);
      if (_coachingPending) _refreshWhilePending();
    }
  }

  /// 관절·구간 코칭이 'pending' 인 동안 주기적으로 재조회해 구간 카드 문구를 채운다.
  /// 완료/실패(또는 화면 이탈·최대 시도 초과)면 멈춘다. 구간 점수는 이미 보이는 상태다.
  Future<void> _refreshWhilePending() async {
    if (_refreshing) return; // 폴링 루프 중복 실행 방지
    final id = _feedback.analysisId;
    if (id.isEmpty) return;
    _refreshing = true;
    try {
      for (
        var attempt = 0;
        attempt < 20 && mounted && _coachingPending;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!mounted) break;
        try {
          final fresh = await _repo.fetchFeedback(
            id,
          ); // firstTime:false → 단발 조회
          if (!mounted) break;
          setState(() => _feedback = fresh);
        } catch (_) {
          // 일시적 실패는 무시하고 다음 시도. 구간 점수 표시에는 영향 없다.
        }
      }
    } finally {
      _refreshing = false;
    }
  }

  @override
  void dispose() {
    _repo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasPhases = _phases.isNotEmpty;
    return Scaffold(
      backgroundColor: AppColors.groupedBackground,
      appBar: AppBar(
        backgroundColor: AppColors.groupedBackground,
        surfaceTintColor: AppColors.groupedBackground,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text('구간별 피드백'),
      ),
      body: !hasPhases
          ? const Center(child: Text('분석할 구간 정보가 없어요.'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                const Text(
                  '구간을 선택하면 점수와 소요 시간을 확인할 수 있어요.',
                  style: TextStyle(fontSize: 13, color: AppColors.hint),
                ),
                if (_coachingPending) ...[
                  const SizedBox(height: 12),
                  const CoachingPendingNote(text: '서버에서 구간별 코멘트를 준비하고 있어요…'),
                ],
                const SizedBox(height: 8),
                CoachingStatusNote(feedback: _feedback),
                const SizedBox(height: 14),
                _OverallScoreCard(feedback: _feedback),
                const SizedBox(height: 14),
                _PhaseStepper(
                  phases: _phases,
                  selected: _selected,
                  onSelect: _select,
                ),
                const SizedBox(height: 14),
                _PhaseGrid(
                  phases: _phases,
                  selected: _selected,
                  onSelect: _select,
                ),
                const SizedBox(height: 14),
                // 내 스윙 영상. 구간을 바꿔도 다시 로드되지 않게 상세 카드 밖(고정 위치)에 둔다.
                _PhaseVideoCard(
                  key: ValueKey('phase-video-${_feedback.analysisId}'),
                  child:
                      widget.videoBuilder?.call() ??
                      SwingVideo(
                        key: ValueKey('phase-swing-${_feedback.analysisId}'),
                        analysisId: _feedback.analysisId,
                        api: _repo.api,
                        fit: BoxFit.contain,
                        preload: true,
                      ),
                ),
                const SizedBox(height: 14),
                _PhaseDetailCard(
                  key: ValueKey('phase-detail-${_phases[_selected].key}'),
                  phase: _phases[_selected],
                  number: _selected + 1,
                ),
                if (_feedback.events.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  SwingEventsCard(events: _feedback.events),
                ],
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// 서버가 제공한 전체 스윙 점수 카드 (구간 점수를 평균 내지 않는다)
// ---------------------------------------------------------------------------
class _OverallScoreCard extends StatelessWidget {
  const _OverallScoreCard({required this.feedback});

  final OverallFeedback feedback;

  @override
  Widget build(BuildContext context) {
    final measured = feedback.phases
        .where((p) => p.available && p.score != null)
        .length;

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '전체 스윙 점수',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            feedbackNumber(
                              feedback.available ? feedback.totalScore : null,
                            ),
                            style: const TextStyle(
                              fontSize: 44,
                              height: 1.0,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.only(bottom: 6, left: 2),
                            child: Text(
                              '/ 100',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.hint,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      reliabilityLabel(feedback.reliability),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.hint,
                      ),
                    ),
                  ],
                ),
              ),
              // 일부 구간만 점수가 나왔을 때만 몇 구간인지 알려준다.
              if (measured < feedback.phases.length)
                Text(
                  '점수 제공 구간 $measured / ${feedback.phases.length}',
                  style: const TextStyle(fontSize: 12, color: AppColors.hint),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 구간 스텝퍼 (번호 + 연결선)
// ---------------------------------------------------------------------------
class _PhaseStepper extends StatelessWidget {
  const _PhaseStepper({
    required this.phases,
    required this.selected,
    required this.onSelect,
  });

  final List<AnalysisPhase> phases;
  final int selected;
  final ValueChanged<int> onSelect;

  static const _circle = 28.0;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: LayoutBuilder(
        builder: (context, c) {
          final nodeW = c.maxWidth / phases.length;
          final inset = nodeW / 2;
          return SizedBox(
            height: 62,
            child: Stack(
              children: [
                // 노드 중심을 잇는 연결선.
                Positioned(
                  left: inset,
                  right: inset,
                  top: _circle / 2 - 1,
                  child: Container(height: 2, color: const Color(0xFFE6E6E6)),
                ),
                Row(
                  children: [
                    for (var i = 0; i < phases.length; i++)
                      SizedBox(
                        width: nodeW,
                        child: _StepNode(
                          key: ValueKey('phase-step-${phases[i].key}'),
                          phase: phases[i],
                          number: i + 1,
                          selected: selected == i,
                          onTap: () => onSelect(i),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StepNode extends StatelessWidget {
  const _StepNode({
    super.key,
    required this.phase,
    required this.number,
    required this.selected,
    required this.onTap,
  });

  final AnalysisPhase phase;
  final int number;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = _badgeColor(phase);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: _PhaseStepper._circle,
            height: _PhaseStepper._circle,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              // 선택한 구간은 같은 색의 연한 테두리를 한 겹 더 두른다.
              boxShadow: selected
                  ? [BoxShadow(color: _softColor(phase), spreadRadius: 3)]
                  : null,
            ),
            child: Text(
              '$number',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            phase.name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 9,
              height: 1.1,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? color : AppColors.hint,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 구간 카드 그리드 (2열)
// ---------------------------------------------------------------------------
class _PhaseGrid extends StatelessWidget {
  const _PhaseGrid({
    required this.phases,
    required this.selected,
    required this.onSelect,
  });

  final List<AnalysisPhase> phases;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < phases.length; i += 2) {
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _PhaseCard(
                  key: ValueKey('phase-card-${phases[i].key}'),
                  phase: phases[i],
                  number: i + 1,
                  selected: selected == i,
                  onTap: () => onSelect(i),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: i + 1 < phases.length
                    ? _PhaseCard(
                        key: ValueKey('phase-card-${phases[i + 1].key}'),
                        phase: phases[i + 1],
                        number: i + 2,
                        selected: selected == i + 1,
                        onTap: () => onSelect(i + 1),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
      if (i + 2 < phases.length) rows.add(const SizedBox(height: 12));
    }
    return Column(children: rows);
  }
}

class _PhaseCard extends StatelessWidget {
  const _PhaseCard({
    super.key,
    required this.phase,
    required this.number,
    required this.selected,
    required this.onTap,
  });

  final AnalysisPhase phase;
  final int number;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = _badgeColor(phase);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          // 선택한 카드는 구간 색(초록/빨강/회색)의 테두리와 아주 연한 배경.
          color: selected
              ? Color.lerp(_softColor(phase), Colors.white, 0.5)
              : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? accent : const Color(0xFFEDEDED),
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 번호 + 구간명
            Row(
              children: [
                _NumberBadge(number: number, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    phase.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // 포즈 자리표시자 + 실제 구간 점수
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _PoseImage(phase: phase, index: number - 1, height: 64),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _scoreText(phase),
                          style: TextStyle(
                            fontSize: 30,
                            height: 1.0,
                            fontWeight: FontWeight.w800,
                            color: _scoreColor(phase),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              // LLM 구간 카드 한 줄이 있으면 그걸, 없으면 측정 상태 문구로 폴백.
              phase.available &&
                      !phase.guidanceLimited &&
                      phase.reliability != 'low' &&
                      phase.coachCardLine.isNotEmpty
                  ? phase.coachCardLine
                  : _statusText(phase),
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: AppColors.hint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 선택 구간 상세 카드
// ---------------------------------------------------------------------------
class _PhaseDetailCard extends StatelessWidget {
  const _PhaseDetailCard({
    super.key,
    required this.phase,
    required this.number,
  });

  final AnalysisPhase phase;
  final int number;

  @override
  Widget build(BuildContext context) {
    final accent = _badgeColor(phase);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 헤더: 번호 + "구간 분석" + 수준 배지
          Row(
            children: [
              _NumberBadge(number: number, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${phase.name} 구간 분석',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _MeasurementBadge(phase: phase),
            ],
          ),
          const SizedBox(height: 14),
          PhaseMetrics(phase: phase),
          const SizedBox(height: 14),
          _buildTipBox(phase),
        ],
      ),
    );
  }
}

/// 내 스윙 영상 카드. 구간 선택과 무관하게 한 번만 로드되도록 상세 카드 밖에 둔다.
class _PhaseVideoCard extends StatelessWidget {
  const _PhaseVideoCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => _Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '내 스윙 영상',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 220,
            width: double.infinity,
            child: ColoredBox(color: Colors.black, child: child),
          ),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// 코칭 팁 박스
// ---------------------------------------------------------------------------
/// 구간 상세 팁 박스를 만든다.
///  - LLM 구간 코칭(tip)이 있으면 코치 서술(comment)+실천 팁(tip)을 보여준다.
///  - 없으면 기존 측정 상태 안내문으로 폴백한다.
Widget _buildTipBox(AnalysisPhase phase) {
  final hasCoach =
      phase.available &&
      !phase.guidanceLimited &&
      phase.reliability != 'low' &&
      phase.coachTip.isNotEmpty;
  if (hasCoach) {
    return _PhaseCoachBox(comment: phase.coachComment, tip: phase.coachTip);
  }
  return _TipBox(
    title: '분석 결과 안내 · 기본 설명',
    tip: !phase.available
        ? '분석되지 않은 구간의 자세는 판정하지 않습니다.'
        : phase.guidanceLimited
        ? phase.guidanceNotice
        : phase.reliability == 'low'
        ? '검출 신뢰도가 낮습니다. 측정값은 참고용으로 확인하세요.'
        : phase.ruleTip.isNotEmpty
        ? phase.ruleTip
        : '교정을 제안할 구간별 측정 근거가 충분하지 않아요. 원본과 측정 상태를 확인하세요.',
  );
}

/// 구간 GPT 코칭. 종합·관절별 화면과 같은 'AI 코치의 한마디' 형식으로 보여준다.
class _PhaseCoachBox extends StatelessWidget {
  const _PhaseCoachBox({required this.comment, required this.tip});

  final String comment;
  final String tip;

  static const _accent = Color(0xFF8A6BEA);

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('phase-ai-coach'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F3FE),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.auto_awesome, size: 16, color: _accent),
              SizedBox(width: 6),
              Text(
                'AI 코치의 한마디',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          if (comment.isNotEmpty)
            _step(Icons.search, '이 구간에서 보이는 점', comment),
          _step(Icons.build_outlined, '이렇게 해보세요', tip),
        ],
      ),
    );
  }

  Widget _step(IconData icon, String label, String text) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: _accent),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: _accent,
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 21, top: 3),
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: AppColors.subtitle,
            ),
          ),
        ),
      ],
    ),
  );
}

class _TipBox extends StatelessWidget {
  const _TipBox({required this.title, required this.tip});

  final String title;
  final String tip;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF6EC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _Bulb(),
              const SizedBox(width: 6),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            tip,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: AppColors.subtitle,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 공통 위젯
// ---------------------------------------------------------------------------

/// 번호 동그라미 배지.
class _NumberBadge extends StatelessWidget {
  const _NumberBadge({required this.number, required this.color});

  final int number;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Text(
        '$number',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// 점수의 좋고 나쁨 대신 실제 측정 상태를 표시한다.
class _MeasurementBadge extends StatelessWidget {
  const _MeasurementBadge({required this.phase});

  final AnalysisPhase phase;

  @override
  Widget build(BuildContext context) {
    final color = _scoreColor(phase);
    final soft = _softColor(phase);
    final text = _statusText(phase);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// 피그마 구간 포즈 일러스트(48.3×64 원본 비율).
class _PoseImage extends StatelessWidget {
  const _PoseImage({
    required this.phase,
    required this.index,
    required this.height,
  });

  final AnalysisPhase phase;
  final int index;
  final double height;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    _poseAsset(phase, index),
    width: height * 48.3019 / 64,
    height: height,
  );
}

class _Bulb extends StatelessWidget {
  const _Bulb();

  @override
  Widget build(BuildContext context) =>
      SvgPicture.asset('assets/phases/bulb.svg', width: 12, height: 14);
}

/// 서버 구간 키 → 포즈 그림. 0.1/0.2 키를 모두 받고, 모르는 키는 순서로 고른다.
String _poseAsset(AnalysisPhase p, int index) {
  const byKey = {
    'stride': 'stride',
    'load': 'stride',
    'transition': 'transition',
    'stance': 'transition',
    'swing': 'swing',
    'follow': 'follow_through',
    'follow_through': 'follow_through',
  };
  const order = ['stride', 'transition', 'swing', 'follow_through'];
  final name = byKey[p.key] ?? order[index.clamp(0, order.length - 1)];
  return 'assets/phases/$name.svg';
}

/// 흰 배경 둥근 카드.
class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
    );
  }
}

enum _PhaseTone { good, bad, neutral }

/// 점수가 [FeedbackRepository.goodScore] 이상이면 초록, 미만이면 빨강.
/// 분석 불가·점수 없음·신뢰도 낮음은 판정하지 않고 회색.
_PhaseTone _toneOf(AnalysisPhase p) {
  if (!p.available ||
      p.guidanceLimited ||
      p.score == null ||
      !const ['high', 'medium'].contains(p.reliability)) {
    return _PhaseTone.neutral;
  }
  return p.score! >= FeedbackRepository.goodScore
      ? _PhaseTone.good
      : _PhaseTone.bad;
}

/// 번호 배지(피그마 구간 번호 색).
Color _badgeColor(AnalysisPhase p) => switch (_toneOf(p)) {
  _PhaseTone.good => const Color(0xFF4CC38A),
  _PhaseTone.bad => AppColors.primary,
  _PhaseTone.neutral => const Color(0xFFC0C4CA),
};

/// 점수 글자색.
Color _scoreColor(AnalysisPhase p) => switch (_toneOf(p)) {
  _PhaseTone.good => const Color(0xFF2FA96B),
  _PhaseTone.bad => AppColors.primary,
  _PhaseTone.neutral => AppColors.hint,
};

Color _softColor(AnalysisPhase p) => switch (_toneOf(p)) {
  _PhaseTone.good => const Color(0xFFE8F6EE),
  _PhaseTone.bad => const Color(0xFFFFECEC),
  _PhaseTone.neutral => const Color(0xFFF0F0F2),
};

String _scoreText(AnalysisPhase p) =>
    feedbackNumber(p.available ? p.score : null);

String _statusText(AnalysisPhase p) => !p.available
    ? '분석 불가'
    : p.score == null
    ? '점수 미제공'
    : p.guidanceLimited || p.reliability == 'low'
    ? '측정 확인 필요'
    : const ['high', 'medium'].contains(p.reliability)
    ? '측정 완료'
    : '신뢰도 미제공';
