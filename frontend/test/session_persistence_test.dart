import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:swing_analysis/data/session.dart';

class MemoryStore implements SessionStore {
  String? value;
  bool failRead = false;

  @override
  Future<String?> read() async {
    if (failRead) throw StateError('unavailable');
    return value;
  }

  @override
  Future<void> write(String value) async => this.value = value;

  @override
  Future<void> delete() async => value = null;
}

void main() {
  late MemoryStore store;
  final session = Session.instance;

  setUp(() {
    store = MemoryStore();
    session.store = store;
    session.clear();
  });
  tearDown(() {
    session.clear();
    session.store = null;
  });

  test('sign-in persists and a fresh restore logs the user back in', () async {
    session.signIn('u1', accessToken: 'tok', expiresIn: 3600);
    await Future<void>.delayed(Duration.zero);
    expect(store.value, isNotNull);

    final saved = store.value;
    session.store = null;
    session.clear();
    expect(session.isLoggedIn, isFalse);

    store.value = saved;
    session.store = store;
    await session.restore();
    expect(session.isLoggedIn, isTrue);
    expect(session.userId, 'u1');
    expect(session.authorizationHeaders['Authorization'], 'Bearer tok');
  });

  test('logout deletes the stored session', () async {
    session.signIn('u1', accessToken: 'tok');
    await Future<void>.delayed(Duration.zero);
    session.clear();
    await Future<void>.delayed(Duration.zero);
    expect(store.value, isNull);
  });

  test('expired stored session is discarded', () async {
    store.value = jsonEncode({
      'user_id': 'u1',
      'access_token': 'tok',
      'expires_at': DateTime.now().subtract(const Duration(minutes: 1)).toUtc().toIso8601String(),
    });
    await session.restore();
    expect(session.isLoggedIn, isFalse);
    expect(store.value, isNull);
  });

  test('corrupt or unreadable storage never throws and stays logged out', () async {
    store.value = 'not json';
    await session.restore();
    expect(session.isLoggedIn, isFalse);
    expect(store.value, isNull);

    store.failRead = true;
    await session.restore();
    expect(session.isLoggedIn, isFalse);
  });
}
