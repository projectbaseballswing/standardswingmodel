import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 카드 제목 옆의 ⓘ 도움말 버튼. 누르면 제목 아래 설명을 펼치거나 접는다.
class InfoToggle extends StatelessWidget {
  const InfoToggle({
    super.key,
    required this.open,
    required this.onTap,
    this.tooltip = '설명 보기',
  });

  final bool open;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Icon(
              open ? CupertinoIcons.info_circle_fill : CupertinoIcons.info_circle,
              size: 18,
              color: open ? AppColors.primary : AppColors.hint,
            ),
          ),
        ),
      ),
    );
  }
}

/// [InfoToggle] 로 펼친 설명 문단(연한 회색 박스).
class InfoText extends StatelessWidget {
  const InfoText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.fieldFill,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          height: 1.45,
          color: AppColors.subtitle,
        ),
      ),
    );
  }
}

/// 제목 + ⓘ 버튼 + (눌렀을 때) 설명. 설명을 기본으로 숨기는 카드 머리글.
class InfoHeader extends StatefulWidget {
  const InfoHeader({
    super.key,
    required this.title,
    required this.explanation,
    this.style = const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
  });

  final String title;
  final String explanation;
  final TextStyle style;

  @override
  State<InfoHeader> createState() => _InfoHeaderState();
}

class _InfoHeaderState extends State<InfoHeader> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(widget.title, style: widget.style),
            InfoToggle(
              tooltip: '${widget.title} 설명',
              open: _open,
              onTap: () => setState(() => _open = !_open),
            ),
          ],
        ),
        if (_open) InfoText(widget.explanation),
      ],
    );
  }
}
