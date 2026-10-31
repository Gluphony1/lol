import 'dart:convert';

/// A lyric line with an optional playback timestamp.
///
/// Untimed lines remain readable, but must never be presented as seekable.
class LyricLine {
  final Duration? start;
  final String text;

  const LyricLine({required this.text, this.start});

  bool get isTimed => start != null && !start!.isNegative;

  factory LyricLine.fromJson(Map<String, dynamic> json) {
    final rawStart = json['start'];
    return LyricLine(
      text: '${json['text'] ?? ''}'.trim(),
      start: rawStart is num && rawStart >= 0
          ? Duration(milliseconds: (rawStart * 1000).round())
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    if (start != null) 'start': start!.inMilliseconds / 1000,
    'text': text,
  };

  /// Reads LRC timestamps, including multiple timestamps on one text line.
  static List<LyricLine> parseLrc(String source) {
    final offsetMatch = RegExp(
      r'^\[offset:([+-]?\d+)\]\s*$',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(source);
    final offset = offsetMatch == null
        ? 0
        : int.tryParse(offsetMatch.group(1) ?? '') ?? 0;
    final stamp = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
    final result = <LyricLine>[];

    for (final rawLine in const LineSplitter().convert(source)) {
      final matches = stamp.allMatches(rawLine).toList(growable: false);
      if (matches.isEmpty) continue;
      final text = rawLine.replaceAll(stamp, '').trim();
      if (text.isEmpty) continue;
      for (final match in matches) {
        final minutes = int.tryParse(match.group(1) ?? '');
        final seconds = int.tryParse(match.group(2) ?? '');
        if (minutes == null || seconds == null || seconds > 59) continue;
        final fraction = match.group(3) ?? '';
        final fractionMillis = switch (fraction.length) {
          0 => 0,
          1 => int.parse(fraction) * 100,
          2 => int.parse(fraction) * 10,
          _ => int.parse(fraction.substring(0, 3)),
        };
        final milliseconds =
            minutes * Duration.millisecondsPerMinute +
            seconds * Duration.millisecondsPerSecond +
            fractionMillis +
            offset;
        if (milliseconds >= 0) {
          result.add(
            LyricLine(
              start: Duration(milliseconds: milliseconds),
              text: text,
            ),
          );
        }
      }
    }
    result.sort((first, second) => first.start!.compareTo(second.start!));
    return List.unmodifiable(result);
  }

  /// Reads ID3v2 SYLT (timed) and USLT (plain) frames from an MP3 tag.
  ///
  /// SYLT timestamps expressed as MPEG frame counts are kept untimed because
  /// converting them without the frame rate would invent false synchronization.
  static List<LyricLine> parseId3v2(List<int> bytes) {
    if (bytes.length < 10 ||
        bytes[0] != 0x49 ||
        bytes[1] != 0x44 ||
        bytes[2] != 0x33) {
      return const [];
    }
    final version = bytes[3];
    if (version < 3 || version > 4) return const [];
    final tagSize = _synchsafe(bytes, 6);
    if (tagSize <= 0 || tagSize > bytes.length - 10) return const [];

    var cursor = 10;
    final end = 10 + tagSize;
    final result = <LyricLine>[];
    while (cursor + 10 <= end) {
      final id = ascii.decode(bytes.sublist(cursor, cursor + 4));
      if (id.trim().isEmpty) break;
      final frameSize = version == 4
          ? _synchsafe(bytes, cursor + 4)
          : _bigEndian(bytes, cursor + 4, 4);
      if (frameSize <= 0 || cursor + 10 + frameSize > end) break;
      if (id == 'USLT' || id == 'SYLT') {
        result.addAll(
          _parseId3LyricsFrame(
            bytes.sublist(cursor + 10, cursor + 10 + frameSize),
            id,
          ),
        );
      }
      cursor += 10 + frameSize;
    }
    result.sort((first, second) {
      if (first.start == null) return second.start == null ? 0 : 1;
      if (second.start == null) return -1;
      return first.start!.compareTo(second.start!);
    });
    return List.unmodifiable(result);
  }

  static List<LyricLine> _parseId3LyricsFrame(List<int> frame, String id) {
    if (frame.length < 6) return const [];
    final encoding = frame[0];
    final terminatorWidth = encoding == 1 || encoding == 2 ? 2 : 1;
    if (id == 'USLT') {
      final descriptorEnd = _findEncodedTerminator(frame, 4, encoding);
      if (descriptorEnd < 0) return const [];
      final textStart = descriptorEnd + terminatorWidth;
      final text = _decodeId3Text(
        frame.sublist(textStart),
        encoding,
      ).replaceAll('\u0000', '').trim();
      return text
          .split(RegExp(r'\r?\n'))
          .map((line) => LyricLine(text: line.trim()))
          .where((line) => line.text.isNotEmpty)
          .toList(growable: false);
    }

    final timestampFormat = frame[4];
    final descriptorEnd = _findEncodedTerminator(frame, 6, encoding);
    if (descriptorEnd < 0) return const [];
    var cursor = descriptorEnd + terminatorWidth;
    final lines = <LyricLine>[];
    while (cursor + terminatorWidth <= frame.length) {
      final terminator = _findEncodedTerminator(frame, cursor, encoding);
      if (terminator < 0) break;
      final text = _decodeId3Text(
        frame.sublist(cursor, terminator),
        encoding,
      ).replaceAll('\u0000', '').trim();
      cursor = terminator + terminatorWidth;
      if (text.isEmpty || cursor + 4 > frame.length) break;
      final rawTimestamp = _bigEndian(frame, cursor, 4);
      cursor += 4;
      lines.add(
        LyricLine(
          start: timestampFormat == 2
              ? Duration(milliseconds: rawTimestamp)
              : null,
          text: text,
        ),
      );
    }
    return lines;
  }

  static int _synchsafe(List<int> bytes, int offset) =>
      (bytes[offset] << 21) |
      (bytes[offset + 1] << 14) |
      (bytes[offset + 2] << 7) |
      bytes[offset + 3];

  static int _bigEndian(List<int> bytes, int offset, int length) {
    var value = 0;
    for (var index = 0; index < length; index++) {
      value = (value << 8) | bytes[offset + index];
    }
    return value;
  }

  static int _findEncodedTerminator(List<int> bytes, int offset, int encoding) {
    final width = encoding == 1 || encoding == 2 ? 2 : 1;
    for (var index = offset; index + width <= bytes.length; index += width) {
      if (bytes[index] == 0 && (width == 1 || bytes[index + 1] == 0)) {
        return index;
      }
    }
    return -1;
  }

  static String _decodeId3Text(List<int> bytes, int encoding) {
    if (encoding == 0) return latin1.decode(bytes, allowInvalid: true);
    if (encoding == 3) return utf8.decode(bytes, allowMalformed: true);
    var offset = 0;
    var bigEndian = encoding == 2;
    if (encoding == 1 && bytes.length >= 2) {
      if (bytes[0] == 0xfe && bytes[1] == 0xff) {
        bigEndian = true;
        offset = 2;
      } else if (bytes[0] == 0xff && bytes[1] == 0xfe) {
        bigEndian = false;
        offset = 2;
      }
    }
    final codeUnits = <int>[];
    for (var index = offset; index + 1 < bytes.length; index += 2) {
      codeUnits.add(
        bigEndian
            ? (bytes[index] << 8) | bytes[index + 1]
            : (bytes[index + 1] << 8) | bytes[index],
      );
    }
    return String.fromCharCodes(codeUnits);
  }
}
