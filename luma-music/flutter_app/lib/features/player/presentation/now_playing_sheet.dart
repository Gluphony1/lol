import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';

class NowPlayingSheet extends StatefulWidget {
  final AudioPlayer player;
  final Track Function() track;
  final bool Function() liked;
  final VoidCallback onLike;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final bool Function() shuffle;
  final bool Function() repeat;
  final VoidCallback onShuffle;
  final VoidCallback onRepeat;
  final List<Map<String, dynamic>> Function() lyrics;
  final Future<void> Function() loadLyrics;
  final double Function() volume;
  final ValueChanged<double> onVolume;
  final bool initialLyrics;

  const NowPlayingSheet({
    super.key,
    required this.player,
    required this.track,
    required this.liked,
    required this.onLike,
    required this.onPrevious,
    required this.onNext,
    required this.shuffle,
    required this.repeat,
    required this.onShuffle,
    required this.onRepeat,
    required this.lyrics,
    required this.loadLyrics,
    required this.volume,
    required this.onVolume,
    required this.initialLyrics,
  });

  @override
  State<NowPlayingSheet> createState() => _NowPlayingSheetState();
}

String _formatDuration(Duration value) {
  final minutes = value.inMinutes;
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

class _NowPlayingSheetState extends State<NowPlayingSheet> {
  bool showLyrics = false;

  @override
  void initState() {
    super.initState();
    showLyrics = widget.initialLyrics;
    if (showLyrics) {
      widget.loadLyrics().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return StatefulBuilder(
      builder: (context, refresh) {
        final track = widget.track();
        return Container(
          height: MediaQuery.sizeOf(context).height,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF15343D),
                Color(0xFF171624),
                LumaColors.background,
              ],
            ),
          ),
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxHeight < 720;
                final coverSize = min(
                  MediaQuery.sizeOf(context).width - 44,
                  compact ? constraints.maxHeight * .40 : 390,
                ).toDouble();
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 22),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 31,
                            ),
                          ),
                          const Expanded(
                            child: Column(
                              children: [
                                Text(
                                  'REPRODUCIENDO',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.6,
                                  ),
                                ),
                                Text(
                                  'Luma Music',
                                  style: TextStyle(
                                    color: LumaColors.muted,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () {},
                            icon: const Icon(Icons.more_vert_rounded),
                          ),
                        ],
                      ),
                      SizedBox(height: compact ? 8 : 24),
                      Hero(
                        tag: 'cover-${track.id}',
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(28),
                          child: Container(
                            width: coverSize,
                            height: coverSize,
                            color: LumaColors.surface,
                            child: track.cover.isEmpty
                                ? const Icon(
                                    Icons.music_note_rounded,
                                    size: 70,
                                    color: LumaColors.cyan,
                                  )
                                : Image.network(track.cover, fit: BoxFit.cover),
                          ),
                        ),
                      ),
                      SizedBox(height: compact ? 12 : 24),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -.8,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: LumaColors.muted,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () {
                              widget.onLike();
                              refresh(() {});
                            },
                            icon: Icon(
                              widget.liked()
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: widget.liked()
                                  ? LumaColors.lime
                                  : Colors.white,
                              size: 27,
                            ),
                          ),
                        ],
                      ),
                      StreamBuilder<Duration>(
                        stream: widget.player.positionStream,
                        builder: (_, positionSnapshot) {
                          final position =
                              positionSnapshot.data ?? Duration.zero;
                          final duration =
                              widget.player.duration ??
                              Duration(seconds: track.durationSeconds);
                          final maxMs = max(
                            1,
                            duration.inMilliseconds,
                          ).toDouble();
                          return Column(
                            children: [
                              Slider(
                                value: min(
                                  position.inMilliseconds.toDouble(),
                                  maxMs,
                                ),
                                max: maxMs,
                                onChanged: (value) => widget.player.seek(
                                  Duration(milliseconds: value.round()),
                                ),
                                activeColor: LumaColors.lime,
                                inactiveColor: Colors.white24,
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      _formatDuration(position),
                                      style: const TextStyle(
                                        color: LumaColors.muted,
                                        fontSize: 10,
                                      ),
                                    ),
                                    Text(
                                      _formatDuration(duration),
                                      style: const TextStyle(
                                        color: LumaColors.muted,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      StreamBuilder<PlayerState>(
                        stream: widget.player.playerStateStream,
                        builder: (_, snapshot) => Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              onPressed: () {
                                widget.onShuffle();
                                refresh(() {});
                              },
                              icon: Icon(
                                Icons.shuffle_rounded,
                                color: widget.shuffle()
                                    ? LumaColors.lime
                                    : LumaColors.muted,
                              ),
                            ),
                            IconButton(
                              onPressed: widget.onPrevious,
                              icon: const Icon(
                                Icons.skip_previous_rounded,
                                size: 37,
                              ),
                            ),
                            IconButton.filled(
                              onPressed: widget.player.playing
                                  ? widget.player.pause
                                  : widget.player.play,
                              style: IconButton.styleFrom(
                                backgroundColor: LumaColors.lime,
                                foregroundColor: Colors.black,
                                fixedSize: const Size(66, 66),
                              ),
                              icon: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                transitionBuilder: (child, animation) =>
                                    ScaleTransition(
                                      scale: animation,
                                      child: child,
                                    ),
                                child: Icon(
                                  widget.player.playing
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  key: ValueKey(widget.player.playing),
                                  size: 36,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: widget.onNext,
                              icon: const Icon(
                                Icons.skip_next_rounded,
                                size: 37,
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                widget.onRepeat();
                                refresh(() {});
                              },
                              icon: Icon(
                                Icons.repeat_rounded,
                                color: widget.repeat()
                                    ? LumaColors.lime
                                    : LumaColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(
                            widget.volume() == 0
                                ? Icons.volume_off_rounded
                                : Icons.volume_down_rounded,
                            size: 20,
                            color: LumaColors.muted,
                          ),
                          Expanded(
                            child: Slider(
                              value: widget.volume(),
                              min: 0,
                              max: 1,
                              onChanged: (value) {
                                widget.onVolume(value);
                                refresh(() {});
                              },
                              activeColor: LumaColors.cyan,
                              inactiveColor: Colors.white24,
                            ),
                          ),
                          SizedBox(
                            width: 42,
                            child: Text(
                              '${(widget.volume() * 100).round()}%',
                              textAlign: TextAlign.end,
                              style: const TextStyle(
                                color: LumaColors.muted,
                                fontSize: 11,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      if (!track.isLocal)
                        ExpansionTile(
                          initiallyExpanded: showLyrics,
                          onExpansionChanged: (open) {
                            showLyrics = open;
                            if (open) {
                              widget.loadLyrics().then((_) {
                                if (mounted) setState(() {});
                              });
                            }
                          },
                          tilePadding: EdgeInsets.zero,
                          childrenPadding: const EdgeInsets.only(bottom: 14),
                          title: const Text(
                            'Letra',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: const Text(
                            'SIGUE LA CANCIÓN',
                            style: TextStyle(
                              color: LumaColors.cyan,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                            ),
                          ),
                          children: [
                            SizedBox(
                              height: 130,
                              child: widget.lyrics().isEmpty
                                  ? const Center(
                                      child: Text(
                                        'Buscando letra…',
                                        style: TextStyle(
                                          color: LumaColors.muted,
                                        ),
                                      ),
                                    )
                                  : ListView(
                                      children: widget
                                          .lyrics()
                                          .map(
                                            (line) => Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 5,
                                                  ),
                                              child: Text(
                                                '${line['text'] ?? ''}',
                                                style: const TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                            ),
                          ],
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
