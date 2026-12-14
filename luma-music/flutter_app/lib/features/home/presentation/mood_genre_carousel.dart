import 'package:flutter/material.dart';

import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
import '../../../core/theme/luma_visual_theme.dart';
import '../../library/presentation/track_cover.dart';

/// A compact, horizontally browsable set of genre entry points.
/// Keeping these tiles in one rail leaves room for listening picks below.
class MoodGenreCarousel extends StatelessWidget {
  const MoodGenreCarousel({
    super.key,
    required this.artworkByGenre,
    required this.onSelected,
    this.onPlayMix,
    this.activeGenre,
  });

  final Map<String, List<Track>> artworkByGenre;
  final ValueChanged<String> onSelected;
  final ValueChanged<String>? onPlayMix;
  final String? activeGenre;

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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final isCompactPortrait = constraints.maxWidth < 600;
      if (isCompactPortrait) {
        const tints = <Color>[
          Color(0xFF281924),
          Color(0xFF1A2233),
          Color(0xFF1D2C26),
          Color(0xFF2F2319),
          Color(0xFF261C34),
          Color(0xFF1C292C),
          Color(0xFF2E1E1E),
          Color(0xFF1F2735),
        ];
        final columnCount = (genres.length / 2).ceil();
        return SizedBox(
          height: 118,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: columnCount,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, colIndex) {
              final firstIndex = colIndex * 2;
              final secondIndex = firstIndex + 1;
              Widget moodCard(int index) {
                final genre = genres[index];
                final isActive = activeGenre == genre.name;
                final art = artworkByGenre[genre.name]?.firstOrNull;
                final tint = tints[index % tints.length];
                return Expanded(
                  child: Material(
                    color: isActive ? LumaColors.ink : tint,
                    borderRadius: BorderRadius.circular(10),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onSelected(genre.name),
                      borderRadius: BorderRadius.circular(10),
                      child: Stack(
                        children: [
                          if (art != null)
                            Positioned(
                              right: -6,
                              bottom: -6,
                              child: Transform.rotate(
                                angle: .20,
                                child: Opacity(
                                  opacity: isActive ? .35 : .78,
                                  child: TrackCover(
                                    track: art,
                                    size: 38,
                                    radius: 5,
                                  ),
                                ),
                              ),
                            )
                          else
                            Positioned(
                              right: 8,
                              bottom: 8,
                              child: Icon(
                                genre.icon,
                                size: 22,
                                color: (isActive ? Colors.black : Colors.white)
                                    .withValues(alpha: .20),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 34, 8),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                genre.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isActive ? Colors.black : Colors.white,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              return SizedBox(
                width: 148,
                child: Column(
                  children: [
                    moodCard(firstIndex),
                    if (secondIndex < genres.length) ...[
                      const SizedBox(height: 8),
                      moodCard(secondIndex),
                    ] else
                      const Spacer(),
                  ],
                ),
              );
            },
          ),
        );
      }
      return SizedBox(
        height: 118,
        child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: genres.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (context, index) {
        final genre = genres[index];
        final isActive = activeGenre == genre.name;
        final visualTheme = LumaVisualTheme.of(context);
        final accent = LumaTokens.of(context).playbackAccent;
        return SizedBox(
          width: 212,
          child: AnimatedScale(
            scale: isActive && !MediaQuery.disableAnimationsOf(context)
                ? 1.015
                : 1.0,
            duration: LumaMotion.duration(context, LumaMotion.ui),
            curve: LumaMotion.enterCurve,
            child: Material(
              color: visualTheme.cardSurfaceColor(accent),
              shape: visualTheme.cardShape(accent, selected: isActive),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                splashFactory: InkSparkle.splashFactory,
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
                            const SizedBox(height: 3),
                            Text(
                              genre.detail,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (onPlayMix != null) ...[
                              const SizedBox(height: 6),
                              GestureDetector(
                                onTap: () => onPlayMix!(genre.name),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.play_arrow_rounded,
                                      size: 14,
                                      color: LumaTokens.of(context)
                                          .playbackAccent,
                                    ),
                                    const SizedBox(width: 2),
                                    Text(
                                      'Play mix',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: LumaTokens.of(context)
                                            .playbackAccent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      _GenreArtwork(
                        tracks: artworkByGenre[genre.name] ?? const <Track>[],
                        fallbackIcon: genre.icon,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
    },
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
    final visualTheme = LumaVisualTheme.of(context);
    Widget artwork(Track track, double size) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(visualTheme.coverRadiusFor(size)),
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
