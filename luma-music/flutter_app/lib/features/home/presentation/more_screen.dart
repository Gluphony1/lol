import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/luma_theme.dart';
import '../../../core/theme/luma_visual_theme.dart';
import '../../player/presentation/now_playing_sheet.dart';

/// Preferences and account entry points for the More tab.
///
/// The parent owns application state and passes explicit values and actions;
/// this widget only renders the tab and its local visual controls.
class MoreScreen extends StatelessWidget {
  const MoreScreen({
    super.key,
    required this.topBar,
    required this.bottomPadding,
    required this.profileAvatar,
    required this.profileName,
    required this.accountLabel,
    required this.dynamicColorEnabled,
    required this.seekBarStyle,
    required this.compactRecentsEnabled,
    required this.segmentedCrossfadeEnabled,
    required this.artworkAccent,
    required this.onOpenAccount,
    required this.onDynamicColorChanged,
    required this.onSeekBarStyleChanged,
    required this.onCompactRecentsChanged,
    required this.onSegmentedCrossfadeChanged,
    required this.onOpenCommunity,
    required this.onOpenFeedback,
    required this.onOpenListenTogether,
    required this.onOpenAlbums,
    required this.onOpenArtists,
  });

  final Widget topBar;
  final double bottomPadding;
  final Widget profileAvatar;
  final String profileName;
  final String accountLabel;
  final bool dynamicColorEnabled;
  final SeekBarStyle seekBarStyle;
  final bool compactRecentsEnabled;
  final bool segmentedCrossfadeEnabled;
  final ValueListenable<Color> artworkAccent;
  final VoidCallback onOpenAccount;
  final ValueChanged<bool> onDynamicColorChanged;
  final ValueChanged<SeekBarStyle> onSeekBarStyleChanged;
  final ValueChanged<bool> onCompactRecentsChanged;
  final ValueChanged<bool> onSegmentedCrossfadeChanged;
  final VoidCallback onOpenCommunity;
  final VoidCallback onOpenFeedback;
  final VoidCallback onOpenListenTogether;
  final VoidCallback onOpenAlbums;
  final VoidCallback onOpenArtists;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      topBar,
      Expanded(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ValueListenableBuilder<Color>(
              valueListenable: artworkAccent,
              builder: (context, artworkColor, _) {
                final visualTheme = LumaVisualTheme.of(context);
                final accent = visualTheme.resolveAccent(artworkColor);
                final cardSurface = visualTheme.cardSurfaceColor(artworkColor);
                final cardShape = visualTheme.cardShape(accent);
                return ListView(
                  padding: EdgeInsets.fromLTRB(18, 8, 18, bottomPadding),
                  children: [
                    Text(
                      'More',
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.4,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Your listener, shared music, and playback.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    Material(
                      color: cardSurface,
                      shape: cardShape,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        customBorder: cardShape,
                        onTap: onOpenAccount,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              profileAvatar,
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      profileName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      accountLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Active listener · manage profiles and sync',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(color: LumaColors.muted),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: LumaColors.muted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    _sectionLabel(context, 'COMMUNITY'),
                    const SizedBox(height: 8),
                    _actionGroup(context, visualTheme, artworkColor),
                    const SizedBox(height: 20),
                    _sectionLabel(context, 'PLAYBACK & APPEARANCE'),
                    const SizedBox(height: 8),
                    Material(
                      color: cardSurface,
                      shape: cardShape,
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          _switchTile(
                            context: context,
                            icon: Icons.palette_outlined,
                            title: 'Dynamic color',
                            subtitle:
                                'Tint controls from the current album cover',
                            value: dynamicColorEnabled,
                            accent: accent,
                            onChanged: onDynamicColorChanged,
                          ),
                          _preferenceDivider(context),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.graphic_eq_rounded,
                                      color: accent,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Seek bar style',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium,
                                          ),
                                          Text(
                                            'Choose how playback progress is drawn',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    for (final style in SeekBarStyle.values) ...[
                                      if (style != SeekBarStyle.wave)
                                        const SizedBox(width: 8),
                                      Expanded(
                                        child: Material(
                                          color: seekBarStyle == style
                                              ? LumaColors.ink
                                              : LumaTokens.of(context).surface,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          clipBehavior: Clip.antiAlias,
                                          child: InkWell(
                                            onTap: () {
                                              HapticFeedback.selectionClick();
                                              onSeekBarStyleChanged(style);
                                            },
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 9,
                                                  ),
                                              child: Center(
                                                child: Text(
                                                  switch (style) {
                                                    SeekBarStyle.wave => 'Wave',
                                                    SeekBarStyle.bars => 'Bars',
                                                    SeekBarStyle.line => 'Line',
                                                  },
                                                  style: TextStyle(
                                                    color: seekBarStyle == style
                                                        ? Colors.black
                                                        : LumaColors.ink,
                                                    fontSize: 13,
                                                    fontWeight:
                                                        seekBarStyle == style
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                          _preferenceDivider(context),
                          _switchTile(
                            context: context,
                            icon: Icons.view_agenda_outlined,
                            title: 'Compact recents',
                            subtitle:
                                'Use compact rows in Browse · Recently played',
                            value: compactRecentsEnabled,
                            accent: accent,
                            onChanged: onCompactRecentsChanged,
                          ),
                          _preferenceDivider(context),
                          _switchTile(
                            context: context,
                            icon: Icons.compare_arrows_rounded,
                            title: 'Segmented crossfade',
                            subtitle: segmentedCrossfadeEnabled
                                ? 'DJ Mix blends the next track over 6 seconds'
                                : 'DJ Mix uses a short 0.9 second handoff',
                            value: segmentedCrossfadeEnabled,
                            accent: accent,
                            onChanged: onSegmentedCrossfadeChanged,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    _sectionLabel(context, 'EXPLORE'),
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cards = [
                          _hubCard(
                            context: context,
                            visualTheme: visualTheme,
                            artworkColor: artworkColor,
                            icon: Icons.album_outlined,
                            title: 'Albums',
                            subtitle: 'From your listening',
                            onTap: onOpenAlbums,
                          ),
                          _hubCard(
                            context: context,
                            visualTheme: visualTheme,
                            artworkColor: artworkColor,
                            icon: Icons.person_outline_rounded,
                            title: 'Artists',
                            subtitle: 'In your rotation',
                            onTap: onOpenArtists,
                          ),
                        ];
                        return constraints.maxWidth < 440
                            ? Column(
                                children: [
                                  cards[0],
                                  const SizedBox(height: 8),
                                  cards[1],
                                ],
                              )
                            : Row(
                                children: [
                                  Expanded(child: cards[0]),
                                  const SizedBox(width: 10),
                                  Expanded(child: cards[1]),
                                ],
                              );
                      },
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Playlists, likes, downloads, and music on this device are in Library.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ],
  );

  Widget _sectionLabel(BuildContext context, String label) => Text(
    label,
    style: Theme.of(context).textTheme.labelSmall
        ?.copyWith(letterSpacing: 1, fontWeight: FontWeight.w700),
  );

  Widget _switchTile({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required Color accent,
    required ValueChanged<bool> onChanged,
  }) => SwitchListTile.adaptive(
    value: value,
    onChanged: (next) {
      HapticFeedback.selectionClick();
      onChanged(next);
    },
    secondary: Icon(icon, color: LumaColors.muted),
    title: Text(title, style: Theme.of(context).textTheme.titleMedium),
    subtitle: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
    activeTrackColor: accent,
    activeThumbColor: LumaColors.onAccent(accent),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
  );

  Widget _preferenceDivider(BuildContext context) => Divider(
    height: 1,
    thickness: 1,
    indent: 54,
    endIndent: 12,
    color: LumaTokens.of(context).divider,
  );

  Widget _actionGroup(
    BuildContext context,
    LumaVisualTheme visualTheme,
    Color artworkColor,
  ) => Material(
    color: visualTheme.cardSurfaceColor(artworkColor),
    shape: visualTheme.cardShape(visualTheme.resolveAccent(artworkColor)),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        _actionTile(
          icon: Icons.public_rounded,
          title: 'Community',
          subtitle: 'Shared playlists',
          onTap: onOpenCommunity,
        ),
        _preferenceDivider(context),
        _actionTile(
          icon: Icons.feedback_outlined,
          title: 'Feedback',
          subtitle: 'Report an issue',
          onTap: onOpenFeedback,
        ),
        _preferenceDivider(context),
        _actionTile(
          icon: Icons.headphones_rounded,
          title: 'Listen together',
          subtitle: 'Join a friend or start a temporary room',
          onTap: onOpenListenTogether,
        ),
      ],
    ),
  );

  Widget _actionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 68),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 21, color: LumaColors.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: LumaColors.muted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: LumaColors.muted),
          ],
        ),
      ),
    ),
  );

  Widget _hubCard({
    required BuildContext context,
    required LumaVisualTheme visualTheme,
    required Color artworkColor,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => Material(
    color: visualTheme.cardSurfaceColor(artworkColor),
    shape: visualTheme.cardShape(visualTheme.resolveAccent(artworkColor)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      customBorder: visualTheme.cardShape(
        visualTheme.resolveAccent(artworkColor),
      ),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 82),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 21, color: LumaColors.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: LumaColors.muted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
