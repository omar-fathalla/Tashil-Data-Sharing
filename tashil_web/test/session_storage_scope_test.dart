// TDS-31: the login session is tab-scoped unless the user chose "Remember me".
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/storage/session_storage.dart';
import 'package:tashil_web/core/storage/session_storage_stub.dart';

const _key = 'tashil_session_state_v1';

SavedSessionState _state(String token) => SavedSessionState(
      activeTenant: 'adeco',
      authToken: token,
      showSuperAdmin: false,
      isLoginMode: false,
    );

void main() {
  setUp(() {
    SessionStorage.clearSession();
    platformStorageRemove(_key);
    platformTabStorageRemove(_key);
  });

  test('default: session goes to tab storage only', () {
    SessionStorage.setRememberSession(false);
    SessionStorage.saveSession(_state('tok-tab'));
    expect(platformTabStorageGet(_key), contains('tok-tab'));
    expect(platformStorageGet(_key), isNull);
    expect(SessionStorage.loadSession()?.authToken, 'tok-tab');
    expect(SessionStorage.rememberSession, isFalse);
  });

  test('remember me: session goes to persistent storage only', () {
    SessionStorage.setRememberSession(true);
    SessionStorage.saveSession(_state('tok-remember'));
    expect(platformStorageGet(_key), contains('tok-remember'));
    expect(platformTabStorageGet(_key), isNull);
    expect(SessionStorage.loadSession()?.authToken, 'tok-remember');
  });

  test('switching mode moves the existing session and leaves no copy behind', () {
    SessionStorage.setRememberSession(true);
    SessionStorage.saveSession(_state('tok-1'));
    SessionStorage.setRememberSession(false);
    expect(platformStorageGet(_key), isNull);
    expect(platformTabStorageGet(_key), contains('tok-1'));
    SessionStorage.setRememberSession(true);
    expect(platformTabStorageGet(_key), isNull);
    expect(platformStorageGet(_key), contains('tok-1'));
  });

  test('a session saved by an older build (localStorage) still loads and stays there', () {
    platformStorageSet(_key, '{"active_tenant":"adeco","auth_token":"tok-old"}');
    expect(SessionStorage.loadSession()?.authToken, 'tok-old');
    expect(SessionStorage.rememberSession, isTrue);
    SessionStorage.saveSession(_state('tok-old'));
    expect(platformStorageGet(_key), contains('tok-old'));
    expect(platformTabStorageGet(_key), isNull);
  });

  test('logout clears both stores and resets to tab scope', () {
    SessionStorage.setRememberSession(true);
    SessionStorage.saveSession(_state('tok-x'));
    platformTabStorageSet(_key, '{"auth_token":"stray"}');
    SessionStorage.clearSession();
    expect(platformStorageGet(_key), isNull);
    expect(platformTabStorageGet(_key), isNull);
    expect(SessionStorage.loadSession(), isNull);
    expect(SessionStorage.rememberSession, isFalse);
  });
}
