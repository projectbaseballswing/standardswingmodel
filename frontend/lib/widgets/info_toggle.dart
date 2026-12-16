import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 카드 제목 오른쪽 끝의 ⓘ 도움말 버튼.
///
/// 누르면 아이콘 바로 아래(공간이 없으면 위)에 작은 말풍선이 뜬다.
/// 버튼은 없고, 말풍선 바깥 아무 곳이나 누르면 사라진다.
class InfoButton extends StatelessWidget {
  const InfoButton({super.key, required this.text, this.label = '설명 보기'});

  final String text;

  /// 스크린리더용 이름.
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showInfoPopover(context, text),
        child: const Padding(
          padding: EdgeInsets.fromLTRB(8, 4, 0, 4),
          child: Icon(
            CupertinoIcons.info_circle,
            size: 19,
            color: AppColors.hint,
          ),
        ),
      ),
    );
  }
}

/// [anchorContext] 위젯 근처에 설명 말풍선을 띄운다. 바깥을 누르면 닫힌다.
Future<void> showInfoPopover(BuildContext anchorContext, String text) {
  final box = anchorContext.findRenderObject() as RenderBox?;
  final overlay =
      Navigator.of(anchorContext).overlay?.context.findRenderObject()
          as RenderBox?;
  if (box == null || overlay == null) return Future.value();
  final anchor = Rect.fromPoints(
    box.localToGlobal(Offset.zero, ancestor: overlay),
    box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
  );
  return showGeneralDialog<void>(
    context: anchorContext,
    barrierDismissible: true,
    barrierLabel: '닫기',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (context, _, _) => _Popover(anchor: anchor, text: text),
    transitionBuilder: (context, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: child,
    ),
  );
}

class _Popover extends StatelessWidget {
  const _Popover({required this.anchor, required this.text});

  final Rect anchor;
  final String text;

  static const double _margin = 16;
  static const double _maxWidth = 300;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final width = (screen.width - _margin * 2).clamp(0.0, _maxWidth);
    // 아이콘 오른쪽 끝에 맞춰 붙이되 화면 밖으로 나가지 않게.
    final left = (anchor.right - width).clamp(
      _margin,
      screen.width - width - _margin,
    );
    // 아래 공간이 부족하면 위로 띄운다.
    final below = screen.height - anchor.bottom > 220;
    return Stack(
      children: [
        Positioned(
          left: left,
          width: width,
          top: below ? anchor.bottom + 6 : null,
          bottom: below ? null : screen.height - anchor.top + 6,
          child: Container(
            key: const Key('info-popover'),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x29000000),
                  blurRadius: 18,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: AppColors.subtitle,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 제목 + 오른쪽 끝 ⓘ 버튼. 설명은 ⓘ 를 눌렀을 때 말풍선으로 보인다.
class InfoHeader extends StatelessWidget {
  const InfoHeader({
    super.key,
    required this.title,
    required this.explanation,
    this.buttonKey,
    this.style = const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
  });

  final String title;
  final String explanation;
  final Key? buttonKey;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(title, style: style)),
        if (explanation.isNotEmpty)
          InfoButton(key: buttonKey, text: explanation, label: '$title 설명'),
      ],
    );
  }
}
