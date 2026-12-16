import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:go_router/go_router.dart';

import '../api/analysis_api.dart';
import '../api/original_video_api.dart';
import '../api/auth_api.dart' show ApiException;
import '../data/feedback_repository.dart';
import '../data/feedback_overview_text.dart';
import '../models/feedback.dart';
import '../theme/app_theme.dart';
import '../video/selected_video.dart';
import '../widgets/body_part_art.dart';
import '../widgets/swing_video.dart';
import '../widgets/feedback_metrics.dart';
import '../widgets/coaching_status_note.dart';
import '../widgets/info_toggle.dart';
import '../features/swing_3d/user_swing_3d_screen.dart';

/// 종합 피드백 화면.
///
/// 영상 분석이 끝나면 처음 보여주는 화면이다.
/// 새 업로드 및 과거 기록의 실제 분석 결과를 같은 화면에서 그린다.
class OverallFeedbackScreen extends StatefulWidget {
  const OverallFeedbackScreen({
    super.key,
    required this.analysisId,
    this.firstTime = false,
    this.videoPath,
    this.repository,
    this.videoApi,
  });

  /// 조회할 분석 id.
  final String analysisId;

  /// 새 업로드의 분석 완료를 기다릴 때 true. 과거 기록 조회는 false.
  final bool firstTime;

  /// 새 영상의 로컬 경로 또는 웹 Blob URL. 이 화면 종료 시 Blob을 해제한다.
  final String? videoPath;

  final FeedbackRepository? repository;

  /// 원본 영상 삭제 API (테스트 주입용). 없으면 필요할 때 만든다.
  final OriginalVideoApi? videoApi;

  @override
  State<OverallFeedbackScreen> createState() => _OverallFeedbackScreenState();
}

class _OverallFeedbackScreenState extends State<OverallFeedbackScreen> {
  late final FeedbackRepository _repo;
  late Future<OverallFeedback> _future;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? FeedbackRepository();
    _future = _repo.fetchFeedback(
      widget.analysisId,
      firstTime: widget.firstTime,
    );
  }

  @override
  void didUpdateWidget(OverallFeedbackScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoPath != widget.videoPath) {
      releaseSelectedVideo(oldWidget.videoPath);
    }
    if (oldWidget.analysisId != widget.analysisId ||
        oldWidget.firstTime != widget.firstTime) {
      _future = _repo.fetchFeedback(
        widget.analysisId,
        firstTime: widget.firstTime,
      );
    }
  }

  @override
  void dispose() {
    releaseSelectedVideo(widget.videoPath);
    if (widget.repository == null) _repo.dispose();
    super.dispose();
  }

  bool _deleting = false;

  Future<void> _openMoreMenu() async {
    final action = await showCupertinoModalPopup<String>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            key: const Key('feedback-delete-video'),
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, 'delete-video'),
            child: const Text('원본 영상 삭제'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
      ),
    );
    if (action == 'delete-video' && mounted) await _deleteOriginalVideo();
  }

  // 원본 영상만 지운다. 분석 점수·피드백·3D 기록은 서버에 그대로 남는다.
  Future<void> _deleteOriginalVideo() async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('원본 영상 삭제'),
        content: const Text(
          '원본 영상을 삭제하시겠습니까? 삭제한 영상은 복구할 수 없지만 분석 점수와 3D 스윙 기록은 유지됩니다.',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final api = widget.videoApi ?? OriginalVideoApi();
    setState(() => _deleting = true);
    try {
      await api.delete(widget.analysisId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('원본 영상을 삭제했습니다. 분석 점수와 3D 기록은 유지됩니다.')),
      );
      _retry();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (widget.videoApi == null) api.dispose();
      if (mounted) setState(() => _deleting = false);
    }
  }

  void _retry() {
    setState(() {
      _future = _repo.fetchFeedback(
        widget.analysisId,
        firstTime: widget.firstTime,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.groupedBackground,
      appBar: AppBar(
        backgroundColor: AppColors.groupedBackground,
        surfaceTintColor: AppColors.groupedBackground,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text('종합 피드백'),
        actions: [
          // 미트볼(···) 메뉴: iOS 액션 시트로 기록 관련 작업을 고른다.
          IconButton(
            key: const Key('feedback-more-menu'),
            tooltip: '더보기',
            icon: const Icon(CupertinoIcons.ellipsis_circle, size: 24),
            onPressed: _deleting ? null : _openMoreMenu,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: FutureBuilder<OverallFeedback>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator.adaptive());
          }
          if (snapshot.hasError || !snapshot.hasData) {
            final error = snapshot.error;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      error is ApiException ? error.message : '피드백을 불러오지 못했어요.',
                      textAlign: TextAlign.center,
                    ),
                    TextButton(onPressed: _retry, child: const Text('다시 시도')),
                  ],
                ),
              ),
            );
          }
          return _FeedbackBody(
            feedback: snapshot.data!,
            analysisId: widget.analysisId,
            videoPath: widget.videoPath,
            api: _repo.api,
          );
        },
      ),
    );
  }
}

/// 스크롤되는 본문 + 하단 고정 버튼.
class _FeedbackBody extends StatelessWidget {
  const _FeedbackBody({
    required this.feedback,
    required this.analysisId,
    required this.api,
    this.videoPath,
  });

  final OverallFeedback feedback;
  final String analysisId;
  final String? videoPath;
  final AnalysisApi api;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _dateLabel(feedback.recordedAt),
                const SizedBox(height: 12),
                _VideoRow(
                  videoStatus: feedback.videoStatus,
                  analysisId: analysisId,
                  videoPath: videoPath,
                  api: api,
                ),
                const SizedBox(height: 16),
                _ScoreCard(feedback: feedback),
                if (feedback.comparisonNotice.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    feedback.comparisonNotice,
                    key: const Key('comparison-compatibility-notice'),
                    style: const TextStyle(fontSize: 12, color: AppColors.hint),
                  ),
                ],
                // [주석처리] 점수 영향도 카드 — UI에서 숨김(요청). 되살리려면 주석 해제 +
                // 아래 _ScoreContributionCard 클래스 주석도 해제.
                /*
                if (feedback.scoreContributions.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _ScoreContributionCard(
                    contributions: feedback.scoreContributions,
                  ),
                ],
                */
                const SizedBox(height: 12),
                _CoachCard(feedback: feedback),
                const SizedBox(height: 12),
                ..._buildCategorySections(feedback),
                if (feedback.speedMetrics.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SpeedFeedbackCard(metrics: feedback.speedMetrics),
                ],
              ],
            ),
          ),
        ),
        _BottomBar(feedback: feedback),
      ],
    );
  }

  Widget _dateLabel(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    final text =
        '${at.year}. ${two(at.month)}. ${two(at.day)}  ${two(at.hour)}:${two(at.minute)}';
    return Text(
      text,
      style: const TextStyle(fontSize: 13, color: AppColors.hint),
    );
  }

  /// 실제 이전 스윙과의 비교 여부에 따라 분류 카드를 만든다.
  List<Widget> _buildCategorySections(OverallFeedback f) {
    final sections = <_CategorySpec>[];
    if (!f.hasComparison) {
      // 이전 스윙과 비교하지 않은 결과: 프로 기준 대비 level로 나눈다.
      sections.add(
        _CategorySpec(
          title: '잘한 부분',
          tone: _Tone.good,
          items: f.items
              .where(
                (i) => i.status(hasComparison: false) == JointStatus.proGood,
              )
              .toList(),
        ),
      );
      sections.add(
        _CategorySpec(
          title: '개선이 필요한 부분',
          tone: _Tone.bad,
          items: f.items
              .where(
                (i) => i.status(hasComparison: false) == JointStatus.proBad,
              )
              .toList(),
        ),
      );
    } else {
      // 반복 피드백: 이전 대비 증감으로 나눈다.
      sections.add(
        _CategorySpec(
          title: '개선된 부분',
          tone: _Tone.good,
          items: f.items
              .where(
                (i) => i.status(hasComparison: true) == JointStatus.improved,
              )
              .toList(),
        ),
      );
      sections.add(
        _CategorySpec(
          title: '개선이 필요한 부분',
          tone: _Tone.bad,
          items: f.items
              .where(
                (i) => i.status(hasComparison: true) == JointStatus.worsened,
              )
              .toList(),
        ),
      );
      sections.add(
        _CategorySpec(
          title: '유지된 부분',
          tone: _Tone.neutral,
          items: f.items
              .where(
                (i) => i.status(hasComparison: true) == JointStatus.unchanged,
              )
              .toList(),
        ),
      );
    }
    // '측정 확인 필요'(참고용)는 항상 맨 아래에 둔다.
    sections.add(
      _CategorySpec(
        title: '측정 확인 필요',
        tone: _Tone.neutral,
        limited: true,
        items: f.items
            .where(
              (i) =>
                  i.status(hasComparison: f.hasComparison) ==
                  JointStatus.limited,
            )
            .toList(),
      ),
    );

    final widgets = <Widget>[];
    for (final spec in sections) {
      if (spec.items.isEmpty) continue;
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _CategoryCard(spec: spec),
        ),
      );
    }
    return widgets;
  }
}

// ---------------------------------------------------------------------------
// 상단: 날짜 아래 영상 2개
// ---------------------------------------------------------------------------
/// 내 스윙 영상(왼쪽) + 3D 스윙(오른쪽) + 두 칸을 함께 움직이는 시간 바.
///
/// 바를 움직이면 영상이 그 시점으로 가고, 3D 는 같은 시각의 자세를 보여준다.
/// 영상을 재생하면 3D 도 따라 움직인다. 3D 칸을 누르면 3D 상세 화면을 연다.
class _VideoRow extends StatefulWidget {
  const _VideoRow({
    required this.analysisId,
    required this.api,
    this.videoPath,
    this.videoStatus = 'unknown',
  });

  final String analysisId;

  final String? videoPath;

  final AnalysisApi api;
  final String videoStatus;

  @override
  State<_VideoRow> createState() => _VideoRowState();
}

class _VideoRowState extends State<_VideoRow>
    with SingleTickerProviderStateMixin {
  final _sync = SwingVideoSync();

  /// 영상·3D 가 함께 보는 시각(초).
  final _time = ValueNotifier<double>(0);
  late final Ticker _ticker;
  double _clipDuration = 0;

  // 웹 영상은 재생 위치를 띄엄띄엄(약 0.25초마다) 알려준다. 재생 중에는 마지막
  // 보고 시각에서 흐른 시간만큼 앞으로 당겨 3D 가 부드럽게 움직이게 한다.
  double _reportedSeconds = 0;
  final _sinceReport = Stopwatch();
  bool _playing = false;

  bool get _hasVideo =>
      widget.videoStatus != 'deleted' && widget.videoStatus != 'deleting';

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => _extrapolate());
    _sync.addListener(_videoMoved);
  }

  void _videoMoved() {
    final seconds = _sync.position.inMicroseconds / 1e6;
    final advanced = seconds - _reportedSeconds;
    _playing =
        advanced > 0 &&
        advanced < 1.0 &&
        _sinceReport.elapsedMilliseconds < 900;
    _reportedSeconds = seconds;
    _sinceReport
      ..reset()
      ..start();
    _time.value = seconds;
    if (_playing && !_ticker.isActive) _ticker.start();
    if (!_playing && _ticker.isActive) _ticker.stop();
    setState(() {}); // 바 길이(영상 길이)가 바뀔 수 있다.
  }

  void _extrapolate() {
    if (!_playing) return;
    final elapsed = _sinceReport.elapsedMicroseconds / 1e6;
    if (elapsed > 0.6) {
      // 한동안 보고가 없으면 멈춘 것으로 본다.
      _playing = false;
      _ticker.stop();
      return;
    }
    final next = math.min(_reportedSeconds + elapsed, _maxSeconds);
    if (next > _time.value) _time.value = next;
  }

  double get _maxSeconds {
    final video = _sync.duration.inMicroseconds / 1e6;
    if (_hasVideo && video > 0) return video;
    return _clipDuration;
  }

  void _scrub(double seconds) {
    _playing = false;
    _ticker.stop();
    _time.value = seconds;
    if (_hasVideo) {
      _sync.seekTo(Duration(microseconds: (seconds * 1e6).round()));
    }
  }

  void _open3d() => context.push(
    '/analyses/${Uri.encodeComponent(widget.analysisId)}/pose-3d',
  );

  @override
  void dispose() {
    _ticker.dispose();
    _sync.removeListener(_videoMoved);
    _sync.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final max = _maxSeconds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _ThumbFrame(
                label: '내 스윙 영상',
                child: !_hasVideo
                    ? ColoredBox(
                        color: const Color(0xFFE6E6E6),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              widget.videoStatus == 'deleted'
                                  ? '원본 영상이 삭제되었습니다'
                                  : '원본 영상 삭제가 진행 중입니다.\n목록에서 삭제를 다시 요청해주세요.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      )
                    : SwingVideo(
                        key: ValueKey((widget.analysisId, widget.videoPath)),
                        analysisId: widget.analysisId,
                        videoPath: widget.videoPath,
                        api: widget.api,
                        preload: true,
                        sync: _sync,
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: GestureDetector(
                key: const Key('open-swing-3d'),
                behavior: HitTestBehavior.opaque,
                onTap: _open3d,
                child: _ThumbFrame(
                  label: '3D 스윙 보기',
                  trailing: const Icon(
                    CupertinoIcons.arrow_up_left_arrow_down_right,
                    size: 12,
                    color: AppColors.subtitle,
                  ),
                  child: ColoredBox(
                    color: const Color(0xFF1F2A3C),
                    child: UserSwing3dPreview(
                      analysisId: widget.analysisId,
                      time: _time,
                      onDuration: (d) {
                        if (mounted && d != _clipDuration) {
                          setState(() => _clipDuration = d);
                        }
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (max > 0) ...[
          const SizedBox(height: 6),
          ValueListenableBuilder<double>(
            valueListenable: _time,
            builder: (context, t, _) => Row(
              children: [
                SizedBox(
                  width: 40,
                  child: Text(
                    '${t.clamp(0, max).toStringAsFixed(2)}s',
                    style: const TextStyle(fontSize: 11, color: AppColors.hint),
                  ),
                ),
                // 눌러서 바로 이동 + 끌어서 탐색. 모양은 iOS 슬라이더(흰 손잡이).
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 4,
                      activeTrackColor: AppColors.primary,
                      inactiveTrackColor: AppColors.line,
                      thumbColor: Colors.white,
                      overlayColor: Colors.transparent,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 11,
                        elevation: 3,
                        pressedElevation: 4,
                      ),
                    ),
                    child: Slider(
                      key: const Key('media-sync-scrubber'),
                      value: t.clamp(0, max).toDouble(),
                      max: max,
                      onChanged: _scrub,
                    ),
                  ),
                ),
                SizedBox(
                  width: 40,
                  child: Text(
                    '${max.toStringAsFixed(2)}s',
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 11, color: AppColors.hint),
                  ),
                ),
              ],
            ),
          ),
          const Text(
            '바를 움직이면 영상과 3D 자세가 같은 시점으로 함께 이동해요.',
            style: TextStyle(fontSize: 11.5, color: AppColors.hint),
          ),
        ],
      ],
    );
  }
}

/// 5:7(가로:세로) 비율 썸네일 틀 + 아래 라벨.
class _ThumbFrame extends StatelessWidget {
  const _ThumbFrame({required this.label, required this.child, this.trailing});

  final String label;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AspectRatio(
          aspectRatio: 5 / 7,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: child,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: AppColors.subtitle),
            ),
            if (trailing != null) ...[const SizedBox(width: 4), trailing!],
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 전체 스윙 점수 카드
// ---------------------------------------------------------------------------
class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.feedback});

  final OverallFeedback feedback;

  @override
  Widget build(BuildContext context) {
    final delta = feedback.totalDelta;
    final hasSubScores =
        feedback.postureScore != null || feedback.speedScore != null;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 제목 + 오른쪽 끝 ⓘ : 누르면 점수 산출 방식(자세+손 속도)을 말풍선으로.
          InfoHeader(
            title: '전체 스윙 점수',
            explanation: feedback.scoreExplanation,
            buttonKey: const Key('score-evidence'),
          ),
          const SizedBox(height: 10),
          Text(
            reliabilityLabel(feedback.reliability),
            style: const TextStyle(fontSize: 11.5, color: AppColors.hint),
          ),
          for (final warning in feedback.warnings)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                warning,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.subtitle,
                ),
              ),
            ),
          const SizedBox(height: 4),
          // 점수  / 100  [▼ 9]  (이전 70점)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  feedbackNumber(feedback.totalScore),
                  style: const TextStyle(
                    fontSize: 30,
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 4),
                const Text(
                  '/ 100',
                  style: TextStyle(fontSize: 12, color: _gray),
                ),
                if (delta != null) ...[
                  // 변화가 0(표시 기준)이면 ▲/▼ 배지는 숨긴다.
                  if (feedbackNumber(delta.abs()) != '0') ...[
                    const SizedBox(width: 8),
                    _DeltaBadge(delta: delta),
                  ],
                  const SizedBox(width: 8),
                  Text(
                    '(이전 ${feedback.previousTotalScore}점)',
                    style: const TextStyle(fontSize: 10, color: _gray),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          // 요약 분홍 박스
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1F1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              // 직전 스윙이 있으면 '지난번 대비' 규칙 기반 요약을 라벨 없이 보여준다.
              // 없으면: GPT 코칭일 땐 'GPT 코칭 · 검토 완료' 라벨을 숨기고 요약만,
              // 규칙 기반 폴백일 땐 출처 라벨('분석 결과 안내 · 기본 설명')을 유지한다.
              feedback.comparisonSummary.isNotEmpty
                  ? feedback.comparisonSummary
                  : feedback.summaryFromGpt
                  ? feedback.summary
                  : '${feedback.summarySource}\n${feedback.summary}',
              style: const TextStyle(
                fontSize: 13,
                height: 15 / 13,
                color: Color(0xFFD9534F),
              ),
            ),
          ),
          if (hasSubScores) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _SubScore(
                    label: '자세',
                    weight: feedback.confirmedComposite ? '70%' : '',
                    score: feedback.postureScore,
                    note: feedback.postureCapped
                        ? '상한 40점 적용 · 몸통 회전 부족'
                        : '프로 선수 자세와 얼마나 비슷한지',
                    capped: feedback.postureCapped,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SubScore(
                    label: '속도',
                    weight: feedback.confirmedComposite ? '30%' : '',
                    score: feedback.speedScore,
                    note: '스윙 시점의 최대 손 속도',
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 종합 점수를 이루는 자세/속도 점수 한 칸.
class _SubScore extends StatelessWidget {
  const _SubScore({
    required this.label,
    required this.weight,
    required this.score,
    required this.note,
    this.capped = false,
  });

  final String label;
  final String weight;
  final double? score;
  final String note;
  final bool capped;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: capped ? const Color(0xFFFDECEC) : AppColors.fieldFill,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            weight.isEmpty ? '$label 점수' : '$label 점수 · 반영 $weight',
            style: const TextStyle(fontSize: 11.5, color: AppColors.hint),
          ),
          const SizedBox(height: 4),
          Text(
            score == null ? '-' : feedbackNumber(score),
            style: TextStyle(
              fontSize: 22,
              height: 1.1,
              fontWeight: FontWeight.w800,
              color: capped ? AppColors.primary : AppColors.subtitle,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            score == null ? '측정하지 못했어요' : note,
            style: TextStyle(
              fontSize: 11,
              height: 1.35,
              color: capped ? const Color(0xFFC0514F) : AppColors.hint,
            ),
          ),
        ],
      ),
    );
  }
}

/// 피그마 보조 글자색.
const Color _gray = Color(0xFF8E8E93);

// ---------------------------------------------------------------------------
// 점수 영향도: 자세 계산의 표준화 차이 제곱합을 부위별로 나눈 상대 비중.
// ---------------------------------------------------------------------------
// [주석처리] 점수 영향도 카드 — UI에서 숨김(요청). 위 렌더링 블록과 함께 되살릴 것.
/*
class _ScoreContributionCard extends StatelessWidget {
  const _ScoreContributionCard({required this.contributions});

  final List<ScoreContribution> contributions;

  // PR87's single neutral color is retained; uncertain values use gray.
  static const Color _bar = Color(0xFF6B7FB3);
  static const Color _unknown = Color(0xFFC9CDD3);

  @override
  Widget build(BuildContext context) {
    final hasLow = contributions.any((c) => c.isLowReliability);
    // 막대 길이는 비중 그대로(트랙 전체=100%). "전체 중 이만큼"으로 읽히게.
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '점수 영향도',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            '자세 점수 계산에 쓰인 기준과의 차이를 부위별 비중으로 보여줘요. '
            '표시된 부위 안에서 비교한 비율이며, 종합점수가 몇 점 낮아졌다는 뜻은 아니에요.',
            style: TextStyle(fontSize: 12, color: AppColors.hint, height: 1.4),
          ),
          const SizedBox(height: 13),
          for (final c in contributions)
            Padding(
              padding: const EdgeInsets.only(bottom: 11),
              child: Opacity(
                opacity: 1,
                child: Row(
                  children: [
                    SizedBox(
                      width: 84,
                      child: Text(
                        c.isLowReliability ? '${c.name}\n측정 확인 필요' : c.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.subtitle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(
                          key: ValueKey('score-contribution-${c.key}'),
                          value: c.share.clamp(0.0, 1.0),
                          minHeight: 9,
                          backgroundColor: const Color(0xFFEEF0F2),
                          valueColor: AlwaysStoppedAnimation(
                            c.isLowReliability ? _unknown : _bar,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 38,
                      child: Text(
                        '${(c.share * 100).round()}%',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (hasLow)
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Text(
                '측정 확인 필요 부위도 계산 비중에는 포함돼요. '
                '회색 막대는 참고용이며, 비중이 크다는 이유로 교정 대상이 되지는 않아요.',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.hint,
                  height: 1.5,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
*/

/// ▼9 / ▲8 같은 증감 배지.
class _DeltaBadge extends StatelessWidget {
  const _DeltaBadge({required this.delta});

  final double delta;

  @override
  Widget build(BuildContext context) {
    final up = delta > 0;
    final style = _toneStyle(up ? _Tone.good : _Tone.bad);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: style.soft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '${up ? '▲' : '▼'} ${feedbackNumber(delta.abs())}',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: style.color,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 분류 카드 (개선된 / 개선 필요 / 유지된 / 잘한 부분)
// ---------------------------------------------------------------------------
enum _Tone { good, bad, neutral }

class _CategorySpec {
  _CategorySpec({
    required this.title,
    required this.tone,
    required this.items,
    this.limited = false,
  });

  final String title;
  final _Tone tone;
  final List<FeedbackItem> items;
  final bool limited;
}

class _CategoryCard extends StatefulWidget {
  const _CategoryCard({required this.spec});

  final _CategorySpec spec;

  @override
  State<_CategoryCard> createState() => _CategoryCardState();
}

class _CategoryCardState extends State<_CategoryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    final tone = _toneStyle(spec.tone);
    final hasMore = spec.items.length > 1;
    final visible = (_expanded || !hasMore)
        ? spec.items
        : spec.items.take(1).toList();

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 헤더: 아이콘 + 제목. 나머지 항목은 맨 아래 'N개 더보기'로 펼친다.
          Row(
            children: [
              Icon(tone.icon, size: 18, color: tone.color),
              const SizedBox(width: 6),
              Text(
                spec.title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: tone.color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < visible.length; i++) ...[
            if (i > 0)
              const Divider(
                height: 20,
                thickness: 0.6,
                color: Color(0xFFEDEDED),
              ),
            _ItemRow(item: visible[i], tone: spec.tone, limited: spec.limited),
          ],
          if (hasMore) ...[
            const Divider(height: 20, thickness: 0.6, color: Color(0xFFEDEDED)),
            GestureDetector(
              key: Key('category-more-${spec.title}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _expanded = !_expanded),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _expanded ? '접기' : '${spec.items.length - 1}개 더보기',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.hint,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    _expanded
                        ? CupertinoIcons.chevron_up
                        : CupertinoIcons.chevron_down,
                    size: 13,
                    color: AppColors.hint,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.tone,
    required this.limited,
  });

  final FeedbackItem item;
  final _Tone tone;
  final bool limited;

  @override
  Widget build(BuildContext context) {
    final delta = limited ? null : item.delta;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BodyPartThumb(
          part: item.part,
          region: bodyRegionOf(
            key: item.key,
            label: item.label,
            part: item.part,
          ),
          tone: switch (tone) {
            _Tone.good => BodyTone.good,
            _Tone.bad => BodyTone.bad,
            _Tone.neutral => BodyTone.neutral,
          },
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 이름 + 점수
              if (limited)
                Text(
                  '${item.label} · 참고용\n'
                  '${item.previousScore == null ? '' : '이전 ${feedbackNumber(item.previousScore)}점 · '}'
                  '현재 ${feedbackNumber(item.currentScore)}점',
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: AppColors.subtitle,
                  ),
                )
              else if (delta != null)
                // 반복 피드백: 이름  72 → 80점  (+8) — 길면 줄바꿈된다.
                Text.rich(
                  TextSpan(
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                    children: [
                      TextSpan(text: item.label),
                      TextSpan(
                        text:
                            '  ${feedbackNumber(item.previousScore)} → ${feedbackNumber(item.currentScore)}점',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextSpan(
                        text:
                            '  (${delta > 0 ? '+' : ''}${feedbackNumber(delta)})',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: delta > 0
                              ? const Color(0xFF2E9E5B)
                              : (delta < 0
                                    ? AppColors.primary
                                    : AppColors.hint),
                        ),
                      ),
                    ],
                  ),
                )
              else
                // 이전 비교 없음: 이름 - 81점 (길면 줄바꿈)
                Text.rich(
                  TextSpan(
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                    children: [
                      TextSpan(text: item.label),
                      TextSpan(
                        text: '  -  ${feedbackNumber(item.currentScore)}점',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 3),
              Text(
                reliabilityLabel(item.reliability),
                style: const TextStyle(fontSize: 11, color: AppColors.hint),
              ),
              Text(
                item.description,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: AppColors.subtitle,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// AI 코치의 한마디
// ---------------------------------------------------------------------------
class _CoachCard extends StatelessWidget {
  const _CoachCard({required this.feedback});
  final OverallFeedback feedback;

  static const _accent = Color(0xFF8A6BEA);

  @override
  Widget build(BuildContext context) {
    // final cf = feedback.coaching?.coachFeedback; // [주석처리] 아래 cf 섹션과 함께 숨김
    final first = feedback.priorities.firstOrNull;
    final strength = feedback.strengths.firstOrNull;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // AI 코칭은 ✨, 규칙 기반 안내는 ⓘ.
              Icon(
                feedback.coaching != null
                    ? Icons.auto_awesome
                    : Icons.info_outline,
                size: 16,
                color: _accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  // GPT 코칭이면 'AI 코치의 한마디', 규칙 기반 폴백이면 출처 라벨 유지.
                  feedback.coaching != null
                      ? 'AI 코치의 한마디'
                      : feedback.coachSource,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          CoachingStatusNote(feedback: feedback),
          const SizedBox(height: 14),
          if (strength != null)
            _CoachStep(
              icon: Icons.check_circle_outline,
              label: feedback.coaching == null ? '잘한 점 · 기준과 가까운 구간' : '주요 강점',
              text: strength.observation,
            ),
          if (feedback.coaching != null) ...[
            _CoachStep(
              icon: Icons.flag_outlined,
              label: '우선 개선점',
              text: feedback.coachComment,
            ),
            // 우선 개선점을 더 자세히 보려면 어느 관절/구간 화면을 보면 되는지 안내.
            if (first != null)
              _CoachStep(
                icon: Icons.search,
                label: '세부 분석 정보',
                text:
                    "더 자세히 보려면 '상세 피드백 보기'의 "
                    "${feedback.priorityPartName.isEmpty ? first.name : '${feedback.priorityPartName} → ${first.name}'}, "
                    "'구간별 피드백 보기'의 ${first.phaseName} 구간을 확인해 보세요.",
                isLast: true,
              ),
          ] else if (first != null) ...[
            _CoachStep(
              icon: Icons.flag_outlined,
              label: '가장 먼저 확인할 동작',
              text: first.observation,
            ),
            _CoachStep(
              icon: Icons.search,
              label: '영상 확인 방법',
              text: overviewVideoCheck(first),
            ),
            if (first.qualityNotice.isNotEmpty)
              _CoachStep(
                icon: Icons.info_outline,
                label: '인식 품질 확인',
                text: first.qualityNotice,
              ),
            if (first.practice?.isNotEmpty == true)
              _CoachStep(
                icon: Icons.sports_baseball_outlined,
                label: '선택적 연습',
                text: overviewOptionalPractice(first)!,
                isLast: true,
              ),
            if (first.limitations.isNotEmpty)
              Material(
                type: MaterialType.transparency,
                child: ExpansionTile(
                  key: const Key('feedback-measurement-limits'),
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 8),
                  title: const Text(
                    '측정 해석과 한계',
                    style: TextStyle(fontSize: 12, color: AppColors.hint),
                  ),
                  children: [
                    Text(
                      first.action,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: AppColors.subtitle,
                      ),
                    ),
                    if (first.practice != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        first.practice!,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          color: AppColors.subtitle,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      first.limitations,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: AppColors.subtitle,
                      ),
                    ),
                  ],
                ),
              ),
          ] else
            Text(feedback.coachComment),
          // [주석처리] 기준과의 차이/원인/교정/추천연습 섹션 — 요청으로 숨김.
          // 되살리려면 아래 블록 주석을 해제하고 상단 `final cf = ...` 도 해제할 것.
          /*
          if (cf != null) ...[
            _CoachStep(icon: Icons.search, label: '기준과의 차이', text: cf.problem),
            _CoachStep(
              icon: Icons.help_outline,
              label: '원인과 확인 범위',
              text: cf.cause,
            ),
            _CoachStep(
              icon: Icons.build_outlined,
              label: '확인 후 시도할 작은 조절',
              text: cf.fix,
            ),
            _CoachStep(
              icon: Icons.sports_baseball_outlined,
              label: '추천 연습 · 효과 검증과 구분',
              text: cf.drill,
              isLast: true,
            ),
          ],
          */
        ],
      ),
    );
  }
}

/// AI 코치 4단 중 한 단계. 아이콘 + 라벨 + 본문.
class _CoachStep extends StatelessWidget {
  const _CoachStep({
    required this.icon,
    required this.label,
    required this.text,
    this.isLast = false,
  });

  final IconData icon;
  final String label;
  final String text;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: _CoachCard._accent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _CoachCard._accent,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: AppColors.subtitle,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 하단 버튼 2개
// ---------------------------------------------------------------------------
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.feedback});

  final OverallFeedback feedback;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 50,
                child: OutlinedButton(
                  onPressed: () {
                    // 관절별 분석(상세 피드백) 화면으로 이동.
                    context.push('/joint-analysis', extra: feedback);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    backgroundColor: const Color(0xFFFDECEC),
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    '상세 피드백 보기',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: () {
                    // 구간별 피드백 화면으로 이동.
                    context.push('/phase-feedback', extra: feedback);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    '구간별 피드백 보기',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 공통 위젯
// ---------------------------------------------------------------------------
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

class _ToneStyle {
  const _ToneStyle({
    required this.color,
    required this.soft,
    required this.icon,
  });
  final Color color;
  final Color soft;
  final IconData icon;
}

_ToneStyle _toneStyle(_Tone tone) {
  switch (tone) {
    case _Tone.good:
      return const _ToneStyle(
        color: Color(0xFF2E9E5B),
        soft: Color(0xFFE7F5EC),
        icon: Icons.trending_up,
      );
    case _Tone.bad:
      return const _ToneStyle(
        color: AppColors.primary,
        soft: Color(0xFFFDECEC),
        icon: Icons.trending_down,
      );
    case _Tone.neutral:
      return const _ToneStyle(
        color: Color(0xFF9E9E9E),
        soft: Color(0xFFEFEFEF),
        icon: Icons.remove,
      );
  }
}
