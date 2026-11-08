import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/models/lyric_line.dart';
import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
import '../../library/presentation/track_cover.dart';

class NowPlayingSheet extends StatefulWidget {
  final Stream<void> playbackChanges;
  final Stream<Duration> positionStream;
  final Duration? Function() duration;
  final bool Function() playing;
  final Future<void> Function() onTogglePlayback;
  final ValueChanged<Duration> onSeek;
  final Track Function() track;
  final bool Function() liked;
  final ValueChanged<Track> onLike;
  final ValueChanged<Track> onOpenArtist;
  final VoidCallback onAddToPlaylist;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final bool Function() shuffle;
  final bool Function() repeat;
  final VoidCallback onShuffle;
  final VoidCallback onRepeat;
  final bool Function() djMix;
  final VoidCallback onToggleDjMix;
  final Future<void> Function() onOpenQueue;
  final int Function() queueCount;
  final List<LyricLine> Function() lyrics;
  final bool Function() lyricsLoading;
  final String? Function() lyricsError;
  final Future<void> Function() loadLyrics;
  final Future<void> Function() retryLyrics;
  final VoidCallback onMore;
  final double Function() volume;
  final ValueChanged<double> onVolume;
  final bool initialLyrics;

  const NowPlayingSheet({
    super.key,
    required this.playbackChanges,
    required this.positionStream,
    required this.duration,
    required this.playing,
    required this.onTogglePlayback,
    required this.onSeek,
    required this.track,
    required this.liked,
    required this.onLike,
    required this.onOpenArtist,
    required this.onAddToPlaylist,
    required this.onPrevious,
    required this.onNext,
    required this.shuffle,
    required this.repeat,
    required this.onShuffle,
    required this.onRepeat,
    required this.djMix,
    required this.onToggleDjMix,
    required this.onOpenQueue,
    required this.queueCount,
    required this.lyrics,
    required this.lyricsLoading,
    required this.lyricsError,
    required this.loadLyrics,
    required this.retryLyrics,
    required this.onMore,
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

class _NowPlayingSheetState extends State<NowPlayingSheet>
    with SingleTickerProviderStateMixin {
  bool showLyrics = false;
  bool _showVolumeControls = false;
  StreamSubscription<void>? _playbackSubscription;
  late final AnimationController _signalController;
  String? _displayedTrackId;
  String? _optimisticLikedTrackId;
  bool? _optimisticLikedValue;
  Duration? _seekPreview;
  final ScrollController _lyricsScrollController = ScrollController();
  int _scrolledLyricIndex = -1;

  @override
  void initState() {
    super.initState();
    _signalController = AnimationController(
      vsync: this,
      duration: LumaMotion.signalCycle,
    );
    showLyrics = widget.initialLyrics;
    _displayedTrackId = widget.track().id;
    _playbackSubscription = widget.playbackChanges.listen((_) {
      if (!mounted) return;
      final currentId = widget.track().id;
      final trackChanged = currentId != _displayedTrackId;
      setState(() {
        _displayedTrackId = currentId;
        if (trackChanged) {
          _seekPreview = null;
          _scrolledLyricIndex = -1;
          if (_optimisticLikedTrackId != currentId) {
            _optimisticLikedTrackId = null;
            _optimisticLikedValue = null;
          }
        }
      });
      _updateSignalAnimation();
      if (trackChanged && showLyrics) {
        unawaited(_loadCurrentLyrics());
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateSignalAnimation();
    });
    if (showLyrics) {
      unawaited(_loadCurrentLyrics());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateSignalAnimation();
  }

  void _updateSignalAnimation() {
    if (!mounted) return;
    final shouldAnimate =
        widget.playing() && !MediaQuery.disableAnimationsOf(context);
    if (shouldAnimate && !_signalController.isAnimating) {
      _signalController.repeat();
    } else if (!shouldAnimate && _signalController.isAnimating) {
      _signalController.stop();
      if (!widget.playing()) _signalController.value = 0;
    }
  }

  Future<void> _loadCurrentLyrics() async {
    final request = widget.loadLyrics();
    if (mounted) setState(() {});
    await request;
    if (mounted) setState(() {});
  }

  bool _isLiked(Track track) => _optimisticLikedTrackId == track.id
      ? _optimisticLikedValue ?? widget.liked()
      : widget.liked();

  int _activeLyricIndex(List<LyricLine> lines, Duration position) {
    var active = -1;
    for (var index = 0; index < lines.length; index++) {
      final start = lines[index].start;
      if (start == null) continue;
      if (position >= start) {
        active = index;
      } else {
        break;
      }
    }
    return active;
  }

  void _keepActiveLyricVisible(int index) {
    if (index < 0 || index == _scrolledLyricIndex) return;
    _scrolledLyricIndex = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_lyricsScrollController.hasClients) return;
      final target = (index * 44.0 - 44.0).clamp(
        0.0,
        _lyricsScrollController.position.maxScrollExtent,
      );
      _lyricsScrollController.animateTo(
        target,
        duration: LumaMotion.duration(context, LumaMotion.ui),
        curve: LumaMotion.enterCurve,
      );
    });
  }

  @override
  void dispose() {
    _playbackSubscription?.cancel();
    _signalController.dispose();
    _lyricsScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatefulBuilder(
      builder: (context, refresh) {
        final track = widget.track();
        final lyricLines = widget.lyrics();
        final lyricsLoading = widget.lyricsLoading();
        final lyricsError = widget.lyricsError();
        final sourceLabel = track.isOffline
            ? 'Downloaded'
            : track.source == 'device'
            ? 'On this device'
            : track.isLocal
            ? 'Local audio'
            : 'Online';
        return Container(
          height: MediaQuery.sizeOf(context).height,
          decoration: const BoxDecoration(color: LumaColors.background),
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final phone = constraints.maxWidth < 460;
                final compact = phone || constraints.maxHeight < 720;
                final contentWidth = min(constraints.maxWidth, 620.0);
                final coverSize = min(
                  max(
                    180.0,
                    contentWidth *
                        (phone
                            ? LumaLayout.compactPlayerCoverWidthFraction
                            : LumaLayout.playerCoverWidthFraction),
                  ),
                  compact
                      ? constraints.maxHeight *
                            (phone
                                ? LumaLayout.phonePlayerCoverHeightFraction
                                : LumaLayout.compactPlayerCoverHeightFraction)
                      : LumaLayout.playerCoverMax,
                ).toDouble();
                return Center(
                  child: SizedBox(
                    width: contentWidth,
                    child: SingleChildScrollView(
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
                              Expanded(
                                child: Column(
                                  children: [
                                    const Text(
                                      'NOW PLAYING',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.6,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (widget.playing()) ...[
                                          _PlaybackSignal(
                                            animation: _signalController,
                                          ),
                                          const SizedBox(width: 6),
                                        ],
                                        AnimatedSwitcher(
                                          duration: LumaMotion.duration(
                                            context,
                                            LumaMotion.press,
                                          ),
                                          child: Text(
                                            '${widget.playing() ? 'Playing' : 'Paused'} · $sourceLabel',
                                            key: ValueKey(
                                              '${track.id}:${widget.playing()}:$sourceLabel',
                                            ),
                                            style: const TextStyle(
                                              color: LumaColors.muted,
                                              fontSize: 10,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'More track actions',
                                onPressed: widget.onMore,
                                icon: const Icon(Icons.more_vert_rounded),
                              ),
                            ],
                          ),
                          SizedBox(height: compact ? 4 : 18),
                          SizedBox.square(
                            dimension: coverSize,
                            child: AnimatedSwitcher(
                              duration: LumaMotion.duration(
                                context,
                                LumaMotion.ui,
                              ),
                              switchInCurve: LumaMotion.enterCurve,
                              switchOutCurve: LumaMotion.exitCurve,
                              transitionBuilder: (child, animation) =>
                                  FadeTransition(
                                    opacity: animation,
                                    child: SlideTransition(
                                      position: animation.drive(
                                        Tween<Offset>(
                                          begin: LumaMotion.artworkEnterOffset,
                                          end: Offset.zero,
                                        ),
                                      ),
                                      child: child,
                                    ),
                                  ),
                              child: Hero(
                                key: ValueKey(track.id),
                                tag: 'cover-${track.id}',
                                child: TrackCover(
                                  track: track,
                                  size: coverSize,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: compact ? 7 : 18),
                          LayoutBuilder(
                            builder: (context, headerConstraints) {
                              final compactWidth =
                                  headerConstraints.maxWidth < 390;
                              final metadata = Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  AnimatedSwitcher(
                                    duration: LumaMotion.duration(
                                      context,
                                      LumaMotion.ui,
                                    ),
                                    switchInCurve: LumaMotion.enterCurve,
                                    switchOutCurve: LumaMotion.exitCurve,
                                    transitionBuilder: (child, animation) =>
                                        FadeTransition(
                                          opacity: animation,
                                          child: SlideTransition(
                                            position: animation.drive(
                                              Tween<Offset>(
                                                begin:
                                                    LumaMotion.titleEnterOffset,
                                                end: Offset.zero,
                                              ),
                                            ),
                                            child: child,
                                          ),
                                        ),
                                    child: Text(
                                      track.title,
                                      key: ValueKey('title-${track.id}'),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: compactWidth ? 20 : 22,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -.6,
                                        height: 1.1,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Semantics(
                                    button: track.artist.trim().isNotEmpty,
                                    label: 'View artist ${track.artist}',
                                    child: Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        onTap: track.artist.trim().isEmpty
                                            ? null
                                            : () => widget.onOpenArtist(track),
                                        borderRadius: BorderRadius.circular(8),
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minHeight: 44,
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 7,
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    track.artist,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: LumaColors.muted,
                                                      fontSize: 14,
                                                    ),
                                                  ),
                                                ),
                                                if (track.artist
                                                    .trim()
                                                    .isNotEmpty) ...[
                                                  const SizedBox(width: 3),
                                                  const Icon(
                                                    Icons.chevron_right_rounded,
                                                    size: 17,
                                                    color: LumaColors.muted,
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                              final actions = Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: _isLiked(track)
                                        ? 'Remove from liked songs'
                                        : 'Like song',
                                    onPressed: () {
                                      final nextLiked = !_isLiked(track);
                                      setState(() {
                                        _optimisticLikedTrackId = track.id;
                                        _optimisticLikedValue = nextLiked;
                                      });
                                      HapticFeedback.selectionClick();
                                      widget.onLike(track);
                                      refresh(() {});
                                    },
                                    icon: Icon(
                                      _isLiked(track)
                                          ? Icons.favorite_rounded
                                          : Icons.favorite_border_rounded,
                                      color: Colors.white,
                                      size: 25,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Add to playlist',
                                    onPressed: widget.onAddToPlaylist,
                                    icon: const Icon(
                                      Icons.playlist_add_rounded,
                                    ),
                                  ),
                                ],
                              );
                              if (compactWidth) {
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: double.infinity,
                                      child: metadata,
                                    ),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: actions,
                                    ),
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  Expanded(child: metadata),
                                  actions,
                                ],
                              );
                            },
                          ),
                          StreamBuilder<Duration>(
                            stream: widget.positionStream,
                            builder: (_, positionSnapshot) {
                              final position =
                                  positionSnapshot.data ?? Duration.zero;
                              final duration =
                                  widget.duration() ??
                                  Duration(seconds: track.durationSeconds);
                              final maxMs = max(
                                1,
                                duration.inMilliseconds,
                              ).toDouble();
                              return Column(
                                children: [
                                  Slider(
                                    value: min(
                                      (_seekPreview ?? position).inMilliseconds
                                          .toDouble(),
                                      maxMs,
                                    ),
                                    max: maxMs,
                                    onChangeStart: (value) => setState(() {
                                      _seekPreview = Duration(
                                        milliseconds: value.round(),
                                      );
                                    }),
                                    onChanged: (value) => setState(() {
                                      _seekPreview = Duration(
                                        milliseconds: value.round(),
                                      );
                                    }),
                                    onChangeEnd: (value) {
                                      widget.onSeek(
                                        Duration(milliseconds: value.round()),
                                      );
                                      setState(() => _seekPreview = null);
                                    },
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
                                          _formatDuration(
                                            _seekPreview ?? position,
                                          ),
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
                          SizedBox(height: compact ? 2 : 8),
                          StreamBuilder<void>(
                            stream: widget.playbackChanges,
                            builder: (_, snapshot) => Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                IconButton(
                                  tooltip: widget.shuffle()
                                      ? 'Shuffle is on'
                                      : 'Turn on shuffle',
                                  onPressed: () {
                                    widget.onShuffle();
                                    refresh(() {});
                                  },
                                  icon: AnimatedScale(
                                    scale: widget.shuffle()
                                        ? LumaMotion.selectedScale
                                        : 1,
                                    duration: LumaMotion.duration(
                                      context,
                                      LumaMotion.press,
                                    ),
                                    curve: LumaMotion.enterCurve,
                                    child: Icon(
                                      Icons.shuffle_rounded,
                                      color: widget.shuffle()
                                          ? LumaColors.ink
                                          : LumaColors.muted,
                                    ),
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
                                  onPressed: widget.onTogglePlayback,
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
                                      widget.playing()
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      key: ValueKey(widget.playing()),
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
                                        ? LumaColors.ink
                                        : LumaColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(height: compact ? 2 : 8),
                          Row(
                            children: [
                              _DjMixControl(
                                enabled: widget.djMix(),
                                onPressed: () {
                                  widget.onToggleDjMix();
                                  refresh(() {});
                                },
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () async {
                                    await widget.onOpenQueue();
                                    if (mounted) setState(() {});
                                  },
                                  icon: const Icon(
                                    Icons.queue_music_rounded,
                                    size: 17,
                                  ),
                                  label: Text(
                                    'Queue · ${widget.queueCount()}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: LumaColors.ink,
                                    side: const BorderSide(
                                      color: LumaColors.border,
                                    ),
                                    minimumSize: const Size(0, 44),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        LumaRadii.control,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                tooltip: _showVolumeControls
                                    ? 'Hide volume controls'
                                    : 'Show volume controls',
                                onPressed: () => setState(() {
                                  _showVolumeControls = !_showVolumeControls;
                                }),
                                icon: Icon(
                                  widget.volume() == 0
                                      ? Icons.volume_off_rounded
                                      : Icons.volume_up_rounded,
                                  color: _showVolumeControls
                                      ? LumaColors.ink
                                      : LumaColors.muted,
                                ),
                              ),
                            ],
                          ),
                          AnimatedSize(
                            duration: LumaMotion.duration(
                              context,
                              LumaMotion.ui,
                            ),
                            curve: LumaMotion.enterCurve,
                            alignment: Alignment.topCenter,
                            child: _showVolumeControls
                                ? Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Row(
                                      children: [
                                        Icon(
                                          widget.volume() == 0
                                              ? Icons.volume_off_rounded
                                              : Icons.volume_down_rounded,
                                          size: 18,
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
                                            activeColor: LumaColors.ink,
                                            inactiveColor: LumaColors.border,
                                          ),
                                        ),
                                        SizedBox(
                                          width: 36,
                                          child: Text(
                                            '${(widget.volume() * 100).round()}%',
                                            textAlign: TextAlign.end,
                                            style: const TextStyle(
                                              color: LumaColors.muted,
                                              fontSize: 11,
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Close volume controls',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => setState(() {
                                            _showVolumeControls = false;
                                          }),
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : const SizedBox(width: double.infinity),
                          ),
                          SizedBox(height: compact ? 0 : 5),
                          ExpansionTile(
                            initiallyExpanded: showLyrics,
                            onExpansionChanged: (open) {
                              showLyrics = open;
                              if (open) {
                                unawaited(_loadCurrentLyrics());
                              }
                            },
                            tilePadding: EdgeInsets.zero,
                            childrenPadding: const EdgeInsets.only(bottom: 14),
                            title: const Text(
                              'Lyrics',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            subtitle: Text(
                              lyricLines.any((line) => line.isTimed)
                                  ? 'TAP A LINE TO JUMP'
                                  : track.isLocal
                                  ? 'SAVED LYRICS · NO TIMING AVAILABLE'
                                  : 'LYRICS',
                              style: TextStyle(
                                color: LumaColors.muted,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                              ),
                            ),
                            children: [
                              SizedBox(
                                height: 160,
                                child: AnimatedSwitcher(
                                  duration: LumaMotion.duration(
                                    context,
                                    LumaMotion.ui,
                                  ),
                                  child: lyricsLoading
                                      ? const Center(
                                          key: ValueKey('lyrics-loading'),
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: LumaColors.muted,
                                          ),
                                        )
                                      : lyricsError != null
                                      ? Center(
                                          key: const ValueKey('lyrics-error'),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                lyricsError,
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  color: LumaColors.muted,
                                                  fontSize: 13,
                                                ),
                                              ),
                                              TextButton.icon(
                                                onPressed: () => unawaited(
                                                  widget.retryLyrics(),
                                                ),
                                                icon: const Icon(
                                                  Icons.refresh_rounded,
                                                ),
                                                label: const Text('Try again'),
                                              ),
                                            ],
                                          ),
                                        )
                                      : lyricLines.isEmpty
                                      ? const Center(
                                          key: ValueKey('lyrics-empty'),
                                          child: Text(
                                            'Lyrics are not available for this track.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: LumaColors.muted,
                                              fontSize: 13,
                                            ),
                                          ),
                                        )
                                      : StreamBuilder<Duration>(
                                          key: ValueKey('lyrics-${track.id}'),
                                          stream: widget.positionStream,
                                          builder: (context, snapshot) {
                                            final activeIndex =
                                                _activeLyricIndex(
                                                  lyricLines,
                                                  snapshot.data ??
                                                      Duration.zero,
                                                );
                                            _keepActiveLyricVisible(
                                              activeIndex,
                                            );
                                            return ListView.builder(
                                              controller:
                                                  _lyricsScrollController,
                                              itemExtent: 44,
                                              itemCount: lyricLines.length,
                                              itemBuilder: (_, index) {
                                                final active =
                                                    index == activeIndex;
                                                final line = lyricLines[index];
                                                return Semantics(
                                                  button: line.isTimed,
                                                  label: line.isTimed
                                                      ? '${line.text}. Jump to ${_formatDuration(line.start!)}'
                                                      : line.text,
                                                  child: InkWell(
                                                    onTap: line.isTimed
                                                        ? () {
                                                            widget.onSeek(
                                                              line.start!,
                                                            );
                                                            HapticFeedback.selectionClick();
                                                          }
                                                        : null,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          LumaRadii.control,
                                                        ),
                                                    child: AnimatedContainer(
                                                      duration:
                                                          LumaMotion.duration(
                                                            context,
                                                            LumaMotion.press,
                                                          ),
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 10,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: active
                                                            ? LumaColors
                                                                  .surfaceRaised
                                                            : Colors
                                                                  .transparent,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              LumaRadii.control,
                                                            ),
                                                      ),
                                                      child: Text(
                                                        line.text,
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          color: active
                                                              ? LumaColors.ink
                                                              : LumaColors
                                                                    .muted,
                                                          fontSize: 15,
                                                          fontWeight: active
                                                              ? FontWeight.w700
                                                              : FontWeight.w500,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                );
                                              },
                                            );
                                          },
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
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

class _PlaybackSignal extends StatelessWidget {
  const _PlaybackSignal({required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: animation,
      builder: (context, _) => SizedBox(
        height: LumaLayout.signalBlockHeight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var index = 0; index < 3; index++)
              Padding(
                padding: EdgeInsets.only(
                  left: index == 0 ? 0 : LumaLayout.signalBarGap,
                ),
                child: Transform.scale(
                  scaleY:
                      LumaMotion.signalFloorScale +
                      ((sin(
                                    animation.value * 2 * pi +
                                        index * LumaMotion.signalPhaseStep,
                                  ) +
                                  1) /
                              2) *
                          LumaMotion.signalTravelScale,
                  alignment: Alignment.bottomCenter,
                  child: SizedBox(
                    width: LumaLayout.signalBarWidth,
                    height: LumaLayout.signalBarHeights[index],
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        color: LumaColors.ink,
                        borderRadius: BorderRadius.all(
                          Radius.circular(LumaRadii.signalBar),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _DjMixControl extends StatelessWidget {
  final bool enabled;
  final VoidCallback onPressed;

  const _DjMixControl({required this.enabled, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final motionDuration = LumaMotion.duration(context, LumaMotion.ui);
    return Semantics(
      button: true,
      selected: enabled,
      label: enabled ? 'DJ Mix on' : 'Turn on DJ Mix',
      child: AnimatedContainer(
        duration: motionDuration,
        curve: LumaMotion.enterCurve,
        decoration: BoxDecoration(
          color: enabled ? LumaColors.surfaceRaised : LumaColors.surface,
          borderRadius: BorderRadius.circular(LumaRadii.control),
          border: Border.all(
            color: enabled ? LumaColors.lime : LumaColors.border,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(LumaRadii.control),
            onTap: onPressed,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 84, minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: motionDuration,
                      switchInCurve: LumaMotion.enterCurve,
                      switchOutCurve: LumaMotion.exitCurve,
                      transitionBuilder: (child, animation) => ScaleTransition(
                        scale: animation,
                        child: FadeTransition(opacity: animation, child: child),
                      ),
                      child: Icon(
                        enabled
                            ? Icons.graphic_eq_rounded
                            : Icons.equalizer_rounded,
                        key: ValueKey(enabled),
                        size: 18,
                        color: enabled ? LumaColors.lime : LumaColors.muted,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'DJ Mix',
                      style: TextStyle(
                        color: enabled ? LumaColors.ink : LumaColors.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
