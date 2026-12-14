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
    this.onPlayNext,
    this.onSelectionDragUpdate,
    this.onSelectionDragEnd,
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
  final VoidCallback? onPlayNext;
  final GestureLongPressMoveUpdateCallback? onSelectionDragUpdate;
  final VoidCallback? onSelectionDragEnd;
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
    return RepaintBoundary(
      child: SizedBox(
        height: visualTheme.rowHeight,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final tileContent = Column(
      children: [
        Expanded(
          child: Material(
            color: isSelected
                ? _playbackAccent(context).withValues(alpha: .14)
                : Colors.transparent,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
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
              onSelectionDragUpdate: onSelectionDragUpdate,
              onSelectionDragEnd: onSelectionDragEnd,
              child: Stack(
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isSelected ? 6 : 0,
                    ),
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
                                    borderRadius: BorderRadius.circular(6),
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
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelLarge
                                    ?.copyWith(
                                      color: isCurrent
                                          ? _playbackAccent(context)
                                          : LumaColors.ink,
                                      fontWeight: isCurrent
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                    ),
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      track.displayArtist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ),
                                  if (isDownloaded || track.isOffline) ...[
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
                              if (!compactTrailing && constraints.maxWidth >= 420)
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
                              if (!compactTrailing && constraints.maxWidth >= 420)
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: track.isLocal && !isDownloaded
                                      ? 'Ya está en el teléfono'
                                      : isDownloaded
                                      ? 'Eliminar descarga'
                                      : 'Guardar sin conexión',
                                  onPressed: track.isLocal && !isDownloaded
                                      ? null
                                      : onToggleDownload,
                                  icon: Icon(
                                    isDownloaded
                                        ? Icons.download_done_rounded
                                        : Icons.download_for_offline_outlined,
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
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(left: coverSize + 12),
          child: const Divider(
            height: 1,
            thickness: .4,
            color: Color(0x5527272A),
          ),
        ),
      ],
    );
            if (selectionMode || onPlayNext == null) {
              return tileContent;
            }
            return Dismissible(
              key: ValueKey('swipe-${track.source}-${track.id}-${track.uri}'),
              direction: DismissDirection.startToEnd,
              dismissThresholds: const {DismissDirection.startToEnd: 0.24},
              confirmDismiss: (_) async {
                unawaited(HapticFeedback.mediumImpact());
                onPlayNext!();
                return false;
              },
              background: Container(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.only(left: 16),
                decoration: BoxDecoration(
                  color: LumaTokens.of(context).surfaceRaised,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.playlist_play_rounded,
                      color: LumaColors.ink,
                      size: 22,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Play next',
                      style: TextStyle(
                        color: LumaColors.ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              child: tileContent,
            );
          },
        ),
      ),
    );
  }
}

class _TrackRowPressScale extends StatefulWidget {
  const _TrackRowPressScale({
    required this.onTap,
    required this.onLongPress,
    this.onSelectionDragUpdate,
    this.onSelectionDragEnd,
    required this.child,
  });

  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final GestureLongPressMoveUpdateCallback? onSelectionDragUpdate;
  final VoidCallback? onSelectionDragEnd;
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
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onLongPressStart: (_) {
      HapticFeedback.selectionClick();
      widget.onLongPress();
    },
    onLongPressMoveUpdate: widget.onSelectionDragUpdate,
    onLongPressEnd: widget.onSelectionDragEnd == null
        ? null
        : (_) => widget.onSelectionDragEnd!(),
    child: InkWell(
      splashFactory: InkSparkle.splashFactory,
      onHighlightChanged: _setPressed,
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onTap();
      },
      child: ScaleTransition(scale: _scale, child: widget.child),
    ),
  );
}
