import 'package:flutter/material.dart';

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
    required this.onPlay,
    required this.onLike,
    required this.onToggleDownload,
    required this.onMore,
  });

  final Track track;
  final List<Track> queue;
  final bool isLiked;
  final bool isDownloaded;
  final ValueChanged<List<Track>> onPlay;
  final VoidCallback onLike;
  final VoidCallback onToggleDownload;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) => ListTile(
    key: ValueKey(track.id),
    contentPadding: const EdgeInsets.symmetric(vertical: 5),
    onTap: () => onPlay(queue),
    leading: TrackCover(track: track, size: 58),
    title: Text(
      track.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    ),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        track.artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: LumaColors.muted, fontSize: 12),
      ),
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: onLike,
          tooltip: isLiked ? 'Quitar de favoritas' : 'Guardar en favoritas',
          icon: Icon(
            isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: isLiked ? LumaColors.ink : LumaColors.muted,
            size: 21,
          ),
        ),
        IconButton(
          tooltip: track.isLocal && !isDownloaded
              ? 'Ya está en el teléfono'
              : isDownloaded
              ? 'Eliminar descarga'
              : 'Guardar sin conexión',
          onPressed: track.isLocal && !isDownloaded ? null : onToggleDownload,
          icon: Icon(
            isDownloaded
                ? Icons.download_done_rounded
                : Icons.download_for_offline_outlined,
            color: isDownloaded ? LumaColors.ink : LumaColors.muted,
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
  );
}
