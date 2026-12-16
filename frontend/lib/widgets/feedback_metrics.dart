import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/feedback.dart';
import '../theme/app_theme.dart';

/// 선택된 구간의 실제 시간·템포·신뢰도. 점수는 구간 화면의 점수 카드에 표시한다.
class PhaseMetrics extends StatelessWidget {
  const PhaseMetrics({super.key, required this.phase});
  final AnalysisPhase phase;

  @override
  Widget build(BuildContext context) {
    // '주요 관절 차이'만 보여준다. (시간/신뢰도/템포/몸통 회전 등은 표시하지 않는다.)
    if (!phase.available) {
      return _note(phase.unavailableReason ?? '이 구간은 분석할 수 없습니다.');
    }
    if (phase.deviations.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _note('신뢰 가능한 측정값에서 표시할 주요 관절 차이가 없어요.'),
          for (final warning in phase.warnings) _hint(warning),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '주요 관절 차이',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        if (phase.deviations.any((d) => d.hasValues))
          const _DotLegend()
        else
          _hint(
            '프로 기준 스윙과 비교한 차이예요. 막대가 길수록 기준에서 많이 벗어난 거예요(색: 초록 양호·주황 주의·빨강 경고).',
          ),
        for (final deviation in phase.deviations)
          _DeviationRow(deviation: deviation),
        _hint('차이 크기는 기준 분포와의 비교이며 실제 자세 정확도나 점수 기여도가 아닙니다.'),
        for (final warning in phase.warnings) _hint(warning),
      ],
    );
  }
}

/// '주요 관절 차이' 한 줄: 관절 이름 + 방향(색) + 뭘 재는지 설명 + 양방향 막대.
/// 가운데가 기준(0). 막대는 z 부호 방향으로, |z| 가 클수록 길게. 숫자는 보여주지 않는다.
class _DeviationRow extends StatelessWidget {
  const _DeviationRow({required this.deviation});
  final PhaseDeviation deviation;

  @override
  Widget build(BuildContext context) {
    if (deviation.hasValues) return _DeviationDotRow(deviation: deviation);
    final color = _devColor(deviation.level, deviation.zScore);
    final label =
        deviation.directionText ?? _directionLabel(deviation.direction);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            deviation.name,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          if (deviation.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                deviation.description,
                style: const TextStyle(fontSize: 10.5, color: AppColors.hint),
              ),
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 10,
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _DeviationBarPainter(
                      magnitude: (deviation.zScore ?? 0).abs(),
                      color: color,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// '주요 관절 차이' 한 줄(값이 있을 때): 기준 범위 띠 위에 기준(세로선)과 내 값(점)을 찍는다.
///
///   앞팔 팔꿈치 각도                    [더 펴져 있어요]
///          기준 130°        나 152°
///   ──────[████|████]────────●─────
///   ← 더 굽혀짐                더 펴짐 →
class _DeviationDotRow extends StatelessWidget {
  const _DeviationDotRow({required this.deviation});
  final PhaseDeviation deviation;

  static const double _trackHeight = 18;
  static const double _labelHeight = 16;
  static const double _dot = 20;

  @override
  Widget build(BuildContext context) {
    final d = deviation;
    final user = d.userValue!, ref = d.referenceValue!, std = d.referenceStd!;
    final color = _devColor(d.level, d.zScore);
    // 오른쪽 상태: 차이를 숫자로. 예) '22° 더 펴짐', 비슷하면 '프로와 비슷'.
    final sideLabel = user >= ref ? d.higherLabel : d.lowerLabel;
    final status = d.direction == 'similar' || sideLabel.isEmpty
        ? (d.direction == 'similar'
              ? '프로와 비슷'
              : (d.directionText ?? _directionLabel(d.direction)))
        // '더/덜 ~' 처럼 숫자를 붙여 읽히는 라벨만 숫자를 앞에 붙인다.
        : RegExp(r'^(더|덜) ').hasMatch(sideLabel)
        ? '${_fmtDiff((user - ref).abs(), d.unit)} ${_short(sideLabel)}'
        : _short(sideLabel);
    // 축 범위: 기준을 가운데 두고, 기준 범위(±2.5σ)와 내 값이 모두 들어오게.
    final half = [std * 2.5, (user - ref).abs() * 1.25].reduce(
      (a, b) => a > b ? a : b,
    );
    final lo = ref - half, hi = ref + half;
    double frac(double v) => ((v - lo) / (hi - lo)).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  d.name,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          if (d.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                d.description,
                style: const TextStyle(fontSize: 10.5, color: AppColors.hint),
              ),
            ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final refX = frac(ref) * w;
              final userX = frac(user) * w;
              final bandL = frac(ref - std) * w, bandR = frac(ref + std) * w;
              // 두 라벨이 겹치면 위아래로 나눈다.
              final apart = (userX - refX).abs() > 96;
              Widget label(String text, double x, Color c, {bool bold = false}) {
                const lw = 96.0;
                final left = (x - lw / 2).clamp(0.0, w - lw);
                return Positioned(
                  left: left,
                  width: lw,
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.3,
                      color: c,
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                );
              }

              final trackTop = apart ? _labelHeight + 2 : _labelHeight * 2 + 2;
              return SizedBox(
                height: trackTop + _dot + 2,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // 라벨: 기준(회색), 나(색).
                    if (apart) ...[
                      label('프로 평균 ${_fmt(ref, d.unit)}', refX, AppColors.hint),
                      label('나 ${_fmt(user, d.unit)}', userX, color, bold: true),
                    ] else ...[
                      label('프로 평균 ${_fmt(ref, d.unit)}', refX, AppColors.hint),
                      Positioned(
                        top: _labelHeight,
                        left: 0,
                        right: 0,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            SizedBox(height: _labelHeight, width: w),
                            label(
                              '나 ${_fmt(user, d.unit)}',
                              userX,
                              color,
                              bold: true,
                            ),
                          ],
                        ),
                      ),
                    ],
                    // 트랙
                    Positioned(
                      top: trackTop + (_dot - _trackHeight) / 2,
                      left: 0,
                      right: 0,
                      child: Container(
                        height: _trackHeight,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0F0F3),
                          borderRadius: BorderRadius.circular(_trackHeight),
                        ),
                      ),
                    ),
                    // 프로 보통 범위 띠(평균 ± 표준편차). 폭이 되면 안에 '프로 범위'라고 적는다.
                    Positioned(
                      top: trackTop + (_dot - _trackHeight) / 2,
                      left: bandL,
                      width: (bandR - bandL).clamp(2.0, w),
                      child: Container(
                        height: _trackHeight,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _bandColor,
                          borderRadius: BorderRadius.circular(_trackHeight),
                        ),
                        // 가운데는 평균선이 지나가므로 글자는 띠의 왼쪽 절반에 둔다.
                        child: bandR - bandL > 110
                            ? const Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '프로 범위',
                                      maxLines: 1,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 10,
                                        height: 1,
                                        fontWeight: FontWeight.w600,
                                        color: _bandText,
                                      ),
                                    ),
                                  ),
                                  Expanded(child: SizedBox()),
                                ],
                              )
                            : null,
                      ),
                    ),
                    // 기준 평균 세로선
                    Positioned(
                      top: trackTop - 2,
                      left: refX - 1,
                      child: Container(
                        width: 2,
                        height: _dot + 4,
                        color: const Color(0xFF3C3C43),
                      ),
                    ),
                    // 내 값 점
                    Positioned(
                      top: trackTop,
                      left: (userX - _dot / 2).clamp(0.0, w - _dot),
                      child: Container(
                        width: _dot,
                        height: _dot,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: const [
                            BoxShadow(color: Color(0x33000000), blurRadius: 3),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          if (d.lowerLabel.isNotEmpty && d.higherLabel.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '← ${_short(d.lowerLabel)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.hint,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${_short(d.higherLabel)} →',
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.hint,
                      ),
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

const Color _bandColor = Color(0xFFD5F0DF);
const Color _bandText = Color(0xFF2E8B57);

/// 점 비교 그래프 범례: ● 나 · │ 프로 평균 · ▬ 프로 보통 범위.
class _DotLegend extends StatelessWidget {
  const _DotLegend();

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 11, color: AppColors.subtitle);
    Widget item(Widget mark, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [mark, const SizedBox(width: 4), Text(text, style: style)],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 14,
        runSpacing: 4,
        children: [
          item(
            Container(
              width: 10,
              height: 10,
              decoration: const BoxDecoration(
                color: Color(0xFFF5A623),
                shape: BoxShape.circle,
              ),
            ),
            '나',
          ),
          item(
            Container(width: 2, height: 12, color: const Color(0xFF3C3C43)),
            '프로 평균',
          ),
          item(
            Container(
              width: 18,
              height: 8,
              decoration: BoxDecoration(
                color: _bandColor,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            '프로 보통 범위',
          ),
        ],
      ),
    );
  }
}

/// 차이 표시: 각도는 정수 °, 체장 기준 거리는 소수 둘째 자리.
String _fmtDiff(double v, String unit) => switch (unit) {
  'deg' => '${v.round()}°',
  _ => v.toStringAsFixed(2),
};

/// 값 표시: 각도는 정수 + °, 체장 기준 거리는 소수 둘째 자리.
String _fmt(double v, String unit) => switch (unit) {
  'deg' => '${v.round()}°',
  _ => v.toStringAsFixed(2),
};

/// 축 끝 라벨용으로 '~있어요/~해요' 같은 어미를 줄인다. 예) '더 펴져 있어요' → '더 펴짐'.
String _short(String label) {
  var t = label.trim();
  for (final (from, to) in const [
    ('져 있어요', '짐'), // 더 펴져 있어요 → 더 펴짐
    (' 있어요', ''), // 더 열려 있어요 → 더 열려
    ('낮아요', '낮음'),
    ('높아요', '높음'),
  ]) {
    if (t.endsWith(from)) {
      t = t.substring(0, t.length - from.length) + to;
      break;
    }
  }
  return t;
}

String _directionLabel(String direction) => switch (direction) {
  'higher' => '기준보다 큼',
  'lower' => '기준보다 작음',
  'similar' => '기준과 비슷',
  _ => '',
};

/// 레벨(없으면 |z|)로 막대·라벨 색을 정한다. 양호=초록, 주의=주황, 경고=빨강.
Color _devColor(String level, double? z) {
  final lv = level.isNotEmpty
      ? level
      : z == null
      ? 'good'
      : z.abs() >= 2
      ? 'warning'
      : z.abs() >= 1
      ? 'caution'
      : 'good';
  return switch (lv) {
    'warning' => AppColors.primary,
    'caution' => const Color(0xFFF5A623),
    _ => const Color(0xFF4CC38A),
  };
}

/// 왼쪽(기준과 같음) → 오른쪽으로 '벗어난 정도(|z|)'만큼 차는 막대.
/// 좌우에 방향 의미는 없다. 길수록 많이 벗어난 것이고, 색이 심각도를 나타낸다.
class _DeviationBarPainter extends CustomPainter {
  _DeviationBarPainter({required this.magnitude, required this.color});

  /// 기준에서 벗어난 크기(|z|). 0 이면 기준과 같음.
  final double magnitude;
  final Color color;

  /// |z| 가 이 값 이상이면 막대가 끝까지 찬다.
  static const double _zMax = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final r = size.height / 2; // 둥근 끝 반지름
    final left = r;
    final right = size.width - r;
    final track = Paint()
      ..color = const Color(0xFFECECEF)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = size.height;
    canvas.drawLine(Offset(left, cy), Offset(right, cy), track);

    final frac = (magnitude / _zMax).clamp(0.0, 1.0);
    final fill = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = size.height;
    if (frac <= 0) {
      canvas.drawCircle(Offset(left, cy), r, fill);
    } else {
      canvas.drawLine(
        Offset(left, cy),
        Offset(left + frac * (right - left), cy),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(_DeviationBarPainter old) =>
      old.magnitude != magnitude || old.color != color;
}

class SwingEventsCard extends StatelessWidget {
  const SwingEventsCard({super.key, required this.events});
  final List<SwingEvent> events;

  @override
  Widget build(BuildContext context) {
    final shown = events
        .where(
          (e) =>
              const ['foot_plant', 'swing_start', 'follow_end'].contains(e.key),
        )
        .toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return CaptionDisclosure(
      title: '주요 동작 시점 · 임팩트 기준',
      toggleKey: const Key('swing-events-toggle'),
      children: [
        for (final e in shown)
          _hint(
            '${e.name}: ${e.msFromImpact == null
                ? '시간 정보 없음'
                : e.msFromImpact == 0
                ? '임팩트 시점'
                : '임팩트 ${e.msFromImpact! < 0 ? '전' : '후'} ${feedbackNumber(e.msFromImpact!.abs())} ms'} · 프레임 ${e.frame}',
          ),
      ],
    );
  }
}

/// 흰 카드 없이 화면 아래에 캡션처럼 두는 접힌 항목. 제목을 누르면 [children] 을 펼친다.
class CaptionDisclosure extends StatefulWidget {
  const CaptionDisclosure({
    super.key,
    required this.title,
    required this.children,
    this.toggleKey,
  });

  final String title;
  final List<Widget> children;
  final Key? toggleKey;

  @override
  State<CaptionDisclosure> createState() => _CaptionDisclosureState();
}

class _CaptionDisclosureState extends State<CaptionDisclosure> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          key: widget.toggleKey,
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Row(
              children: [
                Text(
                  widget.title,
                  style: const TextStyle(fontSize: 13, color: AppColors.hint),
                ),
                const SizedBox(width: 4),
                Icon(
                  _open ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down,
                  size: 13,
                  color: AppColors.hint,
                ),
              ],
            ),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: widget.children,
            ),
          ),
      ],
    );
  }
}

/// 속도와 타이밍. 흰 카드 없이 화면 맨 아래 캡션처럼 두고, 눌러서 펼쳐 본다.
class SpeedFeedbackCard extends StatelessWidget {
  const SpeedFeedbackCard({super.key, required this.metrics});
  final List<SpeedMetric> metrics;

  @override
  Widget build(BuildContext context) => CaptionDisclosure(
    title: '속도와 타이밍',
    toggleKey: const Key('speed-timing-toggle'),
    children: [
      for (final metric in metrics) ...[
        const SizedBox(height: 8),
        Text(
          metric.name,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: AppColors.subtitle,
          ),
        ),
        _hint(
          '내 ${_value(metric.user, metric.unit)} / 기준 ${_value(metric.reference, metric.unit)}',
        ),
        if (!metric.available)
          _hint('분석 불가')
        else if (metric.user == null)
          _hint('측정값이 제공되지 않았습니다.'),
        _hint(reliabilityLabel(metric.reliability)),
      ],
      if (metrics.any((m) => m.unit == 'body/s')) ...[
        const SizedBox(height: 8),
        _hint('body/s는 체장 기준 상대속도입니다. 실제 이동 속도(m/s, km/h)가 아닙니다.'),
      ],
    ],
  );
}

String _value(double? value, String unit) =>
    value == null ? '-' : '${feedbackNumber(value)} $unit';

Widget _note(String text) => Padding(
  padding: const EdgeInsets.only(top: 4),
  child: Text(
    text,
    style: const TextStyle(
      fontSize: 11.5,
      color: AppColors.subtitle,
      height: 1.4,
    ),
  ),
);

/// 설명용 더 옅은 회색 줄.
Widget _hint(String text) => Padding(
  padding: const EdgeInsets.only(top: 2),
  child: Text(
    text,
    style: const TextStyle(fontSize: 11, color: AppColors.hint, height: 1.4),
  ),
);
