import 'dart:async';
import 'dart:math' as math;
import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
import '../../../core/theme/luma_visual_theme.dart';

/// Keeps the current art visible while the next image is resolved and decoded.
/// This avoids the blank/fallback flash that was visible between tracks.
class TrackCover extends ConsumerStatefulWidget {
  const TrackCover({
    super.key,
    required this.track,
    required this.size,
    this.radius = 8,
    this.heroTag,
    this.offlineUnavailable = false,
  });

  final Track track;
  final double size;
  final double radius;
  final String? heroTag;
  final bool offlineUnavailable;

  @override
  ConsumerState<TrackCover> createState() => _TrackCoverState();
}

class _TrackCoverState extends ConsumerState<TrackCover> {
  List<ImageProvider<Object>> _providers = const [];
  int _providerIndex = 0;
  String? _requestedKey;
  int _requestGeneration = 0;
  int? _scheduledFailureIndex;
  Timer? _loadTimeout;
  String? _albumArtworkRequestKey;
  DateTime? _lastAlbumArtworkAttemptAt;

  int get _cachePixels {
    final scaled = (widget.size * MediaQuery.devicePixelRatioOf(context))
        .round();
    if (widget.size <= 72) {
      return math.min(144, math.max(96, scaled));
    }
    return scaled;
  }

  String get _sourceKey =>
      '${widget.track.id}|${widget.track.source}|${widget.track.cover}|${widget.track.uri}|$_cachePixels|${widget.offlineUnavailable}';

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
    final candidates = await _artworkCandidates();
    if (!mounted || generation != _requestGeneration) return;
    // Keep the previous artwork until this track's sources are ready, then let
    // Image report decode/network failures so the next source can be tried.
    setState(() {
      _providers = candidates
          .map(
            (candidate) => ResizeImage(
              candidate,
              width: _cachePixels,
              height: _cachePixels,
              // Keep the source aspect ratio while bounding its decoded size.
              policy: ResizeImagePolicy.fit,
            ),
          )
          .toList(growable: false);
      _providerIndex = 0;
      _scheduledFailureIndex = null;
    });
    _armLoadTimeout(generation, 0);
  }

  Future<List<ImageProvider<Object>>> _artworkCandidates() async {
    final candidates = <ImageProvider<Object>>[];
    if (widget.track.requiresAlbumArtworkResolution) {
      final cachedAlbumArtwork = await ref
          .read(offlineLibraryProvider)
          .cachedAlbumArtworkPath(widget.track.id);
      if (cachedAlbumArtwork != null) {
        final file = File(cachedAlbumArtwork);
        if (await file.exists()) candidates.add(FileImage(file));
      }
    }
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
        if (!widget.track.isOffline && !widget.offlineUnavailable) {
          if (!widget.track.usesVideoThumbnailArtwork) {
            candidates.addAll(_higherResolutionCandidates(uri!));
          }
          // Prefer verified release artwork from `luma-album-artwork` (added
          // above), but fall back to the track's own remote cover URL when no
          // catalog release cover is cached yet.
          candidates.add(NetworkImage(uri.toString()));
        }
      } else {
        try {
          final path = uri?.scheme == 'file' ? uri!.toFilePath() : cover;
          final file = File(path);
          if (await file.exists()) {
            candidates.add(FileImage(file));
          }
        } catch (_) {
          // Old profile syncs may contain paths from another device.
        }
      }
    }

    // Offline rows must not depend on a remote cover. If the cached cover is
    // missing, recover embedded audio artwork before showing the fallback.
    final missingOfflineFileCover =
        widget.track.isOffline &&
        widget.track.usesVideoThumbnailArtwork &&
        candidates.isEmpty;
    if ((widget.track.source == 'device' || missingOfflineFileCover) &&
        widget.track.uri.isNotEmpty) {
      try {
        final path = await ref
            .read(localAudioRepositoryProvider)
            .artworkFor(widget.track);
        if (path != null && path.isNotEmpty && await File(path).exists()) {
          final persistedPath = widget.track.isOffline
              ? (await ref
                        .read(offlineLibraryProvider)
                        .persistEmbeddedArtwork(
                          track: widget.track,
                          artworkPath: path,
                        ))
                    .cover
              : path;
          final artworkFile = File(persistedPath);
          if (!await artworkFile.exists()) return candidates;
          final embeddedArtwork = FileImage(artworkFile);
          if (widget.track.isOffline) {
            candidates.insert(0, embeddedArtwork);
          } else {
            candidates.add(embeddedArtwork);
          }
        }
      } catch (_) {
        // Reading embedded art is best-effort; it must not block the row.
      }
    }

    if (!widget.offlineUnavailable &&
        widget.track.source != 'device' &&
        RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(widget.track.id)) {
      candidates.add(
        NetworkImage('https://i.ytimg.com/vi/${widget.track.id}/hqdefault.jpg'),
      );
    }

    return _deduplicateCandidates(candidates);
  }

  List<ImageProvider<Object>> _higherResolutionCandidates(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host.endsWith('googleusercontent.com')) {
      final upgraded = uri.toString().replaceFirst(
        RegExp(r'=w\d+-h\d+[^#]*$'),
        '=w$_cachePixels-h$_cachePixels-l90-rj',
      );
      if (upgraded != uri.toString()) return [NetworkImage(upgraded)];
    }

    return const [];
  }

  void _scheduleAlbumArtworkResolution(String baseUrl) {
    final track = widget.track;
    if (baseUrl.isEmpty ||
        !track.requiresAlbumArtworkResolution ||
        track.source == 'device' ||
        widget.offlineUnavailable) {
      return;
    }
    final requestKey =
        '$baseUrl|${track.id}|${track.title}|${track.artist}|${track.durationSeconds}';
    if (_albumArtworkRequestKey == requestKey) return;
    final lastAttempt = _lastAlbumArtworkAttemptAt;
    if (lastAttempt != null &&
        DateTime.now().difference(lastAttempt) < const Duration(minutes: 2)) {
      return;
    }
    _albumArtworkRequestKey = requestKey;
    _lastAlbumArtworkAttemptAt = DateTime.now();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_resolveAlbumArtwork(track, baseUrl, requestKey));
      }
    });
  }

  Future<void> _resolveAlbumArtwork(
    Track track,
    String baseUrl,
    String requestKey,
  ) async {
    try {
      final cached = await ref
          .read(offlineLibraryProvider)
          .cachedAlbumArtworkPath(track.id);
      if (cached != null) {
        await _showResolvedAlbumArtwork(cached, track, requestKey);
        return;
      }
      final artworkUrl = await ref
          .read(albumArtworkResolverProvider)
          .resolve(track, baseUrl: baseUrl);
      if (artworkUrl == null || artworkUrl.isEmpty) {
        _allowArtworkRetry(requestKey);
        return;
      }
      final cachedPath = await ref
          .read(offlineLibraryProvider)
          .cacheResolvedAlbumArtwork(
            trackId: track.id,
            artworkUrl: artworkUrl,
            baseUrl: baseUrl,
            client: ref.read(httpClientProvider),
          );
      await _showResolvedAlbumArtwork(
        cachedPath ?? artworkUrl,
        track,
        requestKey,
      );
    } catch (_) {
      // Keep the currently available artwork. Resolution is best-effort and
      // must never block scrolling or playback.
      _allowArtworkRetry(requestKey);
    }
  }

  void _allowArtworkRetry(String requestKey) {
    if (!mounted || _albumArtworkRequestKey != requestKey) return;
    // Let a later rebuild retry after the short per-widget cooldown. The
    // shared resolver still coalesces requests and caches negative results.
    setState(() => _albumArtworkRequestKey = null);
  }

  Future<void> _showResolvedAlbumArtwork(
    String pathOrUrl,
    Track track,
    String requestKey,
  ) async {
    if (!mounted ||
        _albumArtworkRequestKey != requestKey ||
        widget.track.id != track.id) {
      return;
    }
    final uri = Uri.tryParse(pathOrUrl);
    final ImageProvider<Object> provider;
    if (uri?.scheme == 'http' || uri?.scheme == 'https') {
      provider = NetworkImage(pathOrUrl);
    } else {
      final file = File(uri?.scheme == 'file' ? uri!.toFilePath() : pathOrUrl);
      if (!await file.exists()) return;
      provider = FileImage(file);
    }
    if (!mounted || _albumArtworkRequestKey != requestKey) return;
    final resizedProvider = ResizeImage(
      provider,
      width: _cachePixels,
      height: _cachePixels,
      policy: ResizeImagePolicy.fit,
    );
    setState(() {
      _providers = [
        resizedProvider,
        ..._providers.where((candidate) => candidate != resizedProvider),
      ];
      _providerIndex = 0;
      _scheduledFailureIndex = null;
    });
    _armLoadTimeout(_requestGeneration, 0);
  }

  List<ImageProvider<Object>> _deduplicateCandidates(
    List<ImageProvider<Object>> candidates,
  ) {
    final seen = <String>{};
    return candidates
        .where((candidate) {
          if (candidate is NetworkImage) return seen.add(candidate.url);
          return true;
        })
        .toList(growable: false);
  }

  void _armLoadTimeout(int generation, int index) {
    _loadTimeout?.cancel();
    if (index >= _providers.length || _providers[index] is! ResizeImage) {
      return;
    }
    _loadTimeout = Timer(const Duration(seconds: 8), () {
      if (mounted && generation == _requestGeneration) {
        _advanceCandidate(index, timedOut: true);
      }
    });
  }

  void _advanceCandidate(int failedIndex, {bool timedOut = false}) {
    if (!mounted || failedIndex != _providerIndex) return;
    _loadTimeout?.cancel();
    if (!timedOut && failedIndex < _providers.length) {
      unawaited(_providers[failedIndex].evict());
    }
    if (_providerIndex + 1 >= _providers.length) {
      // A timeout is not proof that the only available image is broken. Keep
      // its ImageStream alive so a slow but valid cover can still arrive.
      // Actual image errors continue to clear the failed candidate.
      if (timedOut) return;
      setState(() {
        _providers = const [];
        _providerIndex = 0;
      });
      return;
    }
    setState(() {
      _providerIndex++;
      _scheduledFailureIndex = null;
    });
    _armLoadTimeout(_requestGeneration, _providerIndex);
  }

  Widget _failedImage(int index) {
    if (_scheduledFailureIndex != index) {
      _scheduledFailureIndex = index;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scheduledFailureIndex == index) {
          _advanceCandidate(index);
        }
      });
    }
    return _LumaArtworkFallback(
      offlineUnavailable: widget.offlineUnavailable,
      size: widget.size,
      videoThumbnail: widget.track.usesVideoThumbnailArtwork,
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseUrl = ref.watch(lumaApiBaseUrlProvider);
    _scheduleAlbumArtworkResolution(baseUrl);
    final tokens = LumaTokens.of(context);
    final coverRadius = LumaVisualTheme.of(context).coverRadiusFor(widget.size);
    final content = ClipRRect(
      borderRadius: BorderRadius.circular(coverRadius),
      child: SizedBox.square(
        dimension: widget.size,
        child: ColoredBox(
          // Blend the unused square area into the image's own black
          // letterboxing instead of adding a visible grey frame.
          color: widget.track.usesVideoThumbnailArtwork
              ? tokens.canvas
              : tokens.surfaceRaised,
          child: AnimatedSwitcher(
            duration: LumaMotion.duration(context, LumaMotion.artworkSwap),
            switchInCurve: LumaMotion.enterCurve,
            switchOutCurve: LumaMotion.exitCurve,
            child: _providers.isEmpty
                ? _LumaArtworkFallback(
                    key: const ValueKey('luma-fallback'),
                    offlineUnavailable: widget.offlineUnavailable,
                    size: widget.size,
                    videoThumbnail: widget.track.usesVideoThumbnailArtwork,
                  )
                : Image(
                    key: ValueKey('$_requestedKey|$_providerIndex'),
                    image: _providers[_providerIndex],
                    // YouTube video thumbnails and embedded device artwork
                    // are often landscape or portrait. Filling a square with
                    // BoxFit.cover crops those sources, making the art look
                    // cut off in both streaming and on-device lists.
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    frameBuilder:
                        (context, child, frame, wasSynchronouslyLoaded) {
                          if (frame != null || wasSynchronouslyLoaded) {
                            _loadTimeout?.cancel();
                          }
                          return frame == null && !wasSynchronouslyLoaded
                              ? _LumaArtworkFallback(
                                  offlineUnavailable: widget.offlineUnavailable,
                                  size: widget.size,
                                  videoThumbnail:
                                      widget.track.usesVideoThumbnailArtwork,
                                )
                              : child;
                        },
                    errorBuilder: (_, _, _) => _failedImage(_providerIndex),
                  ),
          ),
        ),
      ),
    );
    if (widget.heroTag == null || widget.heroTag!.isEmpty) return content;
    return Hero(tag: widget.heroTag!, child: content);
  }

  @override
  void dispose() {
    _loadTimeout?.cancel();
    super.dispose();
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final radius =
          constraints.maxWidth.isFinite && constraints.maxHeight.isFinite
          ? LumaVisualTheme.of(context).coverRadiusFor(
              math.min(constraints.maxWidth, constraints.maxHeight),
            )
          : widget.radius;
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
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
    },
  );
}

class _LumaArtworkFallback extends StatelessWidget {
  const _LumaArtworkFallback({
    super.key,
    this.offlineUnavailable = false,
    this.size = 64,
    this.videoThumbnail = false,
  });

  final bool offlineUnavailable;
  final double size;
  final bool videoThumbnail;

  @override
  Widget build(BuildContext context) {
    final tokens = LumaTokens.of(context);
    return Semantics(
      label: offlineUnavailable
          ? 'Artwork is not cached. Connect to load it.'
          : 'Artwork unavailable',
      child: ColoredBox(
        color: videoThumbnail ? tokens.canvas : tokens.surfaceRaised,
        child: Center(
          child: offlineUnavailable
              ? Icon(
                  Icons.cloud_off_outlined,
                  size: math.min(24, size * .48),
                  color: LumaColors.muted.withValues(alpha: .9),
                )
              : Column(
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
      ),
    );
  }
}
