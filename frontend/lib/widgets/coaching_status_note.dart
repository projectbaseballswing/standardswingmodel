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
    final notice = coaching == null && feedback.coachingReview.canDisplay
        ? '측정 근거가 충분하지 않아 기본 피드백을 제공해요.'
        : feedback.coachingReview.notice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          notice,
          key: const Key('coaching-review-notice'),
          style: const TextStyle(fontSize: 11.5, color: AppColors.hint),
        ),
        if (coaching != null)
          Text(
            coaching.basisLabel,
            key: const Key('coaching-comparison-basis'),
            style: const TextStyle(fontSize: 11.5, color: AppColors.hint),
          ),
      ],
    );
  }
}
