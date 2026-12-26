import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'masjid_quiet.dart';

/// "My masjid bank": the masjids its owner added, as a small file that family can add to theirs.
const _format = 'auraaq-masjids';
const bankMost = 5000;

String encodeBank(Iterable<Masjid> own) => const JsonEncoder.withIndent(' ').convert({
  'format': _format,
  'version': 1,
  'masjids': [
    for (final m in own)
      if (m.lat != null && m.lng != null) {'name': m.name, 'lat': m.lat, 'lng': m.lng},
  ],
});

/// What a bank file holds, or null when it is something else. The file comes from outside: every place is checked.
List<Map<String, Object?>>? decodeBank(String text) {
  try {
    final j = jsonDecode(text);
    if (j is! Map || j['format'] != _format || j['masjids'] is! List) return null;
    return [
      for (final m in (j['masjids'] as List).take(bankMost))
        if (m is Map && _place(m['lat'], m['lng'])) {'name': _name(m['name']), 'lat': (m['lat'] as num).toDouble(), 'lng': (m['lng'] as num).toDouble()},
    ];
  } catch (_) {
    return null;
  }
}

bool _place(Object? lat, Object? lng) => lat is num && lng is num && lat.abs() <= 90 && lng.abs() <= 180 && (lat != 0 || lng != 0);

String _name(Object? v) {
  final s = v is String ? v.replaceAll(RegExp(r'[\x00-\x1f\u200e\u200f\u202a-\u202e\u2066-\u2069]+'), ' ').trim() : '';
  return s.length > 80 ? s.substring(0, 80) : s;
}

/// "32.4539, 74.7407", as maps show a place; null when it is none.
(double, double)? parsePlace(String text) {
  final m = RegExp(r'^\s*\(?\s*(-?\d{1,2}\.\d{3,})\s*°?\s*[,،\s]\s*(-?\d{1,3}\.\d{3,})\s*°?\s*\)?\s*$').firstMatch(text);
  if (m == null) return null;
  final a = double.parse(m[1]!), b = double.parse(m[2]!);
  return _place(a, b) ? (a, b) : null;
}

/// Lets its owner choose a bank file and gives its text; null when nothing was chosen. Overridden in tests.
final bankPickerProvider = Provider<Future<String?> Function()>((_) => () async {
  final path = (await FilePicker.pickFiles()).singleOrNull?.path;
  if (path == null) return null;
  final f = File(path);
  if (await f.length() > 2000000) return '';
  return utf8.decode(await f.readAsBytes(), allowMalformed: true);
});

final bankDirProvider = Provider<Future<Directory> Function()>((_) => () async => Directory('${(await getTemporaryDirectory()).path}/masjid_bank'));
