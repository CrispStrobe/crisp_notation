// The string player's thumb (kFingeringThumb, printed `T`) was written as
// its sentinel value: MEI `<fing>-1</fing>`, MuseScore `<text>-1</text>`
// and LilyPond `--1`, which LilyPond reads as a tenuto. Each codec now
// writes it as that format spells the thumb, and reads it back.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  final base = Score.simple(notes: 'c4:q d4:q e4:q f4:q');
  final [first, second, ...rest] = base.measures.first.elements;
  final score = base.copyWith(measures: [
    base.measures.first.copyWith(elements: [
      (first as NoteElement).copyWith(fingerings: [kFingeringThumb]),
      (second as NoteElement).copyWith(fingerings: [kFingeringThumb, 2]),
      ...rest,
    ]),
  ]);
  List<List<int>> fingers(Score s) => [
        for (final e in s.measures.first.elements.whereType<NoteElement>())
          e.fingerings,
      ];

  for (final (name, write, read, spelled) in [
    ('MEI', scoreToMei, (String x) => scoreFromMei(x), '<fing'),
    ('MuseScore', scoreToMscx, (String x) => scoreFromMscx(x), '<text>T'),
    (
      'LilyPond',
      scoreToLilyPond,
      (String x) => scoreFromLilyPond(x),
      r'\thumb'
    ),
    (
      'MusicXML',
      scoreToMusicXml,
      (String x) => scoreFromMusicXml(x),
      '<fingering>T</fingering>'
    ),
  ]) {
    test('$name writes and reads the thumb', () {
      final text = write(score);
      expect(text, contains(spelled));
      expect(text, isNot(contains('-1<')));
      expect(text, isNot(contains('--1')));
      // LilyPond sets `\thumb` after the digits, so only the set is kept.
      final [a, b, ...] = fingers(read(text));
      expect(a, [kFingeringThumb]);
      expect(b, unorderedEquals([kFingeringThumb, 2]));
    });
  }

  test('MEI spells it T', () {
    expect(scoreToMei(score), contains('>T</fing>'));
  });
}
