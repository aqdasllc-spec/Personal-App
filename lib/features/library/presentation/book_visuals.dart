import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/app_database.dart';
import '../../../design_system/tokens.dart';
import '../application/covers.dart';

const _spinePalette = <Color>[
  Color(0xFF2F5D50),
  Color(0xFF7A3B2E),
  Color(0xFF2E4A6B),
  Color(0xFF8A6A2A),
  Color(0xFF55406B),
  Color(0xFF3F4A3A),
  Color(0xFF8C4F5E),
  Color(0xFF30606B),
  Color(0xFF5E4B3A),
  Color(0xFF6B3B3B),
];

int _h(String s) {
  var h = 17;
  for (final c in s.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

Color bookColor(BookRow b) => _spinePalette[_h(b.id) % _spinePalette.length];
Color onBookColor(Color c) =>
    ThemeData.estimateBrightnessForColor(c) == Brightness.dark
    ? const Color(0xFFF6F2EA)
    : const Color(0xFF1F1B16);

/// A small cover-like tile (grid and list use it).
class CoverTile extends ConsumerWidget {
  const CoverTile({super.key, required this.book, this.size = 56});
  final BookRow book;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = bookColor(book);
    final radius = BorderRadius.circular(Radii.input);
    final cover = ref.watch(coverBytesProvider(book.id)).value;
    final w = size * .75;
    final letter = Text(
      book.title.isEmpty ? '?' : book.title.characters.first.toUpperCase(),
      style: TextStyle(
        color: onBookColor(c),
        fontFamily: 'serif',
        fontSize: size * .38,
        fontWeight: FontWeight.w700,
      ),
    );
    return Container(
      width: w,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c,
        borderRadius: radius,
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 4,
            offset: Offset(1, 2),
          ),
        ],
      ),
      // the real first page once it has been rendered, a coloured letter until then (or if it cannot be)
      child: cover == null
          ? letter
          : ClipRRect(
              borderRadius: radius,
              child: Image.memory(
                cover,
                key: Key('cover-${book.id}'),
                width: w,
                height: size,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                cacheWidth: (w * 2).round(),
                gaplessPlayback: true,
              ),
            ),
    );
  }
}
