import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 세션을 기기에 남기는 저장소. 테스트는 연결하지 않아 메모리만 쓴다.
abstract class SessionStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

/// iOS 키체인 / Android Keystore(암호화)에 저장한다.
/// 웹은 브라우저 저장소를 쓰므로 모바일보다 보호 수준이 낮다.
class SecureSessionStore implements SessionStore {
  SecureSessionStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'auth_session_v1';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> delete() => _storage.delete(key: _key);
}

/// 로그인한 사용자 정보를 보관하는 세션.
///
/// 로그인 성공 시 [signIn] 으로 아이디를 채우고, 로그아웃 시 [clear] 로 비운다.
/// 프로필 화면 등에서 현재 사용자를 참조하거나, 서버 호출 시 아이디를 넘길 때 쓴다.
///
/// 사용자 ID는 표시용이다. 인증은 서버가 발급·검증하는 Bearer 토큰으로만 한다.
/// [store] 가 연결돼 있으면(앱 실행 시 main 에서 연결) 토큰과 만료 시각을 기기에
/// 저장해, 앱을 다시 열어도 토큰이 만료되기 전까지 로그인이 유지된다.
class Session extends ChangeNotifier {
  Session._();
  static final Session instance = Session._();

  /// 영구 저장소. null 이면 메모리에만 보관한다(테스트 기본값).
  SessionStore? store;

  /// 로그인한 사용자의 아이디. 로그인 전/로그아웃 후에는 null.
  String? userId;
  String? _accessToken;
  DateTime? _expiresAt;

  String? get accessToken =>
      _expiresAt != null && DateTime.now().isBefore(_expiresAt!)
      ? _accessToken
      : null;

  Map<String, String> get authorizationHeaders => {
    if (accessToken != null) 'Authorization': 'Bearer $accessToken',
  };

  /// 프로필 사진(갤러리에서 고른 이미지의 바이트). 설정 전에는 null.
  ///
  /// TODO(backend): 서버에 프로필 사진 업로드/조회 API 가 생기면, 이 값을 올리고
  /// 로그인/프로필 조회 시 내려받은 URL 로 바꾼다. 지금은 앱 실행 동안만 유지된다.
  Uint8List? profileImage;

  bool get isLoggedIn => userId != null && accessToken != null;

  void signIn(String userId, {String? accessToken, int expiresIn = 28800}) {
    this.userId = userId;
    _accessToken = accessToken;
    _expiresAt = accessToken == null
        ? null
        : DateTime.now().add(Duration(seconds: expiresIn));
    notifyListeners();
    final token = accessToken;
    final expiresAt = _expiresAt;
    if (token != null && expiresAt != null) {
      _persist(() => store?.write(jsonEncode({
        'user_id': userId,
        'access_token': token,
        'expires_at': expiresAt.toUtc().toIso8601String(),
      })));
    } else {
      _persist(() => store?.delete());
    }
  }

  void clear() {
    userId = null;
    _accessToken = null;
    _expiresAt = null;
    profileImage = null;
    notifyListeners();
    _persist(() => store?.delete());
  }

  /// 저장된 세션을 불러온다. 만료됐거나 손상된 값은 지운다. 실패해도 예외를 던지지 않는다.
  Future<void> restore() async {
    final store = this.store;
    if (store == null) return;
    try {
      // 저장소가 응답하지 않아도 앱 시작을 막지 않는다(그 경우 로그인 화면부터).
      final raw = await store.read().timeout(const Duration(seconds: 3));
      if (raw == null) return;
      final data = jsonDecode(raw);
      final user = data is Map ? data['user_id'] : null;
      final token = data is Map ? data['access_token'] : null;
      final expires = data is Map && data['expires_at'] is String
          ? DateTime.tryParse(data['expires_at'] as String)
          : null;
      if (user is! String || token is! String || expires == null ||
          !DateTime.now().isBefore(expires)) {
        await store.delete();
        return;
      }
      userId = user;
      _accessToken = token;
      _expiresAt = expires.toLocal();
      notifyListeners();
    } catch (error) {
      debugPrint('session restore failed: ${error.runtimeType}');
      try {
        await store.delete();
      } catch (_) {}
    }
  }

  // 저장 실패가 로그인/로그아웃 자체를 막지 않게 한다(메모리 세션은 이미 반영됨).
  void _persist(Future<void>? Function() action) {
    Future<void>.sync(() => action())
        .catchError((Object error) =>
            debugPrint('session persist failed: ${error.runtimeType}'));
  }
}
