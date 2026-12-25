import 'dart:io';
import 'dart:typed_data';

import 'package:auraaq/features/quran/prayer/mp3.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every built-in sound can be joined to itself; other files are refused', () {
    final sounds = Directory('assets/sounds').listSync().whereType<File>().where((f) => f.path.endsWith('.mp3')).toList();
    expect(sounds.length, 7);
    for (final f in sounds) {
      final b = f.readAsBytesSync(), twice = repeatMp3(b, 2)!;
      expect(twice.length, inInclusiveRange(b.length * 2 - 3000, b.length * 2), reason: f.path);
      expect(twice.length.isEven && twice[0] == 0xff, isTrue);
      expect(twice.sublist(0, twice.length ~/ 2), twice.sublist(twice.length ~/ 2), reason: 'the same sound two times');
    }
    expect(repeatMp3(Uint8List(5000), 2), isNull);
    expect(repeatMp3(Uint8List(3), 2), isNull);
  });
}
