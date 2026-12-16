import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../api/auth_api.dart' show ApiException;
import '../data/session.dart';
import '../data/swing_repository.dart';
import '../models/swing.dart';
import '../models/swing_trend.dart';
import '../theme/app_theme.dart';
import '../widgets/swing_trend_chart.dart';

class SwingTrendScreen extends StatefulWidget {
  const SwingTrendScreen({super.key, this.repository, this.clock});
  final SwingRepository? repository;
  final DateTime Function()? clock;

  @override
  State<SwingTrendScreen> createState() => _SwingTrendScreenState();
}

class _SwingTrendScreenState extends State<SwingTrendScreen> {
  late final SwingRepository _repository;
  List<Swing> _swings = [];
  SwingTrendPeriod _period = SwingTrendPeriod.month;
  String? _error, _userId, _token;

  /// 그래프에서 고른 날짜(로컬 0시). 없으면 가장 최근 날.
  DateTime? _selectedDay;
  bool _loading = true;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? SwingRepository();
    _userId = Session.instance.userId;
    _token = Session.instance.accessToken;
    Session.instance.addListener(_sessionChanged);
    _load();
  }

  void _sessionChanged() {
    if (_userId == Session.instance.userId &&
        _token == Session.instance.accessToken) {
      return;
    }
    _userId = Session.instance.userId;
    _token = Session.instance.accessToken;
    _load();
  }

  // 이 화면이 다시 보이는 순간(다른 탭에서 돌아오거나, 위에 열린 상세 화면을
  // 닫았을 때) 새로 불러온다. 숨겨진 화면은 TickerMode 가 꺼진다.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && _visible == false) _load();
    _visible = visible;
  }

  bool? _visible;

  @override
  void dispose() {
    Session.instance.removeListener(_sessionChanged);
    if (widget.repository == null) _repository.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
      _swings = [];
    });
    try {
      final records = await _repository.fetchAllMySwings();
      if (!mounted || request != _requestId) return;
      setState(() {
        _swings = records;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _requestId) return;
      setState(() {
        _loading = false;
        _error = e is ApiException
            ? e.message
            : '스윙 기록을 불러오지 못했습니다. 다시 시도해주세요.';
      });
    }
  }

  void _backToList() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/swings');
    }
  }

  void _openFeedback(Swing swing) =>
      context.push('/analyses/${Uri.encodeComponent(swing.analysisId)}');

  static const _weekdayNames = ['월', '화', '수', '목', '금', '토', '일'];
  String _dayTitle(DateTime d) =>
      '${d.month}월 ${d.day}일 (${_weekdayNames[d.weekday - 1]})';

  @override
  Widget build(BuildContext context) {
    final trend = SwingTrend.fromSwings(
      _swings,
      period: _period,
      now: widget.clock?.call() ?? DateTime.now(),
    );
    final points = trend.points;
    final days = trend.days;
    final selected =
        days.where((d) => d.day == _selectedDay).firstOrNull ?? days.lastOrNull;
    return Scaffold(
      backgroundColor: AppColors.groupedBackground,
      appBar: AppBar(
        title: const Text('스윙 추이'),
        // 탭의 첫 화면이면 뒤로가기 없이 탭 바로 이동한다(iOS 탭 구조).
        automaticallyImplyLeading: false,
        leading: context.canPop()
            ? IconButton(
                tooltip: '스윙 기록으로',
                onPressed: _backToList,
                icon: const Icon(Icons.arrow_back_ios_new, size: 20),
              )
            : null,
        actions: [
          IconButton(
            tooltip: '새로고침',
            onPressed: _loading ? null : _load,
            icon: const Icon(CupertinoIcons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: RefreshIndicator(
              onRefresh: _load,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '나의 스윙 점수 변화',
                            style: TextStyle(
                              fontSize: 23,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            '기록을 쌓으며 종합 점수의 변화를 확인해보세요.',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.subtitle,
                            ),
                          ),
                          const SizedBox(height: 20),
                          // iOS 세그먼트 컨트롤로 기간을 고른다.
                          SizedBox(
                            width: double.infinity,
                            child:
                                CupertinoSlidingSegmentedControl<
                                  SwingTrendPeriod
                                >(
                                  groupValue: _period,
                                  onValueChanged: (period) {
                                    if (period == null) return;
                                    setState(() {
                                      _period = period;
                                      _selectedDay = null;
                                    });
                                  },
                                  children: {
                                    for (final period
                                        in SwingTrendPeriod.values)
                                      period: Padding(
                                        key: ValueKey(
                                          'trend-period-${period.name}',
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 6,
                                        ),
                                        child: Text(
                                          period.label,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: _period == period
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                          ),
                                        ),
                                      ),
                                  },
                                ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _period.days == null
                                ? '전체 기록 · 기기 현지 날짜 기준'
                                : '오늘 포함 ${_period.days}일 · 기기 현지 날짜 기준',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.subtitle,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_loading)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: CircularProgressIndicator.adaptive(),
                      ),
                    )
                  else if (_error != null)
                    _message(
                      Icons.cloud_off_outlined,
                      '기록을 불러오지 못했어요',
                      _error!,
                      action: TextButton(
                        onPressed: Session.instance.isLoggedIn
                            ? _load
                            : () => context.go('/login'),
                        child: Text(
                          Session.instance.isLoggedIn ? '다시 시도' : '로그인하기',
                        ),
                      ),
                    )
                  else if (points.isEmpty)
                    _message(
                      Icons.show_chart,
                      _swings.isEmpty
                          ? '아직 스윙 기록이 없어요'
                          : trend.recordCount == 0
                          ? '선택한 기간에 기록이 없어요'
                          : '표시할 종합 점수가 없어요',
                      trend.recordCount == 0
                          ? '기간을 바꾸거나 스윙을 촬영해보세요.'
                          : '분석이 완료되고 유효한 점수가 있는 기록만 표시합니다.\n중복 ID의 내용이 서로 다르면 추이에서 제외합니다.',
                    )
                  else ...[
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          children: [
                            _card(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      _metric('분석 기록', '${points.length}건'),
                                      _metric(
                                        '평균 점수',
                                        '${trend.average!.toStringAsFixed(1)}점',
                                      ),
                                      _metric(
                                        '첫 기록 대비',
                                        trend.change == null
                                            ? '비교 전'
                                            : '${trend.change! > 0 ? '+' : ''}${trend.change!.toStringAsFixed(1)}점',
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 22),
                                  const Text(
                                    '종합 점수',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  SwingTrendChart(
                                    days: days,
                                    selectedDay: selected!.day,
                                    onSelect: (d) =>
                                        setState(() => _selectedDay = d.day),
                                  ),
                                  Text(
                                    days.length == 1
                                        ? '점은 하루 평균 점수예요. 다른 날에 기록이 쌓이면 변화를 비교할 수 있어요.'
                                        : '점은 하루 평균 점수예요. 점을 누르면 그날의 기록을 볼 수 있어요.',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.subtitle,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (trend.excludedCount +
                                    trend.conflictingCount +
                                    trend.duplicateCount >
                                0)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Text(
                                  '집계 제외: 미완료·점수 없음/범위 오류 ${trend.excludedCount}건, 내용이 다른 중복 ID ${trend.conflictingCount}건. 동일한 중복 행 ${trend.duplicateCount}개는 한 번만 반영했습니다.',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.subtitle,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 24),
                            // 선택한 날: 날짜 · 하루 평균 · 기록 수
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Text(
                                    _dayTitle(selected.day),
                                    key: const ValueKey('trend-selected-day'),
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Text(
                                  '평균 ${selected.average.toStringAsFixed(1)}점 · ${selected.swings.length}건',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppColors.subtitle,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                      sliver: SliverToBoxAdapter(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: ColoredBox(
                            color: Colors.white,
                            child: Column(
                              children: [
                                for (
                                  var i = 0;
                                  i < selected.swings.length;
                                  i++
                                ) ...[
                                  if (i > 0)
                                    const Padding(
                                      padding: EdgeInsets.only(left: 88),
                                      child: Divider(height: 0.5),
                                    ),
                                  _recordRow(selected.swings[i]),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // 그날 기록 한 줄: 썸네일 · 시각 · 점수. 누르면 종합 피드백.
  Widget _recordRow(Swing swing) {
    final videoGone =
        swing.videoStatus == 'deleted' || swing.videoStatus == 'deleting';
    return InkWell(
      key: ValueKey('trend-record-${swing.analysisId}'),
      onTap: () => _openFeedback(swing),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52 * 7 / 5,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: AppColors.fieldFill,
                borderRadius: BorderRadius.circular(8),
              ),
              child: videoGone
                  ? const Icon(
                      Icons.videocam_off_outlined,
                      color: AppColors.hint,
                      size: 20,
                    )
                  : swing.thumbnailUrl == null
                  ? const Icon(
                      Icons.play_circle_outline,
                      color: AppColors.hint,
                      size: 26,
                    )
                  : Image.network(
                      swing.thumbnailUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => const Icon(
                        Icons.play_circle_outline,
                        color: AppColors.hint,
                        size: 26,
                      ),
                    ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    swing.timeLabel,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (videoGone)
                    Text(
                      swing.videoStatus == 'deleted' ? '원본 삭제됨' : '삭제 재시도 필요',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.hint,
                      ),
                    ),
                ],
              ),
            ),
            Text(
              '${swing.score!.toStringAsFixed(1)}점',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              CupertinoIcons.chevron_forward,
              size: 16,
              color: Color(0xFFC4C4C7),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );

  Widget _metric(String label, String value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.subtitle),
        ),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );

  Widget _message(
    IconData icon,
    String title,
    String message, {
    Widget? action,
  }) => SliverFillRemaining(
    hasScrollBody: false,
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 46, color: AppColors.hint),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.subtitle),
          ),
          if (action != null) ...[const SizedBox(height: 12), action],
        ],
      ),
    ),
  );
}
