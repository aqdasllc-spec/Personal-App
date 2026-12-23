import 'package:flutter/material.dart';

/// The app's logo: a page with an arched door (drawn by tool/brand_icon.py). Decorative: the name stands next to it.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 56});
  final double size;

  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/brand/logo.png', width: size, height: size, excludeFromSemantics: true, filterQuality: FilterQuality.medium);
}
