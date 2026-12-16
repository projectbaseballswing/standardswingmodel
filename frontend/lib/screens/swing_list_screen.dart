import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../api/auth_api.dart' show ApiException;
import '../api/original_video_api.dart';
import '../data/session.dart';
import '../data/swing_repository.dart';
import '../models/swing.dart';
import '../route_observer.dart';
import '../theme/app_theme.dart';

/// 스윙 목록 화면 (로그인 후 첫 화면).
///
/// 달력에서 촬영한 날짜에 썸네일을 보여주고, 날짜를 선택하면 아래에 그날의
/// 스윙 영상들이 나온다. 완료된 기록은 저장된 피드백을 조회한다.
class SwingListScreen extends StatefulWidget {
  const SwingListScreen({super.key, this.repository, this.videoApi});

  final SwingRepository? repository;
  final OriginalVideoApi? videoApi;

  @override
  State<SwingListScreen> createState() => _SwingListScreenState();
}

class _SwingListScreenState extends State<SwingListScreen> with RouteAware {
  late final SwingRepository _repository;
  late final OriginalVideoApi _videoApi;
  final Set<String> _busyVideoIds = {};
  final Set<String> _deletingVideoIds = {};
  final Set<String> _confirmedDeletedVideoIds = {};
  bool _videoMenuOpen = false;
  ModalRoute<dynamic>? _route;
  int _requestId = 0;

  List<Swing> _swings = [];
  bool _loading = true;
  String? _error;

  // 달력에 표시할 기준 달과, 현재 선택된 날짜.
  late DateTime _month;
  DateTime? _selectedDay;

  /// true 면 달력 대신 이번 달 기록을 최신순 목록으로 보여준다.
  bool _monthListMode = false;

  // 우측 상단 프로필 아바타 hover 상태(웹/데스크톱에서 마우스 올렸을 때).

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? SwingRepository();
    _videoApi = widget.videoApi ?? OriginalVideoApi();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = outermostRoute(context);
    if (route != _route) {
      swingRouteObserver.unsubscribe(this);
      _route = route;
      if (route != null) swingRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPopNext() {
    // Menus/dialogs are ModalRoutes too. Closing them is not a return from
    // another screen; keep the selected day and scroll position during delete.
    if (_videoMenuOpen || _busyVideoIds.isNotEmpty) return;
    // 카메라 push의 Future는 pushReplacement 시점에 끝날 수 있으므로,
    // 실제 결과 화면에서 목록으로 돌아왔을 때 다시 조회한다.
    _load();
  }

  @override
  void dispose() {
    _calendarScroll.dispose();
    swingRouteObserver.unsubscribe(this);
    if (widget.repository == null) _repository.dispose();
    if (widget.videoApi == null) _videoApi.dispose();
    super.dispose();
  }

  DateTime _defaultDay(DateTime month) {
    final now = DateTime.now();
    return now.year == month.year && now.month == month.month
        ? DateTime(now.year, now.month, now.day)
        : month;
  }

  Future<void> _load() async {
    final requestId = ++_requestId;
    final month = _month;
    setState(() {
      _loading = true;
      _error = null;
      _swings = [];
      _selectedDay = _defaultDay(month);
    });
    try {
      final swings = await _repository.fetchMySwings(
        year: month.year,
        month: month.month,
      );
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _swings = swings
            .map(
              (s) => _confirmedDeletedVideoIds.contains(s.analysisId)
                  ? s.withVideoStatus('deleted')
                  : s,
            )
            .toList();
        _loading = false;
        if (swings.isNotEmpty) {
          final latest = swings.first.recordedAt;
          if (latest.year == month.year && latest.month == month.month) {
            _selectedDay = DateTime(latest.year, latest.month, latest.day);
          }
        }
      });
    } on ApiException catch (e) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  // 이전/다음 달로 이동. delta: -1 = 이전 달, +1 = 다음 달.
  void _changeMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
    });
    _load();
  }

  // 왼쪽으로 밀면(손가락이 오른쪽→왼쪽) 다음 달, 오른쪽으로 밀면 이전 달.
  void _onCalendarSwipe(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 200) return;
    _changeMonth(velocity < 0 ? 1 : -1);
  }

  List<Swing> _swingsOn(DateTime day) =>
      _swings.where((s) => s.isOnDay(day)).toList()
        ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));

  void _openFeedback(Swing swing) {
    if (swing.status == 'done') {
      context.push('/analyses/${Uri.encodeComponent(swing.analysisId)}');
      return;
    }
    final message = switch (swing.status) {
      'queued' || 'processing' => '분석이 진행 중입니다. 잠시 후 다시 확인해주세요.',
      'failed' => '분석에 실패한 기록입니다. 영상을 다시 업로드해주세요.',
      _ => '분석 상태를 확인할 수 없습니다.',
    };
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _deleteOriginal(Swing swing) async {
    if (!swing.canDeleteVideo || _busyVideoIds.contains(swing.analysisId)) {
      return;
    }
    final userId = Session.instance.userId;
    final token = Session.instance.accessToken;
    setState(() => _busyVideoIds.add(swing.analysisId));
    try {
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
              key: const ValueKey('confirm-original-video-delete'),
              isDestructiveAction: true,
              onPressed: () => Navigator.pop(context, true),
              child: const Text('삭제'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      if (userId != Session.instance.userId ||
          token != Session.instance.accessToken) {
        throw ApiException('로그인 정보가 변경되었습니다. 목록을 다시 확인해주세요.');
      }
      setState(() => _deletingVideoIds.add(swing.analysisId));
      await _videoApi.delete(swing.analysisId);
      if (!mounted ||
          userId != Session.instance.userId ||
          token != Session.instance.accessToken) {
        return;
      }
      setState(() {
        _confirmedDeletedVideoIds.add(swing.analysisId);
        _swings = _swings
            .map(
              (s) => s.analysisId == swing.analysisId
                  ? s.withVideoStatus('deleted')
                  : s,
            )
            .toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('원본 영상을 삭제했습니다. 분석 점수와 3D 기록은 유지됩니다.')),
      );
    } on ApiException catch (e) {
      if (mounted &&
          userId == Session.instance.userId &&
          token == Session.instance.accessToken) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busyVideoIds.remove(swing.analysisId);
          _deletingVideoIds.remove(swing.analysisId);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(),
            const SizedBox(height: 12),
            Expanded(child: _monthListMode ? _monthList() : _calendarView()),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 달력 보기: 달력(접히는 머리) + 선택한 날의 기록 목록(세로 스크롤).
  // 목록을 올리면 달력이 위로 밀려 '12월 15일 · 달력' 바로 접히고, 바를 누르면 다시 펼쳐진다.
  // ---------------------------------------------------------------------------
  Widget _calendarView() {
    final selected = _selectedDay ?? DateTime.now();
    final daySwings = _swingsOn(selected);
    return LayoutBuilder(
      builder: (context, box) {
        final calendarHeight = _calendarHeight(box.maxWidth);
        return CustomScrollView(
          key: const PageStorageKey('swing-calendar-scroll'),
          controller: _calendarScroll,
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _CollapsingCalendarDelegate(
                expandedHeight: calendarHeight,
                collapsedHeight: _collapsedBarHeight,
                calendar: GestureDetector(
                  // 달력을 좌우로 밀면 이전/다음 달로 넘어간다.
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragEnd: _onCalendarSwipe,
                  child: _calendar(),
                ),
                bar: _collapsedBar(selected),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Text(
                  _dayTitle(selected),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            if (_loading || _error != null)
              SliverToBoxAdapter(child: _listContent(selected, daySwings))
            else if (daySwings.isEmpty)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 140,
                  child: Center(
                    child: Text(
                      _swings.isEmpty
                          ? '이번 달의 스윙 기록이 없습니다.'
                          : '이 날 촬영한 스윙이 없습니다.',
                      style: const TextStyle(color: AppColors.hint),
                    ),
                  ),
                ),
              )
            else
              SliverList.separated(
                itemCount: daySwings.length,
                separatorBuilder: (_, _) => const Padding(
                  padding: EdgeInsets.only(left: 96),
                  child: Divider(height: 0.5),
                ),
                itemBuilder: (_, i) => _swingRow(daySwings[i]),
              ),
            // 기록이 몇 개 없어도 끝까지 올리면 달력이 바로 접히도록 아래 여백을 채운다.
            SliverToBoxAdapter(
              child: SizedBox(
                height: daySwings.isEmpty || _loading || _error != null
                    ? 32
                    : math.max(
                        32,
                        box.maxHeight -
                            _collapsedBarHeight -
                            _dayTitleHeight -
                            daySwings.length * _rowHeight,
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  // 아래 여백 계산용 대략 높이(제목 줄, 기록 한 줄).
  static const double _dayTitleHeight = 46;
  static const double _rowHeight = _thumbHeight + 20 + 0.5;

  static const double _collapsedBarHeight = 48;
  final _calendarScroll = ScrollController();

  /// 달력 전체 높이(요일 줄 + 주 수만큼의 칸과 구분선). [_calendar] 의 배치와 같다.
  double _calendarHeight(double width) {
    final cellWidth =
        (width - _calendarMargin * 2 - _cellInset * 2 - _cellGap * 6) / 7;
    final cellHeight = cellWidth * _cellAspect;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leadingBlank = DateTime(_month.year, _month.month, 1).weekday % 7;
    final rows = ((leadingBlank + daysInMonth) / 7).ceil();
    return 20 + 3 + 1 + rows * (cellHeight + 8 + 1);
  }

  // 접힌 달력 바. 누르면 달력이 다시 펼쳐진다.
  Widget _collapsedBar(DateTime selected) {
    return GestureDetector(
      key: const Key('calendar-collapsed-bar'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _calendarScroll.animateTo(
        0,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(
            bottom: BorderSide(color: AppColors.separator, width: 0.5),
          ),
        ),
        child: Row(
          children: [
            const Icon(CupertinoIcons.calendar, size: 18, color: AppColors.primary),
            const SizedBox(width: 8),
            Text(
              _dayTitle(selected),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            const Text(
              '달력',
              style: TextStyle(fontSize: 14, color: AppColors.primary),
            ),
            const SizedBox(width: 2),
            const Icon(
              CupertinoIcons.chevron_down,
              size: 14,
              color: AppColors.primary,
            ),
          ],
        ),
      ),
    );
  }

  static const _weekdayNames = ['월', '화', '수', '목', '금', '토', '일'];
  String _dayTitle(DateTime d) =>
      '${d.month}월 ${d.day}일 (${_weekdayNames[d.weekday - 1]})';

  // ---------------------------------------------------------------------------
  // 목록 보기: 이번 달 기록을 날짜별로 묶어 최신순으로.
  // ---------------------------------------------------------------------------
  Widget _monthList() {
    if (_loading || _error != null) {
      return Align(
        alignment: Alignment.topCenter,
        child: _listContent(_selectedDay ?? DateTime.now(), const []),
      );
    }
    final sorted = [..._swings]
      ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    if (sorted.isEmpty) {
      return const Center(
        child: Text(
          '이번 달의 스윙 기록이 없습니다.',
          style: TextStyle(color: AppColors.hint),
        ),
      );
    }
    final children = <Widget>[];
    DateTime? day;
    for (final swing in sorted) {
      final local = swing.recordedAt.toLocal();
      final d = DateTime(local.year, local.month, local.day);
      if (day != d) {
        day = d;
        children.add(
          Padding(
            padding: EdgeInsets.fromLTRB(20, children.isEmpty ? 4 : 20, 20, 4),
            child: Text(
              _dayTitle(d),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.hint,
              ),
            ),
          ),
        );
      } else {
        children.add(
          const Padding(
            padding: EdgeInsets.only(left: 96),
            child: Divider(height: 0.5),
          ),
        );
      }
      children.add(_swingRow(swing));
    }
    return ListView(
      key: const PageStorageKey('swing-month-list'),
      padding: const EdgeInsets.only(bottom: 32),
      children: children,
    );
  }

  Widget _listContent(DateTime selected, List<Swing> daySwings) {
    if (_loading) {
      return const SizedBox(
        height: _daySectionHeight,
        child: Center(child: CircularProgressIndicator.adaptive()),
      );
    }
    if (_error != null) {
      return SizedBox(
        height: _daySectionHeight,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              TextButton(onPressed: _load, child: const Text('다시 시도')),
            ],
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  // 상단: iOS 큰 제목("N월") + 이전/다음 달 + 촬영(+) 버튼.
  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // 연도는 올해가 아닐 때만 보조로 표시.
          if (_month.year != DateTime.now().year) ...[
            Text(
              '${_month.year}년 ',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: AppColors.hint,
              ),
            ),
          ],
          Text(
            '${_month.month}월',
            style: const TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(width: 4),
          _compactIcon(
            CupertinoIcons.chevron_left,
            () => _changeMonth(-1),
            22,
            tooltip: '이전 달',
          ),
          _compactIcon(
            CupertinoIcons.chevron_right,
            () => _changeMonth(1),
            22,
            tooltip: '다음 달',
          ),
          const Spacer(),
          _compactIcon(
            _monthListMode
                ? CupertinoIcons.calendar
                : CupertinoIcons.list_bullet,
            () => setState(() => _monthListMode = !_monthListMode),
            24,
            tooltip: _monthListMode ? '달력으로 보기' : '목록으로 보기',
          ),
          const SizedBox(width: 6),
          _compactIcon(CupertinoIcons.add, _openCamera, 28, tooltip: '스윙 촬영'),
        ],
      ),
    );
  }

  Widget _compactIcon(
    IconData icon,
    VoidCallback onPressed,
    double size, {
    String? tooltip,
  }) {
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, size: size, color: AppColors.primary),
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
    );
  }

  // 피그마 기준(402px 화면): 구분선은 좌우 10px 여백, 칸은 선 안쪽 4px부터
  // 4px 간격으로 놓이고 칸 비율은 가로:세로 = 5:7.
  static const double _calendarMargin = 10;
  static const double _cellInset = 4;
  static const double _cellGap = 4;
  static const double _cellAspect = 7 / 5;
  static const double _daySectionHeight = 240;

  static const Widget _calendarLine = Divider(
    height: 1,
    thickness: 1,
    color: AppColors.line,
  );

  // 달력: 요일 줄 + 주 단위 칸. 각 줄 아래에 구분선을 긋는다.
  Widget _calendar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _calendarMargin),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cellWidth =
              (constraints.maxWidth - _cellInset * 2 - _cellGap * 6) / 7;
          return Column(
            children: [
              _weekdayRow(cellWidth),
              const SizedBox(height: 3),
              _calendarLine,
              ..._calendarRows(cellWidth),
            ],
          );
        },
      ),
    );
  }

  Widget _weekRow(List<Widget> cells) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _cellInset),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0) const SizedBox(width: _cellGap),
            cells[i],
          ],
        ],
      ),
    );
  }

  Widget _weekdayRow(double cellWidth) {
    const labels = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];
    return _weekRow([
      for (final d in labels)
        SizedBox(
          width: cellWidth,
          height: 20,
          child: Center(
            child: Text(
              d,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.gray600,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
    ]);
  }

  // 달력 그리드: 일요일 시작. 스윙이 있는 날은 썸네일 배경을 깐다.
  List<Widget> _calendarRows(double cellWidth) {
    final cellHeight = cellWidth * _cellAspect;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    // 이 달 1일의 요일(일=0 ~ 토=6)만큼 앞을 비운다.
    final leadingBlank = DateTime(_month.year, _month.month, 1).weekday % 7;
    final totalCells = leadingBlank + daysInMonth;
    final rows = (totalCells / 7).ceil();

    return [
      for (var row = 0; row < rows; row++) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: _weekRow([
            for (var col = 0; col < 7; col++)
              SizedBox(
                width: cellWidth,
                height: cellHeight,
                child: () {
                  final dayNum = row * 7 + col - leadingBlank + 1;
                  if (dayNum < 1 || dayNum > daysInMonth) return null;
                  final date = DateTime(_month.year, _month.month, dayNum);
                  return _dayCell(date, dayNum);
                }(),
              ),
          ]),
        ),
        _calendarLine,
      ],
    ];
  }

  Widget _dayCell(DateTime date, int dayNum) {
    final swings = _swingsOn(date);
    final hasSwing = swings.isNotEmpty;
    final thumbnailUrl = hasSwing ? swings.first.thumbnailUrl : null;
    final isSelected =
        _selectedDay != null &&
        date.year == _selectedDay!.year &&
        date.month == _selectedDay!.month &&
        date.day == _selectedDay!.day;
    // 썸네일 이미지가 깔린 칸(또는 선택한 날짜)만 숫자를 흰색으로 쓴다.
    final onImage = thumbnailUrl != null;
    final numberStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: onImage || isSelected ? Colors.white : AppColors.gray600,
    );

    return GestureDetector(
      onTap: () => setState(() => _selectedDay = date),
      behavior: HitTestBehavior.opaque,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 스윙이 있으면 가장 최근 스윙의 썸네일을 깔고 20% 어둡게 덮는다.
          // 썸네일이 없으면(서버 미구현) 연한 회색 칸에 야구공 표시.
          if (onImage) ...[
            Image.network(
              thumbnailUrl,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) =>
                  const ColoredBox(color: _noThumbnailColor),
            ),
            ColoredBox(color: Colors.black.withValues(alpha: 0.2)),
          ] else if (hasSwing)
            const ColoredBox(
              color: _noThumbnailColor,
              child: Center(
                child: Icon(
                  Icons.sports_baseball,
                  size: 18,
                  color: AppColors.hint,
                ),
              ),
            ),
          // 선택한 날짜는 17px 빨간 원 위에 숫자를 올린다.
          if (isSelected)
            Positioned(
              left: 1,
              top: 2,
              child: Container(
                width: 17,
                height: 17,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
                child: Text('$dayNum', style: numberStyle),
              ),
            )
          else
            Positioned(
              left: 3,
              top: 3,
              child: Text('$dayNum', style: numberStyle),
            ),
        ],
      ),
    );
  }

  // 썸네일이 없는 스윙 날짜의 배경.
  static const Color _noThumbnailColor = Color(0xFFEDEEF0);

  // 목록 한 줄의 썸네일(5:7).
  static const double _thumbWidth = 56;
  static const double _thumbHeight = _thumbWidth * _cellAspect;

  /// 기록 한 줄: 썸네일 · 시각 · 상태/점수 · 더보기(⋮). 누르면 종합 피드백을 연다.
  Widget _swingRow(Swing swing) {
    final videoGone =
        swing.videoStatus == 'deleted' || swing.videoStatus == 'deleting';
    return InkWell(
      key: ValueKey('swing-row-${swing.analysisId}'),
      onTap: () => _openFeedback(swing),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 4, 10),
        child: Row(
          children: [
            Container(
              width: _thumbWidth,
              height: _thumbHeight,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: AppColors.fieldFill,
                borderRadius: BorderRadius.circular(8),
              ),
              child: videoGone
                  ? const Icon(
                      Icons.videocam_off_outlined,
                      color: AppColors.hint,
                      size: 22,
                    )
                  : swing.thumbnailUrl == null
                  ? _thumbnailPlaceholder()
                  : Image.network(
                      swing.thumbnailUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          _thumbnailPlaceholder(),
                    ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    swing.timeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _statusLabel(swing),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.hint,
                    ),
                  ),
                  if (videoGone)
                    Text(
                      swing.videoStatus == 'deleted'
                          ? '원본 삭제됨'
                          : '삭제 재시도 필요',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.hint,
                      ),
                    ),
                ],
              ),
            ),
            if (_deletingVideoIds.contains(swing.analysisId))
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator.adaptive(
                    strokeWidth: 2,
                    semanticsLabel: '원본 영상 삭제 처리 중',
                  ),
                ),
              )
            else
              PopupMenuButton<String>(
                enabled: !_busyVideoIds.contains(swing.analysisId),
                key: ValueKey('video-menu-${swing.analysisId}'),
                tooltip: '스윙 기록 더보기',
                icon: const Icon(
                  CupertinoIcons.ellipsis,
                  color: AppColors.hint,
                ),
                onOpened: () => _videoMenuOpen = true,
                onCanceled: () => _videoMenuOpen = false,
                onSelected: (_) {
                  _videoMenuOpen = false;
                  _deleteOriginal(swing);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'delete',
                    enabled: swing.canDeleteVideo,
                    child: Text(
                      swing.videoStatus == 'deleted'
                          ? '원본 영상 삭제됨'
                          : swing.videoStatus == 'deleting'
                          ? '원본 영상 삭제 재시도'
                          : '원본 영상 삭제',
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _thumbnailPlaceholder() =>
      const Icon(Icons.play_circle_outline, color: AppColors.hint, size: 32);

  String _statusLabel(Swing swing) => switch (swing.status) {
    'queued' => '분석 대기 중',
    'processing' => '분석 중',
    'failed' => '분석 실패',
    'done' =>
      swing.score == null
          ? '분석 완료'
          : '완료 · ${swing.score!.toStringAsFixed(1)}점',
    _ => '상태 확인 중',
  };

  // 스윙 촬영 화면으로 이동.
  void _openCamera() => context.push('/swings/camera');
}

/// 목록을 올리면 위로 밀려 접히는 달력. 다 접히면 [bar] 만 남는다.
class _CollapsingCalendarDelegate extends SliverPersistentHeaderDelegate {
  _CollapsingCalendarDelegate({
    required this.expandedHeight,
    required this.collapsedHeight,
    required this.calendar,
    required this.bar,
  });

  final double expandedHeight;
  final double collapsedHeight;
  final Widget calendar;
  final Widget bar;

  @override
  double get maxExtent => expandedHeight;

  @override
  double get minExtent => collapsedHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final range = maxExtent - minExtent;
    final progress = range <= 0 ? 0.0 : (shrinkOffset / range).clamp(0.0, 1.0);
    return ClipRect(
      child: ColoredBox(
        color: Colors.white,
        child: Stack(
          children: [
            // 달력은 접히는 만큼 위로 밀려 올라간다(다 접히면 그리지 않는다).
            if (progress < 0.9)
              Positioned(
                top: -shrinkOffset,
                left: 0,
                right: 0,
                height: expandedHeight,
                child: calendar,
              ),
            // 거의 다 접히면 바가 나타난다(짧게 페이드 인).
            if (progress >= 0.9)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: collapsedHeight,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 150),
                  builder: (context, t, child) =>
                      Opacity(opacity: t, child: child),
                  child: bar,
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_CollapsingCalendarDelegate old) => true;
}
