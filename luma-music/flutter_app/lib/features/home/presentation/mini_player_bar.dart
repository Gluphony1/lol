import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
import '../../library/presentation/track_cover.dart';

/// Compact playback controls shared by the phone navigation bar and wide
/// layouts. Position updates stay inside the progress indicator subtree.
class MiniPlayerBar extends StatefulWidget {
  const MiniPlayerBar({
    super.key,
    required this.track,
    required this.isLiked,
    required this.isPlaying,
    required this.positionStream,
    required this.duration,
    required this.artworkAccent,
    required this.onOpen,
    required this.onToggleLike,
    required this.onTogglePlayback,
    this.onNext,
    this.onPrevious,
  });

  final Track track;
  final bool isLiked;
  final bool isPlaying;
  final Stream<Duration> positionStream;
  final Duration? Function() duration;
  final ValueListenable<Color> artworkAccent;
  final VoidCallback onOpen;
  final VoidCallback onToggleLike;
  final VoidCallback onTogglePlayback;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  @override
  State<MiniPlayerBar> createState() => _MiniPlayerBarState();
}

class _MiniPlayerBarState extends State<MiniPlayerBar> {
  double _dragDistance = 0;
  double _dragOffset = 0;
  double _settleFrom = 0;
  int _settleGeneration = 0;
  bool _isDragging = false;

  void _onDragStart(DragStartDetails _) {
    setState(() {
      _dragDistance = 0;
      _dragOffset = 0;
      _settleFrom = 0;
      _isDragging = true;
    });
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final delta = details.primaryDelta ?? 0;
    setState(() {
      _dragDistance += delta;
      _dragOffset = (_dragOffset + delta).clamp(-20.0, 0.0).toDouble();
    });
  }

  void _settleDrag() {
    if (!mounted) return;
    setState(() {
      _settleFrom = _dragOffset;
      _dragOffset = 0;
      _dragDistance = 0;
      _isDragging = false;
      _settleGeneration++;
    });
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity < -200 || _dragDistance < -32) {
      setState(() {
        _dragDistance = 0;
        _dragOffset = 0;
        _settleFrom = 0;
        _isDragging = false;
      });
      unawaited(HapticFeedback.lightImpact());
      widget.onOpen();
      return;
    }
    _settleDrag();
  }

  Widget _positionedCard(BuildContext context, Widget child) {
    if (_isDragging) {
      return Transform.translate(offset: Offset(0, _dragOffset), child: child);
    }
    if (_settleFrom == 0) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey(_settleGeneration),
      tween: Tween(begin: _settleFrom, end: 0),
      duration: LumaMotion.duration(context, LumaMotion.sheetDismiss),
      curve: LumaMotion.enterCurve,
      onEnd: () {
        if (mounted && _settleFrom != 0) {
          setState(() => _settleFrom = 0);
        }
      },
      builder: (context, offset, child) =>
          Transform.translate(offset: Offset(0, offset), child: child),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    explicitChildNodes: true,
    label: 'Now playing: ${widget.track.title} by ${widget.track.displayArtist}',
    hint: 'Tap or swipe up to open the player',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onOpen,
      onVerticalDragStart: _onDragStart,
      onVerticalDragUpdate: _onDragUpdate,
      onVerticalDragEnd: _onDragEnd,
      onVerticalDragCancel: _settleDrag,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity < -240 && widget.onNext != null) {
          unawaited(HapticFeedback.selectionClick());
          widget.onNext!();
        } else if (velocity > 240 && widget.onPrevious != null) {
          unawaited(HapticFeedback.selectionClick());
          widget.onPrevious!();
        }
      },
      child: _positionedCard(
        context,
        Container(
          height: 58,
          margin: const EdgeInsets.fromLTRB(10, 2, 10, 6),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: LumaTokens.of(context).surfaceRaised,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Colors.white.withValues(alpha: .08),
              width: 0.6,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x55000000),
                blurRadius: 14,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: RepaintBoundary(
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const SizedBox(width: 8),
                      SizedBox.square(
                        dimension: 42,
                        child: TrackCover(
                          track: widget.track,
                          size: 42,
                          radius: 6,
                          heroTag: 'cover-${widget.track.id}',
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              widget.track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: LumaTokens.of(context).content,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              widget.track.displayArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: LumaTokens.of(context).contentMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: widget.isPlaying ? 'Pause' : 'Play',
                        visualDensity: VisualDensity.compact,
                        onPressed: widget.onTogglePlayback,
                        icon: Icon(
                          widget.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: LumaTokens.of(context).content,
                          size: 28,
                        ),
                      ),
                      if (widget.onNext != null)
                        IconButton(
                          tooltip: 'Next track',
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.onNext,
                          icon: Icon(
                            Icons.skip_next_rounded,
                            color: LumaTokens.of(context).content,
                            size: 25,
                          ),
                        )
                      else
                        ValueListenableBuilder<Color>(
                          valueListenable: widget.artworkAccent,
                          builder: (context, accent, _) => IconButton(
                            tooltip: widget.isLiked
                                ? 'Remove from liked songs'
                                : 'Like song',
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.onToggleLike,
                            icon: Icon(
                              widget.isLiked
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: widget.isLiked ? accent : LumaColors.muted,
                              size: 21,
                            ),
                          ),
                        ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
                StreamBuilder<Duration>(
                  stream: widget.positionStream,
                  builder: (context, snapshot) {
                    final duration = widget.duration()?.inMilliseconds ?? 0;
                    final position = snapshot.data?.inMilliseconds ?? 0;
                    final progress = duration <= 0
                        ? 0.0
                        : (position / duration).clamp(0.0, 1.0);
                    return ValueListenableBuilder<Color>(
                      valueListenable: widget.artworkAccent,
                      builder: (context, accent, _) => LinearProgressIndicator(
                        value: progress,
                        minHeight: 2,
                        color: accent.computeLuminance() < 0.2
                            ? LumaColors.ink
                            : accent,
                        backgroundColor: Colors.white.withValues(alpha: .08),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
