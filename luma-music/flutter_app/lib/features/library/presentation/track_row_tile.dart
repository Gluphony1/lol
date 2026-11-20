import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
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
    required this.onMore,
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
  final VoidCallback onMore;

  Color _playbackAccent(BuildContext context) =>
      LumaTokens.of(context).playbackAccent;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      children: [
        AnimatedContainer(
          duration: LumaMotion.duration(context, LumaMotion.press),
          color: isCurrent ? LumaColors.surfaceRaised : Colors.transparent,
          child: Material(
            color: Colors.transparent,
            child: _TrackRowPressScale(
              onTap: () => onPlay(queue),
              child: Stack(
                children: [
                  ListTile(
                    key: ValueKey(track.id),
                    dense: true,
                    minVerticalPadding: 5,
                    horizontalTitleGap: 10,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    selected: isCurrent,
                    selectedColor: LumaColors.ink,
                    selectedTileColor: Colors.transparent,
                    leading: SizedBox.square(
                      dimension: 50,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          TrackCover(track: track, size: 50, radius: 6),
                          if (isCurrent && !isPreparing)
                            Positioned.fill(
                              child: CoverEqualizerOverlay(
                                isPlaying: isPlaying,
                                accent: _playbackAccent(context),
                                radius: 6,
                              ),
                            ),
                          if (isPreparing)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: LumaColors.background.withValues(
                                  alpha: .72,
                                ),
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
                    title: Text(
                      track.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(
                        children: [
                          Expanded(
                            child: Row(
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
                          ),
                        ],
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          onPressed: onLike,
                          tooltip: isLiked
                              ? 'Quitar de favoritas'
                              : 'Guardar en favoritas',
                          icon: Icon(
                            isLiked
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: isLiked ? LumaColors.ink : LumaColors.muted,
                            size: 21,
                          ),
                        ),
                        if (constraints.maxWidth >= 420)
                          IconButton(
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
                              size: 21,
                            ),
                          ),
                        IconButton(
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
                  ),
                  if (isCurrent)
                    Positioned(
                      left: 0,
                      top: 10,
                      bottom: 10,
                      child: AnimatedContainer(
                        duration: LumaMotion.duration(context, LumaMotion.ui),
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
        const Padding(
          padding: EdgeInsets.only(left: 68),
          child: Divider(height: 1, thickness: .5),
        ),
      ],
    ),
  );
}

class _TrackRowPressScale extends StatefulWidget {
  const _TrackRowPressScale({required this.onTap, required this.child});

  final VoidCallback onTap;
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
    onHighlightChanged: _setPressed,
    onTap: () {
      HapticFeedback.selectionClick();
      widget.onTap();
    },
    child: ScaleTransition(scale: _scale, child: widget.child),
  );
}
