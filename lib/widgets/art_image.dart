import 'dart:io';

import 'package:flutter/material.dart';

/// Shows a picture from the web or, for saved covers, from a phone path.
class ArtImage extends StatelessWidget {
  final String src;
  final BoxFit fit;
  final ImageErrorWidgetBuilder? errorBuilder;
  const ArtImage(
    this.src, {
    super.key,
    this.fit = BoxFit.cover,
    this.errorBuilder,
  });

  static bool isFile(String s) => s.startsWith('/');

  @override
  Widget build(BuildContext context) => isFile(src)
      ? Image.file(File(src), fit: fit, errorBuilder: errorBuilder)
      : Image.network(src, fit: fit, errorBuilder: errorBuilder);
}
