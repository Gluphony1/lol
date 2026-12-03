import 'package:flutter/material.dart';

import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
import '../../../core/theme/luma_visual_theme.dart';
import '../../library/presentation/track_cover.dart';

/// Recent history presentation, kept independent from the home coordinator.
class RecentTracksSection extends StatelessWidget {
  const RecentTracksSection({
    super.key,
    required this.tracks,
    required this.historyCount,
    required this.current,
    required this.isPlaying,
    required this.preparingTrackId,
    required this.browse,
    required this.compact,
    required this.shuffled,
    required this.timeLabel,
    required this.onPlay,
    required this.onOpenAll,
    required this.onCompactChanged,
    required this.onShuffleChanged,
  });

  final List<Track> tracks;
  final int historyCount;
  final Track? current;
  final bool isPlaying;
  final String? preparingTrackId;
  final bool browse;
  final bool compact;
  final bool shuffled;
  final String Function(Track) timeLabel;
  final ValueChanged<Track> onPlay;
  final VoidCallback onOpenAll;
  final ValueChanged<bool> onCompactChanged;
  final ValueChanged<bool> onShuffleChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Recently played',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 3),
                Text(
                  browse && shuffled
                      ? 'Shuffled from your listening history'
                      : 'Your latest listening, newest first',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (historyCount > 0)
            TextButton(
              onPressed: onOpenAll,
              child: Text('All history · $historyCount'),
            ),
        ],
      ),
      const SizedBox(height: 8),
      if (browse) ...[
        Row(
          children: [
            Expanded(
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Standard')),
                  ButtonSegment(value: true, label: Text('Compact')),
                ],
                selected: {compact},
                onSelectionChanged: (selection) {
                  if (selection.isNotEmpty) onCompactChanged(selection.first);
                },
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: shuffled ? 'Show latest first' : 'Shuffle recent picks',
              onPressed: () => onShuffleChanged(!shuffled),
              icon: Icon(
                shuffled ? Icons.sort_rounded : Icons.shuffle_rounded,
                size: 20,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
      ],
      if (tracks.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 22),
          child: Text(
            'Songs you play will appear here.',
            style: TextStyle(color: LumaColors.muted, fontSize: 13),
          ),
        )
      else
        AnimatedSize(
          duration: LumaMotion.duration(context, LumaMotion.ui),
          curve: LumaMotion.enterCurve,
          alignment: Alignment.topCenter,
          child: Column(
            children: [
              for (var index = 0; index < tracks.length; index++)
                compact
                    ? _CompactRecentRow(
                        track: tracks[index],
                        current: current,
                        isPlaying: isPlaying,
                        isPreparing: preparingTrackId == tracks[index].id,
                        accent: LumaTokens.of(context).playbackAccent,
                        onTap: () => onPlay(tracks[index]),
                      )
                    : _TimelineRecentRow(
                        track: tracks[index],
                        index: index,
                        isLast: index == tracks.length - 1,
                        current: current,
                        isPlaying: isPlaying,
                        isPreparing: preparingTrackId == tracks[index].id,
                        accent: LumaTokens.of(context).playbackAccent,
                        timeLabel: timeLabel(tracks[index]),
                        onTap: () => onPlay(tracks[index]),
                      ),
            ],
          ),
        ),
    ],
  );
}

class _CompactRecentRow extends StatelessWidget {
  const _CompactRecentRow({
    required this.track,
    required this.current,
    required this.isPlaying,
    required this.isPreparing,
    required this.accent,
    required this.onTap,
  });

  final Track track;
  final Track? current;
  final bool isPlaying;
  final bool isPreparing;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isCurrent = current?.id == track.id;
    final visualTheme = LumaVisualTheme.of(context);
    final rowShape = visualTheme.cardShape(accent, selected: isCurrent);
    return Column(
      children: [
        Material(
          color: isCurrent
              ? LumaTokens.of(context).surfaceRaised
              : Colors.transparent,
          shape: rowShape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: rowShape,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: 40,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          TrackCover(track: track, size: 40, radius: 4),
                          if (isCurrent && !isPreparing)
                            CoverEqualizerOverlay(
                              isPlaying: isPlaying,
                              accent: accent,
                              radius: 4,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(color: isCurrent ? accent : null),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (!isCurrent)
                      const Icon(
                        Icons.play_arrow_rounded,
                        size: 19,
                        color: LumaColors.muted,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(left: 58),
          child: Divider(height: 1, thickness: .5),
        ),
      ],
    );
  }
}

class _TimelineRecentRow extends StatelessWidget {
  const _TimelineRecentRow({
    required this.track,
    required this.index,
    required this.isLast,
    required this.current,
    required this.isPlaying,
    required this.isPreparing,
    required this.accent,
    required this.timeLabel,
    required this.onTap,
  });

  final Track track;
  final int index;
  final bool isLast;
  final Track? current;
  final bool isPlaying;
  final bool isPreparing;
  final Color accent;
  final String timeLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isCurrent = current?.id == track.id;
    final visualTheme = LumaVisualTheme.of(context);
    final rowShape = visualTheme.cardShape(accent, selected: isCurrent);
    return Material(
      color: Colors.transparent,
      shape: rowShape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: rowShape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: SizedBox(
            height: 68,
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned(
                        top: index == 0 ? 34 : 0,
                        bottom: isLast ? 34 : 0,
                        child: Container(width: 1, color: LumaColors.border),
                      ),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: LumaColors.muted,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox.square(
                  dimension: 44,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      TrackCover(track: track, size: 44, radius: 4),
                      if (isCurrent && !isPreparing)
                        CoverEqualizerOverlay(
                          isPlaying: isPlaying,
                          accent: accent,
                          radius: 4,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isCurrent ? accent : LumaColors.ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        track.artist,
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
                const SizedBox(width: 8),
                SizedBox(
                  width: 82,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        timeLabel,
                        maxLines: 2,
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          color: LumaColors.muted,
                          fontSize: 9,
                        ),
                      ),
                      const SizedBox(height: 3),
                      if (!isCurrent)
                        const Icon(
                          Icons.play_arrow_rounded,
                          color: LumaColors.muted,
                          size: 19,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
