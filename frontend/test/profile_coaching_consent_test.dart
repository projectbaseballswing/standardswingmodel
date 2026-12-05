import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:swing_analysis/api/auth_api.dart';
import 'package:swing_analysis/data/session.dart';
import 'package:swing_analysis/screens/profile_screen.dart';
import 'package:swing_analysis/widgets/coaching_consent_card.dart';

Map<String, dynamic> consentState(
  bool granted, {
  String? state,
  String? current,
  String? version,
}) => {
  'consent': granted,
  'state': state ?? (granted ? 'granted' : 'not_granted'),
  'consented_at': granted || version != null ? '2026-12-03T09:10:11Z' : null,
  'consent_version':
      version ?? (granted ? AuthApi.coachingConsentVersion : null),
  'current_version': current ?? AuthApi.coachingConsentVersion,
};
http.Response response(Map<String, dynamic> data, [int status = 200]) =>
    http.Response(
      jsonEncode(data),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Future<void> open(
  WidgetTester tester,
  AuthApi api, {
  bool profile = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(api.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: profile
          ? ProfileScreen(authApi: api)
          : Scaffold(
              body: SingleChildScrollView(child: CoachingConsentCard(api: api)),
            ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> agree(WidgetTester tester) async {
  final start = find.byKey(const Key('profile-consent-agree'));
  await tester.ensureVisible(start);
  await tester.tap(start);
  await tester.pumpAndSettle();
  final confirm = find.byKey(const Key('profile-consent-confirm-submit'));
  expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
  final checkbox = find.byKey(const Key('profile-consent-confirm-check'));
  expect(tester.widget<CheckboxListTile>(checkbox).value, isFalse);
  await tester.ensureVisible(checkbox);
  await tester.tap(checkbox);
  await tester.pumpAndSettle();
  await tester.tap(confirm);
  await tester.pumpAndSettle();
}

void main() {
  setUp(
    () => Session.instance.signIn('local-test', accessToken: 'synthetic-token'),
  );
  tearDown(Session.instance.clear);

  testWidgets(
    'existing member can agree, withdraw, and agree again in profile',
    (tester) async {
      var value = consentState(false);
      final writes = <Map<String, dynamic>>[];
      final api = AuthApi(
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer synthetic-token');
          if (request.url.path == '/api/me') {
            return response({
              'id': 'local-test',
              'email': 'synthetic@example.com',
            });
          }
          expect(request.url.path, '/api/me/coaching-consent');
          expect(request.url.query, isEmpty);
          if (request.method == 'PUT') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            writes.add(body);
            value = consentState(
              body['consent'] == true,
              version: AuthApi.coachingConsentVersion,
            );
          }
          return response(value);
        }),
      );
      await open(tester, api, profile: true);
      expect(find.textContaining('동의하지 않음'), findsOneWidget);
      await agree(tester);
      expect(find.text('동의함'), findsOneWidget);
      expect(writes.single, {
        'consent': true,
        'notice_version': AuthApi.coachingConsentVersion,
      });
      final withdraw = find.byKey(const Key('profile-consent-withdraw'));
      await tester.ensureVisible(withdraw);
      await tester.tap(withdraw);
      await tester.pumpAndSettle();
      expect(find.textContaining('이미 전송된 요청은 취소할 수 없어요.'), findsOneWidget);
      expect(find.textContaining('기존 코칭과 분석 기록은 삭제하지 않으며'), findsOneWidget);
      await tester.tap(find.text('철회하기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('동의하지 않음'), findsOneWidget);
      expect(find.textContaining('마지막 동의:'), findsOneWidget);
      expect(writes.last, {'consent': false});
      await agree(tester);
      expect(find.text('동의함'), findsOneWidget);
      expect(writes, hasLength(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'signup consent is shown without resending or changing its date',
    (tester) async {
      final api = AuthApi(
        client: MockClient((request) async {
          expect(request.method, 'GET');
          return response(consentState(true));
        }),
      );
      await open(tester, api);
      expect(find.text('동의함'), findsOneWidget);
      expect(
        find.textContaining('안내문 버전: ${AuthApi.coachingConsentVersion}'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('profile-consent-agree')), findsNothing);
      await tester.tap(find.text('전송 정보와 이용 조건 확인'));
      await tester.pumpAndSettle();
      expect(find.textContaining('OpenAI'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cancel leaves consent unchanged and sends no PUT', (
    tester,
  ) async {
    var puts = 0;
    final api = AuthApi(
      client: MockClient((request) async {
        if (request.method == 'PUT') puts++;
        return response(consentState(true));
      }),
    );
    await open(tester, api);
    await tester.tap(find.byKey(const Key('profile-consent-withdraw')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(find.text('동의함'), findsOneWidget);
    expect(puts, 0);
  });

  testWidgets(
    'unknown notice version prevents agreement but permits withdrawal',
    (tester) async {
      final writes = <Map<String, dynamic>>[];
      final api = AuthApi(
        client: MockClient((request) async {
          if (request.method == 'PUT') {
            writes.add(jsonDecode(request.body) as Map<String, dynamic>);
            return response(
              consentState(false, current: 'new-notice', version: 'old-notice'),
            );
          }
          return response(
            consentState(
              false,
              state: 'renewal_required',
              current: 'new-notice',
              version: 'old-notice',
            ),
          );
        }),
      );
      await open(tester, api);
      expect(find.textContaining('새 안내문 확인 필요'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('profile-consent-agree')),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const Key('profile-consent-withdraw')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('철회하기'));
      await tester.pumpAndSettle();
      expect(writes, [
        {'consent': false},
      ]);
    },
  );

  testWidgets('old consent can renew against the supported current notice', (
    tester,
  ) async {
    var calls = 0;
    final api = AuthApi(
      client: MockClient((request) async {
        if (request.method == 'PUT') {
          calls++;
          return response(consentState(true));
        }
        return response(
          consentState(false, state: 'renewal_required', version: 'old-notice'),
        );
      }),
    );
    await open(tester, api);
    expect(find.text('다시 동의하기'), findsOneWidget);
    await agree(tester);
    expect(find.text('동의함'), findsOneWidget);
    expect(calls, 1);
  });

  testWidgets('failed update hides stale state and requires fresh lookup', (
    tester,
  ) async {
    var reads = 0;
    final api = AuthApi(
      client: MockClient((request) async {
        if (request.method == 'PUT') {
          return response({'detail': '동의 저장 실패'}, 503);
        }
        reads++;
        return response(consentState(false));
      }),
    );
    await open(tester, api);
    await agree(tester);
    expect(find.text('동의 저장 실패'), findsOneWidget);
    expect(find.byKey(const Key('profile-consent-agree')), findsNothing);
    await tester.tap(find.text('동의 상태 다시 조회'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.textContaining('동의하지 않음'), findsOneWidget);
  });

  testWidgets('pending write freezes controls without optimistic approval', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    var writes = 0;
    final api = AuthApi(
      client: MockClient((request) async {
        if (request.method == 'PUT') {
          writes++;
          return pending.future;
        }
        return response(consentState(true));
      }),
    );
    await open(tester, api);
    await tester.tap(find.byKey(const Key('profile-consent-withdraw')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('철회하기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const Key('profile-consent-withdraw')),
          )
          .onPressed,
      isNull,
    );
    expect(find.text('동의함'), findsOneWidget);
    expect(writes, 1);
    pending.complete(
      response(consentState(false, version: AuthApi.coachingConsentVersion)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('동의하지 않음'), findsOneWidget);
  });

  testWidgets('unauthenticated profile consent never requests account state', (
    tester,
  ) async {
    Session.instance.clear();
    final api = AuthApi(
      client: MockClient((_) async => throw StateError('Unexpected request')),
    );
    await open(tester, api);
    expect(find.text('동의 상태를 확인하려면 로그인해주세요.'), findsOneWidget);
    expect(find.byKey(const Key('profile-consent-agree')), findsNothing);
  });

  test('malformed server state cannot appear as granted', () {
    for (final body in <Map<String, dynamic>>[
      {},
      {...consentState(true), 'consent': 'true'},
      {...consentState(true), 'consented_at': 'bad'},
      {...consentState(true), 'consent_version': 'old'},
      {...consentState(true), 'state': 'not_granted'},
    ]) {
      expect(
        () => CoachingConsent.fromJson(body),
        throwsA(isA<ApiException>()),
      );
    }
  });
}
