// Found sweeping 442 Mutopia LilyPond files through a LilyPond round trip:
//
// - a slur bracket after a command (`e4\fermata)`, `c4\trill(`, `c4^\p(`)
//   was left a word of its own and the slur lost;
// - `instrumentName = #"Guitar I"` (a Scheme string) read as `#`, and a
//   lone staff's name was not read at all;
// - a first bar with a meter of its own (unlike the score's) was written
//   under the score's meter, so LilyPond re-barred it. kern and MuseScore
//   lost that meter the same way.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  group('a slur after a command belongs to the note', () {
    for (final src in [
      r"{ c'4( d'4 e'4\fermata) f'4 }",
      r"{ c'4\fermata( d'4 e'4) f'4 }",
      r"{ c'4\trill( d'4 e'4\trill) f'4 }",
      r"{ c'4^\p( d'4 e'4) f'4 }",
      r"{ c'4\fermata\=1( d'4 e'4\fermata\=1) f'4 }",
    ]) {
      test(src, () {
        final s = scoreFromLilyPond(src);
        expect(s.slurs, hasLength(1));
        expect(scoreFromLilyPond(scoreToLilyPond(s)).slurs, hasLength(1));
      });
    }

    test('a phrasing slur keeps its bracket', () {
      expect(scoreFromLilyPond(r"{ c'4\( d'4 e'4\) f'4 }").slurs, isEmpty);
    });
  });

  test('a Scheme string names the instrument', () {
    final parts = multiPartFromLilyPond(r'''\score { <<
  \new Staff \with { instrumentName = #"Guitar I" } { c'4 d' e' f' }
  \new Staff \with { instrumentName = "Guitar II" } { c4 d e f }
>> }''');
    expect(parts.parts.map((p) => p.metadata.instrument),
        ['Guitar I', 'Guitar II']);
  });

  test('a lone staff keeps its instrument name', () {
    final s = Score.simple(notes: 'c4:q d4:q e4:q f4:q');
    final named =
        s.copyWith(metadata: s.metadata.copyWith(instrument: 'Violin'));
    expect(scoreFromLilyPond(scoreToLilyPond(named)).metadata.instrument,
        'Violin');
  });

  final base = Score.simple(
      timeSignature: TimeSignature.fourFour, notes: 'c4:h. d4:q e4:h | f4:w');
  final firstBarMeter = base.copyWith(measures: [
    base.measures[0].copyWith(timeChange: const TimeSignature(6, 4)),
    base.measures[1].copyWith(timeChange: TimeSignature.fourFour),
  ]);
  for (final (name, write, read) in [
    ('LilyPond', scoreToLilyPond, (String x) => scoreFromLilyPond(x)),
    ('kern', scoreToKern, (String x) => scoreFromKern(x)),
    ('MuseScore', scoreToMscx, (String x) => scoreFromMscx(x)),
    ('MusicXML', scoreToMusicXml, (String x) => scoreFromMusicXml(x)),
    ('MEI', scoreToMei, (String x) => scoreFromMei(x)),
    ('ABC', scoreToAbc, (String x) => scoreFromAbc(x)),
  ]) {
    test('$name keeps a first bar\'s own meter', () {
      final back = read(write(firstBarMeter));
      expect(back.measures, hasLength(2));
      expect(back.measures.first.timeChange ?? back.timeSignature,
          const TimeSignature(6, 4));
    });
  }
}
