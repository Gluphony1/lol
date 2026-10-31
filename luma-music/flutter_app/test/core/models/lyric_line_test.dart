import 'package:flutter_test/flutter_test.dart';
import 'package:luma_music_mobile/core/models/lyric_line.dart';

void main() {
  test('parses timed LRC lines, offsets, and repeated timestamps', () {
    final lines = LyricLine.parseLrc('''
[offset:250]
[00:01.20][00:02:3]first line
[00:03:04]second line
[00:90.00]invalid timestamp
[ti:ignored metadata]
''');

    expect(lines.map((line) => line.text), [
      'first line',
      'first line',
      'second line',
    ]);
    expect(lines.map((line) => line.start!.inMilliseconds), [1450, 2550, 3290]);
    expect(lines.every((line) => line.isTimed), isTrue);
  });

  test('keeps untimed lyrics non-seekable', () {
    final lines = LyricLine.parseId3v2(const []);
    expect(lines, isEmpty);
    const lyric = LyricLine(text: 'Plain lyrics');
    expect(lyric.isTimed, isFalse);
    expect(lyric.toJson().containsKey('start'), isFalse);
  });
}
