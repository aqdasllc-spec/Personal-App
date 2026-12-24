import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/features/vault/data/copy_maker.dart';
import 'package:auraaq/features/vault/domain/paper.dart';
import 'package:image/image.dart' as img;

Uint8List photo(int w, int h) => img.encodeJpg(img.fill(img.Image(width: w, height: h), color: img.ColorRgb8(200, 30, 30)));

void main() {
  test('covers replace what is below them; the rest of the page stays', () async {
    final bytes = photo(200, 100);
    final codec = await ui.instantiateImageCodec(bytes);
    final page = (await codec.getNextFrame()).image;
    final out = await paintCopy(page, [(page: 0, l: .5, t: .5, r: .9, b: .7)], '');
    final rgba = (await out.toByteData())!;
    int red(int x, int y) => rgba.getUint8((y * 200 + x) * 4);
    expect(red(140, 60), 0);
    expect(red(20, 20), greaterThan(150));
    final words = await paintCopy(page, const [], 'Only for visa application');
    final w = (await words.toByteData())!;
    final plain = (await page.toByteData())!;
    var changed = 0;
    for (var i = 0; i < w.lengthInBytes; i += 4) {
      if ((w.getUint8(i + 1) - plain.getUint8(i + 1)).abs() > 8) changed++;
    }
    expect(changed, greaterThan(100), reason: 'the purpose is written on the page');
  });

  test('photos lose their hidden details and are made smaller', () async {
    final src = img.Image(width: 4000, height: 1000)..exif.gpsIfd.setGpsLocation(latitude: 31.5, longitude: 74.3);
    final bytes = img.encodeJpg(src);
    expect(img.decodeJpg(bytes)!.exif.gpsIfd.isEmpty, isFalse, reason: 'the test photo has a place in it');
    final p = (await RealPageDrawer().cleanPhoto(bytes))!;
    expect((p.width, p.height), (2600, 650));
    expect(img.decodeJpg(p.jpeg)!.exif.gpsIfd.isEmpty, isTrue);
    expect(await RealPageDrawer().cleanPhoto(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('a password makes an encrypted PDF', () async {
    final page = PagePicture(photo(200, 120), 200, 120);
    final locked = await picturesToPdf([page, page], password: 'pass-word ü'), open = await picturesToPdf([page]);
    expect(String.fromCharCodes(locked), contains('/Encrypt'));
    expect(String.fromCharCodes(open), isNot(contains('/Encrypt')));
    final keep = Platform.environment['KEEP_PDF'];
    if (keep != null) File(keep).writeAsBytesSync(locked);
  });

  test('the number is covered on every line that shows it', () {
    final p = Paper(id: 'a', name: 'Passport', kind: PaperKind.passport, section: VaultSection.id, addedAt: DateTime(2026), number: 'L898902C3', lines: const [
      PaperLine(0, 'Passport No L898902C3', [.1, .1, .5, .15]),
      PaperLine(0, 'ANNA', [.1, .2, .5, .25]),
      PaperLine(0, 'L898902C36UTO7408122F', [0, .9, 1, .95]),
    ]);
    expect(numberCovers(p).map((c) => c.t), [.1, .9]);
    expect(numberCovers(p.copyWith(number: '')), isEmpty);
  });
}
