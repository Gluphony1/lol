import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';

class TrackCover extends ConsumerWidget {
  const TrackCover({
    super.key,
    required this.track,
    required this.size,
    this.radius = 8,
  });

  final Track track;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: ColoredBox(
          color: LumaColors.surfaceRaised,
          child: _artwork(context, ref, pixels),
        ),
      ),
    );
  }

  Widget _artwork(BuildContext context, WidgetRef ref, int pixels) {
    final cover = track.cover.trim();
    if (cover.isNotEmpty) {
      final uri = Uri.tryParse(cover);
      if (uri?.scheme == 'http' || uri?.scheme == 'https') {
        return Image.network(
          cover,
          fit: BoxFit.cover,
          cacheWidth: pixels,
          cacheHeight: pixels,
          loadingBuilder: (_, child, progress) =>
              progress == null ? child : const _ArtworkLoading(),
          errorBuilder: (_, _, _) => const _LumaArtworkFallback(),
        );
      }
      final filePath = uri?.scheme == 'file' ? uri!.toFilePath() : cover;
      return Image.file(
        File(filePath),
        fit: BoxFit.cover,
        cacheWidth: pixels,
        cacheHeight: pixels,
        errorBuilder: (_, _, _) => const _LumaArtworkFallback(),
      );
    }
    if (!track.isLocal || track.uri.isEmpty) {
      return const _LumaArtworkFallback();
    }
    return FutureBuilder<String?>(
      future: ref.read(localAudioRepositoryProvider).artworkFor(track),
      builder: (context, snapshot) {
        final path = snapshot.data;
        if (path == null) return const _LumaArtworkFallback();
        return Image.file(
          File(path),
          fit: BoxFit.cover,
          cacheWidth: pixels,
          cacheHeight: pixels,
          errorBuilder: (_, _, _) => const _LumaArtworkFallback(),
        );
      },
    );
  }
}

class _ArtworkLoading extends StatelessWidget {
  const _ArtworkLoading();

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: LumaColors.surfaceRaised,
    child: Center(
      child: SizedBox.square(
        dimension: 16,
        child: CircularProgressIndicator(
          strokeWidth: 1.5,
          color: LumaColors.muted,
        ),
      ),
    ),
  );
}

class _LumaArtworkFallback extends StatelessWidget {
  const _LumaArtworkFallback();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: LumaColors.surfaceRaised,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.graphic_eq_rounded,
            size: 22,
            color: LumaColors.muted.withValues(alpha: .8),
          ),
          const SizedBox(height: 3),
          Text(
            'LUMA',
            style: TextStyle(
              color: LumaColors.muted.withValues(alpha: .72),
              fontSize: 7,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.5,
            ),
          ),
        ],
      ),
    ),
  );
}
