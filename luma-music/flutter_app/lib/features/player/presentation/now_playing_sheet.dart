import 'dart:async';
import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/models/lyric_line.dart';
import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
import '../../library/presentation/track_cover.dart';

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
      final target = (index * 56.0 - 56.0).clamp(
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
      color: LumaColors.surfaceRaised,
      borderRadius: BorderRadius.circular(LumaRadii.playerPanel),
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
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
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
                            final fadeColor = LumaColors.surfaceRaised;
                            return Stack(
                              children: [
                                Positioned.fill(
                                  child: ListView.builder(
                                    controller: _lyricsScrollController,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    itemExtent: 56,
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
                                            child: AnimatedContainer(
                                              duration: LumaMotion.duration(
                                                context,
                                                LumaMotion.press,
                                              ),
                                              alignment: Alignment.centerLeft,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: active
                                                    ? accent.withValues(
                                                        alpha: .12,
                                                      )
                                                    : Colors.transparent,
                                                borderRadius:
                                                    BorderRadius.circular(10),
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
                                                          ? LumaColors.ink
                                                          : LumaColors.muted,
                                                      fontSize: active
                                                          ? 17
                                                          : 14,
                                                      fontWeight: active
                                                          ? FontWeight.w700
                                                          : FontWeight.w500,
                                                      height: 1.15,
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
                                ),
                                Positioned(
                                  top: 0,
                                  left: 0,
                                  right: 0,
                                  height: 30,
                                  child: IgnorePointer(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [
                                            fadeColor,
                                            fadeColor.withValues(alpha: 0),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  bottom: 0,
                                  left: 0,
                                  right: 0,
                                  height: 30,
                                  child: IgnorePointer(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [
                                            fadeColor.withValues(alpha: 0),
                                            fadeColor,
                                          ],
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
              ),
            ],
          ),
        ),
      ),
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
    final useAmbientArtwork = !track.usesVideoThumbnailArtwork;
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
        onVerticalDragStart: showLyrics ? null : _startDismissDrag,
        onVerticalDragUpdate: showLyrics ? null : _updateDismissDrag,
        onVerticalDragEnd: showLyrics ? null : _finishDismissDrag,
        onVerticalDragCancel: showLyrics ? null : _settleDismissDrag,
        child: ValueListenableBuilder<double>(
          valueListenable: _dismissDragOffset,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (useAmbientArtwork)
                RepaintBoundary(
                  child: IgnorePointer(
                    child: ClipRect(
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: tokens.ambientBlurSigma,
                          sigmaY: tokens.ambientBlurSigma,
                        ),
                        child: Opacity(
                          opacity: tokens.ambientArtworkOpacity,
                          child: Transform.scale(
                            scale: tokens.ambientArtworkScale,
                            child: TrackCover(
                              track: track,
                              size: tokens.ambientArtworkSize,
                              radius: 0,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (useAmbientArtwork)
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          tokens.canvas.withValues(
                            alpha: tokens.ambientScrimTopOpacity,
                          ),
                          tokens.canvas.withValues(
                            alpha: tokens.ambientScrimBottomOpacity,
                          ),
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
                            height: 44,
                            decoration: BoxDecoration(
                              color: selected
                                  ? tokens.playbackAccent.withValues(alpha: .14)
                                  : LumaColors.surfaceRaised,
                              borderRadius: BorderRadius.circular(999),
                              boxShadow: label == 'DJ Mix' && selected
                                  ? [
                                      BoxShadow(
                                        color: tokens.playbackAccent.withValues(
                                          alpha: .12,
                                        ),
                                        blurRadius: LumaEffects.djGlowBlur,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: onPressed,
                                borderRadius: BorderRadius.circular(999),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      icon,
                                      size: 17,
                                      color: selected
                                          ? tokens.playbackAccent
                                          : LumaColors.ink,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: selected
                                              ? tokens.playbackAccent
                                              : LumaColors.ink,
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
                              height: 48,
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
                                            color: LumaColors.muted,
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
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  action(
                                    'More track actions',
                                    Icons.more_vert_rounded,
                                    () {
                                      _selectionHaptic();
                                      widget.onMore();
                                    },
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
                                        child: showLyrics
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
                                                      child: Hero(
                                                        tag:
                                                            'cover-${track.id}',
                                                        child: TrackCover(
                                                          track: track,
                                                          size: coverSize,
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
                                          fontSize: compact ? 20 : 24,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -.2,
                                          height: 1.08,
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
                                          '${track.artist}  ›',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: LumaColors.muted,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              action(
                                'Listen together',
                                Icons.radio_rounded,
                                () async {
                                  _selectionHaptic();
                                  await widget.onOpenListenTogether();
                                  if (mounted) setState(() {});
                                },
                                color: tokens.playbackAccent,
                                background: tokens.playbackAccent.withValues(
                                  alpha: .12,
                                ),
                              ),
                              action(
                                widget.onShare == null
                                    ? 'Sharing unavailable'
                                    : 'Share track',
                                Icons.ios_share_rounded,
                                widget.onShare == null
                                    ? null
                                    : () {
                                        _commitHaptic();
                                        widget.onShare!();
                                      },
                                color: widget.onShare == null
                                    ? LumaColors.muted.withValues(alpha: .45)
                                    : LumaColors.ink,
                              ),
                              action(
                                _isLiked(track)
                                    ? 'Remove from liked songs'
                                    : 'Like song',
                                _isLiked(track)
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                () {
                                  final liked = !_isLiked(track);
                                  setState(() {
                                    _optimisticLikedTrackId = track.id;
                                    _optimisticLikedValue = liked;
                                  });
                                  _commitHaptic();
                                  widget.onLike(track);
                                },
                                color: _isLiked(track)
                                    ? tokens.playbackAccent
                                    : LumaColors.ink,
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
                                                        inactiveColor:
                                                            LumaColors.border,
                                                        isPlaying: widget
                                                            .playing(),
                                                      )
                                                    : _WaveformBarsPainter(
                                                        phase:
                                                            _wavePhaseController,
                                                        progress: progress,
                                                        activeColor: tokens
                                                            .playbackAccent,
                                                        inactiveColor:
                                                            LumaColors.border,
                                                        isPlaying: widget
                                                            .playing(),
                                                      ),
                                              ),
                                            ),
                                          ),
                                        SliderTheme(
                                          data: Theme.of(context).sliderTheme
                                              .copyWith(
                                                trackHeight: 2,
                                                thumbShape:
                                                    style == SeekBarStyle.line
                                                    ? const RoundSliderThumbShape(
                                                        enabledThumbRadius: 7,
                                                      )
                                                    : SliderComponentShape
                                                          .noThumb,
                                                overlayShape:
                                                    const RoundSliderOverlayShape(
                                                      overlayRadius: 16,
                                                    ),
                                                activeTrackColor:
                                                    style == SeekBarStyle.line
                                                    ? tokens.playbackAccent
                                                    : Colors.transparent,
                                                inactiveTrackColor:
                                                    style == SeekBarStyle.line
                                                    ? LumaColors.border
                                                    : Colors.transparent,
                                                thumbColor:
                                                    tokens.playbackAccent,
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
                                          style: const TextStyle(
                                            color: LumaColors.muted,
                                            fontSize: 11,
                                            fontFeatures:
                                                LumaTypography.tabularFigures,
                                          ),
                                        ),
                                        Text(
                                          _formatDuration(duration),
                                          style: const TextStyle(
                                            color: LumaColors.muted,
                                            fontSize: 11,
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
                              final accent = tokens.playbackAccent;
                              Widget transport(
                                IconData icon,
                                String tooltip,
                                VoidCallback callback, {
                                bool selected = false,
                                double size = 25,
                              }) => _PlayerPressScale(
                                child: AnimatedScale(
                                  scale: selected ? 1.04 : 1,
                                  duration: LumaMotion.duration(
                                    context,
                                    LumaMotion.ui,
                                  ),
                                  child: AnimatedContainer(
                                    duration: LumaMotion.duration(
                                      context,
                                      LumaMotion.ui,
                                    ),
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? accent.withValues(alpha: .14)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: IconButton(
                                      tooltip: tooltip,
                                      onPressed: callback,
                                      style: IconButton.styleFrom(
                                        foregroundColor: selected
                                            ? accent
                                            : LumaColors.muted,
                                        minimumSize: const Size(48, 48),
                                      ),
                                      icon: Icon(icon, size: size),
                                    ),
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
                                    size: 34,
                                  ),
                                  _PlayerPressScale(
                                    child: AnimatedContainer(
                                      duration: LumaMotion.duration(
                                        context,
                                        LumaMotion.playbackMorph,
                                      ),
                                      curve: LumaMotion.playbackMorphCurve,
                                      width: 64,
                                      height: 64,
                                      decoration: BoxDecoration(
                                        color: accent,
                                        borderRadius: BorderRadius.circular(
                                          widget.playing()
                                              ? LumaRadii.playbackMorphSquircle
                                              : LumaRadii.playbackMorphCircle,
                                        ),
                                      ),
                                      child: Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          onTap: () {
                                            _selectionHaptic();
                                            widget.onTogglePlayback();
                                          },
                                          borderRadius: BorderRadius.circular(
                                            widget.playing()
                                                ? LumaRadii
                                                      .playbackMorphSquircle
                                                : LumaRadii.playbackMorphCircle,
                                          ),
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
                                                size: 34,
                                                color: LumaColors.onAccent(
                                                  accent,
                                                ),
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
                                    size: 34,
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

                          // 5. Equal quick-action pills.
                          Row(
                            children: [
                              pill('Lyrics', Icons.lyrics_rounded, () {
                                final next = !showLyrics;
                                setState(() => showLyrics = next);
                                _selectionHaptic();
                                if (next) unawaited(_loadCurrentLyrics());
                              }, selected: showLyrics),
                              const SizedBox(width: 8),
                              pill('DJ Mix', Icons.graphic_eq_rounded, () {
                                widget.onToggleDjMix();
                                _selectionHaptic();
                              }, selected: widget.djMix()),
                              const SizedBox(width: 8),
                              pill(
                                'Queue · ${widget.queueCount()}',
                                Icons.queue_music_rounded,
                                () async {
                                  _selectionHaptic();
                                  await widget.onOpenQueue();
                                  if (mounted) setState(() {});
                                },
                              ),
                            ],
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
