import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import '../vault/data/vault_crypto.dart';

abstract interface class Authenticator {
  Future<bool> isAvailable();
  Future<bool> authenticate(String reason);
}

/// Windows Hello, Touch ID / Face ID, Android biometrics, with device credential fallback.
class LocalAuthAuthenticator implements Authenticator {
  LocalAuthAuthenticator([LocalAuthentication? a])
    : _a = a ?? LocalAuthentication();
  final LocalAuthentication _a;

  @override
  Future<bool> isAvailable() async {
    try {
      return await _a.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _a.authenticate(localizedReason: reason);
    } catch (_) {
      return false;
    }
  }
}

class LockState {
  const LockState({
    required this.enabled,
    required this.locked,
    this.timeout = const Duration(minutes: 1),
    this.failed = false,
    this.hasPassword = false,
  });
  final bool enabled;
  final bool locked;
  final Duration timeout;
  final bool failed;

  /// The owner chose an app password (otherwise the phone's own check opens the app).
  final bool hasPassword;
  LockState copyWith({bool? enabled, bool? locked, Duration? timeout, bool? failed, bool? hasPassword}) => LockState(
    enabled: enabled ?? this.enabled,
    locked: locked ?? this.locked,
    timeout: timeout ?? this.timeout,
    failed: failed ?? this.failed,
    hasPassword: hasPassword ?? this.hasPassword,
  );
}

/// The app password. Only a salted Argon2id check of it is kept, never the password.
class AppPasswordCheck {
  const AppPasswordCheck([this._crypto = const VaultCrypto()]);
  final VaultCrypto _crypto;
  static const _use = 'app-password';

  Future<String> make(String password) async => jsonEncode(await _crypto.wrap(VaultCrypto.random(32), password, _use));

  Future<bool> matches(String saved, String password) async {
    try {
      await _crypto.unwrap(jsonDecode(saved) as Map<String, dynamic>, password, _use);
      return true;
    } on WrongSecretException {
      return false;
    }
  }
}

const appPasswordMinLength = 4;

/// Locks the UI after [timeout] in the background. Locking never touches data; it only gates the screen (the DB
/// key is held by the OS secure store).
class AppLockController extends Notifier<LockState> {
  AppLockController({
    required this.authenticator,
    DateTime Function()? now,
    this._startEnabled = false,
    this.persistEnabled,
    this._password,
    this.persistPassword,
    this.check = const AppPasswordCheck(),
  }) : _now = now ?? DateTime.now;

  /// Persists the setting (so it survives restarts).
  final Future<void> Function(bool enabled)? persistEnabled;

  /// Persists the check of the app password; null removes it.
  final Future<void> Function(String? check)? persistPassword;

  final Authenticator authenticator;
  final AppPasswordCheck check;
  final DateTime Function() _now;
  final bool _startEnabled;
  String? _password;
  DateTime? _backgroundedAt;
  int _wrong = 0;
  DateTime? _waitUntil;

  static const freeTries = 5;

  @override
  LockState build() => LockState(enabled: _startEnabled, locked: _startEnabled, hasPassword: _password != null);

  /// How long to wait before the next try, after too many wrong passwords.
  Duration get wait {
    final w = _waitUntil?.difference(_now()) ?? Duration.zero;
    return w.isNegative ? Duration.zero : w;
  }

  /// True when [password] is right. After [freeTries] wrong ones, every further one costs a wait.
  Future<bool> isPassword(String password) async {
    final saved = _password;
    if (saved == null || wait > Duration.zero) return false;
    if (await check.matches(saved, password)) {
      _wrong = 0;
      _waitUntil = null;
      return true;
    }
    _wrong++;
    if (_wrong >= freeTries) {
      final s = 30 * (1 << (_wrong - freeTries).clamp(0, 4)); // 30 s, 1, 2, 4, then 8 minutes
      _waitUntil = _now().add(Duration(seconds: s));
    }
    return false;
  }

  Future<bool> unlockWithPassword(String password) async {
    if (!await isPassword(password)) {
      state = state.copyWith(failed: true);
      return false;
    }
    state = state.copyWith(locked: false, failed: false);
    return true;
  }

  /// Sets or changes the password, and turns the lock on. The caller has already checked who is asking.
  Future<void> setPassword(String password) async {
    final made = await check.make(password);
    await persistPassword?.call(made);
    await persistEnabled?.call(true);
    _password = made;
    _wrong = 0;
    _waitUntil = null;
    state = state.copyWith(enabled: true, locked: false, failed: false, hasPassword: true);
  }

  /// Turns the lock off; needs the current password.
  Future<bool> removePassword(String password) async {
    if (!await isPassword(password)) return false;
    await persistEnabled?.call(false);
    await persistPassword?.call(null);
    _password = null;
    state = state.copyWith(enabled: false, locked: false, failed: false, hasPassword: false);
    return true;
  }

  Future<bool> setEnabled(bool enable) async {
    if (enable == state.enabled) return true;
    // Require a successful check before turning ON, so users can't lock themselves out
    // with a method that doesn't work on this device; and before turning OFF, so a borrowed
    // unlocked phone can't disable it.
    if (!await authenticator.isAvailable()) return false;
    if (!await authenticator.authenticate(enable ? 'Confirm to turn on app lock' : 'Confirm to turn off app lock')) {
      return false;
    }
    await persistEnabled?.call(enable);
    state = state.copyWith(enabled: enable, locked: false);
    return true;
  }

  void setTimeout(Duration d) => state = state.copyWith(timeout: d);

  void onBackgrounded() => _backgroundedAt = _now();

  void onResumed() {
    final at = _backgroundedAt;
    _backgroundedAt = null;
    if (state.enabled && at != null && _now().difference(at) >= state.timeout) {
      state = state.copyWith(locked: true, failed: false);
    }
  }

  /// Opens with the phone's own check: fingerprint, face or the phone's PIN.
  Future<bool> unlock() async {
    final ok = await authenticator.authenticate('Unlock Auraaq');
    state = state.copyWith(locked: !ok, failed: !ok && !state.hasPassword);
    return ok;
  }
}
