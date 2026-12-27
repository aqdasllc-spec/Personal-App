import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../backup/backup_controller.dart' show backupTempDirProvider;
import '../../library/application/export_notes.dart' show shareFileProvider;

/// Sends what the [RepaintBoundary] with key [of] shows, as a picture.
Future<void> sharePicture(WidgetRef ref, GlobalKey of, {required String name, required String subject}) async {
  final image = await (of.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 3);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  final dir = await ref.read(backupTempDirProvider)();
  await dir.create(recursive: true);
  final f = File('${dir.path}/$name.png');
  await f.writeAsBytes(png!.buffer.asUint8List(), flush: true);
  await ref.read(shareFileProvider)(f, subject);
}
