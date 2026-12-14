import 'package:flutter/material.dart';

enum SurfaceTheme { obsidian, oled, slate, vinyl, crimson, aurora }

enum CardFinish { matte, glass, bordered, tinted }

enum CoverFrameStyle { rounded, sharp, squircle, vinyl }

enum CornerStyle { soft, pill, crisp }

enum GlowLevel { off, subtle, vibrant, neon }

enum LumaEqPreset { balanced, bass, vocal, club }

enum StudioSeekbarMode { wave, glow, clean }

enum StudioRowDensity { standard, compact }

@immutable
class StudioPreset {
  const StudioPreset({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.dynamicAlbumAccent,
    required this.accentColor,
    required this.surfaceTheme,
    required this.cardFinish,
    required this.coverFrame,
    required this.cornerStyle,
    required this.glowLevel,
    required this.seekbarMode,
  });

  final String id;
  final String label;
  final String subtitle;
  final bool dynamicAlbumAccent;
  final Color accentColor;
  final SurfaceTheme surfaceTheme;
  final CardFinish cardFinish;
  final CoverFrameStyle coverFrame;
  final CornerStyle cornerStyle;
  final GlowLevel glowLevel;
  final StudioSeekbarMode seekbarMode;
}

@immutable
class LumaVisualTheme extends ThemeExtension<LumaVisualTheme> {
  const LumaVisualTheme({
    this.surfaceTheme = SurfaceTheme.obsidian,
    this.cardFinish = CardFinish.matte,
    this.coverFrame = CoverFrameStyle.rounded,
    this.cornerStyle = CornerStyle.soft,
    this.glowLevel = GlowLevel.subtle,
    this.seekbarMode = StudioSeekbarMode.wave,
    this.rowDensity = StudioRowDensity.standard,
    this.eqPreset = LumaEqPreset.balanced,
    this.playbackRate = 1.0,
    this.customAccent = const Color(0xFF38BDF8),
    this.dynamicAlbumAccent = true,
  });

  final SurfaceTheme surfaceTheme;
  final CardFinish cardFinish;
  final CoverFrameStyle coverFrame;
  final CornerStyle cornerStyle;
  final GlowLevel glowLevel;
  final StudioSeekbarMode seekbarMode;
  final StudioRowDensity rowDensity;
  final LumaEqPreset eqPreset;
  final double playbackRate;
  final Color customAccent;
  final bool dynamicAlbumAccent;

  static const defaults = LumaVisualTheme();

  Map<String, dynamic> toJson() => {
    'surfaceTheme': surfaceTheme.name,
    'cardFinish': cardFinish.name,
    'coverFrame': coverFrame.name,
    'cornerStyle': cornerStyle.name,
    'glowLevel': glowLevel.name,
    'seekbarMode': seekbarMode.name,
    'rowDensity': rowDensity.name,
    'eqPreset': eqPreset.name,
    'playbackRate': playbackRate,
    'customAccent': customAccent.toARGB32(),
    'dynamicAlbumAccent': dynamicAlbumAccent,
  };

  static LumaVisualTheme fromJson(Map<String, dynamic> json) {
    T parseEnum<T extends Enum>(List<T> values, Object? raw, T fallback) =>
        values.firstWhere((value) => value.name == raw, orElse: () => fallback);

    final rawRate = json['playbackRate'];
    final rate = rawRate is num ? rawRate.toDouble() : 1.0;
    final rawAccent = json['customAccent'];
    return LumaVisualTheme(
      surfaceTheme: parseEnum(
        SurfaceTheme.values,
        json['surfaceTheme'],
        SurfaceTheme.obsidian,
      ),
      cardFinish: parseEnum(
        CardFinish.values,
        json['cardFinish'],
        CardFinish.matte,
      ),
      coverFrame: parseEnum(
        CoverFrameStyle.values,
        json['coverFrame'],
        CoverFrameStyle.rounded,
      ),
      cornerStyle: parseEnum(
        CornerStyle.values,
        json['cornerStyle'],
        CornerStyle.soft,
      ),
      glowLevel: parseEnum(
        GlowLevel.values,
        json['glowLevel'],
        GlowLevel.subtle,
      ),
      seekbarMode: parseEnum(
        StudioSeekbarMode.values,
        json['seekbarMode'],
        StudioSeekbarMode.wave,
      ),
      rowDensity: parseEnum(
        StudioRowDensity.values,
        json['rowDensity'],
        StudioRowDensity.standard,
      ),
      eqPreset: parseEnum(
        LumaEqPreset.values,
        json['eqPreset'],
        LumaEqPreset.balanced,
      ),
      playbackRate: const [0.85, 1.0, 1.15].contains(rate) ? rate : 1.0,
      customAccent: rawAccent is int ? Color(rawAccent) : defaults.customAccent,
      dynamicAlbumAccent: json['dynamicAlbumAccent'] is bool
          ? json['dynamicAlbumAccent'] as bool
          : true,
    );
  }

  static const List<Color> accentSwatches = <Color>[
    Color(0xFFD2FF3A), // Luma Lime
    Color(0xFF38BDF8), // Electric Cyan
    Color(0xFFFB7185), // Hyper Coral
    Color(0xFFA78BFA), // Ultraviolet
    Color(0xFFFBBF24), // Amber Gold
    Color(0xFF34D399), // Fresh Mint
    Color(0xFFEF4444), // Crimson Pulse
    Color(0xFFF1F5F9), // Ice White
  ];

  static const List<StudioPreset> presets = <StudioPreset>[
    StudioPreset(
      id: 'cyber-neon',
      label: 'Cyber Neon',
      subtitle: 'Bordered · Neon · Wave',
      dynamicAlbumAccent: false,
      accentColor: Color(0xFFD2FF3A),
      surfaceTheme: SurfaceTheme.obsidian,
      cardFinish: CardFinish.bordered,
      coverFrame: CoverFrameStyle.squircle,
      cornerStyle: CornerStyle.soft,
      glowLevel: GlowLevel.neon,
      seekbarMode: StudioSeekbarMode.wave,
    ),
    StudioPreset(
      id: 'true-oled',
      label: 'True OLED',
      subtitle: 'Pure black · Sharp · Line',
      dynamicAlbumAccent: true,
      accentColor: Color(0xFFF1F5F9),
      surfaceTheme: SurfaceTheme.oled,
      cardFinish: CardFinish.glass,
      coverFrame: CoverFrameStyle.sharp,
      cornerStyle: CornerStyle.crisp,
      glowLevel: GlowLevel.subtle,
      seekbarMode: StudioSeekbarMode.clean,
    ),
    StudioPreset(
      id: 'analog-vinyl',
      label: 'Analog Vinyl',
      subtitle: 'Warm Vinyl · Disc · Bars',
      dynamicAlbumAccent: false,
      accentColor: Color(0xFFFBBF24),
      surfaceTheme: SurfaceTheme.vinyl,
      cardFinish: CardFinish.tinted,
      coverFrame: CoverFrameStyle.vinyl,
      cornerStyle: CornerStyle.pill,
      glowLevel: GlowLevel.vibrant,
      seekbarMode: StudioSeekbarMode.glow,
    ),
    StudioPreset(
      id: 'midnight-synth',
      label: 'Midnight Synth',
      subtitle: 'Deep indigo · Glass · Wave',
      dynamicAlbumAccent: false,
      accentColor: Color(0xFF38BDF8),
      surfaceTheme: SurfaceTheme.slate,
      cardFinish: CardFinish.glass,
      coverFrame: CoverFrameStyle.rounded,
      cornerStyle: CornerStyle.soft,
      glowLevel: GlowLevel.neon,
      seekbarMode: StudioSeekbarMode.wave,
    ),
    StudioPreset(
      id: 'crimson-velvet',
      label: 'Crimson Velvet',
      subtitle: 'Club maroon · Tinted · Bars',
      dynamicAlbumAccent: false,
      accentColor: Color(0xFFFB7185),
      surfaceTheme: SurfaceTheme.crimson,
      cardFinish: CardFinish.tinted,
      coverFrame: CoverFrameStyle.squircle,
      cornerStyle: CornerStyle.pill,
      glowLevel: GlowLevel.vibrant,
      seekbarMode: StudioSeekbarMode.glow,
    ),
    StudioPreset(
      id: 'aurora-adaptive',
      label: 'Aurora Adaptive',
      subtitle: 'Cover-tinted · Dynamic',
      dynamicAlbumAccent: true,
      accentColor: Color(0xFF34D399),
      surfaceTheme: SurfaceTheme.aurora,
      cardFinish: CardFinish.glass,
      coverFrame: CoverFrameStyle.rounded,
      cornerStyle: CornerStyle.soft,
      glowLevel: GlowLevel.neon,
      seekbarMode: StudioSeekbarMode.wave,
    ),
  ];

  static LumaVisualTheme of(BuildContext context) {
    final theme = Theme.of(context).extension<LumaVisualTheme>();
    assert(
      theme != null,
      'LumaVisualTheme must be attached to the active theme.',
    );
    return theme!;
  }

  Color resolveAccent(Color artworkAccent) =>
      dynamicAlbumAccent ? artworkAccent : customAccent;

  double get rowHeight => switch (rowDensity) {
    StudioRowDensity.standard => 64.0,
    StudioRowDensity.compact => 54.0,
  };

  double get rowCoverSize => switch (rowDensity) {
    StudioRowDensity.standard => 48.0,
    StudioRowDensity.compact => 40.0,
  };

  Color canvasColor(Color artworkAccent) {
    final base = switch (surfaceTheme) {
      SurfaceTheme.obsidian => const Color(0xFF090A0D),
      SurfaceTheme.oled => const Color(0xFF000000),
      SurfaceTheme.slate => const Color(0xFF060B1E),
      SurfaceTheme.vinyl => const Color(0xFF140D08),
      SurfaceTheme.crimson => const Color(0xFF15080D),
      SurfaceTheme.aurora => const Color(0xFF0D1418),
    };
    if (surfaceTheme == SurfaceTheme.aurora) {
      return Color.lerp(base, artworkAccent, .10)!;
    }
    return base;
  }

  Color surfaceColor(Color artworkAccent) {
    final base = switch (surfaceTheme) {
      SurfaceTheme.obsidian => const Color(0xFF12141A),
      SurfaceTheme.oled => const Color(0xFF07080B),
      SurfaceTheme.slate => const Color(0xFF0E1736),
      SurfaceTheme.vinyl => const Color(0xFF21160F),
      SurfaceTheme.crimson => const Color(0xFF241018),
      SurfaceTheme.aurora => const Color(0xFF162229),
    };
    if (surfaceTheme == SurfaceTheme.aurora) {
      return Color.lerp(base, artworkAccent, .12)!;
    }
    return base;
  }

  Color surfaceRaisedColor(Color artworkAccent) {
    final base = switch (surfaceTheme) {
      SurfaceTheme.obsidian => const Color(0xFF161922),
      SurfaceTheme.oled => const Color(0xFF0D0F14),
      SurfaceTheme.slate => const Color(0xFF132048),
      SurfaceTheme.vinyl => const Color(0xFF2B1C13),
      SurfaceTheme.crimson => const Color(0xFF2E1520),
      SurfaceTheme.aurora => const Color(0xFF1B2B34),
    };
    if (surfaceTheme == SurfaceTheme.aurora) {
      return Color.lerp(base, artworkAccent, .14)!;
    }
    return base;
  }

  double get cardRadius => switch (cornerStyle) {
    CornerStyle.soft => 12.0,
    CornerStyle.pill => 18.0,
    CornerStyle.crisp => 8.0,
  };

  double get controlRadius => switch (cornerStyle) {
    CornerStyle.soft => 10.0,
    CornerStyle.pill => 16.0,
    CornerStyle.crisp => 6.0,
  };

  double coverRadiusFor(double size) => switch (coverFrame) {
    CoverFrameStyle.sharp => 2.0,
    CoverFrameStyle.rounded => (size * .085).clamp(4.0, 14.0),
    CoverFrameStyle.squircle => (size * .22).clamp(6.0, 24.0),
    CoverFrameStyle.vinyl => size / 2,
  };

  Color cardSurfaceColor(Color artworkAccent) {
    final surface = surfaceColor(artworkAccent);
    final accent = resolveAccent(artworkAccent);
    return switch (cardFinish) {
      CardFinish.matte || CardFinish.bordered => surface,
      CardFinish.glass => surface.withValues(alpha: .76),
      CardFinish.tinted => Color.lerp(surface, accent, .14)!,
    };
  }

  ShapeBorder cardShape(Color artworkAccent, {bool selected = false}) {
    final accent = resolveAccent(artworkAccent);
    final side = switch (cardFinish) {
      CardFinish.matte =>
        selected
            ? BorderSide(color: accent.withValues(alpha: .18))
            : BorderSide.none,
      CardFinish.glass => BorderSide(
        color: Colors.white.withValues(alpha: selected ? .16 : .10),
      ),
      CardFinish.bordered => BorderSide(
        color: accent.withValues(alpha: selected ? .52 : .36),
        width: selected ? 1.3 : 1.1,
      ),
      CardFinish.tinted => BorderSide(
        color: accent.withValues(alpha: selected ? .24 : .16),
      ),
    };
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(cardRadius),
      side: side,
    );
  }

  double get glowOpacity => switch (glowLevel) {
    GlowLevel.off => 0.0,
    GlowLevel.subtle => 0.025,
    GlowLevel.vibrant => 0.055,
    GlowLevel.neon => 0.09,
  };

  BoxDecoration cardDecoration(Color artworkAccent) {
    final accent = resolveAccent(artworkAccent);
    final surface = surfaceColor(artworkAccent);
    final radius = BorderRadius.circular(cardRadius);
    return switch (cardFinish) {
      CardFinish.matte => BoxDecoration(color: surface, borderRadius: radius),
      CardFinish.glass => BoxDecoration(
        color: surface.withValues(alpha: .76),
        borderRadius: radius,
        border: Border.all(
          color: Colors.white.withValues(alpha: .10),
          width: 1,
        ),
      ),
      CardFinish.bordered => BoxDecoration(
        color: surface,
        borderRadius: radius,
        border: Border.all(color: accent.withValues(alpha: .36), width: 1.1),
      ),
      CardFinish.tinted => BoxDecoration(
        color: Color.lerp(surface, accent, .14),
        borderRadius: radius,
        border: Border.all(color: accent.withValues(alpha: .16), width: 1),
      ),
    };
  }

  LumaVisualTheme applyPreset(StudioPreset preset) => copyWith(
    surfaceTheme: preset.surfaceTheme,
    cardFinish: preset.cardFinish,
    coverFrame: preset.coverFrame,
    cornerStyle: preset.cornerStyle,
    glowLevel: preset.glowLevel,
    seekbarMode: preset.seekbarMode,
    customAccent: preset.accentColor,
    dynamicAlbumAccent: preset.dynamicAlbumAccent,
  );

  @override
  LumaVisualTheme copyWith({
    SurfaceTheme? surfaceTheme,
    CardFinish? cardFinish,
    CoverFrameStyle? coverFrame,
    CornerStyle? cornerStyle,
    GlowLevel? glowLevel,
    StudioSeekbarMode? seekbarMode,
    StudioRowDensity? rowDensity,
    LumaEqPreset? eqPreset,
    double? playbackRate,
    Color? customAccent,
    bool? dynamicAlbumAccent,
  }) => LumaVisualTheme(
    surfaceTheme: surfaceTheme ?? this.surfaceTheme,
    cardFinish: cardFinish ?? this.cardFinish,
    coverFrame: coverFrame ?? this.coverFrame,
    cornerStyle: cornerStyle ?? this.cornerStyle,
    glowLevel: glowLevel ?? this.glowLevel,
    seekbarMode: seekbarMode ?? this.seekbarMode,
    rowDensity: rowDensity ?? this.rowDensity,
    eqPreset: eqPreset ?? this.eqPreset,
    playbackRate: playbackRate ?? this.playbackRate,
    customAccent: customAccent ?? this.customAccent,
    dynamicAlbumAccent: dynamicAlbumAccent ?? this.dynamicAlbumAccent,
  );

  @override
  LumaVisualTheme lerp(covariant LumaVisualTheme? other, double t) {
    if (other == null) return this;
    return LumaVisualTheme(
      surfaceTheme: t < .5 ? surfaceTheme : other.surfaceTheme,
      cardFinish: t < .5 ? cardFinish : other.cardFinish,
      coverFrame: t < .5 ? coverFrame : other.coverFrame,
      cornerStyle: t < .5 ? cornerStyle : other.cornerStyle,
      glowLevel: t < .5 ? glowLevel : other.glowLevel,
      seekbarMode: t < .5 ? seekbarMode : other.seekbarMode,
      rowDensity: t < .5 ? rowDensity : other.rowDensity,
      eqPreset: t < .5 ? eqPreset : other.eqPreset,
      playbackRate: playbackRate + (other.playbackRate - playbackRate) * t,
      customAccent: Color.lerp(customAccent, other.customAccent, t)!,
      dynamicAlbumAccent: t < .5
          ? dynamicAlbumAccent
          : other.dynamicAlbumAccent,
    );
  }
}
