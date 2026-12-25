import 'dart:typed_data';

const _rates1 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320], _rates2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];

/// Length of the MPEG layer III frame at [i], or 0 if there is none.
int _frame(Uint8List b, int i) {
  if (i + 4 > b.length || b[i] != 0xff || b[i + 1] & 0xe0 != 0xe0) return 0;
  final version = (b[i + 1] >> 3) & 3, layer = (b[i + 1] >> 1) & 3, rate = b[i + 2] >> 4, freq = (b[i + 2] >> 2) & 3;
  if (version == 1 || layer != 1 || rate == 0 || rate == 15 || freq == 3) return 0;
  final hz = const [44100, 48000, 32000][freq] ~/ (version == 3 ? 1 : (version == 2 ? 2 : 4));
  return (version == 3 ? 144 : 72) * (version == 3 ? _rates1 : _rates2)[rate] * 1000 ~/ hz + ((b[i + 2] >> 1) & 1);
}

/// The MP3 file [b] played [times] times over, as one file; null if it is not an MP3.
Uint8List? repeatMp3(Uint8List b, int times) {
  var i = 0;
  if (b.length > 10 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) {
    i = 10 + (b[6] << 21 | b[7] << 14 | b[8] << 7 | b[9]) + (b[5] & 0x10 != 0 ? 10 : 0); // the title, picture...
  }
  // some files have a few empty bytes before the sound; two frames in a row are no accident
  for (final end = i + 8192; i < end && i < b.length; i++) {
    final n = _frame(b, i);
    if (n > 0 && _frame(b, i + n) > 0) break;
  }
  var from = i, frames = 0;
  while (true) {
    final n = _frame(b, i);
    if (n == 0 || i + n > b.length) break;
    // the first frame may only tell how long the file is: that would be wrong now
    if (frames == 0 && _says(b, i, i + n)) from = i + n;
    i += n;
    frames++;
  }
  if (frames < 3) return null;
  final one = Uint8List.sublistView(b, from, i);
  final out = BytesBuilder(copy: false);
  for (var k = 0; k < times; k++) {
    out.add(one);
  }
  return out.takeBytes();
}

bool _says(Uint8List b, int from, int to) {
  for (var i = from; i + 4 <= to && i < from + 60; i++) {
    final s = String.fromCharCodes(b, i, i + 4);
    if (s == 'Xing' || s == 'Info' || s == 'VBRI') return true;
  }
  return false;
}
