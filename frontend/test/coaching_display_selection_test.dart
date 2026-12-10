import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swing_analysis/data/session.dart';
import 'package:swing_analysis/screens/joint_analysis_screen.dart';
import 'package:swing_analysis/screens/phase_feedback_screen.dart';
import 'package:swing_analysis/widgets/coaching_status_note.dart';

import 'feedback_repository_test.dart'
    show approvedReviewFixture, repositoryFor, response;
import 'model_v2_feedback_test.dart' show v2, smallView;

Map<String, dynamic> candidate(String marker) => {
  'overall_summary': '$marker 종합 테스트 문구',
  'overall_coach': '$marker 행동 테스트 문구',
  'parts': [
    {
      'key': 'lead_arm',
      'summary': '$marker 부위 테스트 문구',
      'keep_points': <String>[],
      'improve_points': <String>[],
    },
  ],
  'joints': [
    {'key': 'lead_elbow_angle', 'comment': '$marker 관절 테스트 문구'},
  ],
  'phases': [
    {
      'key': 'swing',
      'card_line': '$marker 구간 테스트 문구',
      'comment': '$marker 구간 확인',
      'tip': '$marker 일반 연습 제안',
    },
  ],
};

void main() {
  setUp(() => Session.instance.userId = 'synthetic-user');
  tearDown(() => Session.instance.clear());

  for (final state in ['missing', 'review_required', 'blocked', 'malformed']) {
    test('approved reference survives $state comparison coaching', () async {
      final body = v2();
      final reportBefore = jsonEncode(body);
      body['result']['coaching_review'] = approvedReviewFixture;
      body['result']['coaching'] = candidate('REFERENCE');
      final comparison = {
        'has_previous': true,
        'comparable': true,
        'overall_previous_score': 70.0,
        'parts': [
          {'key': 'lead_arm', 'previous_score': 70.0},
        ],
        'coaching': state == 'malformed' ? {'parts': []} : candidate('HIDDEN'),
        'coaching_review': state == 'malformed'
            ? approvedReviewFixture
            : {'status': state, 'source': 'rules', 'display_allowed': false},
      };
      final repo = repositoryFor(
        (request) async => response(
          request.url.path.endsWith('/comparison') ? comparison : body,
        ),
      );
      final f = await repo.fetchFeedback('synthetic');
      expect(f.coaching?.overallCoach, 'REFERENCE 행동 테스트 문구');
      expect(f.coaching?.isComparison, isFalse);
      expect(f.coaching?.basisLabel, '기준 스윙과 비교한 코칭');
      expect(f.previousTotalScore, 70);
      expect(f.coachingReview.canDisplay, isTrue);
      // 직전 스윙이 있으면 부위 요약은 규칙 기반 '이전 대비' 문장(라벨 숨김)이다.
      // 승인되지 않은 비교 코칭 텍스트(HIDDEN)는 요약에 절대 노출되지 않는다.
      final leadArm = repo
          .buildPartAnalyses(f)
          .firstWhere((p) => p.key == 'lead_arm');
      expect(leadArm.summaryFromGpt, isFalse);
      expect(leadArm.summary, isNot(contains('HIDDEN')));
      expect(f.summary, isNot(contains('HIDDEN')));
      body['result'].remove('coaching_review');
      body['result'].remove('coaching');
      // Existing reports may contain null coaching keys; compare measured fields.
      final before = jsonDecode(reportBefore)['result'];
      for (final key in ['overall', 'joints', 'phases', 'speed']) {
        expect(body['result'][key], before[key]);
      }
    });
  }

  test('approved comparison has explicit precedence and basis', () async {
    final body = v2();
    body['result']['coaching_review'] = approvedReviewFixture;
    body['result']['coaching'] = candidate('REFERENCE');
    final repo = repositoryFor(
      (request) async => response(
        request.url.path.endsWith('/comparison')
            ? {
                'has_previous': true,
                'comparable': true,
                'coaching_review': approvedReviewFixture,
                'coaching': candidate('COMPARISON'),
              }
            : body,
      ),
    );
    final f = await repo.fetchFeedback('synthetic');
    expect(f.coaching?.overallCoach, 'COMPARISON 행동 테스트 문구');
    expect(f.coaching?.basisLabel, '이전 스윙과 비교한 코칭');
  });

  for (final state in ['review_required', 'blocked', 'generation_failed']) {
    testWidgets('all detail screens explain $state without candidate text', (
      tester,
    ) async {
      final body = v2();
      body['result']['coaching_review'] = {
        'status': state,
        'source': 'rules',
        'display_allowed': false,
        'reason': state == 'generation_failed' ? 'generation_disabled' : '',
      };
      body['result']['coaching'] = candidate('NEVER DISPLAY');
      final repo = repositoryFor(
        (request) async => response(
          request.url.path.endsWith('/comparison')
              ? {'has_previous': false}
              : body,
        ),
      );
      final f = await repo.fetchFeedback('synthetic');
      expect(f.coaching, isNull);
      expect(
        f.items.expand((p) => p.features).every((j) => j.comment.isEmpty),
        isTrue,
      );
      expect(f.phases.every((p) => p.coachTip.isEmpty), isTrue);
      smallView(tester);
      for (final screen in [
        JointAnalysisScreen(feedback: f, videoBuilder: (_) => const SizedBox()),
        PhaseFeedbackScreen(feedback: f, videoBuilder: () => const SizedBox()),
      ]) {
        await tester.pumpWidget(MaterialApp(home: screen));
        await tester.pumpAndSettle();
        expect(find.text(f.coachingReview.notice), findsOneWidget);
        expect(find.textContaining('NEVER DISPLAY'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('approved metadata alone does not label withheld text as GPT', (
    tester,
  ) async {
    final body = v2();
    body['result']['overall']['reliability'] = 'low';
    body['result']['coaching_review'] = approvedReviewFixture;
    body['result']['coaching'] = candidate('WITHHELD');
    final repo = repositoryFor(
      (request) async => response(
        request.url.path.endsWith('/comparison')
            ? {'has_previous': false}
            : body,
      ),
    );
    final f = await repo.fetchFeedback('synthetic');
    expect(f.coaching, isNull);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CoachingStatusNote(feedback: f)),
      ),
    );
    expect(find.text('측정 근거가 충분하지 않아 기본 피드백을 제공해요.'), findsOneWidget);
    expect(find.byKey(const Key('coaching-comparison-basis')), findsNothing);
  });
}
