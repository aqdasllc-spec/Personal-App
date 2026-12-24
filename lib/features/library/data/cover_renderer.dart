import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

/// Renders the first page of a PDF as PNG bytes (used for the book preview), or another page (the open book on the desk).
/// An interface so tests need no native PDF engine.
abstract class CoverRenderer {
  Future<Uint8List?> renderPage(File pdf, int number, {int width = 420});
  Future<Uint8List?> renderFirstPage(File pdf, {int width = 420}) => renderPage(pdf, 1, width: width);
}

class PdfrxCoverRenderer extends CoverRenderer {
  @override
  Future<Uint8List?> renderPage(File pdf, int number, {int width = 420}) async {
    PdfDocument? doc;
    ui.Image? image;
    try {
      await pdfrxFlutterInitialize();
      doc = await PdfDocument.openFile(pdf.path);
      if (number < 1 || number > doc.pages.length) return null;
      final page = doc.pages[number - 1];
      final height = (width * page.height / page.width).round().clamp(
        1,
        width * 3,
      );
      image = await page.renderForDisplay(
        fullWidth: width.toDouble(),
        fullHeight: height.toDouble(),
      );
      if (image == null) return null;
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      await doc?.dispose();
    }
  }
}
