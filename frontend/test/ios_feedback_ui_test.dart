import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:swing_analysis/api/original_video_api.dart';
import 'package:swing_analysis/data/session.dart';
import 'package:swing_analysis/models/feedback.dart';
import 'package:swing_analysis/screens/overall_feedback_screen.dart';
import 'package:swing_analysis/widgets/feedback_metrics.dart';

import 'model_v2_feedback_test.dart' show v2, repository, smallView;

const _elbow = PhaseDeviation(
  joint: 'lead_elbow_angle',
  name: '앞팔 팔꿈치 각도',
  direction: 'higher',
  directionText: '기준보다 더 펴져 있어요',
  level: 'caution',
  diff: 22.3,
  zScore: 1.44,
  userValue: 152.1,
  referenceValue: 129.9,
  referenceStd: 15.5,
  unit: 'deg',
  lowerLabel: '더 굽혀져 있어요',
  higherLabel: '더 펴져 있어요',
);

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(
    body: Padding(padding: const EdgeInsets.all(16), child: child),
  ),
);

void main() {
  testWidgets('phase deviation plots reference and my value as points', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const PhaseMetrics(
          phase: AnalysisPhase(
            key: 'transition',
            name: '착지 후 준비',
            available: true,
            reliability: 'high',
            deviations: [_elbow],
          ),
        ),
      ),
    );
    expect(find.text('프로 평균 130°'), findsOneWidget);
    expect(find.text('나 152°'), findsOneWidget);
    expect(find.text('22° 더 펴짐'), findsOneWidget);
    expect(find.text('프로 범위'), findsOneWidget);
    expect(find.text('← 더 굽혀짐'), findsOneWidget);
    expect(find.text('더 펴짐 →'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deviation without values keeps the magnitude bar', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const PhaseMetrics(
          phase: AnalysisPhase(
            key: 'swing',
            name: '스윙',
            available: true,
            reliability: 'high',
            deviations: [
              PhaseDeviation(
                joint: 'hip_turn',
                name: '골반 회전',
                direction: 'lower',
                directionText: '기준보다 덜 열려 있어요',
                level: 'warning',
                zScore: -2.1,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('기준보다 덜 열려 있어요'), findsOneWidget);
    expect(find.textContaining('°'), findsNothing);
  });

  testWidgets('more menu deletes only the original video after confirm', (
    tester,
  ) async {
    Session.instance.signIn('tester', accessToken: 'test-only-token');
    addTearDown(Session.instance.clear);
    smallView(tester);
    final deletes = <Uri>[];
    final videoApi = OriginalVideoApi(
      client: MockClient((request) async {
        deletes.add(request.url);
        return http.Response(
          jsonEncode({'analysis_id': 'menu', 'video_status': 'deleted'}),
          200,
        );
      }),
    );
    addTearDown(videoApi.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OverallFeedbackScreen(
          analysisId: 'menu',
          repository: repository(v2()),
          videoApi: videoApi,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('공유하기'), findsNothing);
    await tester.tap(find.byTooltip('더보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('원본 영상 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(deletes, isEmpty);

    await tester.tap(find.byTooltip('더보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('원본 영상 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(deletes.single.path, '/api/analyses/menu/video');
    expect(find.textContaining('원본 영상을 삭제했습니다'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
