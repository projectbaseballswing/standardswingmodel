import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swing_analysis/features/swing_3d/domain/pose.dart';
import 'package:swing_analysis/features/swing_3d/swing_3d_screen.dart';

import 'synthetic_pose_fixture.dart';

void main() {
  testWidgets('embedded 3D follows the external (video) time without controls', (
    tester,
  ) async {
    final clip = SwingClip.fromJson(syntheticRawJson());
    final time = ValueNotifier<double>(0);
    addTearDown(time.dispose);
    late SwingSceneState scene;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 180,
            height: 250,
            child: Swing3dScreen(
              embedded: true,
              loader: () async => clip,
              externalTime: time,
              sceneBuilder: (context, value) {
                scene = value;
                return const ColoredBox(color: Colors.black);
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // 컨트롤·화면 틀 없이 장면만 그린다.
    expect(find.byKey(const Key('swing-3d-play')), findsNothing);
    expect(find.byKey(const Key('swing-3d-timeline')), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    final first = scene.positions;

    // 바깥 시각을 클립 중간으로 옮기면 그 프레임의 자세로 바뀐다.
    time.value = clip.timestamps[clip.frameCount ~/ 2];
    await tester.pump();
    expect(scene.positions, isNot(equals(first)));

    // 클립 길이를 넘어가면 마지막 자세를 유지한다(예외 없음).
    time.value = clip.duration + 5;
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
