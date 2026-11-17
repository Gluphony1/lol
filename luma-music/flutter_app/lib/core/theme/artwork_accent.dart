import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:palette_generator_plus/palette_generator_plus.dart';

Future<Color?> extractArtworkAccent(ImageProvider<Object> provider) async {
  final palette = await PaletteGenerator.fromImageProvider(
    ResizeImage(provider, width: 48, height: 48),
    maximumColorCount: 16,
  );
  PaletteColor? best;
  var bestScore = -1.0;
  for (final swatch in palette.paletteColors) {
    final hsl = HSLColor.fromColor(swatch.color);
    if (hsl.lightness < .16 || hsl.lightness > .90 || hsl.saturation < .25) {
      continue;
    }
    final score = hsl.saturation * math.sqrt(swatch.population.toDouble());
    if (score > bestScore) {
      best = swatch;
      bestScore = score;
    }
  }
  if (best == null) return null;

  final hsl = HSLColor.fromColor(best.color);
  return hsl.withLightness(hsl.lightness.clamp(.58, .70).toDouble()).toColor();
}
