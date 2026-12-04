import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';
import '../data/session.dart';

/// 서버 호출 중 발생한 오류. UI 에서 message 를 그대로 보여주면 된다.
class ApiException implements Exception {
  ApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 로그인 성공 시 서버가 돌려주는 정보.
class LoginResult {
  const LoginResult({
    required this.userId,
    required this.accessToken,
    required this.expiresIn,
  });
  final String userId;
  final String accessToken;
  final int expiresIn;
}

/// 내 정보 조회 결과. (POST /api/me)
class MyInfo {
  const MyInfo({required this.id, required this.email, this.nickname});
  final String id;
  final String email;

  /// TODO(backend): /api/me 응답에 nickname 이 추가되면 채워진다. 지금은 null.
  final String? nickname;
}

/// 회원가입 결과. registered 가 false 면 어느 항목이 중복인지 알 수 있다.
class RegisterResult {
  const RegisterResult({
    required this.registered,
    required this.idAvailable,
    required this.nicknameAvailable,
  });

  final bool registered;
  final bool idAvailable; // false = 아이디 중복
  final bool nicknameAvailable; // false = 닉네임 중복
}

/// Server-owned consent metadata. This is not GPT generation/approval status.
class CoachingConsent {
  const CoachingConsent({
    required this.consent,
    required this.state,
    required this.currentVersion,
    this.consentedAt,
    this.consentVersion,
  });

  factory CoachingConsent.fromJson(Map<String, dynamic> json) {
    final consent = json['consent'];
    final state = json['state'];
    final current = json['current_version'];
    final version = json['consent_version'];
    final rawTime = json['consented_at'];
    final time = rawTime is String ? DateTime.tryParse(rawTime) : null;
    if (consent is! bool ||
        !const {'granted', 'not_granted', 'renewal_required'}.contains(state) ||
        current is! String ||
        current.isEmpty ||
        (version != null && version is! String) ||
        (rawTime != null && time == null) ||
        (consent != (state == 'granted')) ||
        (consent && (time == null || version != current))) {
      throw ApiException('동의 상태 응답을 확인할 수 없습니다. 다시 조회해주세요.');
    }
    return CoachingConsent(
      consent: consent,
      state: state as String,
      currentVersion: current,
      consentVersion: version as String?,
      consentedAt: time,
    );
  }

  final bool consent;
  final String state, currentVersion;
  final String? consentVersion;
  final DateTime? consentedAt;
  bool get canWithdraw => state == 'granted' || state == 'renewal_required';
  bool get noticeMatches => currentVersion == AuthApi.coachingConsentVersion;
}

/// 회원/로그인 관련 API 모음.
class AuthApi {
  AuthApi({http.Client? client}) : _client = client ?? http.Client();

  /// Must match the notice accepted by /api/register. A stale notice is rejected.
  static const coachingConsentVersion = '2026-12-03-v1';

  final http.Client _client;

  Uri _uri(String path, [Map<String, dynamic>? query]) => Uri.parse(
    '${ApiConfig.baseUrl}$path',
  ).replace(queryParameters: query?.map((k, v) => MapEntry(k, '$v')));

  /// 이메일 중복확인. true = 사용 가능, false = 중복.
  ///
  /// [GET] /api/check-email?email=...  → {"email-uniqueness": 1|0}
  Future<bool> checkEmail(String email) async {
    final res = await _get(_uri('/api/check-email', {'email': email}));
    final body = _decode(res);
    return body['email-uniqueness'] == 1;
  }

  /// 회원가입.
  ///
  /// [POST] /api/register  {id, password, e-mail, nickname}
  ///   → {id-uniqueness, nickname-uniqueness, registered}
  Future<RegisterResult> register({
    required String id,
    required String password,
    required String email,
    required String nickname,
    bool llmCoachingConsent = false,
  }) async {
    final res = await _post('/api/register', {
      'id': id,
      'password': password,
      'email': email,
      'nickname': nickname,
      'llm_coaching_consent': llmCoachingConsent,
      if (llmCoachingConsent)
        'llm_coaching_consent_version': coachingConsentVersion,
    });
    final body = _decode(res);
    return RegisterResult(
      registered: body['registered'] == true,
      idAvailable: body['id-uniqueness'] == 1,
      nicknameAvailable: body['nickname-uniqueness'] == 1,
    );
  }

  /// 로그인.
  ///
  /// [POST] /api/login  {id, password}  → {success, user}
  /// 실패 시 서버가 401 을 주며, ApiException 으로 변환한다.
  Future<LoginResult> login({
    required String id,
    required String password,
  }) async {
    final res = await _post('/api/login', {'id': id, 'password': password});
    final body = _decode(res);
    if (body['success'] != true ||
        body['user'] is! String ||
        (body['user'] as String).isEmpty ||
        body['access_token'] is! String ||
        (body['access_token'] as String).isEmpty ||
        body['token_type'] != 'bearer' ||
        body['expires_in'] is! int ||
        (body['expires_in'] as int) <= 0) {
      throw ApiException('로그인 인증 응답이 올바르지 않습니다. 서버 버전을 확인해주세요.');
    }
    return LoginResult(
      userId: body['user'],
      accessToken: body['access_token'],
      expiresIn: body['expires_in'],
    );
  }

  Future<void> logout() async {
    if (Session.instance.accessToken == null) return;
    final res = await _post('/api/logout', {}).timeout(
      const Duration(seconds: 10),
      onTimeout: () => throw ApiException('로그아웃 서버에 연결하지 못했습니다.'),
    );
    if (res.statusCode != 204) _decode(res);
  }

  /// 내 정보 조회.
  ///
  /// [POST] /api/me  {user}  → {id, email}
  /// (백엔드가 nickname 을 추가하면 자동으로 함께 받는다.)
  Future<MyInfo> fetchMyInfo(String userId) async {
    final res = await _post('/api/me', {'user': userId});
    final body = _decode(res);
    return MyInfo(
      id: body['id'] as String,
      email: body['email'] as String,
      nickname: body['nickname'] as String?,
    );
  }

  Future<CoachingConsent> fetchCoachingConsent() async =>
      CoachingConsent.fromJson(_decode(await _consentRequest()));

  Future<CoachingConsent> updateCoachingConsent({
    required bool consent,
  }) async => CoachingConsent.fromJson(
    _decode(
      await _consentRequest(
        body: {
          'consent': consent,
          if (consent) 'notice_version': coachingConsentVersion,
        },
      ),
    ),
  );

  Future<http.Response> _consentRequest({Map<String, dynamic>? body}) async {
    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      ...Session.instance.authorizationHeaders,
    };
    try {
      final uri = _uri('/api/me/coaching-consent');
      return await (body == null
              ? _client.get(uri, headers: headers)
              : _client.put(uri, headers: headers, body: jsonEncode(body)))
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      throw ApiException('동의 상태를 확인하지 못했습니다. 네트워크를 확인하고 다시 조회해주세요.');
    }
  }

  Future<http.Response> _get(Uri uri) async {
    try {
      return await _client.get(uri, headers: {'Accept': 'application/json'});
    } catch (_) {
      throw ApiException('서버에 연결할 수 없습니다. 네트워크를 확인해주세요.');
    }
  }

  Future<http.Response> _post(String path, Map<String, dynamic> body) async {
    try {
      return await _client.post(
        _uri(path),
        headers: {
          'Content-Type': 'application/json',
          if (path == '/api/me' || path == '/api/logout')
            ...Session.instance.authorizationHeaders,
        },
        body: jsonEncode(body),
      );
    } catch (_) {
      throw ApiException('서버에 연결할 수 없습니다. 네트워크를 확인해주세요.');
    }
  }

  /// 정상(2xx) 응답이면 JSON 을 반환하고, 아니면 서버 메시지로 예외를 던진다.
  Map<String, dynamic> _decode(http.Response res) {
    Map<String, dynamic> body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      body = {};
    }
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return body;
    }
    // FastAPI 는 오류를 {"detail": "..."} 로 준다.
    final detail = body['detail'];
    throw ApiException(
      detail is String ? detail : '요청을 처리하지 못했습니다. (${res.statusCode})',
    );
  }

  void dispose() => _client.close();
}
