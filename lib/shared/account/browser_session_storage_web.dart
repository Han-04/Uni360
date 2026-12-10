import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:web/web.dart' as web;

import 'account_controller.dart';

LocalStorage browserSessionStorage(Uri project) =>
    _BrowserSessionStorage('uni360:${project.origin}:auth');

void recordBrowserSessionActivity(LocalStorage storage, DateTime time) {
  if (storage is _BrowserSessionStorage) storage.recordActivity(time);
}

DateTime? browserSessionActivity(LocalStorage storage) =>
    storage is _BrowserSessionStorage ? storage.lastActivity : null;

class _BrowserSessionStorage extends LocalStorage {
  _BrowserSessionStorage(this.key);

  final String key;
  web.Storage? _storage;

  @override
  Future<void> initialize() async {
    try {
      _storage = web.window.sessionStorage;
    } catch (_) {
      // The browser can disable storage for embedded or restricted pages.
    }
  }

  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;

  @override
  Future<String?> accessToken() async {
    final last = lastActivity;
    if (last == null ||
        DateTime.now().difference(last) >= AccountController.idleTimeout) {
      await removePersistedSession();
      return null;
    }
    return _storage?.getItem(key);
  }

  DateTime? get lastActivity {
    final millis = int.tryParse(_storage?.getItem('$key:activity') ?? '');
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  @override
  Future<void> removePersistedSession() async {
    _storage?.removeItem(key);
    _storage?.removeItem('$key:activity');
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    try {
      _storage?.setItem(key, persistSessionString);
      if (_storage?.getItem('$key:activity') == null) {
        recordActivity(DateTime.now());
      }
    } catch (_) {
      // Sign-in can still continue if the browser lacks storage space.
    }
  }

  void recordActivity(DateTime time) {
    try {
      _storage?.setItem(
        '$key:activity',
        time.millisecondsSinceEpoch.toString(),
      );
    } catch (_) {
      // The in-memory idle timer still applies.
    }
  }
}
