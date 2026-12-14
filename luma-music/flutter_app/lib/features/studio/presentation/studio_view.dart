import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
import '../../../core/theme/luma_visual_theme.dart';
import '../../library/presentation/track_cover.dart';

enum _StudioPreviewTab { appLook, rowsCards, player }

/// Interactive personalization studio for surface themes, card finishes,
/// cover shapes, accent colors, seekbar styles, and playback speed/EQ.
class StudioView extends StatefulWidget {
  const StudioView({
    super.key,
    required this.topBar,
    required this.bottomPadding,
    required this.visualTheme,
    required this.artworkAccent,
    required this.currentTrack,
    required this.sampleTracks,
    required this.isPlaying,
    required this.onThemeChanged,
    required this.onResetDefaults,
  });

  final Widget topBar;
  final double bottomPadding;
  final LumaVisualTheme visualTheme;
  final Color artworkAccent;
  final Track? currentTrack;
  final List<Track> sampleTracks;
  final bool isPlaying;
  final ValueChanged<LumaVisualTheme> onThemeChanged;
  final VoidCallback onResetDefaults;

  @override
  State<StudioView> createState() => _StudioViewState();
}

class _StudioViewState extends State<StudioView> {
  _StudioPreviewTab _previewTab = _StudioPreviewTab.appLook;
  late final TextEditingController _hexController;

  @override
  void initState() {
    super.initState();
    _hexController = TextEditingController(
      text: _colorToHex(widget.visualTheme.customAccent),
    );
  }

  @override
  void didUpdateWidget(covariant StudioView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextHex = _colorToHex(widget.visualTheme.customAccent);
    if (oldWidget.visualTheme.customAccent != widget.visualTheme.customAccent &&
        _hexController.text.toUpperCase() != nextHex) {
      _hexController.text = nextHex;
    }
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  static String _colorToHex(Color color) {
    final rgb = color.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  static Color? _parseHex(String raw) {
    final cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length != 6) return null;
    final value = int.tryParse(cleaned, radix: 16);
    if (value == null) return null;
    return Color(0xFF000000 | value);
  }

  Future<void> _openAccentWheel(LumaVisualTheme theme) async {
    final color = await showDialog<Color>(
      context: context,
      builder: (_) => _AccentWheelDialog(initialColor: theme.customAccent),
    );
    if (color == null || !mounted) return;
    _hexController.text = _colorToHex(color);
    _applyTheme(theme.copyWith(customAccent: color, dynamicAlbumAccent: false));
  }

  void _applyTheme(LumaVisualTheme next) {
    unawaited(HapticFeedback.selectionClick());
    widget.onThemeChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.visualTheme;
    final activeAccent = theme.resolveAccent(widget.artworkAccent);
    final previewTrack =
        widget.currentTrack ??
        (widget.sampleTracks.isNotEmpty
            ? widget.sampleTracks.first
            : const Track(
                id: 'studio-sample',
                title: 'Midnight Telemetry',
                artist: 'Luma Audio',
                album: 'Studio Sessions',
                year: '2025',
                genre: 'Electronic',
                durationSeconds: 214,
                cover: '',
                source: 'catalog',
                uri: '',
              ));

    return CustomScrollView(
      key: const PageStorageKey('studio'),
      slivers: [
        SliverToBoxAdapter(child: widget.topBar),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Studio',
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.4,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Colors, cards, and player look.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Material(
                  color: LumaTokens.of(context).surfaceRaised,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      unawaited(HapticFeedback.lightImpact());
                      widget.onResetDefaults();
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.restart_alt_rounded, size: 16),
                          SizedBox(width: 5),
                          Text(
                            'Reset',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: _StudioPreviewHeaderDelegate(
            height: 186,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
              child: _livePreviewCard(
                context,
                theme,
                activeAccent,
                previewTrack,
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(18, 8, 18, widget.bottomPadding),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              if (_previewTab == _StudioPreviewTab.appLook) ...[
                const SizedBox(height: 16),
                _settingGroup(
                  context,
                  theme: theme,
                  title: 'Quick themes',
                  description:
                      'One-tap styles for backgrounds, cards, and player.',
                  child: _presetsGrid(context, theme, activeAccent),
                ),
                const SizedBox(height: 14),
                _settingGroup(
                  context,
                  theme: theme,
                  title: 'App background',
                  description:
                      'Changes surfaces and panels throughout Luma.',
                  child: _surfaceSelector(context, theme, activeAccent),
                ),
                const SizedBox(height: 14),
                _sectionHeader(
                  context,
                  'Accent color',
                  description:
                      'Sets the accent used by controls and playback progress.',
                ),
                const SizedBox(height: 10),
                _accentControls(context, theme, activeAccent),
              ],
              if (_previewTab == _StudioPreviewTab.appLook ||
                  _previewTab == _StudioPreviewTab.rowsCards) ...[
                const SizedBox(height: 14),
                _settingGroup(
                  context,
                  theme: theme,
                  title: 'Card finish',
                  description:
                      'Changes the fill of cards and song rows.',
                  child: _segmentedChips<CardFinish>(
                    values: CardFinish.values,
                    selected: theme.cardFinish,
                    accent: activeAccent,
                    labelOf: (v) => switch (v) {
                      CardFinish.matte => 'Matte',
                      CardFinish.glass => 'Glass',
                      CardFinish.bordered => 'Bordered',
                      CardFinish.tinted => 'Tinted',
                    },
                    onSelected: (v) => _applyTheme(theme.copyWith(cardFinish: v)),
                  ),
                ),
              ],
              if (_previewTab == _StudioPreviewTab.rowsCards ||
                  _previewTab == _StudioPreviewTab.player) ...[
                const SizedBox(height: 14),
                _settingGroup(
                  context,
                  theme: theme,
                  title: 'Cover frame',
                  description:
                      'Changes artwork corners across rows, cards, and player.',
                  child: _segmentedChips<CoverFrameStyle>(
                    values: CoverFrameStyle.values,
                    selected: theme.coverFrame,
                    accent: activeAccent,
                    labelOf: (v) => switch (v) {
                      CoverFrameStyle.rounded => 'Rounded',
                      CoverFrameStyle.sharp => 'Sharp',
                      CoverFrameStyle.squircle => 'Squircle',
                      CoverFrameStyle.vinyl => 'Vinyl',
                    },
                    onSelected: (v) => _applyTheme(theme.copyWith(coverFrame: v)),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _settingGroup(
                context,
                theme: theme,
                title: 'Corner geometry',
                description: 'Sets the corner shape used by panels and buttons.',
                child: _segmentedChips<CornerStyle>(
                  values: CornerStyle.values,
                  selected: theme.cornerStyle,
                  accent: activeAccent,
                  labelOf: (v) => switch (v) {
                    CornerStyle.soft => 'Soft',
                    CornerStyle.pill => 'Pill',
                    CornerStyle.crisp => 'Crisp',
                  },
                  onSelected: (v) => _applyTheme(theme.copyWith(cornerStyle: v)),
                ),
              ),
              if (_previewTab == _StudioPreviewTab.player) ...[
                const SizedBox(height: 14),
                _settingGroup(
                  context,
                  theme: theme,
                  title: 'Player backdrop',
                  description:
                      'Sets how softly artwork tint appears in Now Playing.',
                  child: _segmentedChips<GlowLevel>(
                    values: GlowLevel.values,
                    selected: theme.glowLevel,
                    accent: activeAccent,
                    labelOf: (v) => switch (v) {
                      GlowLevel.off => 'Off',
                      GlowLevel.subtle => 'Subtle',
                      GlowLevel.vibrant => 'Vibrant',
                      GlowLevel.neon => 'Neon',
                    },
                    onSelected: (v) => _applyTheme(theme.copyWith(glowLevel: v)),
                  ),
                ),
                const SizedBox(height: 14),
                _settingGroup(
                  context,
                  theme: theme,
                  title: 'Seek bar style',
                  description:
                      'Changes the progress line in mini and full players.',
                  child: _segmentedChips<StudioSeekbarMode>(
                    values: StudioSeekbarMode.values,
                    selected: theme.seekbarMode,
                    accent: activeAccent,
                    labelOf: (v) => switch (v) {
                      StudioSeekbarMode.wave => 'Wave',
                      StudioSeekbarMode.glow => 'Bars',
                      StudioSeekbarMode.clean => 'Line',
                    },
                    onSelected: (v) =>
                        _applyTheme(theme.copyWith(seekbarMode: v)),
                  ),
                ),
              ],
              if (_previewTab == _StudioPreviewTab.rowsCards) ...[
                const SizedBox(height: 14),
                _settingGroup(
                  context,
                  theme: theme,
                  title: 'Library row density',
                  description: 'Changes song row height in Library.',
                  child: _segmentedChips<StudioRowDensity>(
                    values: StudioRowDensity.values,
                    selected: theme.rowDensity,
                    accent: activeAccent,
                    labelOf: (v) => switch (v) {
                      StudioRowDensity.standard => 'Standard (64px)',
                      StudioRowDensity.compact => 'Compact (54px)',
                    },
                    onSelected: (v) => _applyTheme(theme.copyWith(rowDensity: v)),
                  ),
                ),
              ],
              if (_previewTab == _StudioPreviewTab.player) ...[
                const SizedBox(height: 14),
                _settingGroup(
                  context,
                  theme: theme,
                  title: 'Playback speed',
                  description: 'Sets the speed used when playing tracks.',
                  child: _segmentedChips<double>(
                    values: const <double>[0.85, 1.0, 1.15, 1.25],
                    selected: theme.playbackRate,
                    accent: activeAccent,
                    labelOf: (v) => '${v.toStringAsFixed(v == 1 ? 0 : 2)}×',
                    onSelected: (v) =>
                        _applyTheme(theme.copyWith(playbackRate: v)),
                  ),
                ),
                const SizedBox(height: 14),
                _settingGroup(
                  context,
                  theme: theme,
                  title: 'Equalizer preset',
                  description: 'Selects the sound profile applied during playback.',
                  child: _segmentedChips<LumaEqPreset>(
                    values: LumaEqPreset.values,
                    selected: theme.eqPreset,
                    accent: activeAccent,
                    labelOf: (v) => switch (v) {
                      LumaEqPreset.balanced => 'Flat',
                      LumaEqPreset.bass => 'Bass+',
                      LumaEqPreset.vocal => 'Vocal',
                      LumaEqPreset.club => 'Club',
                    },
                    onSelected: (v) => _applyTheme(theme.copyWith(eqPreset: v)),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                height: 46,
                child: Material(
                  color: LumaTokens.of(context).surfaceRaised,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () async {
                      unawaited(HapticFeedback.selectionClick());
                      final payload = jsonEncode(<String, Object>{
                        'version': 1,
                        'surface': theme.surfaceTheme.name,
                        'cardFinish': theme.cardFinish.name,
                        'coverFrame': theme.coverFrame.name,
                        'cornerStyle': theme.cornerStyle.name,
                        'glowLevel': theme.glowLevel.name,
                        'seekbarMode': theme.seekbarMode.name,
                        'rowDensity': theme.rowDensity.name,
                        'eqPreset': theme.eqPreset.name,
                        'playbackRate': theme.playbackRate,
                        'customAccent': _colorToHex(theme.customAccent),
                        'dynamicAlbumAccent': theme.dynamicAlbumAccent,
                      });
                      await Clipboard.setData(
                        ClipboardData(text: 'luma-theme:$payload'),
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(content: Text('Studio preset copied')),
                        );
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.copy_rounded, size: 17),
                        SizedBox(width: 8),
                        Text(
                          'Copy Studio theme preset',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }

  Widget _settingGroup(
    BuildContext context, {
    required LumaVisualTheme theme,
    required String title,
    required String description,
    required Widget child,
  }) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: theme.surfaceColor(widget.artworkAccent),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(context, title, description: description),
        const SizedBox(height: 10),
        child,
      ],
    ),
  );

  Widget _sectionHeader(
    BuildContext context,
    String title, {
    required String description,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 2),
      Text(
        description,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: LumaColors.muted),
      ),
    ],
  );

  Widget _livePreviewCard(
    BuildContext context,
    LumaVisualTheme theme,
    Color activeAccent,
    Track previewTrack,
  ) {
    final cardDecoration = theme.cardDecoration(widget.artworkAccent);
    final titleStyle = Theme.of(context).textTheme.labelLarge;
    final artistStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: LumaColors.muted);

    return Container(
      decoration: BoxDecoration(
        color: theme.surfaceColor(widget.artworkAccent),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.white.withValues(alpha: .08),
          width: 0.6,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.visibility_outlined, size: 16),
              const SizedBox(width: 6),
              Text(
                'Live preview',
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              Text(
                'Editing ${switch (_previewTab) {
                  _StudioPreviewTab.appLook => 'App look',
                  _StudioPreviewTab.rowsCards => 'Rows & cards',
                  _StudioPreviewTab.player => 'Player',
                }}',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: LumaColors.muted),
              ),
            ],
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: 32,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final tab in _StudioPreviewTab.values) ...[
                    if (tab != _StudioPreviewTab.appLook)
                      const SizedBox(width: 6),
                    Material(
                      color: _previewTab == tab
                          ? LumaColors.ink
                          : Colors.white.withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(8),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => setState(() => _previewTab = tab),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: Text(
                            switch (tab) {
                              _StudioPreviewTab.appLook => 'App look',
                              _StudioPreviewTab.rowsCards => 'Rows & cards',
                              _StudioPreviewTab.player => 'Player',
                            },
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: _previewTab == tab
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: _previewTab == tab
                                  ? Colors.black
                                  : LumaColors.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 3),
          SizedBox(
            height: 62,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: switch (_previewTab) {
                _StudioPreviewTab.appLook => Container(
                  key: const ValueKey('preview-app'),
                  decoration: cardDecoration,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  child: Row(
                    children: [
                      TrackCover(
                        track: previewTrack,
                        size: 48,
                        radius: theme.coverRadiusFor(48),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              previewTrack.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: titleStyle,
                            ),
                            Text(
                              previewTrack.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: artistStyle,
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.favorite_border_rounded,
                        color: LumaColors.muted,
                      ),
                      const SizedBox(width: 8),
                      Icon(Icons.play_arrow_rounded, color: activeAccent),
                    ],
                  ),
                ),
                _StudioPreviewTab.rowsCards => Row(
                  key: const ValueKey('preview-rows'),
                  children: [
                    Expanded(
                      child: _previewTrackTile(
                        context,
                        theme,
                        activeAccent,
                        previewTrack,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _previewTrackTile(
                        context,
                        theme,
                        activeAccent,
                        widget.sampleTracks.length > 1
                            ? widget.sampleTracks[1]
                            : previewTrack,
                      ),
                    ),
                  ],
                ),
                _StudioPreviewTab.player => Container(
                  key: const ValueKey('preview-player'),
                  decoration: cardDecoration,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  child: Row(
                    children: [
                      TrackCover(
                        track: previewTrack,
                        size: 48,
                        radius: theme.coverRadiusFor(48),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              previewTrack.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: titleStyle,
                            ),
                            Text(
                              previewTrack.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: artistStyle,
                            ),
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: .46,
                                minHeight:
                                    theme.seekbarMode == StudioSeekbarMode.clean
                                    ? 2
                                    : 4,
                                color: activeAccent,
                                backgroundColor: LumaColors.border,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: activeAccent.withValues(
                            alpha: theme.glowOpacity < .12
                                ? .12
                                : theme.glowOpacity,
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Icon(
                          widget.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: activeAccent,
                        ),
                      ),
                    ],
                  ),
                ),
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewTrackTile(
    BuildContext context,
    LumaVisualTheme theme,
    Color accent,
    Track track,
  ) => Container(
    decoration: theme.cardDecoration(widget.artworkAccent),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
    child: Row(
      children: [
        TrackCover(track: track, size: 38, radius: theme.coverRadiusFor(38)),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                track.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: LumaColors.muted),
              ),
            ],
          ),
        ),
        Icon(Icons.graphic_eq_rounded, size: 15, color: accent),
      ],
    ),
  );

  Widget _presetsGrid(
    BuildContext context,
    LumaVisualTheme theme,
    Color activeAccent,
  ) => GridView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    itemCount: LumaVisualTheme.presets.length,
    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 2,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      mainAxisExtent: 74,
    ),
    itemBuilder: (context, index) {
      final preset = LumaVisualTheme.presets[index];
      final selected =
          theme.surfaceTheme == preset.surfaceTheme &&
          theme.cardFinish == preset.cardFinish &&
          theme.coverFrame == preset.coverFrame &&
          theme.cornerStyle == preset.cornerStyle &&
          theme.glowLevel == preset.glowLevel &&
          theme.seekbarMode == preset.seekbarMode &&
          theme.dynamicAlbumAccent == preset.dynamicAlbumAccent &&
          theme.customAccent.toARGB32() == preset.accentColor.toARGB32();
      return Material(
        color: theme.surfaceColor(widget.artworkAccent),
        borderRadius: BorderRadius.circular(theme.controlRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          splashFactory: InkSparkle.splashFactory,
          onTap: () => _applyTheme(theme.applyPreset(preset)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(theme.controlRadius),
              border: Border.all(
                color: selected ? activeAccent : LumaColors.border,
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: preset.accentColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        preset.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      Text(
                        preset.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(fontSize: 10),
                      ),
                    ],
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: activeAccent,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _surfaceSelector(
    BuildContext context,
    LumaVisualTheme theme,
    Color activeAccent,
  ) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final option in SurfaceTheme.values)
        Builder(
          builder: (context) {
            final selected = theme.surfaceTheme == option;
            final label = switch (option) {
              SurfaceTheme.obsidian => 'Obsidian',
              SurfaceTheme.oled => 'Pure OLED',
              SurfaceTheme.slate => 'Midnight',
              SurfaceTheme.vinyl => 'Warm Vinyl',
              SurfaceTheme.crimson => 'Velvet Club',
              SurfaceTheme.aurora => 'Aurora Tint',
            };
            final swatch = theme
                .copyWith(surfaceTheme: option)
                .canvasColor(widget.artworkAccent);
            return Material(
              color: selected
                  ? LumaColors.ink
                  : theme.canvasColor(widget.artworkAccent),
              borderRadius: BorderRadius.circular(8),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () =>
                    _applyTheme(theme.copyWith(surfaceTheme: option)),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(backgroundColor: swatch, radius: 6),
                      const SizedBox(width: 7),
                      Text(
                        label,
                        style: TextStyle(
                          color: selected ? Colors.black : LumaColors.ink,
                          fontSize: 12.5,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
    ],
  );

  Widget _accentControls(
    BuildContext context,
    LumaVisualTheme theme,
    Color activeAccent,
  ) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: theme.surfaceColor(widget.artworkAccent),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Dynamic cover accent'),
          subtitle: const Text('Following active album artwork'),
          value: theme.dynamicAlbumAccent,
          activeThumbColor: activeAccent,
          onChanged: (v) => _applyTheme(theme.copyWith(dynamicAlbumAccent: v)),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final swatch in LumaVisualTheme.accentSwatches)
              Builder(
                builder: (context) {
                  final selected =
                      !theme.dynamicAlbumAccent &&
                      theme.customAccent.toARGB32() == swatch.toARGB32();
                  return GestureDetector(
                    onTap: () => _applyTheme(
                      theme.copyWith(
                        customAccent: swatch,
                        dynamicAlbumAccent: false,
                      ),
                    ),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: swatch,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? LumaColors.ink : Colors.transparent,
                          width: 2.2,
                        ),
                      ),
                      child: selected
                          ? Icon(
                              Icons.check_rounded,
                              size: 14,
                              color: LumaColors.onAccent(swatch),
                            )
                          : null,
                    ),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Text(
              'Custom accent swatch',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const Spacer(),
            Material(
              color: theme.canvasColor(widget.artworkAccent),
              borderRadius: BorderRadius.circular(8),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _openAccentWheel(theme),
                borderRadius: BorderRadius.circular(8),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.color_lens_outlined, size: 16),
                      SizedBox(width: 6),
                      Text(
                        'Hex wheel',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _hexController,
                decoration: const InputDecoration(
                  labelText: 'Custom Hex (#RRGGBB)',
                  isDense: true,
                ),
                onSubmitted: (raw) {
                  final parsed = _parseHex(raw);
                  if (parsed != null) {
                    _applyTheme(
                      theme.copyWith(
                        customAccent: parsed,
                        dynamicAlbumAccent: false,
                      ),
                    );
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: () {
                final parsed = _parseHex(_hexController.text);
                if (parsed != null) {
                  _applyTheme(
                    theme.copyWith(
                      customAccent: parsed,
                      dynamicAlbumAccent: false,
                    ),
                  );
                }
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _segmentedChips<T>({
    required List<T> values,
    required T selected,
    required Color accent,
    required String Function(T) labelOf,
    required ValueChanged<T> onSelected,
  }) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final value in values)
        Material(
          color: value == selected
              ? LumaColors.ink
              : Colors.white.withValues(alpha: .07),
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onSelected(value),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Text(
                labelOf(value),
                style: TextStyle(
                  color: value == selected ? Colors.black : LumaColors.ink,
                  fontSize: 12.5,
                  fontWeight:
                      value == selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _StudioPreviewHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _StudioPreviewHeaderDelegate({
    required this.child,
    required this.height,
  });

  final Widget child;
  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => ColoredBox(
    color: LumaTokens.of(context).canvas,
    child: ClipRect(child: SizedBox.expand(child: child)),
  );

  @override
  bool shouldRebuild(covariant _StudioPreviewHeaderDelegate oldDelegate) =>
      child != oldDelegate.child || height != oldDelegate.height;
}

class _AccentWheelDialog extends StatefulWidget {
  const _AccentWheelDialog({required this.initialColor});

  final Color initialColor;

  @override
  State<_AccentWheelDialog> createState() => _AccentWheelDialogState();
}

class _AccentWheelDialogState extends State<_AccentWheelDialog> {
  late Color _selectedColor = widget.initialColor;

  void _pickHue(Offset position, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final delta = position - center;
    final angle = (math.atan2(delta.dy, delta.dx) * 180 / math.pi + 90) % 360;
    final current = HSVColor.fromColor(_selectedColor);
    setState(() {
      _selectedColor = current
          .withHue(angle < 0 ? angle + 360 : angle)
          .withSaturation(math.max(current.saturation, .85))
          .withValue(math.max(current.value, .9))
          .toColor();
    });
  }

  @override
  Widget build(BuildContext context) {
    final hsv = HSVColor.fromColor(_selectedColor);
    final hex = (_selectedColor.toARGB32() & 0xFFFFFF)
        .toRadixString(16)
        .padLeft(6, '0')
        .toUpperCase();
    return AlertDialog(
      title: const Text('Pick any custom hex color'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 224,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, constraints.maxHeight);
                return GestureDetector(
                  onPanDown: (event) => _pickHue(event.localPosition, size),
                  onPanUpdate: (event) => _pickHue(event.localPosition, size),
                  child: CustomPaint(
                    painter: _AccentHueWheelPainter(
                      hue: hsv.hue,
                      selectedColor: _selectedColor,
                      surfaceColor: Theme.of(context).colorScheme.surface,
                      outlineColor: Theme.of(context).colorScheme.onSurface,
                    ),
                    child: Center(
                      child: Container(
                        width: 78,
                        height: 78,
                        decoration: BoxDecoration(
                          color: _selectedColor,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Theme.of(context).colorScheme.surface,
                            width: 4,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Text('#$hex', style: Theme.of(context).textTheme.labelLarge),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_selectedColor),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _AccentHueWheelPainter extends CustomPainter {
  const _AccentHueWheelPainter({
    required this.hue,
    required this.selectedColor,
    required this.surfaceColor,
    required this.outlineColor,
  });

  final double hue;
  final Color selectedColor;
  final Color surfaceColor;
  final Color outlineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 20;
    final hueStops = List<Color>.generate(
      13,
      (index) => HSVColor.fromAHSV(1, index * 30.0, 1, 1).toColor(),
    );
    final wheelPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 28
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        colors: hueStops,
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, wheelPaint);

    final angle = (hue - 90) * math.pi / 180;
    final handle = center + Offset(math.cos(angle), math.sin(angle)) * radius;
    canvas.drawCircle(handle, 17, Paint()..color = surfaceColor);
    canvas.drawCircle(handle, 12, Paint()..color = selectedColor);
    canvas.drawCircle(
      handle,
      12,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = outlineColor,
    );
  }

  @override
  bool shouldRepaint(covariant _AccentHueWheelPainter oldDelegate) =>
      oldDelegate.hue != hue ||
      oldDelegate.selectedColor != selectedColor ||
      oldDelegate.surfaceColor != surfaceColor ||
      oldDelegate.outlineColor != outlineColor;
}
