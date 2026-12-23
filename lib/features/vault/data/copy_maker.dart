import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show TextPainter, TextSpan, TextStyle, TextDirection, FontWeight, Color;
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart' as rx;

import '../domain/paper.dart';
import '../domain/paper_reading.dart';
import 'pdf_password.dart';

/// A page as a JPEG picture.
class PagePicture {
  const PagePicture(this.jpeg, this.width, this.height);
  final Uint8List jpeg;
  final int width, height;
  double get aspect => width / height;
}

/// Something to cover on a page: left, top, right, bottom as fractions.
typedef Cover = ({int page, double l, double t, double r, double b});

/// Draws pages. An interface so tests need no PDF engine.
abstract interface class PageDrawer {
  /// How many pages this PDF has; null when it cannot be opened (damaged, or locked with a password).
  Future<int?> pdfPages(Uint8List pdf);

  /// Page [index] (from 0) of a stored file, with covers blacked out and [words] written across. The covers become part of
  /// the picture: nothing of what is below them is in the result.
  Future<PagePicture?> draw(Uint8List file, {required bool isPdf, required int index, int width = 1500, List<Cover> covers = const [], String words = ''});

  /// A photo made ready to keep: turned upright, not larger than needed, and without the place and camera details that
  /// phones write into photos. Null when it is not a picture.
  Future<PagePicture?> cleanPhoto(Uint8List photo);
}

class RealPageDrawer implements PageDrawer {
  static const _maxSide = 2600;

  @override
  Future<int?> pdfPages(Uint8List pdf) async {
    rx.PdfDocument? d;
    try {
      await rx.pdfrxFlutterInitialize();
      d = await rx.PdfDocument.openData(pdf);
      return d.pages.isEmpty ? null : d.pages.length;
    } catch (_) {
      return null;
    } finally {
      await d?.dispose();
    }
  }

  Future<ui.Image?> _pdfPage(Uint8List pdf, int index, int width) async {
    rx.PdfDocument? d;
    try {
      await rx.pdfrxFlutterInitialize();
      d = await rx.PdfDocument.openData(pdf);
      if (index < 0 || index >= d.pages.length) return null;
      final p = d.pages[index];
      final h = (width * p.height / p.width).round().clamp(1, width * 4);
      return await p.renderForDisplay(fullWidth: width.toDouble(), fullHeight: h.toDouble());
    } finally {
      await d?.dispose();
    }
  }

  static Future<ui.Image> _photo(Uint8List b, {int? width}) async {
    final buf = await ui.ImmutableBuffer.fromUint8List(b);
    final codec = await ui.instantiateImageCodecWithSize(
      buf,
      getTargetSize: (w, h) {
        final long = math.max(w, h), k = math.min(1.0, _maxSide / long) * (width == null ? 1 : math.min(1.0, width / w));
        return ui.TargetImageSize(width: math.max(1, (w * k).round()), height: math.max(1, (h * k).round()));
      },
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static Future<PagePicture?> _jpeg(ui.Image im, {int quality = 88}) async {
    final w = im.width, h = im.height;
    final data = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    final raw = data.buffer.asUint8List();
    final jpeg = await Isolate.run(() => img.encodeJpg(img.Image.fromBytes(width: w, height: h, bytes: raw.buffer, bytesOffset: raw.offsetInBytes, numChannels: 4), quality: quality));
    return PagePicture(jpeg, w, h);
  }

  @override
  Future<PagePicture?> cleanPhoto(Uint8List photo) async {
    ui.Image? im;
    try {
      im = await _photo(photo);
      return await _jpeg(im);
    } catch (_) {
      return null;
    } finally {
      im?.dispose();
    }
  }

  @override
  Future<PagePicture?> draw(Uint8List file, {required bool isPdf, required int index, int width = 1500, List<Cover> covers = const [], String words = ''}) async {
    ui.Image? page, out;
    try {
      page = isPdf ? await _pdfPage(file, index, width) : await _photo(file, width: width);
      if (page == null) return null;
      out = await paintCopy(page, covers, words);
      return await _jpeg(out);
    } catch (_) {
      return null;
    } finally {
      page?.dispose();
      out?.dispose();
    }
  }
}

/// [page] with [covers] filled in black and [words] repeated across it, slanted.
Future<ui.Image> paintCopy(ui.Image page, List<Cover> covers, String words) async {
  final w = page.width.toDouble(), h = page.height.toDouble();
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.drawRect(ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = const Color(0xFFFFFFFF));
  c.drawImage(page, ui.Offset.zero, ui.Paint());
  for (final x in covers) {
    // a little larger than the words, so no edge of a letter shows
    final pad = (x.b - x.t) * h * .15 + 2;
    c.drawRect(ui.Rect.fromLTRB(x.l * w - pad, x.t * h - pad, x.r * w + pad, x.b * h + pad), ui.Paint()..color = const Color(0xFF000000));
  }
  if (words.trim().isNotEmpty) {
    final tp = TextPainter(
      text: TextSpan(
        text: words.trim(),
        style: TextStyle(fontFamily: 'Inter', fontFamilyFallback: const ['Roboto', 'ScheherazadeNew'], fontSize: math.max(14, math.min(w, h) * .05), fontWeight: FontWeight.w600, color: const Color(0x73B3402F)),
      ),
      textDirection: RegExp(r'[\u0600-\u06FF]').hasMatch(words) ? TextDirection.rtl : TextDirection.ltr,
    )..layout();
    final diag = math.sqrt(w * w + h * h);
    c.save();
    c.clipRect(ui.Rect.fromLTWH(0, 0, w, h));
    c.translate(w / 2, h / 2);
    c.rotate(-math.pi / 9);
    final stepX = tp.width + tp.height * 2, stepY = tp.height * 4.2;
    var row = 0;
    for (var y = -diag / 2; y < diag / 2; y += stepY, row++) {
      for (var x = -diag / 2 - (row.isOdd ? stepX / 2 : 0); x < diag / 2; x += stepX) {
        tp.paint(c, ui.Offset(x, y));
      }
    }
    c.restore();
    tp.dispose();
  }
  final pic = rec.endRecording();
  try {
    return await pic.toImage(page.width, page.height);
  } finally {
    pic.dispose();
  }
}

/// One PDF of page pictures, locked with [password] when it is not empty. Cards keep their size on an A4 page.
Future<Uint8List> picturesToPdf(List<PagePicture> pages, {String password = ''}) => Isolate.run(() async {
  final doc = pw.Document(compress: true);
  if (password.isNotEmpty) doc.document.encryption = PdfPassword(doc.document, password);
  for (final p in pages) {
    const width = 595.0;
    final image = pw.MemoryImage(p.jpeg);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat(width, width / p.aspect),
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(image, fit: pw.BoxFit.fill, width: width, height: width / p.aspect),
      ),
    );
  }
  return doc.save();
});

/// Where the number stands on each page of [paper] (whole lines, so labels next to it go too).
List<Cover> numberCovers(Paper paper) => [
  for (final l in paper.lines)
    if (l.box.length == 4 && paper.number.isNotEmpty && lineShowsNumber(l.text, paper.number)) (page: l.page, l: l.box[0], t: l.box[1], r: l.box[2], b: l.box[3]),
];

/// Deletes copies left from earlier shares, so papers do not linger outside the vault.
Future<void> clearShareCopies(Directory dir) async {
  try {
    if (await dir.exists()) await dir.delete(recursive: true);
  } catch (_) {}
}
