import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';

/// Precomputed A–Z index metadata for a sorted track list so `build()` never
/// normalizes titles or scans the list per frame.
@immutable
class LibraryLetterIndex {
  const LibraryLetterIndex({
    required this.letters,
    required this.firstIndexByLetter,
  });

  static const empty = LibraryLetterIndex(
    letters: <String>[],
    firstIndexByLetter: <String, int>{},
  );

  final List<String> letters;
  final Map<String, int> firstIndexByLetter;

  static final RegExp _leadingWrapperPattern = RegExp(
    r'''^[\s"'`“”‘’(\[{<¡¿]+''',
  );
  static final RegExp _azPattern = RegExp(r'^[A-Z]$');

  static const Map<String, String> _latinFolds = {
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ä': 'a',
    'ã': 'a',
    'å': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'ô': 'o',
    'ö': 'o',
    'õ': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ñ': 'n',
    'ç': 'c',
  };

  /// Strips leading quotes/brackets/parentheses so "(SLOWED) Track" maps to 'S',
  /// while "#1" or "2024" maps to '#'.
  static String normalizeTitle(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.replaceFirst(_leadingWrapperPattern, '').trimLeft();
  }

  /// Stable, case-folded key shared by library sorting and the A–Z rail.
  /// A leading `#` is intentionally preserved and maps to the `#` section.
  static String sortKeyForTitle(String title) {
    final normalized = normalizeTitle(title).toLowerCase();
    return normalized
        .split('')
        .map((character) => _latinFolds[character] ?? character)
        .join();
  }

  static String letterForTitle(String title) {
    final normalized = sortKeyForTitle(title);
    return letterForNormalizedTitle(normalized);
  }

  static String letterForNormalizedTitle(String normalized) {
    if (normalized.isEmpty) return '#';
    final first = normalized.substring(0, 1).toUpperCase();
    return _azPattern.hasMatch(first) ? first : '#';
  }

  factory LibraryLetterIndex.fromTracks(List<Track> tracks) {
    return LibraryLetterIndex.fromLetters(
      tracks.map((track) => letterForTitle(track.title)),
    );
  }

  /// Builds the rail from metadata normalized before the list is rendered.
  factory LibraryLetterIndex.fromLetters(Iterable<String> trackLetters) {
    final firstIndexByLetter = <String, int>{};
    var i = 0;
    for (final letter in trackLetters) {
      firstIndexByLetter.putIfAbsent(letter, () => i);
      i++;
    }
    if (firstIndexByLetter.isEmpty) return empty;
    final letters = firstIndexByLetter.keys.toList()
      ..sort((a, b) {
        if (a == '#') return b == '#' ? 0 : 1;
        if (b == '#') return -1;
        return a.compareTo(b);
      });
    return LibraryLetterIndex(
      letters: List<String>.unmodifiable(letters),
      firstIndexByLetter: Map<String, int>.unmodifiable(firstIndexByLetter),
    );
  }
}

/// Native draggable A–Z scrollbar with a finger-aligned floating letter bubble.
class AlphabetScrubber extends StatefulWidget {
  const AlphabetScrubber({
    super.key,
    required this.indexData,
    required this.railHeight,
    required this.accent,
    required this.onJumpToIndex,
  });

  final LibraryLetterIndex indexData;
  final double railHeight;
  final Color accent;
  final ValueChanged<int> onJumpToIndex;

  @override
  State<AlphabetScrubber> createState() => _AlphabetScrubberState();
}

class _AlphabetScrubberState extends State<AlphabetScrubber> {
  String? _activeLetter;
  bool _scrubbing = false;
  double _fingerY = 0;
  Timer? _hideTimer;

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _handleTouch(double localY) {
    final letters = widget.indexData.letters;
    if (letters.isEmpty || widget.railHeight <= 0) return;
    const verticalInset = 4.0;
    final contentHeight = max(1.0, widget.railHeight - verticalInset * 2);
    final clampedY = (localY - verticalInset).clamp(0.0, contentHeight - 0.001);
    final idx = (clampedY / contentHeight * letters.length).floor().clamp(
      0,
      letters.length - 1,
    );
    final letter = letters[idx];
    final letterChanged = _activeLetter != letter;
    final fingerY = localY
        .clamp(20.0, max(20.0, widget.railHeight - 20.0))
        .toDouble();
    final fingerMoved = (fingerY - _fingerY).abs() >= 1.5;
    _hideTimer?.cancel();
    if (!_scrubbing || letterChanged || fingerMoved) {
      setState(() {
        _scrubbing = true;
        _fingerY = fingerY;
        _activeLetter = letter;
      });
    }
    if (letterChanged) {
      unawaited(HapticFeedback.selectionClick());
      final targetIndex = widget.indexData.firstIndexByLetter[letter];
      if (targetIndex != null) widget.onJumpToIndex(targetIndex);
    }
  }

  void _endTouch() {
    _hideTimer?.cancel();
    if (mounted) {
      setState(() => _scrubbing = false);
    }
    _hideTimer = Timer(const Duration(milliseconds: 180), () {
      if (mounted && !_scrubbing) {
        setState(() => _activeLetter = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final letters = widget.indexData.letters;
    if (letters.isEmpty || widget.railHeight <= 0) {
      return const SizedBox.shrink();
    }

    final bubbleTop = (_fingerY - 22)
        .clamp(0.0, max(0.0, widget.railHeight - 44))
        .toDouble();

    return SizedBox(
      // Keep the gesture target inside the reserved list gutter. A wide
      // transparent hit area made ordinary list swipes feel trapped.
      width: 30,
      height: widget.railHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _handleTouch(d.localPosition.dy),
              onTapUp: (_) => _endTouch(),
              onTapCancel: _endTouch,
              onVerticalDragStart: (d) => _handleTouch(d.localPosition.dy),
              onVerticalDragUpdate: (d) => _handleTouch(d.localPosition.dy),
              onVerticalDragEnd: (_) => _endTouch(),
              onVerticalDragCancel: _endTouch,
              child: Align(
                alignment: Alignment.centerRight,
                child: Container(
                  width: 20,
                  decoration: BoxDecoration(
                    color: _scrubbing
                        ? LumaColors.surfaceRaised.withValues(alpha: .97)
                        : LumaColors.surface.withValues(alpha: .95),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: LumaColors.border.withValues(alpha: .7),
                      width: .6,
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      for (final letter in letters)
                        Expanded(
                          child: Center(
                            child: Text(
                              letter,
                              style: TextStyle(
                                fontSize: 9.5,
                                height: 1,
                                fontWeight: _activeLetter == letter
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: _activeLetter == letter
                                    ? widget.accent
                                    : LumaColors.muted,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_activeLetter != null)
            Positioned(
              right: 48,
              top: bubbleTop,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _scrubbing ? 1 : 0,
                  duration: const Duration(milliseconds: 120),
                  child: Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: widget.accent,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black54,
                          blurRadius: 12,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Text(
                      _activeLetter!,
                      style: TextStyle(
                        color: LumaColors.onAccent(widget.accent),
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
