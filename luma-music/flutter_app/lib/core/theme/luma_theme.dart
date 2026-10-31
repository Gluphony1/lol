import 'package:flutter/material.dart';

abstract final class LumaColors {
  // One restrained palette shared with Luma's dark website theme.
  static const background = Color(0xFF080808);
  static const surface = Color(0xFF141414);
  static const surfaceRaised = Color(0xFF1B1B1B);
  static const border = Color(0xFF303030);
  static const ink = Color(0xFFF4F4F5);
  static const muted = Color(0xFFA1A1AA);
  static const lime = Color(0xFFD6FF3F);
  static const djGlow = Color(0xFFD6FF3F);
  static const profilePalette = <Color>[
    Color(0xFF6F66DF),
    Color(0xFFBC5D3F),
    Color(0xFF397A70),
    Color(0xFF9A6B24),
    Color(0xFF805475),
    Color(0xFF4D6B8A),
    Color(0xFFC45568),
    Color(0xFF6D7D48),
    Color(0xFFB8783E),
    Color(0xFF3F777F),
    Color(0xFF8B6F4E),
    Color(0xFF606B78),
  ];
}

abstract final class LumaRadii {
  static const control = 6.0;
}

abstract final class LumaEffects {
  static const djGlowBlur = 18.0;
  static const djGlowOpacity = .18;
}

abstract final class LumaTheme {
  static ThemeData dark() => ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: LumaColors.background,
    colorScheme: const ColorScheme.dark(
      primary: LumaColors.lime,
      secondary: LumaColors.muted,
      surface: LumaColors.surface,
    ),
    useMaterial3: true,
    fontFamily: 'LumaSans',
    splashColor: LumaColors.ink.withValues(alpha: .06),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: LumaColors.muted,
      selectionColor: Color(0x3DA1A1AA),
      selectionHandleColor: LumaColors.muted,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: LumaColors.background,
      indicatorColor: Colors.transparent,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? LumaColors.ink
              : LumaColors.muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.selected)
              ? LumaColors.ink
              : LumaColors.muted,
          fontSize: 10,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: LumaColors.background,
      indicatorColor: LumaColors.surfaceRaised,
      selectedIconTheme: IconThemeData(color: LumaColors.ink),
      unselectedIconTheme: IconThemeData(color: LumaColors.muted),
      selectedLabelTextStyle: TextStyle(color: LumaColors.ink),
      unselectedLabelTextStyle: TextStyle(color: LumaColors.muted),
    ),
    navigationDrawerTheme: const NavigationDrawerThemeData(
      backgroundColor: LumaColors.background,
      indicatorColor: LumaColors.surfaceRaised,
      iconTheme: WidgetStatePropertyAll(IconThemeData(color: LumaColors.muted)),
      labelTextStyle: WidgetStatePropertyAll(TextStyle(color: LumaColors.ink)),
    ),
  );
}

/// Shared motion values keep navigation, feedback, and content reveals calm.
/// Widgets still resolve these to zero when Android requests reduced motion.
abstract final class LumaMotion {
  static const press = Duration(milliseconds: 140);
  static const ui = Duration(milliseconds: 220);
  static const stagger = Duration(milliseconds: 42);
  static const Curve enterCurve = Curves.easeOutCubic;
  static const Curve exitCurve = Curves.easeInCubic;

  static Duration duration(BuildContext context, Duration value) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : value;
}
