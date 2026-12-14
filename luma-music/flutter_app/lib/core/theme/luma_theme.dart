import 'package:flutter/material.dart';

import 'luma_visual_theme.dart';

/// Product palette primitives. Keep these values in the theme and expose
/// semantic roles through [LumaTokens] to the interface.
abstract final class LumaColors {
  static const background = Color(0xFF090A0D);
  static const surface = Color(0xFF12141A);
  static const surfaceRaised = Color(0xFF161922);
  static const border = Color(0xFF262A33);
  static const ink = Color(0xFFFAFAFA);
  static const muted = Color(0xFFA1A1AA);
  static const lime = Color(0xFFD2FF3A);

  /// Picks whichever neutral foreground has the strongest contrast on [accent].
  static Color onAccent(Color accent) {
    final luminance = accent.computeLuminance();
    final darkContrast = (luminance + .05) / .05;
    final lightContrast = 1.05 / (luminance + .05);
    return darkContrast >= lightContrast ? background : ink;
  }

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

/// Semantic theme slots used by product surfaces. A missing extension is a
/// setup error; failing loudly keeps unthemed overlays from shipping.
@immutable
class LumaTokens extends ThemeExtension<LumaTokens> {
  const LumaTokens({
    required this.canvas,
    required this.surface,
    required this.surfaceRaised,
    required this.divider,
    required this.content,
    required this.contentMuted,
    required this.playbackAccent,
    required this.ambientArtworkOpacity,
    required this.ambientBlurSigma,
    required this.ambientArtworkScale,
    required this.ambientArtworkSize,
    required this.ambientScrimTopOpacity,
    required this.ambientScrimBottomOpacity,
    required this.playerGlowOpacity,
    required this.glassSurface,
    required this.glassBorder,
    required this.controlRadius,
    required this.panelRadius,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceRaised;
  final Color divider;
  final Color content;
  final Color contentMuted;
  final Color playbackAccent;
  final double ambientArtworkOpacity;
  final double ambientBlurSigma;
  final double ambientArtworkScale;
  final double ambientArtworkSize;
  final double ambientScrimTopOpacity;
  final double ambientScrimBottomOpacity;
  final double playerGlowOpacity;
  final Color glassSurface;
  final Color glassBorder;
  final double controlRadius;
  final double panelRadius;

  static LumaTokens of(BuildContext context) {
    final tokens = Theme.of(context).extension<LumaTokens>();
    assert(tokens != null, 'LumaTokens must be attached to the active theme.');
    return tokens!;
  }

  @override
  LumaTokens copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceRaised,
    Color? divider,
    Color? content,
    Color? contentMuted,
    Color? playbackAccent,
    double? ambientArtworkOpacity,
    double? ambientBlurSigma,
    double? ambientArtworkScale,
    double? ambientArtworkSize,
    double? ambientScrimTopOpacity,
    double? ambientScrimBottomOpacity,
    double? playerGlowOpacity,
    Color? glassSurface,
    Color? glassBorder,
    double? controlRadius,
    double? panelRadius,
  }) => LumaTokens(
    canvas: canvas ?? this.canvas,
    surface: surface ?? this.surface,
    surfaceRaised: surfaceRaised ?? this.surfaceRaised,
    divider: divider ?? this.divider,
    content: content ?? this.content,
    contentMuted: contentMuted ?? this.contentMuted,
    playbackAccent: playbackAccent ?? this.playbackAccent,
    ambientArtworkOpacity: ambientArtworkOpacity ?? this.ambientArtworkOpacity,
    ambientBlurSigma: ambientBlurSigma ?? this.ambientBlurSigma,
    ambientArtworkScale: ambientArtworkScale ?? this.ambientArtworkScale,
    ambientArtworkSize: ambientArtworkSize ?? this.ambientArtworkSize,
    ambientScrimTopOpacity:
        ambientScrimTopOpacity ?? this.ambientScrimTopOpacity,
    ambientScrimBottomOpacity:
        ambientScrimBottomOpacity ?? this.ambientScrimBottomOpacity,
    playerGlowOpacity: playerGlowOpacity ?? this.playerGlowOpacity,
    glassSurface: glassSurface ?? this.glassSurface,
    glassBorder: glassBorder ?? this.glassBorder,
    controlRadius: controlRadius ?? this.controlRadius,
    panelRadius: panelRadius ?? this.panelRadius,
  );

  @override
  LumaTokens lerp(covariant LumaTokens? other, double t) {
    if (other == null) return this;
    return LumaTokens(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      content: Color.lerp(content, other.content, t)!,
      contentMuted: Color.lerp(contentMuted, other.contentMuted, t)!,
      playbackAccent: Color.lerp(playbackAccent, other.playbackAccent, t)!,
      ambientArtworkOpacity:
          ambientArtworkOpacity +
          (other.ambientArtworkOpacity - ambientArtworkOpacity) * t,
      ambientBlurSigma:
          ambientBlurSigma + (other.ambientBlurSigma - ambientBlurSigma) * t,
      ambientArtworkScale:
          ambientArtworkScale +
          (other.ambientArtworkScale - ambientArtworkScale) * t,
      ambientArtworkSize:
          ambientArtworkSize +
          (other.ambientArtworkSize - ambientArtworkSize) * t,
      ambientScrimTopOpacity:
          ambientScrimTopOpacity +
          (other.ambientScrimTopOpacity - ambientScrimTopOpacity) * t,
      ambientScrimBottomOpacity:
          ambientScrimBottomOpacity +
          (other.ambientScrimBottomOpacity - ambientScrimBottomOpacity) * t,
      playerGlowOpacity:
          playerGlowOpacity + (other.playerGlowOpacity - playerGlowOpacity) * t,
      glassSurface: Color.lerp(glassSurface, other.glassSurface, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      controlRadius: controlRadius + (other.controlRadius - controlRadius) * t,
      panelRadius: panelRadius + (other.panelRadius - panelRadius) * t,
    );
  }
}

abstract final class LumaRadii {
  static const artwork = 8.0;
  static const playlistRow = 6.0;
  static const control = 10.0;
  static const card = 12.0;
  static const playerControl = 18.0;
  static const playerPanel = 24.0;
  static const signalBar = 2.0;
  static const playbackCircle = 34.0;
  static const playbackSquircle = 22.0;
  static const playbackMorphSquircle = 20.0;
  static const playbackMorphCircle = 32.0;
}

abstract final class LumaShapes {
  static const navigationIndicator = StadiumBorder();
}

abstract final class LumaTypography {
  static const tabularFigures = <FontFeature>[FontFeature.tabularFigures()];
}

abstract final class LumaLayout {
  static const miniPlayerHeight = 66.0;
  static const playerCoverWidthFraction = .78;
  static const compactPlayerCoverWidthFraction = .62;
  static const compactPlayerCoverHeightFraction = .34;
  static const phonePlayerCoverHeightFraction = .29;
  static const playerCoverMax = 360.0;
  static const brandMarkSize = 32.0;
  static const brandMarkTextGap = 8.0;
  static const brandSearchGap = 16.0;
  static const compactBrandSearchGap = 12.0;
  static const signalBarWidth = 3.0;
  static const signalBarHeights = <double>[8, 14, 10];
  static const signalBarGap = 2.0;
  static const signalBlockHeight = 15.0;
  static const waveformScrubberHeight = 20.0;
  static const waveformBarSpacing = 6.0;
  static const waveformBarStroke = 2.2;
  static const waveformMinBars = 18;
  static const waveformMaxBars = 64;
  static const playerGlowPaddingFraction = .16;
  static const sheetBottomMin = 16.0;
  static const sheetBottomGap = 12.0;
}

abstract final class LumaEffects {
  static const artworkShadowBlur = 10.0;
  static const artworkShadowOpacity = .36;
  static const genrePreviewAccentOpacity = .14;
  static const genrePreviewSurfaceOpacity = .96;
  static const djGlowBlur = 18.0;
  static const djGlowOpacity = .18;
  static const playerGlowRadius = .72;
  static const coverEqualizerScrimOpacity = .56;
  static const coverEqualizerBarWidth = 2.6;
  static const coverEqualizerBarGap = 2.5;
  static const coverEqualizerBarHeight = 18.0;
}

abstract final class LumaTheme {
  static final _tokens = LumaTokens(
    canvas: LumaColors.background,
    surface: LumaColors.surface,
    surfaceRaised: LumaColors.surfaceRaised,
    divider: LumaColors.border,
    content: LumaColors.ink,
    contentMuted: LumaColors.muted,
    playbackAccent: LumaColors.lime,
    ambientArtworkOpacity: .2,
    ambientBlurSigma: 24,
    ambientArtworkScale: 1.8,
    ambientArtworkSize: 300,
    ambientScrimTopOpacity: .84,
    ambientScrimBottomOpacity: .96,
    playerGlowOpacity: .12,
    glassSurface: const Color(0xB812141A),
    glassBorder: const Color(0x33262A33),
    controlRadius: LumaRadii.control,
    panelRadius: LumaRadii.card,
  );

  static ThemeData dark() {
    const accent = LumaColors.lime;
    const onAccent = LumaColors.background;
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: LumaColors.background,
      colorScheme: ColorScheme.dark(
        primary: accent,
        onPrimary: onAccent,
        secondary: LumaColors.muted,
        onSecondary: LumaColors.background,
        surface: LumaColors.surface,
        onSurface: LumaColors.ink,
        surfaceContainerLowest: LumaColors.background,
        surfaceContainerLow: LumaColors.surface,
        surfaceContainerHigh: LumaColors.surfaceRaised,
        surfaceContainerHighest: LumaColors.surfaceRaised,
        outline: LumaColors.border,
        outlineVariant: LumaColors.border,
      ),
      extensions: <ThemeExtension<dynamic>>[
        _tokens.copyWith(playbackAccent: accent),
        LumaVisualTheme.defaults,
      ],
      useMaterial3: true,
      fontFamily: 'LumaSans',
      textTheme: const TextTheme(
        displayMedium: TextStyle(
          fontFamily: 'LumaSans',
          color: LumaColors.ink,
          fontSize: 32,
          height: 1.04,
          fontWeight: FontWeight.w700,
          letterSpacing: -.4,
        ),
        headlineSmall: TextStyle(
          fontFamily: 'LumaSans',
          color: LumaColors.ink,
          fontSize: 22,
          height: 1.12,
          fontWeight: FontWeight.w700,
          letterSpacing: -.2,
        ),
        titleLarge: TextStyle(
          fontFamily: 'LumaSans',
          color: LumaColors.ink,
          fontSize: 18,
          height: 1.2,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: TextStyle(
          fontFamily: 'LumaSans',
          color: LumaColors.ink,
          fontSize: 16,
          height: 1.2,
          fontWeight: FontWeight.w500,
        ),
        bodyMedium: TextStyle(
          fontFamily: 'LumaSans',
          color: LumaColors.ink,
          fontSize: 14,
          height: 1.4,
          fontWeight: FontWeight.w400,
        ),
        bodySmall: TextStyle(
          fontFamily: 'LumaSans',
          color: LumaColors.muted,
          fontSize: 12,
          height: 1.35,
          fontWeight: FontWeight.w400,
        ),
        labelLarge: TextStyle(
          fontFamily: 'LumaSans',
          color: LumaColors.ink,
          fontSize: 13,
          height: 1.2,
          fontWeight: FontWeight.w500,
        ),
        labelSmall: TextStyle(
          fontFamily: 'LumaSans',
          color: LumaColors.muted,
          fontSize: 11,
          height: 1.2,
          fontWeight: FontWeight.w500,
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: LumaColors.background,
        foregroundColor: LumaColors.ink,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        elevation: 0,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: LumaColors.surface,
        modalBackgroundColor: LumaColors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: Color(0x4DFFFFFF),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(18),
          ),
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: LumaColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: LumaColors.surfaceRaised,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        hintStyle: const TextStyle(color: LumaColors.muted),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LumaRadii.control),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LumaRadii.control),
          borderSide: const BorderSide(color: LumaColors.border),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: LumaColors.border,
        thickness: 1,
        space: 1,
      ),
      splashColor: LumaColors.ink.withValues(alpha: .06),
      cardTheme: CardThemeData(
        color: LumaColors.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LumaRadii.card),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: LumaColors.muted,
        textColor: LumaColors.ink,
        contentPadding: EdgeInsets.symmetric(horizontal: 12),
        minLeadingWidth: 34,
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: LumaColors.surfaceRaised,
        surfaceTintColor: Colors.transparent,
        textStyle: TextStyle(color: LumaColors.ink, fontSize: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          side: BorderSide(color: Color(0x66262A33), width: 0.6),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: LumaColors.surfaceRaised,
        elevation: 4,
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        contentTextStyle: const TextStyle(
          fontFamily: 'LumaSans',
          color: LumaColors.ink,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: LumaColors.border.withValues(alpha: .55),
            width: 0.6,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: LumaColors.ink,
          side: const BorderSide(color: LumaColors.border),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LumaRadii.control),
          ),
          textStyle: const TextStyle(
            fontFamily: 'LumaSans',
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: LumaColors.ink,
          textStyle: const TextStyle(
            fontFamily: 'LumaSans',
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LumaRadii.control),
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(
              fontFamily: 'LumaSans',
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? LumaColors.ink
                : LumaColors.muted,
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? LumaColors.surfaceRaised
                : LumaColors.background,
          ),
          side: const WidgetStatePropertyAll(
            BorderSide(color: LumaColors.border),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LumaRadii.control),
            ),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          textStyle: const TextStyle(
            fontFamily: 'LumaSans',
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LumaRadii.control),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          foregroundColor: LumaColors.ink,
          backgroundColor: LumaColors.surfaceRaised,
          textStyle: const TextStyle(
            fontFamily: 'LumaSans',
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LumaRadii.control),
            side: const BorderSide(color: LumaColors.border),
          ),
        ),
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: LumaColors.muted,
        selectionColor: Color(0x3DA1A1AA),
        selectionHandleColor: LumaColors.muted,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: LumaColors.background,
        indicatorColor: LumaColors.surfaceRaised,
        indicatorShape: const StadiumBorder(),
        elevation: 0,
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
                ? FontWeight.w500
                : FontWeight.w400,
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
        iconTheme: WidgetStatePropertyAll(
          IconThemeData(color: LumaColors.muted),
        ),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(color: LumaColors.ink),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: accent,
        inactiveTrackColor: LumaColors.border,
        thumbColor: accent,
        overlayColor: accent.withValues(alpha: .12),
        trackHeight: 3,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: LumaColors.muted,
        linearTrackColor: LumaColors.border,
      ),
    );
  }
}

/// Shared motion values keep navigation, feedback, and content reveals calm.
abstract final class LumaMotion {
  static const press = Duration(milliseconds: 140);
  static const pressScale = .96;
  static const ui = Duration(milliseconds: 220);
  static const artworkSwap = Duration(milliseconds: 280);
  static const playbackMorph = Duration(milliseconds: 240);
  static const playbackIconSwap = Duration(milliseconds: 180);
  static const playbackArtworkScale = Duration(milliseconds: 260);
  static const studioRoll = Duration(milliseconds: 520);
  static const interactionAck = Duration(milliseconds: 420);
  static const playbackPausedArtworkScale = .94;
  static const coverEqualizerCycle = Duration(milliseconds: 900);
  static const sheet = Duration(milliseconds: 280);
  static const sheetDismiss = Duration(milliseconds: 200);
  static const signalCycle = Duration(milliseconds: 920);
  static const signalFloorScale = .42;
  static const signalTravelScale = .58;
  static const signalPhaseStep = 1.35;
  static const stagger = Duration(milliseconds: 42);
  static const Curve enterCurve = Curves.easeOutCubic;
  static const Curve exitCurve = Curves.easeInCubic;
  static const Curve playbackMorphCurve = Curves.easeOutBack;
  static const artworkEnterOffset = Offset(0, .02);
  static const titleEnterOffset = Offset(0, .08);
  static const selectedScale = 1.12;

  static Duration duration(BuildContext context, Duration value) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : value;
}
