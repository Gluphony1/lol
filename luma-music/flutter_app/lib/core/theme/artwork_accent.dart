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
    if (hsl.lightness < .12 || hsl.lightness > .92 || hsl.saturation < .30) {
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
  return hsl
      .withSaturation(hsl.saturation.clamp(.48, .88).toDouble())
      .withLightness(hsl.lightness.clamp(.42, .70).toDouble())
      .toColor();
}
