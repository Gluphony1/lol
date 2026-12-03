import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/theme/luma_visual_theme.dart';

void main() {
  test(
    'Studio presets apply expected surface, finish, and accent settings',
    () {
      final base = LumaVisualTheme.defaults;
      final oled = base.applyPreset(LumaVisualTheme.presets[1]);
      expect(oled.surfaceTheme, SurfaceTheme.oled);
      expect(
        oled.canvasColor(const Color(0xFFD2FF3A)),
        const Color(0xFF000000),
      );
      expect(oled.coverFrame, CoverFrameStyle.sharp);
      expect(oled.cornerStyle, CornerStyle.crisp);

      final aurora = base.applyPreset(LumaVisualTheme.presets[5]);
      expect(aurora.surfaceTheme, SurfaceTheme.aurora);
      expect(aurora.dynamicAlbumAccent, isTrue);
      expect(
        aurora.canvasColor(const Color(0xFF38BDF8)),
        isNot(aurora.canvasColor(const Color(0xFFFB7185))),
      );
    },
  );
}
