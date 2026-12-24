// Braille full-measure in-accord: a bar's second (third, fourth) voice
// follows the first after the in-accord sign ⠣⠜. Only voice 1 was written,
// so a two-voice bar lost its lower part.
//
// Part-measure in-accord: a second voice that sounds over only a stretch of
// the bar (hidden rests elsewhere) divides just that stretch, between
// measure-division signs ⠨⠅, its parts parted by ⠐⠂. A further voice's
// slurs and dynamics are written in its own part.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

String bars(String notes) => scoreToBraille(
    Score.simple(timeSignature: TimeSignature.fourFour, notes: notes));

void main() {
  test('a second voice follows the first after the in-accord sign', () {
    // ⠨⠏⠏ two half-note E5s; ⠣⠜; ⠨⠽ a whole C5 with its own octave mark.
    expect(bars('e5:h e5:h ; c5:w'), '⠼⠙⠲ ⠨⠏⠏⠣⠜⠨⠽');
  });

  test('the next bar restates its octave after in-accord parts', () {
    expect(bars('e5:h e5:h ; c5:w | f5:w'), endsWith('⠣⠜⠨⠽ ⠨⠿'));
  });

  test('accidentals hold only within their part', () {
    // F♯ in voice 1 does not carry to voice 2's F, which is natural in C
    // and needs no sign; voice 2's own sharp is written.
    final cells = bars('f#5:h f#5:h ; f5:h f#5:h');
    final parts = cells.split('⠣⠜');
    expect(parts, hasLength(2));
    expect('⠩'.allMatches(parts[0]), hasLength(1)); // sharp once in voice 1
    expect('⠩'.allMatches(parts[1]), hasLength(1)); // and once in voice 2
    expect(parts[1], isNot(startsWith('⠡'))); // no natural on its first F
  });

  test('three voices take two in-accord signs', () {
    expect('⠣⠜'.allMatches(bars('e5:w ; c5:w ; g4:w')), hasLength(2));
  });

  test('a single-voice score is unchanged', () {
    expect(bars('c5:q d5 e5 f5'), isNot(contains('⠣⠜')));
  });

  test('chords and rests in a second voice', () {
    final cells = bars('e5:w ; r:h c4+e4:h');
    final lower = cells.split('⠣⠜')[1];
    expect(lower, startsWith('⠥')); // a half rest
    expect(lower, contains('⠐')); // the chord's first note has an octave mark
    expect(lower, endsWith('⠬')); // and a third interval
  });

  group('part-measure in-accord', () {
    NoteElement n(String id, String p, NoteDuration d) =>
        NoteElement(id: id, pitches: [Pitch.parse(p)], duration: d);
    const q = NoteDuration.quarter, h = NoteDuration.half;
    RestElement gap(String id, NoteDuration d) =>
        RestElement(d, id: id, hidden: true);
    String bar(List<MusicElement> lower,
            {List<MusicElement> third = const [],
            List<Slur> slurs = const [],
            List<DynamicMarking> dynamics = const [],
            List<Hairpin> hairpins = const []}) =>
        scoreToBraille(Score(
          clef: Clef.treble,
          timeSignature: TimeSignature.fourFour,
          slurs: slurs,
          dynamics: dynamics,
          hairpins: hairpins,
          measures: [
            Measure([
              n('a', 'c5', q),
              n('b', 'd5', q),
              n('c', 'e5', q),
              n('d', 'f5', q),
            ], voice2: lower, voice3: third),
          ],
        ));

    test('divides the second half of the bar', () {
      // C D ⠨⠅ E F ⠐⠂ G A — each part restating its octave.
      expect(bar([gap('r', h), n('x', 'g4', q), n('y', 'a4', q)]),
          '⠼⠙⠲ ⠨⠹⠱⠨⠅⠨⠫⠻⠐⠂⠐⠳⠪');
    });

    test('three voices over the same stretch divide it three ways', () {
      expect(
          bar([gap('r', h), n('x', 'g4', q), n('y', 'a4', q)],
              third: [gap('s', h), n('u', 'c4', h)]),
          '⠼⠙⠲ ⠨⠹⠱⠨⠅⠨⠫⠻⠐⠂⠐⠳⠪⠐⠂⠐⠝');
    });

    test('voices over different stretches keep full-measure in-accord', () {
      final cells = bar([gap('r', h), n('x', 'g4', q), n('y', 'a4', q)],
          third: [n('u', 'c4', h), gap('s', h)]);
      expect('⠣⠜'.allMatches(cells), hasLength(2));
      expect(cells, isNot(contains('⠨⠅')));
    });

    test('divides the first half, then the bar goes on', () {
      expect(bar([n('x', 'g4', q), n('y', 'a4', q), gap('r', h)]),
          '⠼⠙⠲ ⠨⠹⠱⠐⠂⠐⠳⠪⠨⠅⠨⠫⠻');
    });

    test('divides a stretch in the middle', () {
      expect(
          bar([
            gap('r', q),
            n('x', 'g4', q),
            n('y', 'a4', q),
            gap('s', q),
          ]),
          '⠼⠙⠲ ⠨⠹⠨⠅⠨⠱⠫⠐⠂⠐⠳⠪⠨⠅⠨⠻');
    });

    test('keeps full-measure in-accord when the stretch splits a note', () {
      final cells = bar([
        gap('r', NoteDuration.eighth),
        n('x', 'g4', q)
      ].followedBy(
          [gap('s', const NoteDuration(DurationBase.half, dots: 1))]).toList());
      expect(cells, contains('⠣⠜'));
      expect(cells, isNot(contains('⠨⠅')));
    });

    test("a further voice's hairpins are its own", () {
      final cells = bar([n('x', 'g4', h), n('y', 'a4', q), n('z', 'b4', q)],
          hairpins: [const Hairpin('x', 'y', HairpinType.crescendo)]);
      // ⠣⠜, the opening ⠜⠉ before G, the closing ⠜⠒ after A, and B
      // restating its octave after that word sign.
      expect(cells, endsWith('⠣⠜⠜⠉⠐⠗⠪⠜⠒⠐⠺'));
    });

    test("a further voice's slurs and dynamics are its own", () {
      final cells = bar([n('x', 'g4', h), n('y', 'a4', q), n('z', 'b4', q)],
          slurs: [Slur('y', 'z')],
          dynamics: [DynamicMarking('x', DynamicLevel.p)]);
      // ⠣⠜ then p (⠜⠏), the G with its octave mark, A slurred (⠉) to B.
      expect(cells, endsWith('⠣⠜⠜⠏⠐⠗⠪⠉⠺'));
    });
  });
}
