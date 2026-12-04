import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:swing_analysis/api/auth_api.dart';
import 'package:swing_analysis/screens/signup_screen.dart';

const consentKey = Key('signup-coaching-consent');
const success = '{"registered":true,"id-uniqueness":1,"nickname-uniqueness":1}';

Future<void> openSignup(WidgetTester tester, AuthApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('로그인 화면')),
      ),
      GoRoute(
        path: '/signup',
        builder: (_, _) => SignupScreen(authApi: api),
      ),
    ],
  );
  addTearDown(router.dispose);
  addTearDown(api.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
  unawaited(router.push('/signup'));
  await tester.pumpAndSettle();
}

Future<void> fillSignup(WidgetTester tester) async {
  for (final entry in {
    '아이디 입력': 'signup-fixture',
    '닉네임 입력': '합성 테스트',
    '이메일 입력': 'signup-fixture@example.com',
    '비밀번호 입력': 'synthetic-password',
    '비밀번호 재입력': 'synthetic-password',
  }.entries) {
    final field = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.hintText == entry.key,
    );
    await tester.ensureVisible(field);
    await tester.enterText(field, entry.value);
  }
  await tester.ensureVisible(find.byType(CheckboxListTile));
  await tester.pumpAndSettle();
}

Future<void> submit(WidgetTester tester) async {
  final button = find.widgetWithText(ElevatedButton, '회원가입');
  await tester.ensureVisible(button);
  await tester.tap(button);
}

void main() {
  for (final agrees in [false, true]) {
    testWidgets('signup optional consent $agrees is sent and signup succeeds', (
      tester,
    ) async {
      final requests = <Map<String, dynamic>>[];
      final api = AuthApi(
        client: MockClient((request) async {
          expect(request.url.path, '/api/register');
          requests.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(success, 200);
        }),
      );
      await openSignup(tester, api);
      expect(
        tester.widget<CheckboxListTile>(find.byKey(consentKey)).value,
        isFalse,
      );
      expect(find.text('동의하지 않아도 가입과 기본 피드백을 이용할 수 있어요.'), findsOneWidget);
      await fillSignup(tester);
      if (agrees) {
        await tester.tap(find.byKey(consentKey));
        await tester.pumpAndSettle();
      }
      await submit(tester);
      await tester.pumpAndSettle();
      expect(requests, hasLength(1));
      expect(requests.single['llm_coaching_consent'], agrees);
      expect(
        requests.single['llm_coaching_consent_version'],
        agrees ? AuthApi.coachingConsentVersion : isNull,
      );
      expect(requests.single.containsKey('llm_coaching_consented_at'), isFalse);
      expect(find.text('로그인 화면'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'notice explains external processing without preselecting consent',
    (tester) async {
      await openSignup(
        tester,
        AuthApi(
          client: MockClient((_) async => throw StateError('No HTTP expected')),
        ),
      );
      await tester.ensureVisible(
        find.byKey(const Key('signup-coaching-consent-details')),
      );
      await tester.tap(find.text('전송 정보 확인'));
      await tester.pumpAndSettle();
      expect(find.textContaining('OpenAI'), findsOneWidget);
      expect(find.textContaining('원본 영상과 가입 정보'), findsOneWidget);
      expect(find.textContaining('검토가 완료된 경우에만'), findsOneWidget);
      expect(
        tester.widget<CheckboxListTile>(find.byKey(consentKey)).value,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('stale notice error preserves signup and choice', (tester) async {
    final api = AuthApi(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'detail': 'GPT 코칭 동의 안내가 변경되었습니다. 화면을 새로 열고 내용을 확인해주세요.',
          }),
          422,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    await openSignup(tester, api);
    await fillSignup(tester);
    await tester.tap(find.byKey(consentKey));
    await tester.pump();
    await submit(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('GPT 코칭 동의 안내가 변경되었습니다.'), findsOneWidget);
    expect(
      tester.widget<CheckboxListTile>(find.byKey(consentKey)).value,
      isTrue,
    );
    expect(find.widgetWithText(ElevatedButton, '회원가입'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('submission freezes choice and prevents duplicate requests', (
    tester,
  ) async {
    var calls = 0;
    final pending = Completer<http.Response>();
    final api = AuthApi(
      client: MockClient((_) {
        calls++;
        return pending.future;
      }),
    );
    await openSignup(tester, api);
    await fillSignup(tester);
    await submit(tester);
    await tester.pump();
    expect(
      tester.widget<CheckboxListTile>(find.byKey(consentKey)).onChanged,
      isNull,
    );
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, '가입 중...'),
          )
          .onPressed,
      isNull,
    );
    expect(calls, 1);
    pending.complete(http.Response(success, 200));
    await tester.pumpAndSettle();
    expect(find.text('로그인 화면'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
