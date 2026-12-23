import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
// the basic PDF values are not exported by the package
// ignore_for_file: implementation_imports
import 'package:pdf/src/pdf/format/dict.dart';
import 'package:pdf/src/pdf/format/num.dart';
import 'package:pdf/src/pdf/format/object_base.dart';
import 'package:pdf/src/pdf/format/string.dart';
import 'package:pointycastle/export.dart';

/// Password protection for a PDF: AES-256, revision 6 (ISO 32000-2, 7.6.4), which current PDF readers open.
/// The `pdf` package can hold an encryption but ships none.
class PdfPassword extends PdfEncryption {
  PdfPassword(super.document, String password) {
    final user = _prep(password);
    // nobody has the owner password: it is random and thrown away
    final owner = _random(32);
    final uv = _random(8), uk = _random(8), ov = _random(8), ok = _random(8);
    final u = _join([_hash(user, uv, const []), uv, uk]);
    final ue = _cbc(_hash(user, uk, const []), Uint8List(16), _key, true);
    final o = _join([_hash(owner, ov, u), ov, ok]);
    final oe = _cbc(_hash(owner, ok, u), Uint8List(16), _key, true);
    const p = -4; // everything is allowed once it is open
    final perms = _join([
      [p & 255, (p >> 8) & 255, (p >> 16) & 255, (p >> 24) & 255, 255, 255, 255, 255, 0x54, 0x61, 0x64, 0x62],
      _random(4),
    ]);
    final ecb = AESEngine()..init(true, KeyParameter(_key));
    final permsOut = Uint8List(16);
    ecb.processBlock(perms, 0, permsOut, 0);
    PdfString s(List<int> b) => PdfString(Uint8List.fromList(b), format: PdfStringFormat.binary, encrypted: false);
    params.values.addAll({
      '/Filter': const PdfName('/Standard'),
      '/V': const PdfNum(5),
      '/R': const PdfNum(6),
      '/Length': const PdfNum(256),
      '/P': const PdfNum(p),
      '/U': s(u),
      '/UE': s(ue),
      '/O': s(o),
      '/OE': s(oe),
      '/Perms': s(permsOut),
      '/CF': PdfDict.values({
        '/StdCF': PdfDict.values({'/CFM': const PdfName('/AESV3'), '/AuthEvent': const PdfName('/DocOpen'), '/Length': const PdfNum(32)}),
      }),
      '/StmF': const PdfName('/StdCF'),
      '/StrF': const PdfName('/StdCF'),
    });
  }

  final Uint8List _key = _random(32);

  @override
  Uint8List encrypt(Uint8List input, PdfObjectBase object) {
    final iv = _random(16), pad = 16 - input.length % 16;
    final padded = Uint8List(input.length + pad)..setAll(0, input);
    padded.fillRange(input.length, padded.length, pad);
    return _join([iv, _cbc(_key, iv, padded, true)]);
  }

  static Uint8List _prep(String p) {
    final b = utf8.encode(p);
    return Uint8List.fromList(b.length > 127 ? b.sublist(0, 127) : b);
  }

  static Uint8List _random(int n) {
    final r = Random.secure();
    return Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
  }

  static Uint8List _join(List<List<int>> parts) {
    final b = BytesBuilder(copy: false);
    for (final x in parts) {
      b.add(x);
    }
    return b.toBytes();
  }

  static Uint8List _cbc(Uint8List key, Uint8List iv, Uint8List data, bool enc) {
    final c = CBCBlockCipher(AESEngine())..init(enc, ParametersWithIV(KeyParameter(key), iv));
    final out = Uint8List(data.length);
    for (var i = 0; i < data.length; i += 16) {
      c.processBlock(data, i, out, i);
    }
    return out;
  }

  /// Algorithm 2.B.
  static Uint8List _hash(Uint8List password, List<int> salt, List<int> u) {
    var k = SHA256Digest().process(_join([password, salt, u]));
    for (var round = 0; ; round++) {
      final one = _join([password, k, u]);
      final k1 = Uint8List(one.length * 64);
      for (var i = 0; i < 64; i++) {
        k1.setAll(i * one.length, one);
      }
      final e = _cbc(Uint8List.sublistView(k, 0, 16), Uint8List.sublistView(k, 16, 32), k1, true);
      final mod = e.take(16).fold(0, (a, b) => a + b) % 3;
      final Digest d = [SHA256Digest.new, SHA384Digest.new, SHA512Digest.new][mod]();
      k = d.process(e);
      if (round >= 63 && e.last <= round - 32) return Uint8List.sublistView(k, 0, 32);
    }
  }
}
