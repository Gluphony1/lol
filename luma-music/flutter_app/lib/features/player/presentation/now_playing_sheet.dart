import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/models/lyric_line.dart';
import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
import '../../library/presentation/track_cover.dart';
import '../domain/queue_track_identity.dart';
import 'queue_sheet.dart';

enum SeekBarStyle { wave, bars, line }

class NowPlayingSheet extends StatefulWidget {
  final Stream<void> playbackChanges;
  final Stream<Duration> positionStream;
  final Stream<Duration> lyricsPositionStream;
  final Duration? Function() duration;
  final bool Function() playing;
  final Future<void> Function() onTogglePlayback;
  final ValueChanged<Duration> onSeek;
  final Track Function() track;
  final bool Function() liked;
  final ValueChanged<Track> onLike;
  final ValueChanged<Track> onOpenArtist;
  final VoidCallback? onShare;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final bool Function() shuffle;
  final bool Function() repeat;
  final VoidCallback onShuffle;
  final VoidCallback onRepeat;
  final bool Function() djMix;
  final VoidCallback onToggleDjMix;
  final Future<void> Function() onOpenQueue;
  final Future<void> Function() onOpenListenTogether;
  final int Function() queueCount;
  final List<LyricLine> Function() lyrics;
  final bool Function() lyricsLoading;
  final String? Function() lyricsError;
  final Future<void> Function() loadLyrics;
  final Future<void> Function() retryLyrics;
  final bool Function()? offline;
  final VoidCallback onMore;
  final SeekBarStyle Function() seekBarStyle;
  final ValueListenable<int> uiStateChanges;
  final bool initialLyrics;
  final ValueListenable<QueueSnapshot>? queueSnapshot;
  final ValueChanged<Track>? onPlayQueuedTrack;
  final void Function(int oldIndex, int newIndex)? onReorderQueue;
  final ValueChanged<int>? onRemoveQueuedTrack;
  final VoidCallback? onClearQueue;
  final VoidCallback? onShuffleQueue;
  final Future<List<Track>> Function()? onLoadMoreQueue;
  final bool Function()? autoPlay;
  final VoidCallback? onToggleAutoPlay;

  const NowPlayingSheet({
    super.key,
    required this.playbackChanges,
    required this.positionStream,
    required this.lyricsPositionStream,
    required this.duration,
    required this.playing,
    required this.onTogglePlayback,
    required this.onSeek,
    required this.track,
    required this.liked,
    required this.onLike,
    required this.onOpenArtist,
    this.onShare,
    required this.onPrevious,
    required this.onNext,
    required this.shuffle,
    required this.repeat,
    required this.onShuffle,
    required this.onRepeat,
    required this.djMix,
    required this.onToggleDjMix,
    required this.onOpenQueue,
    required this.onOpenListenTogether,
    required this.queueCount,
    required this.lyrics,
    required this.lyricsLoading,
    required this.lyricsError,
    required this.loadLyrics,
    required this.retryLyrics,
    this.offline,
    required this.onMore,
    required this.seekBarStyle,
    required this.uiStateChanges,
    required this.initialLyrics,
    this.queueSnapshot,
    this.onPlayQueuedTrack,
    this.onReorderQueue,
    this.onRemoveQueuedTrack,
    this.onClearQueue,
    this.onShuffleQueue,
    this.onLoadMoreQueue,
    this.autoPlay,
    this.onToggleAutoPlay,
  });

  @override
  State<NowPlayingSheet> createState() => _NowPlayingSheetState();
}

class _SineScrubberPainter extends CustomPainter {
  const _SineScrubberPainter({
    required this.phase,
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
    required this.isPlaying,
  }) : super(repaint: phase);

  final Animation<double> phase;
  final double progress;
  final Color activeColor;
  final Color inactiveColor;
  final bool isPlaying;

  double get wavePhase => isPlaying ? phase.value : -1;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 32 || size.height <= 0) return;
    const inset = 16.0;
    const wavelength = 22.0;
    const amplitude = 3.5;
    final width = size.width - inset * 2;
    final centerY = size.height / 2;
    final progressX = inset + width * progress.clamp(0.0, 1.0).toDouble();
    final motionPhase = wavePhase * pi * 2;
    final playedWave = Path()..moveTo(inset, centerY);
    if (progressX > inset) {
      final samples = max(2, ((progressX - inset) / 2).ceil());
      for (var index = 1; index <= samples; index++) {
        final x = inset + (progressX - inset) * index / samples;
        final y = isPlaying
            ? centerY +
                  sin(((x - inset) / wavelength) * pi * 2 - motionPhase) *
                      amplitude
            : centerY;
        playedWave.lineTo(x, y);
      }
    }
    final playedPaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final remainingPaint = Paint()
      ..color = inactiveColor.withValues(alpha: .62)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(progressX, centerY),
      Offset(inset + width, centerY),
      remainingPaint,
    );
    canvas.drawPath(playedWave, playedPaint);
    final markerPaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.fill;
    final marker = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(progressX, centerY),
        width: 3.5,
        height: 18,
      ),
      const Radius.circular(99),
    );
    canvas.drawRRect(marker, markerPaint);
  }

  @override
  bool shouldRepaint(covariant _SineScrubberPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.wavePhase != wavePhase ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor ||
      oldDelegate.isPlaying != isPlaying;
}

class _WaveformBarsPainter extends CustomPainter {
  const _WaveformBarsPainter({
    required this.phase,
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
    required this.isPlaying,
  }) : super(repaint: phase);

  final Animation<double> phase;
  final double progress;
  final Color activeColor;
  final Color inactiveColor;
  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 32 || size.height <= 0) return;
    const inset = 16.0;
    const spacing = 6.0;
    final centerY = size.height / 2;
    final width = size.width - inset * 2;
    final count = max(1, (width / spacing).floor());
    final playedUntil = inset + width * progress.clamp(0.0, 1.0).toDouble();
    final inactivePaint = Paint()
      ..color = inactiveColor.withValues(alpha: .58)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final activePaint = Paint()
      ..color = activeColor
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final motion = phase.value * pi * 2;
    for (var index = 0; index <= count; index++) {
      final x = inset + width * index / count;
      final envelope = .2 + .8 * sin((index / count) * pi).abs();
      final pulse = isPlaying ? .72 + .28 * sin(index * .83 - motion).abs() : 1;
      final halfHeight = min(8.0, 8 * envelope * pulse);
      canvas.drawLine(
        Offset(x, centerY - halfHeight),
        Offset(x, centerY + halfHeight),
        x <= playedUntil ? activePaint : inactivePaint,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(playedUntil, centerY),
          width: 3.5,
          height: 18,
        ),
        const Radius.circular(99),
      ),
      activePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _WaveformBarsPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.phase.value != phase.value ||
      oldDelegate.isPlaying != isPlaying ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor;
}

String _formatDuration(Duration value) {
  final minutes = value.inMinutes;
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

class _NowPlayingSheetState extends State<NowPlayingSheet>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  bool showLyrics = false;
  bool showQueue = false;
  bool _loadingMoreQueue = false;
  StreamSubscription<void>? _playbackSubscription;
  String? _displayedTrackId;
  String? _optimisticLikedTrackId;
  bool? _optimisticLikedValue;
  Duration? _seekPreview;
  final ScrollController _lyricsScrollController = ScrollController();
  final ValueNotifier<double> _dismissDragOffset = ValueNotifier(0);
  late final AnimationController _wavePhaseController;
  late final AnimationController _dismissSettleController;
  double _dismissSettleFrom = 0;
  int _scrolledLyricIndex = -1;

  void _selectionHaptic() => unawaited(HapticFeedback.selectionClick());

  void _commitHaptic() => unawaited(HapticFeedback.lightImpact());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.uiStateChanges.addListener(_handleUiStateChange);
    showLyrics = widget.initialLyrics;
    _displayedTrackId = widget.track().id;
    _wavePhaseController = AnimationController(
      vsync: this,
      duration: LumaMotion.signalCycle,
    );
    _dismissSettleController = AnimationController(
      vsync: this,
      duration: LumaMotion.sheetDismiss,
    )..addListener(_updateDismissSettle);
    _playbackSubscription = widget.playbackChanges.listen((_) {
      if (!mounted) return;
      final currentId = widget.track().id;
      final trackChanged = currentId != _displayedTrackId;
      _syncWaveAnimation();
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
      if (trackChanged && showLyrics) {
        unawaited(_loadCurrentLyrics());
      }
    });
    if (showLyrics) {
      unawaited(_loadCurrentLyrics());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncWaveAnimation();
    });
  }

  void _handleUiStateChange() {
    if (mounted) setState(() {});
  }

  void _startDismissDrag(DragStartDetails _) {
    _dismissSettleController.stop();
    _dismissSettleFrom = _dismissDragOffset.value;
  }

  void _updateDismissDrag(DragUpdateDetails details) {
    final delta = details.primaryDelta ?? 0;
    _dismissDragOffset.value = (_dismissDragOffset.value + delta)
        .clamp(0.0, 240.0)
        .toDouble();
  }

  void _finishDismissDrag(DragEndDetails details) {
    final offset = _dismissDragOffset.value;
    final velocity = details.primaryVelocity ?? 0;
    if (offset > 110 || velocity > 520) {
      _commitHaptic();
      Navigator.of(context).maybePop();
      return;
    }
    _settleDismissDrag();
  }

  void _settleDismissDrag() {
    final offset = _dismissDragOffset.value;
    _dismissSettleFrom = offset;
    final duration = LumaMotion.duration(context, LumaMotion.sheetDismiss);
    if (offset <= 0 || duration == Duration.zero) {
      _dismissDragOffset.value = 0;
      return;
    }
    _dismissSettleController
      ..duration = duration
      ..forward(from: 0);
  }

  void _updateDismissSettle() {
    final progress = LumaMotion.enterCurve.transform(
      _dismissSettleController.value,
    );
    _dismissDragOffset.value = _dismissSettleFrom * (1 - progress);
    if (_dismissSettleController.isCompleted) {
      _dismissDragOffset.value = 0;
    }
  }

  void _syncWaveAnimation() {
    if (!mounted) return;
    final shouldAnimate =
        widget.seekBarStyle() != SeekBarStyle.line &&
        widget.playing() &&
        !MediaQuery.disableAnimationsOf(context);
    if (shouldAnimate && !_wavePhaseController.isAnimating) {
      _wavePhaseController.repeat();
    } else if (!shouldAnimate && _wavePhaseController.isAnimating) {
      _wavePhaseController.stop();
      _wavePhaseController.value = 0;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncWaveAnimation();
    } else {
      _wavePhaseController.stop();
    }
  }

  Future<void> _loadCurrentLyrics() async {
    final request = widget.loadLyrics();
    if (mounted) setState(() {});
    await request;
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncWaveAnimation();
  }

  @override
  void didUpdateWidget(covariant NowPlayingSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uiStateChanges != widget.uiStateChanges) {
      oldWidget.uiStateChanges.removeListener(_handleUiStateChange);
      widget.uiStateChanges.addListener(_handleUiStateChange);
    }
    _syncWaveAnimation();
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
      final target = (index * 64.0 - 110.0).clamp(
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

  Widget _centralLyricsStage({
    required BuildContext context,
    required Color accent,
    required Track track,
    required List<LyricLine> lines,
    required bool loading,
    required String? error,
    required double width,
    required double height,
  }) {
    return Material(
      key: ValueKey('lyrics-stage-${track.id}'),
      color: Colors.white.withValues(alpha: .06),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: width,
        height: height,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'LYRICS',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: accent,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Show album cover',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      _selectionHaptic();
                      setState(() => showLyrics = false);
                    },
                    icon: const Icon(Icons.photo_rounded, size: 19),
                  ),
                ],
              ),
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
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        if (lines.any((line) => line.isTimed))
                          Text(
                            'Tap any line to jump',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: Colors.white.withValues(alpha: .52),
                                ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: AnimatedSwitcher(
                  duration: LumaMotion.duration(context, LumaMotion.ui),
                  switchInCurve: LumaMotion.enterCurve,
                  switchOutCurve: LumaMotion.exitCurve,
                  child: loading
                      ? const Center(
                          key: ValueKey('central-lyrics-loading'),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : error != null
                      ? Center(
                          key: const ValueKey('central-lyrics-error'),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.offline?.call() == true)
                                const Icon(Icons.cloud_off_rounded),
                              const SizedBox(height: 8),
                              Text(
                                widget.offline?.call() == true
                                    ? 'Lyrics are not available offline for this track. Connect to the internet to try again.'
                                    : error,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              if (widget.offline?.call() != true)
                                TextButton.icon(
                                  onPressed: () {
                                    _selectionHaptic();
                                    unawaited(widget.retryLyrics());
                                  },
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('Try again'),
                                ),
                            ],
                          ),
                        )
                      : lines.isEmpty
                      ? const Center(
                          key: ValueKey('central-lyrics-empty'),
                          child: Text(
                            'Lyrics are not available for this track.',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : StreamBuilder<Duration>(
                          key: ValueKey('central-lyrics-${track.id}'),
                          stream: widget.lyricsPositionStream,
                          builder: (context, snapshot) {
                            final activeIndex = _activeLyricIndex(
                              lines,
                              snapshot.data ?? Duration.zero,
                            );
                            _keepActiveLyricVisible(activeIndex);
                            return ShaderMask(
                              blendMode: BlendMode.dstIn,
                              shaderCallback: (bounds) => const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.white,
                                  Colors.white,
                                  Colors.transparent,
                                ],
                                stops: [0.0, 0.08, 0.92, 1.0],
                              ).createShader(bounds),
                              child: ListView.builder(
                                    controller: _lyricsScrollController,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 20,
                                    ),
                                    itemExtent: 64,
                                    itemCount: lines.length,
                                    itemBuilder: (context, index) {
                                      final line = lines[index];
                                      final active = index == activeIndex;
                                      return Semantics(
                                        button: line.isTimed,
                                        label: line.isTimed
                                            ? '${line.text}. Jump to ${_formatDuration(line.start!)}'
                                            : line.text,
                                        child: Material(
                                          color: Colors.transparent,
                                          child: InkWell(
                                            onTap: line.isTimed
                                                ? () {
                                                    widget.onSeek(line.start!);
                                                    _selectionHaptic();
                                                  }
                                                : null,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            child: Container(
                                              alignment: Alignment.centerLeft,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                  ),
                                              child: AnimatedDefaultTextStyle(
                                                duration: LumaMotion.duration(
                                                  context,
                                                  LumaMotion.press,
                                                ),
                                                curve: LumaMotion.enterCurve,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleMedium!
                                                    .copyWith(
                                                      color: active
                                                          ? Colors.white
                                                          : Colors.white
                                                                .withValues(
                                                                  alpha: .44,
                                                                ),
                                                      fontSize: active
                                                          ? 20
                                                          : 15,
                                                      fontWeight: active
                                                          ? FontWeight.w700
                                                          : FontWeight.w500,
                                                      height: 1.18,
                                                    ),
                                                child: Text(
                                                  line.text,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _triggerLoadMoreQueue() async {
    if (_loadingMoreQueue || widget.onLoadMoreQueue == null) return;
    setState(() => _loadingMoreQueue = true);
    try {
      await widget.onLoadMoreQueue!();
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingMoreQueue = false);
    }
  }

  Widget _inlineQueueHeaderChip({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback? onTap,
  }) => Material(
    color: selected ? Colors.white : Colors.white.withValues(alpha: .10),
    borderRadius: BorderRadius.circular(8),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected ? Colors.black : Colors.white,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: selected ? Colors.black : Colors.white,
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _inlineQueueStage(BuildContext context, Color accent) {
    final snapshotListenable = widget.queueSnapshot;
    if (snapshotListenable == null) return const SizedBox.shrink();
    return ValueListenableBuilder<QueueSnapshot>(
      key: const ValueKey('inline-queue-stage'),
      valueListenable: snapshotListenable,
      builder: (context, snapshot, _) {
        final current = snapshot.current;
        final currentIndex = snapshot.currentIndex;
        final upcomingStart = currentIndex < 0 ? 0 : currentIndex + 1;
        final upcoming = snapshot.queue
            .skip(upcomingStart)
            .toList(growable: false);
        final earlier = snapshot.recent
            .where(
              (item) =>
                  current == null ||
                  listeningTrackIdentity(item) != listeningTrackIdentity(current),
            )
            .take(8)
            .toList(growable: false);
        final autoPlayOn = widget.autoPlay?.call() ?? true;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (current != null)
              InkWell(
                onTap: () {
                  _selectionHaptic();
                  setState(() => showQueue = false);
                },
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      TrackCover(track: current, size: 44, radius: 6),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              current.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              current.displayArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.expand_more_rounded,
                        color: Colors.white70,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  'UP NEXT · ${upcoming.length}',
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                  ),
                ),
                const Spacer(),
                _inlineQueueHeaderChip(
                  label: 'Shuffle',
                  icon: Icons.shuffle_rounded,
                  selected: false,
                  onTap: upcoming.length < 2
                      ? null
                      : () {
                          _selectionHaptic();
                          widget.onShuffleQueue?.call();
                        },
                ),
                if (widget.onToggleAutoPlay != null) ...[
                  const SizedBox(width: 6),
                  _inlineQueueHeaderChip(
                    label: 'Autoplay',
                    icon: Icons.all_inclusive_rounded,
                    selected: autoPlayOn,
                    onTap: () {
                      _selectionHaptic();
                      widget.onToggleAutoPlay?.call();
                    },
                  ),
                ],
                if (upcoming.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  _inlineQueueHeaderChip(
                    label: 'Clear',
                    icon: Icons.clear_all_rounded,
                    selected: false,
                    onTap: () {
                      _selectionHaptic();
                      widget.onClearQueue?.call();
                    },
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: upcoming.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.queue_music_rounded,
                            size: 32,
                            color: Colors.white54,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Nothing queued next',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (widget.onLoadMoreQueue != null) ...[
                            const SizedBox(height: 10),
                            _inlineQueueHeaderChip(
                              label: _loadingMoreQueue
                                  ? 'Loading…'
                                  : 'Add similar songs',
                              icon: Icons.add_rounded,
                              selected: false,
                              onTap: _loadingMoreQueue
                                  ? null
                                  : () => unawaited(_triggerLoadMoreQueue()),
                            ),
                          ],
                        ],
                      ),
                    )
                  : NotificationListener<ScrollNotification>(
                      onNotification: (notification) {
                        if (autoPlayOn &&
                            !_loadingMoreQueue &&
                            notification.metrics.extentAfter < 220) {
                          unawaited(_triggerLoadMoreQueue());
                        }
                        return false;
                      },
                      child: ReorderableListView.builder(
                        buildDefaultDragHandles: false,
                        itemCount: upcoming.length,
                        onReorderItem: (oldIndex, newIndex) {
                          if (oldIndex == newIndex) return;
                          _selectionHaptic();
                          widget.onReorderQueue?.call(
                            upcomingStart + oldIndex,
                            upcomingStart + newIndex,
                          );
                        },
                        itemBuilder: (context, index) {
                          final track = upcoming[index];
                          final queueIndex = upcomingStart + index;
                          final rowKey = ValueKey(
                            'inline-q-${queueTrackIdentity(track)}',
                          );
                          return Dismissible(
                            key: ValueKey(
                              'inline-dismiss-${queueTrackIdentity(track)}',
                            ),
                            direction: DismissDirection.endToStart,
                            onDismissed: (_) {
                              _selectionHaptic();
                              widget.onRemoveQueuedTrack?.call(queueIndex);
                            },
                            background: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 14),
                              color: Colors.redAccent.withValues(alpha: .22),
                              child: const Icon(
                                Icons.delete_outline_rounded,
                                color: Colors.redAccent,
                                size: 20,
                              ),
                            ),
                            child: Material(
                              key: rowKey,
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () {
                                  _selectionHaptic();
                                  widget.onPlayQueuedTrack?.call(track);
                                },
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox(
                                  height: 58,
                                  child: Row(
                                    children: [
                                      TrackCover(
                                        track: track,
                                        size: 44,
                                        radius: 6,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              track.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              track.displayArtist,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white60,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      ReorderableDragStartListener(
                                        index: index,
                                        child: const Padding(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 10,
                                          ),
                                          child: Icon(
                                            Icons.drag_handle_rounded,
                                            color: Colors.white54,
                                            size: 20,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
            if (earlier.isNotEmpty) ...[
              const SizedBox(height: 6),
              const Text(
                'HISTORY',
                style: TextStyle(
                  color: Colors.white54,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: earlier.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final track = earlier[index];
                    return InkWell(
                      onTap: () {
                        _selectionHaptic();
                        widget.onPlayQueuedTrack?.call(track);
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 170,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .07),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            TrackCover(track: track, size: 32, radius: 5),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.uiStateChanges.removeListener(_handleUiStateChange);
    _playbackSubscription?.cancel();
    _lyricsScrollController.dispose();
    _dismissDragOffset.dispose();
    _wavePhaseController.dispose();
    _dismissSettleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track();
    final lyrics = widget.lyrics();
    final tokens = LumaTokens.of(context);
    final useAmbientArtwork = track.cover.trim().isNotEmpty || track.isLocal;
    final source = track.isOffline
        ? 'Downloaded'
        : track.source == 'device'
        ? 'On this device'
        : track.isLocal
        ? 'Local audio'
        : 'Online';
    return Scaffold(
      backgroundColor: tokens.canvas,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: (showLyrics || showQueue) ? null : _startDismissDrag,
        onVerticalDragUpdate:
            (showLyrics || showQueue) ? null : _updateDismissDrag,
        onVerticalDragEnd: (showLyrics || showQueue) ? null : _finishDismissDrag,
        onVerticalDragCancel:
            (showLyrics || showQueue) ? null : _settleDismissDrag,
        child: ValueListenableBuilder<double>(
          valueListenable: _dismissDragOffset,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (useAmbientArtwork)
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.48, 0.92],
                        colors: [
                          tokens.playbackAccent.withValues(alpha: .38),
                          tokens.playbackAccent.withValues(alpha: .14),
                          tokens.canvas,
                        ],
                      ),
                    ),
                  ),
                ),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxHeight < 690;
                    final padding = constraints.maxWidth < 380 ? 16.0 : 22.0;
                    final duration =
                        widget.duration() ??
                        Duration(seconds: track.durationSeconds);
                    final maxMs = max(1, duration.inMilliseconds).toDouble();

                    Widget action(
                      String label,
                      IconData icon,
                      VoidCallback? onPressed, {
                      Color color = LumaColors.ink,
                      Color? background,
                    }) => SizedBox(
                      width: 44,
                      height: 44,
                      child: IconButton(
                        tooltip: label,
                        onPressed: onPressed,
                        padding: EdgeInsets.zero,
                        style: IconButton.styleFrom(
                          foregroundColor: color,
                          backgroundColor: background,
                          minimumSize: const Size(44, 44),
                          maximumSize: const Size(44, 44),
                        ),
                        icon: Icon(icon, size: 21),
                      ),
                    );
                    Widget pill(
                      String label,
                      IconData icon,
                      VoidCallback onPressed, {
                      bool selected = false,
                    }) => Expanded(
                      child: _PlayerPressScale(
                        child: AnimatedScale(
                          scale: selected ? 1.025 : 1,
                          duration: LumaMotion.duration(context, LumaMotion.ui),
                          curve: LumaMotion.enterCurve,
                          child: AnimatedContainer(
                            duration: LumaMotion.duration(
                              context,
                              LumaMotion.ui,
                            ),
                            curve: LumaMotion.enterCurve,
                            height: 40,
                            decoration: BoxDecoration(
                              color: selected
                                  ? Colors.white.withValues(alpha: .16)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: onPressed,
                                borderRadius: BorderRadius.circular(10),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      icon,
                                      size: 17,
                                      color: selected
                                          ? Colors.white
                                          : Colors.white70,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: selected
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: selected
                                              ? Colors.white
                                              : Colors.white70,
                                        ),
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

                    return Padding(
                      padding: EdgeInsets.symmetric(horizontal: padding),
                      child: Column(
                        children: [
                          Center(
                            child: Container(
                              width: 38,
                              height: 4.5,
                              margin: const EdgeInsets.only(top: 6, bottom: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: .28),
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                          ),
                          // 1. Top bar.
                          GestureDetector(
                            onVerticalDragStart: showLyrics
                                ? _startDismissDrag
                                : null,
                            onVerticalDragUpdate: showLyrics
                                ? _updateDismissDrag
                                : null,
                            onVerticalDragEnd: showLyrics
                                ? _finishDismissDrag
                                : null,
                            onVerticalDragCancel: showLyrics
                                ? _settleDismissDrag
                                : null,
                            child: SizedBox(
                              height: 44,
                              child: Row(
                                children: [
                                  action(
                                    'Minimize player',
                                    Icons.keyboard_arrow_down_rounded,
                                    () {
                                      _selectionHaptic();
                                      Navigator.of(context).maybePop();
                                    },
                                  ),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          'PLAYING FROM · ${source.toUpperCase()}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 1.3,
                                            color: Colors.white54,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          track.album.trim().isEmpty
                                              ? 'Your music'
                                              : track.album,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: Colors.white70,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  SizedBox.square(
                                    dimension: 36,
                                    child: IconButton(
                                      tooltip: 'More track actions',
                                      padding: EdgeInsets.zero,
                                      style: IconButton.styleFrom(
                                        backgroundColor: Colors.white
                                            .withValues(alpha: .10),
                                        foregroundColor: Colors.white,
                                      ),
                                      onPressed: () {
                                        _selectionHaptic();
                                        widget.onMore();
                                      },
                                      icon: const Icon(
                                        Icons.more_horiz_rounded,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),

                          // 2. Artwork or the interactive lyrics stage.
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, stage) {
                                final width = stage.maxWidth;
                                final height = stage.maxHeight;
                                final coverSize = min(
                                  width,
                                  height,
                                ).clamp(1.0, LumaLayout.playerCoverMax);
                                return Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    if (useAmbientArtwork)
                                      Positioned.fill(
                                        child: IgnorePointer(
                                          child: ClipRect(
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                gradient: RadialGradient(
                                                  radius: LumaEffects
                                                      .playerGlowRadius,
                                                  colors: [
                                                    tokens.playbackAccent
                                                        .withValues(
                                                          alpha: tokens
                                                              .playerGlowOpacity,
                                                        ),
                                                    tokens.playbackAccent
                                                        .withValues(alpha: 0),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    Positioned.fill(
                                      child: AnimatedSwitcher(
                                        duration: LumaMotion.duration(
                                          context,
                                          LumaMotion.artworkSwap,
                                        ),
                                        switchInCurve: LumaMotion.enterCurve,
                                        switchOutCurve: LumaMotion.exitCurve,
                                        transitionBuilder: (child, animation) =>
                                            FadeTransition(
                                              opacity: animation,
                                              child: ScaleTransition(
                                                scale: Tween<double>(
                                                  begin: .97,
                                                  end: 1,
                                                ).animate(animation),
                                                child: child,
                                              ),
                                            ),
                                        child: showQueue
                                            ? _inlineQueueStage(
                                                context,
                                                tokens.playbackAccent,
                                              )
                                            : showLyrics
                                            ? _centralLyricsStage(
                                                context: context,
                                                accent: tokens.playbackAccent,
                                                track: track,
                                                lines: lyrics,
                                                loading: widget.lyricsLoading(),
                                                error: widget.lyricsError(),
                                                width: width,
                                                height: height,
                                              )
                                            : Center(
                                                key: ValueKey(
                                                  'cover-stage-${track.id}',
                                                ),
                                                child: Semantics(
                                                  button: true,
                                                  label:
                                                      'Show lyrics for ${track.title}',
                                                  child: GestureDetector(
                                                    onTap: () {
                                                      _selectionHaptic();
                                                      setState(
                                                        () => showLyrics = true,
                                                      );
                                                      unawaited(
                                                        _loadCurrentLyrics(),
                                                      );
                                                    },
                                                    child: AnimatedScale(
                                                      scale: widget.playing()
                                                          ? 1
                                                          : LumaMotion
                                                                .playbackPausedArtworkScale,
                                                      duration: LumaMotion.duration(
                                                        context,
                                                        LumaMotion
                                                            .playbackArtworkScale,
                                                      ),
                                                      curve:
                                                          LumaMotion.enterCurve,
                                                      child: DecoratedBox(
                                                        decoration: BoxDecoration(
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                12,
                                                              ),
                                                          boxShadow: [
                                                            BoxShadow(
                                                              color: Colors
                                                                  .black
                                                                  .withValues(
                                                                    alpha:
                                                                        widget
                                                                            .playing()
                                                                        ? .46
                                                                        : .28,
                                                                  ),
                                                              blurRadius:
                                                                  widget
                                                                      .playing()
                                                                  ? 28
                                                                  : 16,
                                                              offset:
                                                                  const Offset(
                                                                    0,
                                                                    14,
                                                                  ),
                                                            ),
                                                          ],
                                                        ),
                                                        child: Hero(
                                                          tag:
                                                              'cover-${track.id}',
                                                          child: TrackCover(
                                                            track: track,
                                                            size: coverSize,
                                                            radius: 12,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 8),

                          // 3. Title, artist, Listen Together, Share, and Like.
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    AnimatedSwitcher(
                                      duration: LumaMotion.duration(
                                        context,
                                        LumaMotion.artworkSwap,
                                      ),
                                      child: Text(
                                        track.title,
                                        key: ValueKey('title-${track.id}'),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -.3,
                                          height: 1.1,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    InkWell(
                                      onTap: track.artist.trim().isEmpty
                                          ? null
                                          : () {
                                              _selectionHaptic();
                                              widget.onOpenArtist(track);
                                            },
                                      borderRadius: BorderRadius.circular(10),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 4,
                                          horizontal: 2,
                                        ),
                                        child: Text(
                                          '${track.displayArtist}  ›',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 15,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox.square(
                                dimension: 36,
                                child: IconButton(
                                  tooltip: 'Listen together',
                                  padding: EdgeInsets.zero,
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.white.withValues(
                                      alpha: .10,
                                    ),
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () async {
                                    _selectionHaptic();
                                    await widget.onOpenListenTogether();
                                    if (mounted) setState(() {});
                                  },
                                  icon: const Icon(
                                    Icons.radio_rounded,
                                    size: 18,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox.square(
                                dimension: 36,
                                child: IconButton(
                                  tooltip: widget.onShare == null
                                      ? 'Sharing unavailable'
                                      : 'Share track',
                                  padding: EdgeInsets.zero,
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.white.withValues(
                                      alpha: .10,
                                    ),
                                    foregroundColor: widget.onShare == null
                                        ? Colors.white38
                                        : Colors.white,
                                  ),
                                  onPressed: widget.onShare == null
                                      ? null
                                      : () {
                                          _commitHaptic();
                                          widget.onShare!();
                                        },
                                  icon: const Icon(
                                    Icons.ios_share_rounded,
                                    size: 18,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox.square(
                                dimension: 36,
                                child: IconButton(
                                  tooltip: _isLiked(track)
                                      ? 'Remove from liked songs'
                                      : 'Like song',
                                  padding: EdgeInsets.zero,
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.white.withValues(
                                      alpha: .10,
                                    ),
                                    foregroundColor: _isLiked(track)
                                        ? tokens.playbackAccent
                                        : Colors.white,
                                  ),
                                  onPressed: () {
                                    final liked = !_isLiked(track);
                                    setState(() {
                                      _optimisticLikedTrackId = track.id;
                                      _optimisticLikedValue = liked;
                                    });
                                    _commitHaptic();
                                    widget.onLike(track);
                                  },
                                  icon: Icon(
                                    _isLiked(track)
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    size: 19,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),

                          // 4. Scrubber, times, and five transport controls.
                          StreamBuilder<Duration>(
                            stream: widget.positionStream,
                            builder: (context, snapshot) {
                              final position =
                                  _seekPreview ??
                                  snapshot.data ??
                                  Duration.zero;
                              final style = widget.seekBarStyle();
                              final progress = (position.inMilliseconds / maxMs)
                                  .clamp(0.0, 1.0)
                                  .toDouble();
                              return Column(
                                children: [
                                  SizedBox(
                                    height: 40,
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        if (style != SeekBarStyle.line)
                                          Positioned.fill(
                                            child: RepaintBoundary(
                                              child: CustomPaint(
                                                painter:
                                                    style == SeekBarStyle.wave
                                                    ? _SineScrubberPainter(
                                                        phase:
                                                            _wavePhaseController,
                                                        progress: progress,
                                                        activeColor: tokens
                                                            .playbackAccent,
                                                        inactiveColor: Colors
                                                            .white
                                                            .withValues(
                                                              alpha: .22,
                                                            ),
                                                        isPlaying: widget
                                                            .playing(),
                                                      )
                                                    : _WaveformBarsPainter(
                                                        phase:
                                                            _wavePhaseController,
                                                        progress: progress,
                                                        activeColor: tokens
                                                            .playbackAccent,
                                                        inactiveColor: Colors
                                                            .white
                                                            .withValues(
                                                              alpha: .22,
                                                            ),
                                                        isPlaying: widget
                                                            .playing(),
                                                      ),
                                              ),
                                            ),
                                          ),
                                        SliderTheme(
                                          data: Theme.of(context).sliderTheme
                                              .copyWith(
                                                trackHeight: 3.5,
                                                thumbShape:
                                                    style == SeekBarStyle.line
                                                    ? const RoundSliderThumbShape(
                                                        enabledThumbRadius: 6.5,
                                                      )
                                                    : SliderComponentShape
                                                          .noThumb,
                                                overlayShape:
                                                    const RoundSliderOverlayShape(
                                                      overlayRadius: 16,
                                                    ),
                                                activeTrackColor:
                                                    style == SeekBarStyle.line
                                                    ? Colors.white
                                                    : Colors.transparent,
                                                inactiveTrackColor:
                                                    style == SeekBarStyle.line
                                                    ? Colors.white.withValues(
                                                        alpha: .22,
                                                      )
                                                    : Colors.transparent,
                                                thumbColor: Colors.white,
                                              ),
                                          child: Slider(
                                            value: position.inMilliseconds
                                                .clamp(0, maxMs.toInt())
                                                .toDouble(),
                                            max: maxMs,
                                            onChangeStart: (value) =>
                                                setState(() {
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
                                                Duration(
                                                  milliseconds: value.round(),
                                                ),
                                              );
                                              _selectionHaptic();
                                              setState(
                                                () => _seekPreview = null,
                                              );
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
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
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                              alpha: .74,
                                            ),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            fontFeatures:
                                                LumaTypography.tabularFigures,
                                          ),
                                        ),
                                        Text(
                                          _formatDuration(duration),
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                              alpha: .74,
                                            ),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            fontFeatures:
                                                LumaTypography.tabularFigures,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                          SizedBox(height: compact ? 10 : 16),
                          StreamBuilder<void>(
                            stream: widget.playbackChanges,
                            builder: (context, _) {
                              Widget transport(
                                IconData icon,
                                String tooltip,
                                VoidCallback callback, {
                                bool selected = false,
                                bool bright = false,
                                double size = 22,
                              }) => _PlayerPressScale(
                                child: AnimatedContainer(
                                  duration: LumaMotion.duration(
                                    context,
                                    LumaMotion.ui,
                                  ),
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? Colors.white.withValues(alpha: .14)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: IconButton(
                                    tooltip: tooltip,
                                    onPressed: callback,
                                    padding: EdgeInsets.zero,
                                    style: IconButton.styleFrom(
                                      foregroundColor: (selected || bright)
                                          ? Colors.white
                                          : Colors.white70,
                                      minimumSize: const Size(44, 44),
                                    ),
                                    icon: Icon(icon, size: size),
                                  ),
                                ),
                              );
                              return Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  transport(
                                    Icons.shuffle_rounded,
                                    widget.shuffle() ? 'Shuffle on' : 'Shuffle',
                                    () {
                                      widget.onShuffle();
                                      _selectionHaptic();
                                    },
                                    selected: widget.shuffle(),
                                  ),
                                  transport(
                                    Icons.skip_previous_rounded,
                                    'Previous track',
                                    () {
                                      widget.onPrevious();
                                      _selectionHaptic();
                                    },
                                    bright: true,
                                    size: 38,
                                  ),
                                  _PlayerPressScale(
                                    child: SizedBox.square(
                                      dimension: 68,
                                      child: Material(
                                        color: Colors.white,
                                        shape: const CircleBorder(),
                                        elevation: 6,
                                        shadowColor: Colors.black.withValues(
                                          alpha: .35,
                                        ),
                                        clipBehavior: Clip.antiAlias,
                                        child: InkWell(
                                          customBorder: const CircleBorder(),
                                          onTap: () {
                                            _selectionHaptic();
                                            widget.onTogglePlayback();
                                          },
                                          child: Center(
                                            child: AnimatedSwitcher(
                                              duration: LumaMotion.duration(
                                                context,
                                                LumaMotion.playbackIconSwap,
                                              ),
                                              transitionBuilder:
                                                  (child, animation) =>
                                                      FadeTransition(
                                                        opacity: animation,
                                                        child: ScaleTransition(
                                                          scale: animation,
                                                          child: child,
                                                        ),
                                                      ),
                                              child: Icon(
                                                widget.playing()
                                                    ? Icons.pause_rounded
                                                    : Icons.play_arrow_rounded,
                                                key: ValueKey(widget.playing()),
                                                size: 38,
                                                color: LumaColors.background,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  transport(
                                    Icons.skip_next_rounded,
                                    'Next track',
                                    () {
                                      widget.onNext();
                                      _selectionHaptic();
                                    },
                                    bright: true,
                                    size: 38,
                                  ),
                                  transport(
                                    widget.repeat()
                                        ? Icons.repeat_one_rounded
                                        : Icons.repeat_rounded,
                                    widget.repeat() ? 'Repeat on' : 'Repeat',
                                    () {
                                      widget.onRepeat();
                                      _selectionHaptic();
                                    },
                                    selected: widget.repeat(),
                                  ),
                                ],
                              );
                            },
                          ),
                          SizedBox(height: compact ? 14 : 22),

                          // 5. Equal quick-action pills in a translucent dock.
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: .08),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                pill('Lyrics', Icons.lyrics_rounded, () {
                                  final next = !showLyrics;
                                  setState(() {
                                    showLyrics = next;
                                    if (next) showQueue = false;
                                  });
                                  _selectionHaptic();
                                  if (next) unawaited(_loadCurrentLyrics());
                                }, selected: showLyrics),
                                const SizedBox(width: 6),
                                pill('DJ Mix', Icons.graphic_eq_rounded, () {
                                  widget.onToggleDjMix();
                                  _selectionHaptic();
                                }, selected: widget.djMix()),
                                const SizedBox(width: 6),
                                if (widget.queueSnapshot != null)
                                  ValueListenableBuilder<QueueSnapshot>(
                                    valueListenable: widget.queueSnapshot!,
                                    builder: (context, snapshot, _) {
                                      final liveQueueCount =
                                          snapshot.currentIndex < 0
                                          ? snapshot.queue.length
                                          : max(
                                              0,
                                              snapshot.queue.length -
                                                  snapshot.currentIndex -
                                                  1,
                                            );
                                      return pill(
                                        'Queue · $liveQueueCount',
                                        Icons.queue_music_rounded,
                                        () async {
                                          _selectionHaptic();
                                          final next = !showQueue;
                                          setState(() {
                                            showQueue = next;
                                            if (next) showLyrics = false;
                                          });
                                          if (next &&
                                              liveQueueCount == 0 &&
                                              (widget.autoPlay?.call() ??
                                                  true) &&
                                              widget.onLoadMoreQueue != null &&
                                              !_loadingMoreQueue) {
                                            unawaited(_triggerLoadMoreQueue());
                                          }
                                        },
                                        selected: showQueue,
                                      );
                                    },
                                  )
                                else
                                  pill(
                                    'Queue · ${widget.queueCount()}',
                                    Icons.queue_music_rounded,
                                    () async {
                                      _selectionHaptic();
                                      await widget.onOpenQueue();
                                      if (mounted) setState(() {});
                                    },
                                    selected: showQueue,
                                  ),
                              ],
                            ),
                          ),
                          SizedBox(height: compact ? 12 : 20),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          builder: (context, dragOffset, child) => Transform.translate(
            offset: Offset(0, dragOffset * .88),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _PlayerPressScale extends StatefulWidget {
  const _PlayerPressScale({required this.child});

  final Widget child;

  @override
  State<_PlayerPressScale> createState() => _PlayerPressScaleState();
}

class _PlayerPressScaleState extends State<_PlayerPressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: LumaMotion.press,
      reverseDuration: LumaMotion.press,
    );
    _scale = Tween<double>(begin: 1, end: LumaMotion.pressScale).animate(
      CurvedAnimation(
        parent: _controller,
        curve: LumaMotion.enterCurve,
        reverseCurve: LumaMotion.exitCurve,
      ),
    );
  }

  void _press(PointerDownEvent _) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _controller.forward();
  }

  void _release(PointerEvent _) => _controller.reverse();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final duration = LumaMotion.duration(context, LumaMotion.press);
    _controller
      ..duration = duration
      ..reverseDuration = duration;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _press,
    onPointerUp: _release,
    onPointerCancel: _release,
    child: ScaleTransition(scale: _scale, child: widget.child),
  );
}
