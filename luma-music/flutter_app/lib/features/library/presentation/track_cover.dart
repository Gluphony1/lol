import 'dart:async';
import 'dart:math' as math;
import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';

/// Keeps the current art visible while the next image is resolved and decoded.
/// This avoids the blank/fallback flash that was visible between tracks.
class TrackCover extends ConsumerStatefulWidget {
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
  ConsumerState<TrackCover> createState() => _TrackCoverState();
}

class _TrackCoverState extends ConsumerState<TrackCover> {
  ImageProvider<Object>? _provider;
  String? _requestedKey;
  int _requestGeneration = 0;

  int get _cachePixels =>
      (widget.size * MediaQuery.devicePixelRatioOf(context)).round();

  String get _sourceKey =>
      '${widget.track.id}|${widget.track.source}|${widget.track.cover}|${widget.track.uri}|$_cachePixels';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveIfNeeded();
  }

  @override
  void didUpdateWidget(covariant TrackCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolveIfNeeded();
  }

  void _resolveIfNeeded() {
    final key = _sourceKey;
    if (_requestedKey == key) return;
    _requestedKey = key;
    unawaited(_resolveArtwork(key, ++_requestGeneration));
  }

  Future<void> _resolveArtwork(String key, int generation) async {
    for (final candidate in await _artworkCandidates()) {
      if (!mounted || generation != _requestGeneration) return;
      final sized = ResizeImage.resizeIfNeeded(
        _cachePixels,
        _cachePixels,
        candidate,
      );
      if (!await _canDecode(sized)) continue;
      if (!mounted || generation != _requestGeneration) return;
      setState(() => _provider = sized);
      return;
    }

    if (!mounted || generation != _requestGeneration) return;
    // Synced likes can contain a device-local artwork path from the device
    // that originally downloaded the track. If that path is stale here, try
    // the catalog thumbnail before showing the Luma fallback.
    setState(() => _provider = null);
  }

  Future<List<ImageProvider<Object>>> _artworkCandidates() async {
    final candidates = <ImageProvider<Object>>[];
    final cover = widget.track.cover.trim();
    if (cover.startsWith('data:image/')) {
      final comma = cover.indexOf(',');
      if (comma >= 0) {
        try {
          candidates.add(MemoryImage(base64Decode(cover.substring(comma + 1))));
        } on FormatException {
          // Ignore invalid persisted data and continue through normal sources.
        }
      }
    } else if (cover.isNotEmpty) {
      final uri = Uri.tryParse(cover);
      if (uri?.scheme == 'http' || uri?.scheme == 'https') {
        final preferred = _preferredNetworkCover(uri!);
        candidates.add(NetworkImage(preferred));
        if (preferred != cover) candidates.add(NetworkImage(cover));
      } else {
        try {
          final path = uri?.scheme == 'file' ? uri!.toFilePath() : cover;
          final file = File(path);
          if (await file.exists()) candidates.add(FileImage(file));
        } catch (_) {
          // Old profile syncs may contain paths from another device.
        }
      }
    }

    if (widget.track.isLocal && widget.track.uri.isNotEmpty) {
      try {
        final path = await ref
            .read(localAudioRepositoryProvider)
            .artworkFor(widget.track);
        if (path != null && path.isNotEmpty && await File(path).exists()) {
          candidates.add(FileImage(File(path)));
        }
      } catch (_) {
        // Reading embedded art is best-effort; it must not block the row.
      }
    }

    if (widget.track.id.length == 11 && !widget.track.isLocal) {
      final encodedId = Uri.encodeComponent(widget.track.id);
      candidates.add(
        NetworkImage('https://i.ytimg.com/vi/$encodedId/hqdefault.jpg'),
      );
    }
    return candidates;
  }

  Future<bool> _canDecode(ImageProvider<Object> provider) async {
    Object? loadError;
    try {
      await precacheImage(
        provider,
        context,
        onError: (exception, _) => loadError = exception,
      );
    } catch (error) {
      loadError = error;
    }
    return loadError == null;
  }

  String _preferredNetworkCover(Uri uri) {
    if (uri.host != 'i.ytimg.com') return uri.toString();
    final videoThumbnail = RegExp(
      r'/(?:default|mqdefault|hqdefault|sddefault|maxresdefault)\.jpg$',
    );
    if (!videoThumbnail.hasMatch(uri.path)) return uri.toString();
    return uri
        .replace(path: uri.path.replaceFirst(videoThumbnail, '/hq720.jpg'))
        .toString();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox.square(
        dimension: widget.size,
        child: ColoredBox(
          color: LumaColors.surfaceRaised,
          child: AnimatedSwitcher(
            duration: LumaMotion.duration(context, LumaMotion.artworkSwap),
            switchInCurve: LumaMotion.enterCurve,
            switchOutCurve: LumaMotion.exitCurve,
            child: _provider == null
                ? const _LumaArtworkFallback(key: ValueKey('luma-fallback'))
                : Image(
                    key: ValueKey(_requestedKey),
                    image: _provider!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => const _LumaArtworkFallback(),
                  ),
          ),
        ),
      ),
    );
  }
}

/// A restrained playback signal rendered over the current track's artwork.
/// The ticker pauses whenever playback stops, animations are disabled, the app
/// is backgrounded, or its route is no longer active.
class CoverEqualizerOverlay extends StatefulWidget {
  const CoverEqualizerOverlay({
    super.key,
    required this.isPlaying,
    required this.accent,
    this.radius = 6,
  });

  final bool isPlaying;
  final Color accent;
  final double radius;

  @override
  State<CoverEqualizerOverlay> createState() => _CoverEqualizerOverlayState();
}

class _CoverEqualizerOverlayState extends State<CoverEqualizerOverlay>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;

  bool get _shouldAnimate =>
      widget.isPlaying &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      TickerMode.valuesOf(context).enabled &&
      !MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: LumaMotion.coverEqualizerCycle,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncAnimation());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant CoverEqualizerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _syncAnimation();

  void _syncAnimation() {
    if (!mounted) return;
    if (_shouldAnimate) {
      if (!_controller.isAnimating) _controller.repeat();
    } else if (_controller.isAnimating) {
      _controller
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(widget.radius),
    child: ColoredBox(
      color: Colors.black.withValues(
        alpha: LumaEffects.coverEqualizerScrimOpacity,
      ),
      child: Center(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            const staticHeights = <double>[.46, .88, .62];
            double heightFor(int index) {
              if (!_shouldAnimate) {
                return LumaEffects.coverEqualizerBarHeight *
                    staticHeights[index];
              }
              final phase = 2 * math.pi * _controller.value - index * .72;
              final level = .5 + .5 * math.sin(phase);
              return LumaEffects.coverEqualizerBarHeight *
                  (.18 + .82 * level.clamp(0.0, 1.0));
            }

            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var index = 0; index < staticHeights.length; index++)
                  Padding(
                    padding: EdgeInsets.only(
                      right: index == staticHeights.length - 1
                          ? 0
                          : LumaEffects.coverEqualizerBarGap,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: widget.accent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: SizedBox(
                        width: LumaEffects.coverEqualizerBarWidth,
                        height: heightFor(index),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _LumaArtworkFallback extends StatelessWidget {
  const _LumaArtworkFallback({super.key});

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
