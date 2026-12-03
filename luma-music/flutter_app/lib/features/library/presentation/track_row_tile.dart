import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
import '../../../core/theme/luma_visual_theme.dart';
import 'track_cover.dart';

class TrackRowTile extends StatelessWidget {
  const TrackRowTile({
    super.key,
    required this.track,
    required this.queue,
    required this.isLiked,
    required this.isDownloaded,
    required this.isCurrent,
    required this.isPlaying,
    required this.isPreparing,
    required this.onPlay,
    required this.onLike,
    required this.onToggleDownload,
    required this.onAddToPlaylist,
    required this.onMore,
    required this.onToggleSelection,
    required this.onBeginSelection,
    this.selectionMode = false,
    this.isSelected = false,
    this.compactTrailing = false,
    this.offlineUnavailable = false,
  });

  final Track track;
  final List<Track> queue;
  final bool isLiked;
  final bool isDownloaded;
  final bool isCurrent;
  final bool isPlaying;
  final bool isPreparing;
  final ValueChanged<List<Track>> onPlay;
  final VoidCallback onLike;
  final VoidCallback onToggleDownload;
  final VoidCallback onAddToPlaylist;
  final VoidCallback onMore;
  final VoidCallback onToggleSelection;
  final VoidCallback onBeginSelection;
  final bool selectionMode;
  final bool isSelected;
  final bool compactTrailing;
  final bool offlineUnavailable;

  Color _playbackAccent(BuildContext context) =>
      LumaTokens.of(context).playbackAccent;

  @override
  Widget build(BuildContext context) {
    final visualTheme = LumaVisualTheme.of(context);
    final coverSize = visualTheme.rowCoverSize;
    final coverRadius = visualTheme.coverRadiusFor(coverSize);
    return SizedBox(
      height: visualTheme.rowHeight,
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            Expanded(
              child: AnimatedScale(
                scale: isCurrent && !MediaQuery.disableAnimationsOf(context)
                    ? 1.015
                    : 1.0,
                duration: LumaMotion.duration(context, LumaMotion.ui),
                curve: LumaMotion.enterCurve,
                child: Material(
                  color: isCurrent
                      ? LumaTokens.of(context).surfaceRaised
                      : isSelected
                      ? _playbackAccent(context).withValues(alpha: .12)
                      : Colors.transparent,
                  elevation: isCurrent ? 2 : 0,
                  shadowColor: Colors.black54,
                  shape: visualTheme.cardShape(
                    _playbackAccent(context),
                    selected: isCurrent || isSelected,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _TrackRowPressScale(
                    onTap: () {
                      if (selectionMode) {
                        onToggleSelection();
                      } else {
                        onPlay(queue);
                      }
                    },
                    onLongPress: onBeginSelection,
                    child: Stack(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            children: [
                              SizedBox.square(
                                dimension: coverSize,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    TrackCover(
                                      track: track,
                                      size: coverSize,
                                      radius: coverRadius,
                                      offlineUnavailable: offlineUnavailable,
                                    ),
                                    if (isCurrent && !isPreparing)
                                      Positioned.fill(
                                        child: CoverEqualizerOverlay(
                                          isPlaying: isPlaying,
                                          accent: _playbackAccent(context),
                                          radius: coverRadius,
                                        ),
                                      ),
                                    if (isPreparing)
                                      DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: LumaColors.background
                                              .withValues(alpha: .72),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: const Center(
                                          child: SizedBox.square(
                                            dimension: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge,
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            track.artist,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                        ),
                                        if (isDownloaded ||
                                            track.isOffline) ...[
                                          const SizedBox(width: 5),
                                          const Icon(
                                            Icons.offline_pin_rounded,
                                            size: 13,
                                            color: LumaColors.muted,
                                            semanticLabel: 'Available offline',
                                          ),
                                        ],
                                        if (track.year.trim().isNotEmpty)
                                          Flexible(
                                            child: Text(
                                              ' · ${track.year.trim()}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              if (selectionMode)
                                AnimatedSwitcher(
                                  duration: LumaMotion.duration(
                                    context,
                                    LumaMotion.ui,
                                  ),
                                  child: Icon(
                                    isSelected
                                        ? Icons.check_circle_rounded
                                        : Icons.circle_outlined,
                                    key: ValueKey(isSelected),
                                    color: isSelected
                                        ? _playbackAccent(context)
                                        : LumaColors.muted,
                                    size: 21,
                                  ),
                                )
                              else
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      onPressed: onLike,
                                      visualDensity: VisualDensity.compact,
                                      tooltip: isLiked
                                          ? 'Quitar de favoritas'
                                          : 'Guardar en favoritas',
                                      icon: Icon(
                                        isLiked
                                            ? Icons.favorite_rounded
                                            : Icons.favorite_border_rounded,
                                        color: isLiked
                                            ? LumaColors.ink
                                            : LumaColors.muted,
                                        size: 20,
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: onAddToPlaylist,
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Add to playlist',
                                      icon: const Icon(
                                        Icons.playlist_add_rounded,
                                        color: LumaColors.muted,
                                        size: 20,
                                      ),
                                    ),
                                    if (!compactTrailing &&
                                        constraints.maxWidth >= 420)
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: track.isLocal && !isDownloaded
                                            ? 'Ya está en el teléfono'
                                            : isDownloaded
                                            ? 'Eliminar descarga'
                                            : 'Guardar sin conexión',
                                        onPressed:
                                            track.isLocal && !isDownloaded
                                            ? null
                                            : onToggleDownload,
                                        icon: Icon(
                                          isDownloaded
                                              ? Icons.download_done_rounded
                                              : Icons
                                                    .download_for_offline_outlined,
                                          color: isDownloaded
                                              ? LumaColors.ink
                                              : LumaColors.muted,
                                          size: 20,
                                        ),
                                      ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Más acciones',
                                      onPressed: onMore,
                                      icon: const Icon(
                                        Icons.more_vert_rounded,
                                        color: LumaColors.muted,
                                        size: 20,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        if (isCurrent)
                          Positioned(
                            left: 0,
                            top: 10,
                            bottom: 10,
                            child: AnimatedContainer(
                              duration: LumaMotion.duration(
                                context,
                                LumaMotion.ui,
                              ),
                              width: 3,
                              decoration: BoxDecoration(
                                color: _playbackAccent(context),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(left: 68),
              child: Divider(height: 1, thickness: .5),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrackRowPressScale extends StatefulWidget {
  const _TrackRowPressScale({
    required this.onTap,
    required this.onLongPress,
    required this.child,
  });

  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final Widget child;

  @override
  State<_TrackRowPressScale> createState() => _TrackRowPressScaleState();
}

class _TrackRowPressScaleState extends State<_TrackRowPressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: LumaMotion.press);
    _scale = Tween<double>(begin: 1, end: LumaMotion.pressScale).animate(
      CurvedAnimation(parent: _controller, curve: LumaMotion.enterCurve),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.duration = LumaMotion.duration(context, LumaMotion.press);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (pressed) {
      unawaited(_controller.forward());
    } else {
      unawaited(_controller.reverse());
    }
  }

  @override
  Widget build(BuildContext context) => InkWell(
    splashFactory: InkSparkle.splashFactory,
    onHighlightChanged: _setPressed,
    onLongPress: () {
      HapticFeedback.selectionClick();
      widget.onLongPress();
    },
    onTap: () {
      HapticFeedback.selectionClick();
      widget.onTap();
    },
    child: ScaleTransition(scale: _scale, child: widget.child),
  );
}
