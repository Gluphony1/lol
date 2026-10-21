import 'package:flutter/material.dart';

abstract final class LumaColors {
  // Mirrors the website's dark theme: plum surfaces, electric lime and soft lilac.
  static const background = Color(0xFF0D0B12);
  static const surface = Color(0xFF17131B);
  static const surfaceRaised = Color(0xFF211B25);
  static const ink = Color(0xFFF5F0F4);
  static const muted = Color(0xFFB9AFBA);
  static const lime = Color(0xFFEDFF64);
  static const cyan = Color(0xFFC3A7FF);
  static const violet = Color(0xFF7562C6);
  static const pink = Color(0xFFD987A8);
}

abstract final class LumaTheme {
  static ThemeData dark() => ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: LumaColors.background,
    colorScheme: const ColorScheme.dark(
      primary: LumaColors.lime,
      secondary: LumaColors.cyan,
      surface: LumaColors.surface,
    ),
    useMaterial3: true,
    fontFamily: 'Roboto',
    splashColor: LumaColors.lime.withValues(alpha: .12),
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
