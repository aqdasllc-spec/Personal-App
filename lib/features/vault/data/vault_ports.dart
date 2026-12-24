import 'dart:io';

import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'dart:ui' show ImmutableBuffer, ImageDescriptor;
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart' as ml;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart' as rx;

import '../domain/paper.dart';

/// A file on its way into the vault, in memory.
class Incoming {
  const Incoming(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
  bool get isPdf => bytes.length > 4 && String.fromCharCodes(bytes.take(5)) == '%PDF-';
}

/// Where papers come from. Empty = the person cancelled.
abstract interface class PaperSource {
  bool get canScan;

  /// The phone's document camera: finds the edges, straightens and crops.
  Future<List<Incoming>> scan();
  Future<List<Incoming>> files();
  Future<List<Incoming>> photos();
}

class PhonePaperSource implements PaperSource {
  @override
  bool get canScan => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  /// Reads the files and removes the plain copies the scanner or picker left behind.
  static Future<List<Incoming>> _take(Iterable<String> paths, {required bool ours}) async {
    final out = <Incoming>[];
    for (final path in paths) {
      final f = File(path);
      out.add(Incoming(f.uri.pathSegments.last, await f.readAsBytes()));
      if (ours) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
    return out;
  }

  @override
  Future<List<Incoming>> scan() async {
    final r = await CunningDocumentScanner.scanDocuments(noOfPages: 20);
    try {
      return await _take(r?.images ?? const [], ours: true);
    } finally {
      try {
        await CunningDocumentScanner.cleanCache();
      } catch (_) {}
    }
  }

  Future<List<Incoming>> _pick(FileType type, List<String>? ext) async {
    final picked = await FilePicker.pickFiles(type: type, allowedExtensions: ext);
    // on phones the picker hands over its own copy; on a computer the path is the person's original
    final ours = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
    return _take([for (final f in picked) ?f.path], ours: ours);
  }

  @override
  Future<List<Incoming>> files() => _pick(FileType.custom, const ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic']);
  @override
  Future<List<Incoming>> photos() => _pick(FileType.image, null);
}

/// Reads the words on a page picture or in a PDF. Works on the phone, offline.
abstract interface class PaperReader {
  Future<List<PaperLine>> read(Uint8List file, {required bool isPdf, required int pages, required int firstPage, required Future<Uint8List?> Function(int index) picture});
}

class PhonePaperReader implements PaperReader {
  static const _maxPages = 12;

  @override
  Future<List<PaperLine>> read(Uint8List file, {required bool isPdf, required int pages, required int firstPage, required Future<Uint8List?> Function(int index) picture}) async {
    final out = <PaperLine>[];
    final ocr = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
    for (var i = 0; i < pages && i < _maxPages; i++) {
      var lines = isPdf ? await _pdfText(file, i, firstPage + i) : const <PaperLine>[];
      if (lines.isEmpty && ocr) lines = await _ocr(await picture(i), firstPage + i);
      out.addAll(lines);
    }
    return out;
  }

  Future<List<PaperLine>> _pdfText(Uint8List pdf, int index, int page) async {
    rx.PdfDocument? d;
    try {
      await rx.pdfrxFlutterInitialize();
      d = await rx.PdfDocument.openData(pdf);
      final p = d.pages[index];
      final t = await p.loadStructuredText();
      if (t.fullText.trim().length < 20) return const [];
      final rows = <({StringBuffer s, List<double> b})>[];
      for (final f in t.fragments) {
        if (f.text.trim().isEmpty) continue;
        final r = f.bounds; // PDF counts up from the bottom
        final b = [r.left / p.width, 1 - r.top / p.height, r.right / p.width, 1 - r.bottom / p.height];
        final last = rows.lastOrNull;
        if (last != null && (last.b[1] - b[1]).abs() < .006 && b[0] >= last.b[0]) {
          last.s.write(last.s.toString().endsWith(' ') || f.text.startsWith(' ') ? f.text : ' ${f.text}');
          last.b[2] = b[2] > last.b[2] ? b[2] : last.b[2];
          last.b[3] = b[3] > last.b[3] ? b[3] : last.b[3];
        } else {
          rows.add((s: StringBuffer(f.text), b: b));
        }
      }
      return [for (final r in rows) PaperLine(page, r.s.toString().trim(), [for (final v in r.b) v.clamp(0.0, 1.0)])];
    } catch (_) {
      return const [];
    } finally {
      await d?.dispose();
    }
  }

  Future<List<PaperLine>> _ocr(Uint8List? jpeg, int page) async {
    if (jpeg == null) return const [];
    final rec = ml.TextRecognizer(script: ml.TextRecognitionScript.latin);
    File? tmp;
    try {
      final buf = await ImmutableBuffer.fromUint8List(jpeg);
      final d = await ImageDescriptor.encoded(buf);
      final w = d.width, h = d.height;
      d.dispose();
      // the recogniser only takes a file: a short-lived one in the app's private cache
      tmp = File('${(await getTemporaryDirectory()).path}/v${DateTime.now().microsecondsSinceEpoch}.jpg');
      await tmp.writeAsBytes(jpeg, flush: true);
      final r = await rec.processImage(ml.InputImage.fromFilePath(tmp.path));
      final lines = [
        for (final b in r.blocks)
          for (final l in b.lines)
            if (l.text.trim().isNotEmpty)
              PaperLine(page, l.text.trim(), [
                (l.boundingBox.left / w).clamp(0.0, 1.0),
                (l.boundingBox.top / h).clamp(0.0, 1.0),
                (l.boundingBox.right / w).clamp(0.0, 1.0),
                (l.boundingBox.bottom / h).clamp(0.0, 1.0),
              ]),
      ]..sort((a, b) => (a.box[1] - b.box[1]).abs() < .01 ? a.box[0].compareTo(b.box[0]) : a.box[1].compareTo(b.box[1]));
      return lines;
    } catch (_) {
      return const [];
    } finally {
      await rec.close();
      try {
        if (tmp != null && await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
  }
}

/// Stops screenshots and hides the screen among recent apps.
abstract interface class ScreenGuard {
  bool get supported;
  Future<void> set(bool on);
}

class PhoneScreenGuard implements ScreenGuard {
  static const _ch = MethodChannel('auraaq/secure');
  @override
  bool get supported => defaultTargetPlatform == TargetPlatform.android;
  @override
  Future<void> set(bool on) async {
    if (!supported) return;
    try {
      await _ch.invokeMethod<void>('set', on);
    } catch (_) {}
  }
}
