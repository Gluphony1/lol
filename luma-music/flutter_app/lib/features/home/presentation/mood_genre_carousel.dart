import 'package:flutter/material.dart';

import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
import '../../library/presentation/track_cover.dart';

/// A compact, horizontally browsable set of genre entry points.
/// Keeping these tiles in one rail leaves room for listening picks below.
class MoodGenreCarousel extends StatelessWidget {
  const MoodGenreCarousel({
    super.key,
    required this.artworkByGenre,
    required this.onSelected,
  });

  final Map<String, List<Track>> artworkByGenre;
  final ValueChanged<String> onSelected;

  static const genres = <({String name, String detail, IconData icon})>[
    (
      name: 'Pop',
      detail: 'Hooks, charts & new releases',
      icon: Icons.equalizer_rounded,
    ),
    (
      name: 'Latin',
      detail: 'Reggaeton, salsa & Latin pop',
      icon: Icons.graphic_eq_rounded,
    ),
    (
      name: 'R&B',
      detail: 'Soulful vocals & smooth beats',
      icon: Icons.multitrack_audio_rounded,
    ),
    (
      name: 'Hip-Hop',
      detail: 'Rap, beats & new voices',
      icon: Icons.mic_rounded,
    ),
    (
      name: 'Rock',
      detail: 'Guitars, anthems & classics',
      icon: Icons.music_note_rounded,
    ),
    (
      name: 'Electronic',
      detail: 'Dancefloor & electronic',
      icon: Icons.album_outlined,
    ),
    (
      name: 'Indie',
      detail: 'Independent sounds',
      icon: Icons.headphones_rounded,
    ),
    (
      name: 'K-Pop',
      detail: 'Korean pop & global hits',
      icon: Icons.star_rounded,
    ),
    (
      name: 'Reggaeton',
      detail: 'Dembow, urbano & Latin hits',
      icon: Icons.graphic_eq_rounded,
    ),
    (
      name: 'Afrobeats',
      detail: 'Afro-pop & rhythmic grooves',
      icon: Icons.public_rounded,
    ),
    (name: 'Jazz', detail: 'Improvised & timeless', icon: Icons.piano_rounded),
    (
      name: 'Classical',
      detail: 'Orchestral & piano pieces',
      icon: Icons.piano_rounded,
    ),
    (
      name: 'Metal',
      detail: 'Heavy riffs & high energy',
      icon: Icons.graphic_eq_rounded,
    ),
    (name: 'Folk', detail: 'Acoustic stories & roots', icon: Icons.spa_rounded),
    (
      name: 'Soundtracks',
      detail: 'Music from film & TV',
      icon: Icons.movie_outlined,
    ),
    (
      name: 'Ambient',
      detail: 'Atmospheric & unhurried',
      icon: Icons.blur_on_rounded,
    ),
    (name: 'Urban', detail: 'Rap, trap & urbano', icon: Icons.mic_none_rounded),
    (
      name: 'Chill',
      detail: 'Low-key listening',
      icon: Icons.nightlight_outlined,
    ),
    (
      name: 'Focus',
      detail: 'Steady music for deep work',
      icon: Icons.center_focus_strong_rounded,
    ),
    (
      name: 'Sleep',
      detail: 'Soft sounds to wind down',
      icon: Icons.bedtime_outlined,
    ),
    (name: 'Workout', detail: 'High-energy tracks', icon: Icons.bolt_rounded),
    (
      name: 'Party',
      detail: 'Upbeat crowd favorites',
      icon: Icons.celebration_rounded,
    ),
    (
      name: 'Throwbacks',
      detail: 'Hits worth revisiting',
      icon: Icons.history_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 112,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: genres.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (context, index) {
        final genre = genres[index];
        return SizedBox(
          width: 188,
          child: Material(
            color: LumaColors.surface,
            borderRadius: BorderRadius.circular(LumaRadii.card),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onSelected(genre.name),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            genre.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            genre.detail,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    _GenreArtwork(
                      tracks: artworkByGenre[genre.name] ?? const <Track>[],
                      fallbackIcon: genre.icon,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _GenreArtwork extends StatelessWidget {
  const _GenreArtwork({required this.tracks, required this.fallbackIcon});

  final List<Track> tracks;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    if (tracks.isEmpty) {
      return SizedBox.square(
        dimension: 48,
        child: Icon(fallbackIcon, color: LumaColors.muted, size: 25),
      );
    }

    final front = tracks.first;
    final back = tracks.length > 1 ? tracks[1] : null;
    Widget artwork(Track track, double size) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(LumaRadii.artwork),
        boxShadow: [
          BoxShadow(
            color: LumaColors.background.withValues(
              alpha: LumaEffects.artworkShadowOpacity,
            ),
            blurRadius: LumaEffects.artworkShadowBlur,
          ),
        ],
      ),
      child: TrackCover(track: track, size: size, radius: LumaRadii.artwork),
    );
    return SizedBox(
      width: 52,
      height: 56,
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          if (back != null && back.id != front.id)
            Align(
              alignment: Alignment.centerLeft,
              child: Transform.rotate(angle: -.12, child: artwork(back, 40)),
            ),
          Transform.rotate(angle: .08, child: artwork(front, 48)),
        ],
      ),
    );
  }
}
