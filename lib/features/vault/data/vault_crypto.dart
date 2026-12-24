import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class WrongSecretException implements Exception {
  const WrongSecretException();
  @override
  String toString() => 'That is not right.';
}

class DamagedVaultException implements Exception {
  const DamagedVaultException();
  @override
  String toString() => 'This paper is damaged and cannot be opened.';
}

/// How much work it takes to try one passphrase (Argon2id). Tests use a tiny setting.
class VaultKdf {
  const VaultKdf({this.memoryKiB = 19456, this.iterations = 2, this.isolate = true});
  final int memoryKiB, iterations;

  /// Work off the main thread, so the screen keeps moving.
  final bool isolate;
}

/// The vault's encryption.
///
/// One random 256-bit vault key encrypts every paper and page (AES-256-GCM, a fresh nonce each time, and the paper's id
/// is authenticated so files cannot be swapped). The vault key itself is stored only "wrapped": once under a key made
/// from the passphrase and once under a key made from the recovery code (both Argon2id with their own salt).
class VaultCrypto {
  const VaultCrypto([this.kdf = const VaultKdf()]);
  final VaultKdf kdf;
  static final _gcm = AesGcm.with256bits();
  static const _version = 1;

  static Uint8List random(int n) {
    final r = Random.secure();
    return Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
  }

  Future<T> _run<T>(Future<T> Function() f) => kdf.isolate ? Isolate.run(f) : f();

  /// version | nonce(12) | ciphertext | tag(16)
  static Future<Uint8List> _seal(Uint8List key, List<int> plain, String aad) async {
    final nonce = random(12);
    final box = await _gcm.encrypt(plain, secretKey: SecretKey(key), nonce: nonce, aad: utf8.encode(aad));
    final out = Uint8List(1 + 12 + box.cipherText.length + 16);
    out[0] = _version;
    out.setAll(1, nonce);
    out.setAll(13, box.cipherText);
    out.setAll(13 + box.cipherText.length, box.mac.bytes);
    return out;
  }

  static Future<Uint8List> _open(Uint8List key, Uint8List sealed, String aad) async {
    if (sealed.length < 29 || sealed[0] != _version) throw const DamagedVaultException();
    try {
      final plain = await _gcm.decrypt(
        SecretBox(Uint8List.sublistView(sealed, 13, sealed.length - 16), nonce: Uint8List.sublistView(sealed, 1, 13), mac: Mac(Uint8List.sublistView(sealed, sealed.length - 16))),
        secretKey: SecretKey(key),
        aad: utf8.encode(aad),
      );
      return plain is Uint8List ? plain : Uint8List.fromList(plain);
    } on SecretBoxAuthenticationError {
      throw const DamagedVaultException();
    }
  }

  static const _big = 64 * 1024;

  Future<Uint8List> seal(Uint8List key, Uint8List plain, String aad) =>
      plain.length > _big ? _run(() => _seal(key, plain, aad)) : _seal(key, plain, aad);

  Future<Uint8List> open(Uint8List key, Uint8List sealed, String aad) =>
      sealed.length > _big ? _run(() => _open(key, sealed, aad)) : _open(key, sealed, aad);

  /// Locks [vaultKey] under [secret].
  Future<Map<String, Object>> wrap(Uint8List vaultKey, String secret, String use) {
    final m = kdf.memoryKiB, t = kdf.iterations;
    return _run(() async {
      final salt = random(16);
      final k = await _derive(secret, salt, m, t);
      return {'v': 1, 'kdf': 'argon2id', 'm': m, 't': t, 'salt': base64Encode(salt), 'box': base64Encode(await _seal(k, vaultKey, 'auraaq-vault-$use'))};
    });
  }

  /// Opens a wrap; [WrongSecretException] when [secret] is not the one.
  Future<Uint8List> unwrap(Map<String, dynamic> w, String secret, String use) {
    final m = w['m'] as int, t = w['t'] as int;
    if (w['v'] != 1 || m < 8 || m > 1 << 20 || t < 1 || t > 100) throw const DamagedVaultException();
    final salt = base64Decode(w['salt'] as String), box = base64Decode(w['box'] as String);
    return _run(() async {
      final k = await _derive(secret, salt, m, t);
      try {
        return await _open(k, box, 'auraaq-vault-$use');
      } on DamagedVaultException {
        try {
          return await _open(k, box, 'folio-vault-$use'); // a vault from before the app was renamed
        } on DamagedVaultException {
          throw const WrongSecretException();
        }
      }
    });
  }

  static Future<Uint8List> _derive(String secret, List<int> salt, int m, int t) async {
    final k = await Argon2id(parallelism: 1, memory: m, iterations: t, hashLength: 32).deriveKeyFromPassword(password: secret, nonce: salt);
    return Uint8List.fromList(await k.extractBytes());
  }
}

/// The recovery code: 24 characters without look-alikes (120 random bits), written as six groups of four.
abstract final class RecoveryCode {
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static const length = 24;

  static String create() => [for (final b in VaultCrypto.random(length)) _alphabet[b & 31]].join();

  static List<String> groups(String code) => [for (var i = 0; i < code.length; i += 4) code.substring(i, (i + 4).clamp(0, code.length))];

  /// What was typed, without spaces and dashes, and with look-alikes corrected (O is 0, I and L are 1).
  static String normalise(String typed) =>
      typed.toUpperCase().replaceAll('O', '0').replaceAll(RegExp('[IL]'), '1').replaceAll(RegExp('[^0-9A-Z]'), '');
}

enum PassStrength {
  short('Too short: use at least 10 characters.'),
  weak('Easy to guess. Add another word or two.'),
  good('Good. Four words or more is best.'),
  strong('Strong.');

  const PassStrength(this.label);
  final String label;
  bool get ok => index >= good.index;
}

const _common = ['password', 'qwerty', '123456', '111111', 'abcdef', 'iloveyou', 'pakistan', 'bismillah', 'letmein', 'welcome', 'admin'];

PassStrength strengthOf(String p) {
  final t = p.trim();
  if (t.length < 10) return PassStrength.short;
  final low = t.toLowerCase();
  final kinds = [RegExp('[a-z]'), RegExp('[A-Z]'), RegExp('[0-9]'), RegExp(r'[^A-Za-z0-9\s]')].where((r) => r.hasMatch(t)).length;
  final words = low.split(RegExp(r'[\s\-_]+')).where((w) => w.length > 2).toSet().length;
  final unique = low.split('').toSet().length;
  if (unique < 6 || RegExp(r'^\d+$').hasMatch(t)) return PassStrength.weak;
  if (_common.any((c) => low.contains(c)) && t.length < 18) return PassStrength.weak;
  if (words >= 4 || t.length >= 20 || (t.length >= 14 && kinds >= 3)) return PassStrength.strong;
  if (words >= 3 || t.length >= 14 || kinds >= 3) return PassStrength.good;
  return PassStrength.weak;
}
