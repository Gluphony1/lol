import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
import '../../catalog/data/luma_api.dart';
import '../../catalog/domain/spotify_catalog.dart';

class SpotifyArtistScreen extends StatefulWidget {
  const SpotifyArtistScreen({
    super.key,
    required this.details,
    required this.api,
    required this.onPlay,
  });

  final SpotifyArtistDetails details;
  final LumaApi api;
  final void Function(Track track, List<Track> queue) onPlay;

  @override
  State<SpotifyArtistScreen> createState() => _SpotifyArtistScreenState();
}

class _SpotifyArtistScreenState extends State<SpotifyArtistScreen> {
  SpotifyAlbumDetails? _album;
  final Map<String, SpotifyCatalogTrack> _resolvedTracks = {};
  final Set<String> _resolvingTracks = {};
  final Map<String, String> _matchErrors = {};
  bool _loadingAlbum = false;
  String? _albumError;

  bool get _showingAlbum =>
      _album != null || _loadingAlbum || _albumError != null;

  Future<void> _openRelease(SpotifyRelease release) async {
    setState(() {
      _album = null;
      _albumError = null;
      _loadingAlbum = true;
    });
    try {
      final result = await widget.api.spotifyAlbum(release.id);
      if (!mounted) return;
      setState(() {
        _album = result;
        _loadingAlbum = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingAlbum = false;
        _albumError = '$error';
      });
    }
  }

  Future<void> _resolveTrack(SpotifyCatalogTrack track) async {
    if (_resolvedTracks.containsKey(track.id) ||
        !_resolvingTracks.add(track.id)) {
      return;
    }
    setState(() => _matchErrors.remove(track.id));
    try {
      final resolved = await widget.api.spotifyTrack(track.id);
      if (!mounted) return;
      setState(() => _resolvedTracks[track.id] = resolved);
    } catch (error) {
      if (!mounted) return;
      setState(() => _matchErrors[track.id] = '$error');
    } finally {
      _resolvingTracks.remove(track.id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _tapTrack(SpotifyCatalogTrack track) async {
    final resolved = _resolvedTracks[track.id];
    if (resolved?.lumaTrack != null) {
      _play(track);
      return;
    }
    if (resolved != null) {
      _showMessage('This track is not available in Luma.');
      return;
    }
    if (_resolvingTracks.contains(track.id)) return;
    await _resolveTrack(track);
    if (!mounted) return;
    if (_resolvedTracks[track.id]?.lumaTrack != null) {
      _play(track);
    }
  }

  Future<void> _openSpotify(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host != 'open.spotify.com') {
      _showMessage('This Spotify link is not available.');
      return;
    }
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) _showMessage('Could not open Spotify.');
    } catch (_) {
      if (mounted) _showMessage('Could not open Spotify.');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<SpotifyCatalogTrack> get _visibleTracks =>
      _album?.tracks ?? widget.details.topTracks;

  void _returnToArtist() {
    setState(() {
      _album = null;
      _albumError = null;
      _loadingAlbum = false;
    });
  }

  void _play(SpotifyCatalogTrack sourceTrack) {
    final playable = _resolvedTracks[sourceTrack.id]?.lumaTrack;
    if (playable == null) return;
    final queue = _visibleTracks
        .map((item) => _resolvedTracks[item.id]?.lumaTrack)
        .whereType<Track>()
        .toList(growable: false);
    widget.onPlay(playable, queue);
  }

  @override
  Widget build(BuildContext context) {
    final artist = widget.details.artist;
    final selectedRelease = _album;
    return PopScope<void>(
      canPop: !_showingAlbum,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _showingAlbum) _returnToArtist();
      },
      child: Scaffold(
        backgroundColor: LumaColors.background,
        appBar: AppBar(
          backgroundColor: LumaColors.background,
          leading: IconButton(
            tooltip: _showingAlbum ? 'Back to artist' : 'Back',
            onPressed: _showingAlbum
                ? _returnToArtist
                : () => Navigator.maybePop(context),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            selectedRelease?.title ?? artist.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          actions: [
            IconButton(
              tooltip: 'Open in Spotify',
              onPressed: () => _openSpotify(
                selectedRelease?.spotifyUrl ?? artist.spotifyUrl,
              ),
              icon: const Icon(Icons.open_in_new_rounded),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: _showingAlbum
              ? _buildAlbum(selectedRelease)
              : _buildArtist(artist),
        ),
      ),
    );
  }

  Widget _buildArtist(SpotifyArtistProfile artist) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _Artwork(url: artist.cover, size: 92),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _Eyebrow('SPOTIFY ARTIST'),
                const SizedBox(height: 7),
                Text(
                  artist.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: LumaColors.ink,
                    fontSize: 23,
                    height: 1.08,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  _artistStats(artist),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: LumaColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
      if (artist.bio.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text(
          artist.bio,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: LumaColors.muted,
            fontSize: 13,
            height: 1.45,
          ),
        ),
      ],
      const SizedBox(height: 22),
      _sourceNote(),
      const SizedBox(height: 24),
      _sectionHeading('Popular on Spotify'),
      if (widget.details.topTracks.isEmpty)
        const _EmptyMessage('No popular tracks were returned for this artist.')
      else
        ...widget.details.topTracks.map(_trackRow),
      if (widget.details.releases.isNotEmpty) ...[
        const SizedBox(height: 24),
        _sectionHeading('Albums and singles'),
        const SizedBox(height: 12),
        SizedBox(
          height: 180,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: widget.details.releases.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) =>
                _releaseCard(widget.details.releases[index]),
          ),
        ),
      ],
      const SizedBox(height: 26),
      OutlinedButton.icon(
        onPressed: () => _openSpotify(artist.spotifyUrl),
        icon: const Icon(Icons.open_in_new_rounded, size: 17),
        label: const Text('View full artist on Spotify'),
      ),
    ],
  );

  Widget _buildAlbum(SpotifyAlbumDetails? album) {
    if (_loadingAlbum) {
      return Center(
        child: CircularProgressIndicator(
          color: Theme.of(context).colorScheme.primary,
          strokeWidth: 2,
        ),
      );
    }
    if (_albumError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, color: LumaColors.muted),
              const SizedBox(height: 10),
              Text(
                _albumError!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: LumaColors.muted),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _openSpotify(widget.details.artist.spotifyUrl),
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('Open artist on Spotify'),
              ),
            ],
          ),
        ),
      );
    }
    if (album == null) return const SizedBox.shrink();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        Row(
          children: [
            _Artwork(url: album.cover, size: 82),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Eyebrow(
                    '${album.year.isEmpty ? 'SPOTIFY' : album.year} RELEASE',
                  ),
                  const SizedBox(height: 6),
                  Text(
                    album.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      height: 1.12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${album.artist} · ${album.tracks.length} ${album.tracks.length == 1 ? 'song' : 'songs'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: LumaColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _sourceNote(),
        const SizedBox(height: 18),
        if (album.tracks.isEmpty)
          const _EmptyMessage('No tracks are available for this release.')
        else
          ...album.tracks.map(_trackRow),
        const SizedBox(height: 22),
        OutlinedButton.icon(
          onPressed: () => _openSpotify(album.spotifyUrl),
          icon: const Icon(Icons.open_in_new_rounded, size: 17),
          label: const Text('Open release on Spotify'),
        ),
      ],
    );
  }

  Widget _releaseCard(SpotifyRelease release) => SizedBox(
    width: 124,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openRelease(release),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Artwork(url: release.cover, size: 112),
              const SizedBox(height: 7),
              Text(
                release.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                release.type == 'single' ? 'Single' : 'Album',
                style: const TextStyle(color: LumaColors.muted, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _trackRow(SpotifyCatalogTrack sourceTrack) {
    final resolved = _resolvedTracks[sourceTrack.id];
    final lumaTrack = resolved?.lumaTrack;
    final resolving = _resolvingTracks.contains(sourceTrack.id);
    final error = _matchErrors[sourceTrack.id];
    final artwork = lumaTrack?.cover ?? sourceTrack.cover;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => _tapTrack(sourceTrack),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          _Artwork(url: artwork, size: 48),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  sourceTrack.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  [
                                        sourceTrack.artist,
                                        if (sourceTrack.durationSeconds > 0)
                                          _duration(
                                            sourceTrack.durationSeconds,
                                          ),
                                      ]
                                      .where((part) => part.isNotEmpty)
                                      .join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: LumaColors.muted,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (resolving)
                const SizedBox.square(
                  dimension: 34,
                  child: Padding(
                    padding: EdgeInsets.all(9),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else if (lumaTrack != null)
                IconButton.filled(
                  tooltip: 'Play in Luma',
                  onPressed: () => _play(sourceTrack),
                  icon: const Icon(Icons.play_arrow_rounded, size: 19),
                  style: IconButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    minimumSize: const Size(36, 36),
                  ),
                )
              else if (resolved != null)
                IconButton(
                  tooltip: 'Open this track on Spotify',
                  onPressed: () => _openSpotify(sourceTrack.spotifyUrl),
                  icon: const Icon(Icons.open_in_new_rounded, size: 19),
                  color: LumaColors.muted,
                )
              else
                IconButton(
                  tooltip: 'Check if this recording is available in Luma',
                  onPressed: () => _resolveTrack(sourceTrack),
                  icon: const Icon(Icons.search_rounded, size: 20),
                  color: LumaColors.muted,
                ),
            ],
          ),
          if (resolved != null || error != null)
            Padding(
              padding: const EdgeInsets.only(left: 59, top: 1),
              child: Row(
                children: [
                  Icon(
                    lumaTrack == null
                        ? Icons.open_in_new_rounded
                        : Icons.check_circle_outline_rounded,
                    size: 12,
                    color: LumaColors.muted,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      error != null
                          ? 'Could not check Luma · tap to open Spotify'
                          : lumaTrack == null
                          ? 'Not found in Luma · Spotify remains available'
                          : 'Confirmed match in Luma',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: LumaColors.muted,
                        fontSize: 10,
                      ),
                    ),
                  ),
                  if (error != null)
                    TextButton(
                      onPressed: () => _openSpotify(sourceTrack.spotifyUrl),
                      style: TextButton.styleFrom(
                        foregroundColor: LumaColors.ink,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text(
                        'Spotify',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
            ),
          const Divider(height: 14, color: LumaColors.border),
        ],
      ),
    );
  }

  Widget _sourceNote() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: LumaColors.surface,
      border: Border.all(color: LumaColors.border),
      borderRadius: BorderRadius.circular(8),
    ),
    child: const Text(
      'Spotify metadata · Luma checks each recording before offering playback. Unmatched tracks stay linked to Spotify.',
      style: TextStyle(color: LumaColors.muted, fontSize: 11, height: 1.4),
    ),
  );

  Widget _sectionHeading(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      title,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
    ),
  );

  String _artistStats(SpotifyArtistProfile artist) {
    final followers = artist.followers;
    final listeners = artist.monthlyListeners;
    if (followers > 0 && listeners > 0) {
      return '${_compactNumber(listeners)} monthly listeners · ${_compactNumber(followers)} followers';
    }
    if (listeners > 0) return '${_compactNumber(listeners)} monthly listeners';
    if (followers > 0) return '${_compactNumber(followers)} followers';
    return 'Artist profile';
  }

  String _compactNumber(int value) {
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}K';
    return '$value';
  }

  String _duration(int seconds) =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.url, required this.size});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: SizedBox.square(
      dimension: size,
      child: url.isEmpty
          ? const ColoredBox(
              color: LumaColors.surfaceRaised,
              child: Icon(Icons.music_note_rounded, color: LumaColors.muted),
            )
          : Image.network(
              url,
              fit: BoxFit.cover,
              cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                  .round(),
              errorBuilder: (_, _, _) => const ColoredBox(
                color: LumaColors.surfaceRaised,
                child: Icon(Icons.music_note_rounded, color: LumaColors.muted),
              ),
            ),
    ),
  );
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(
      color: LumaColors.muted,
      fontSize: 9,
      fontWeight: FontWeight.w800,
      letterSpacing: .9,
    ),
  );
}

class _EmptyMessage extends StatelessWidget {
  const _EmptyMessage(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Text(
      label,
      style: const TextStyle(color: LumaColors.muted, fontSize: 12),
    ),
  );
}
