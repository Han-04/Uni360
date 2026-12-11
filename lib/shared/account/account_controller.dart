import 'dart:async';

import 'package:flutter/foundation.dart';

import 'account.dart';
import 'account_repository.dart';

class AccountController extends ChangeNotifier {
  AccountController(
    this._repository, {
    this.administratorsUsePortal = false,
    Account? initialAccount,
    DateTime? initialActivity,
    this.onActivity,
  }) : _account = initialAccount,
       lastActivity = initialActivity ?? DateTime.now() {
    _subscription = _repository.signedOut.listen((_) {
      if (_account == null || _disposed) return;
      _account = null;
      _clearPhoto();
      _patrolRecording = false;
      sessionMessage = 'Your session ended. Sign in again.';
      notifyListeners();
    });
  }

  final AccountRepository _repository;
  final bool administratorsUsePortal;
  final ValueChanged<DateTime>? onActivity;
  static const idleTimeout = Duration(minutes: 15);
  late final StreamSubscription<void> _subscription;
  Account? _account;
  Uint8List? _photo;
  Future<Uint8List?>? _photoRequest;
  bool _disposed = false;
  bool _busy = false;
  bool _patrolRecording = false;
  DateTime lastActivity;
  String? sessionMessage;

  Account? get account => _account;
  bool get busy => _busy;

  Future<void> signIn(
    String email,
    String password, {
    bool administratorOnly = false,
  }) async {
    if (_busy || _account != null) return;
    _busy = true;
    sessionMessage = null;
    notifyListeners();
    try {
      final signedIn = await _repository.signIn(
        email.trim().toLowerCase(),
        password,
      );
      if (_disposed) {
        await _repository.signOut();
        return;
      }
      final rejection = switch ((
        administratorOnly,
        signedIn.role.isAdministrator,
      )) {
        (true, false) => 'Use an Administrator or Super Administrator account.',
        (false, true) when administratorsUsePortal =>
          'Use Admin login on the Uni360 website.',
        _ => null,
      };
      if (rejection != null) {
        try {
          await _repository.signOut();
        } on Exception {
          // The repository clears its local session before remote sign-out.
        }
        throw AccountException(rejection);
      }
      _account = signedIn;
      _recordActivity();
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> signOut({bool expired = false, String? message}) async {
    if (_account == null) return;
    _account = null;
    _clearPhoto();
    _patrolRecording = false;
    _busy = true;
    sessionMessage = message ?? (expired ? 'Your session expired. Sign in again.' : null);
    notifyListeners();
    try {
      await _repository.signOut();
    } on Exception {
      sessionMessage ??=
          'Signed out on this device. Server sign-out could not be confirmed.';
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void touch() {
    checkSession();
    if (_account != null) _recordActivity();
  }

  void _recordActivity() {
    lastActivity = DateTime.now();
    onActivity?.call(lastActivity);
  }

  void checkSession() {
    if (_account != null &&
        !_patrolRecording &&
        DateTime.now().difference(lastActivity) >= idleTimeout) {
      unawaited(signOut(expired: true));
    }
  }

  void setPatrolRecording(String workerId, bool recording) {
    if (_account?.id != workerId || _account?.role != AccountRole.worker) {
      return;
    }
    _patrolRecording = recording;
    _recordActivity();
  }

  Future<void> updateProfile(
    String name,
    String phone, {
    Uint8List? photo,
  }) async {
    touch();
    final current = _account;
    if (current == null) throw const AccountException('Sign in again.');
    final updated = await _repository.updateContact(
      current,
      name.trim(),
      phone.trim(),
      photo: photo,
    );
    if (!_disposed && identical(_account, current)) {
      if (photo != null || updated.photoPath != current.photoPath) {
        _clearPhoto();
        if (updated.photoPath != null) _photo = photo;
      }
      _account = updated;
      notifyListeners();
    }
  }

  void _clearPhoto() {
    _photoRequest = null;
    _photo = null;
  }

  Future<Uint8List?> profilePhoto(Account profile) {
    if (_account?.id != profile.id ||
        profile.photoPath == null ||
        _account?.photoPath != profile.photoPath) {
      return SynchronousFuture(null);
    }
    if (_photo != null) return SynchronousFuture(_photo);
    if (_photoRequest case final pending?) return pending;
    final request = _repository.loadProfilePhoto(profile);
    _photoRequest = request;
    return request.then(
      (bytes) {
        if (identical(request, _photoRequest)) {
          _photo = bytes;
          _photoRequest = null;
        }
        return bytes;
      },
      onError: (Object error, StackTrace stack) {
        if (identical(request, _photoRequest)) _photoRequest = null;
        Error.throwWithStackTrace(error, stack);
      },
    );
  }

  Future<void> changePassword(String current, String next) async {
    touch();
    if (_account == null) throw const AccountException('Sign in again.');
    await _repository.changePassword(current, next);
  }

  @override
  void dispose() {
    _disposed = true;
    _clearPhoto();
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
