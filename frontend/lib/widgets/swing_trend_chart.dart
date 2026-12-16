import 'package:flutter/material.dart';

import '../models/swing_trend.dart';
import '../theme/app_theme.dart';

/// 하루 평균 종합 점수를 날짜 위치에 점으로 찍는다. 기록이 없는 날은 점을 만들지 않는다.
/// 점을 누르면 그날을 선택한다([onSelect]).
class SwingTrendChart extends StatelessWidget {
  const SwingTrendChart({
    super.key,
    required this.days,
    required this.selectedDay,
    required this.onSelect,
  });

  final List<SwingTrendDay> days;
  final DateTime? selectedDay;
  final ValueChanged<SwingTrendDay> onSelect;

  static const double _height = 220;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _height,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, _height);
        final positions = _positions(days, size);
        return Semantics(
          label: '하루 평균 종합 점수 그래프, 0점부터 100점. ${days.length}일.',
          child: GestureDetector(
            key: const ValueKey('swing-trend-chart'),
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) {
              if (positions.isEmpty) return;
              var closest = 0;
              for (var i = 1; i < positions.length; i++) {
                if ((positions[i].dx - details.localPosition.dx).abs() <
                    (positions[closest].dx - details.localPosition.dx).abs()) {
                  closest = i;
                }
              }
              onSelect(days[closest]);
            },
            child: CustomPaint(
              painter: _TrendPainter(
                days,
                selectedDay,
                Directionality.of(context),
              ),
              size: size,
            ),
          ),
        );
      },
    ),
  );
}

const double _left = 34, _right = 16, _top = 26, _bottom = 30;

List<Offset> _positions(List<SwingTrendDay> days, Size size) {
  if (days.isEmpty) return [];
  final width = (size.width - _left - _right).clamp(1.0, double.infinity);
  final height = size.height - _top - _bottom;
  final first = days.first.day;
  final span = days.last.day.difference(first).inHours / 24;
  return [
    for (final d in days)
      Offset(
        _left +
            width * (span == 0 ? .5 : d.day.difference(first).inHours / 24 / span),
        _top + height * (1 - d.average / 100),
      ),
  ];
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.days, this.selectedDay, this.direction);
  final List<SwingTrendDay> days;
  final DateTime? selectedDay;
  final TextDirection direction;

  void _text(
    Canvas canvas,
    String text,
    Offset at, {
    double alignment = 0,
    TextStyle style = const TextStyle(fontSize: 11, color: AppColors.hint),
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
    )..layout();
    painter.paint(canvas, at - Offset(painter.width * alignment, 0));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plotHeight = size.height - _top - _bottom;
    final grid = Paint()
      ..color = AppColors.line
      ..strokeWidth = 1;
    for (var score = 0; score <= 100; score += 50) {
      final y = _top + plotHeight * (1 - score / 100);
      canvas.drawLine(Offset(_left, y), Offset(size.width - _right, y), grid);
      _text(canvas, '$score', Offset(_left - 8, y - 7), alignment: 1);
    }
    final locations = _positions(days, size);
    if (locations.isEmpty) return;

    // 날짜 사이를 잇는 얇은 선.
    if (locations.length > 1) {
      final path = Path()..moveTo(locations.first.dx, locations.first.dy);
      for (final point in locations.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = AppColors.primary.withValues(alpha: .35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      );
    }

    for (var i = 0; i < locations.length; i++) {
      final selected = selectedDay != null && days[i].day == selectedDay;
      final at = locations[i];
      if (selected) {
        // 선택한 날: 세로 안내선 + 큰 점 + 평균 점수 라벨.
        canvas.drawLine(
          Offset(at.dx, _top),
          Offset(at.dx, _top + plotHeight),
          Paint()
            ..color = AppColors.primary.withValues(alpha: .25)
            ..strokeWidth = 1.5,
        );
        canvas.drawCircle(at, 8, Paint()..color = AppColors.primary);
        canvas.drawCircle(at, 3.5, Paint()..color = Colors.white);
        _text(
          canvas,
          days[i].average.toStringAsFixed(1),
          Offset(at.dx, at.dy - 26),
          alignment: .5,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
          ),
        );
      } else {
        canvas.drawCircle(at, 5, Paint()..color = AppColors.primary);
        canvas.drawCircle(at, 2, Paint()..color = Colors.white);
      }
    }

    String date(DateTime d) => '${d.month}.${d.day}';
    final labelY = size.height - _bottom + 10;
    if (days.length == 1) {
      _text(
        canvas,
        date(days.first.day),
        Offset(locations.first.dx, labelY),
        alignment: .5,
      );
    } else {
      _text(canvas, date(days.first.day), Offset(_left, labelY));
      _text(
        canvas,
        date(days.last.day),
        Offset(size.width - _right, labelY),
        alignment: 1,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) =>
      old.days != days ||
      old.selectedDay != selectedDay ||
      old.direction != direction;
}
