import 'package:flutter/material.dart';

import '../models/feedback.dart';
import '../theme/app_theme.dart';

/// No candidate text is read here. Repository/API approval gates still apply.
class CoachingStatusNote extends StatelessWidget {
  const CoachingStatusNote({super.key, required this.feedback});

  final OverallFeedback feedback;

  @override
  Widget build(BuildContext context) {
    final coaching = feedback.coaching;
    // GPT 코칭이 정상 표시되는 경우엔 '검토 완료' 같은 안내 문구를 따로 띄우지 않는다.
    if (coaching != null && feedback.coachingReview.canDisplay) {
      return const SizedBox.shrink(key: Key('coaching-review-notice'));
    }
    final notice = coaching == null && feedback.coachingReview.canDisplay
        ? '측정 근거가 충분하지 않아 기본 피드백을 제공해요.'
        : feedback.coachingReview.notice;
    // 비교 기준 라벨('기준/이전 스윙과 비교한 코칭')은 노출하지 않는다(검토 상태만 표시).
    return Text(
      notice,
      key: const Key('coaching-review-notice'),
      style: const TextStyle(fontSize: 11.5, color: AppColors.hint),
    );
  }
}
