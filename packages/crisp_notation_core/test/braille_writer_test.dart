import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Phase 7.5: Braille music export. Expected cells are written as dot-number
/// lists (1–6) so they read against a braille chart.
String cell(List<int> dots) {
  var bits = 0;
  for (final d in dots) {
    bits |= 1 << (d - 1);
  }
  return String.fromCharCode(0x2800 + bits);
}

String cells(List<List<int>> each) => each.map(cell).join();

void main() {
  group('scoreToBraille', () {
    test('a single quarter middle-C = octave-4 mark + C-quarter sign', () {
      // Octave 4 = dots 5; quarter C = name C (1,4,5) + value dot 6.
      expect(
          scoreToBraille(Score.simple(notes: 'c4:q')),
          cells([
            [5],
            [1, 4, 5, 6]
          ]));
    });

    test('the four note values on middle C', () {
      String only(String notes) =>
          scoreToBraille(Score.simple(notes: notes)).substring(1); // drop 8ve
      expect(only('c4:w'), cell([1, 3, 4, 5, 6])); // whole   ⠽
      expect(only('c4:h'), cell([1, 3, 4, 5])); //     half    ⠝
      expect(only('c4:q'), cell([1, 4, 5, 6])); //     quarter ⠹
      expect(only('c4:e'), cell([1, 4, 5])); //        eighth  ⠙
    });

    test('the seven note names (eighth signs = letters d–j)', () {
      String note(String n) =>
          scoreToBraille(Score.simple(notes: '$n:e')).substring(1);
      expect(note('c4'), cell([1, 4, 5])); // d
      expect(note('d4'), cell([1, 5])); // e
      expect(note('e4'), cell([1, 2, 4])); // f
      expect(note('f4'), cell([1, 2, 4, 5])); // g
      expect(note('g4'), cell([1, 2, 5])); // h
      expect(note('a4'), cell([2, 4])); // i
      expect(note('b4'), cell([2, 4, 5])); // j
    });

    test('a C-major scale marks only the first octave', () {
      final braille =
          scoreToBraille(Score.simple(notes: 'c4:q d4 e4 f4 g4 a4 b4 c5'));
      // Octave marks are the seven cells {4},{45},{456},{5},{46},{56},{6}.
      const marks = [
        [4], [4, 5], [4, 5, 6], [5], [4, 6], [5, 6], [6] //
      ];
      final markChars = {for (final m in marks) cell(m)};
      final count =
          braille.split('').where((c) => markChars.contains(c)).length;
      expect(count, 1, reason: 'stepwise motion needs no further octave marks');
    });

    test('octave marks follow the interval rule', () {
      String brl(String notes) => scoreToBraille(Score.simple(notes: notes));
      final o4 = cell([5]);
      final o5 = cell([4, 6]);
      // A 4th within the same octave: no mark on the second note.
      expect(brl('c4:q f4').contains(o4 + cell([5])), isFalse);
      expect(brl('c4:q f4'), startsWith(o4)); // only the first
      // A 4th that changes octave (g4 → c5): the second note IS marked.
      expect(brl('g4:q c5').endsWith(o5 + cell([1, 4, 5, 6])), isTrue);
      // A 6th or more (c4 → c5, an octave): marked.
      expect(brl('c4:q c5').endsWith(o5 + cell([1, 4, 5, 6])), isTrue);
    });

    test('accidentals show only when not implied by the key', () {
      final sharp = cell([1, 4, 6]);
      // The music sits after any signature header (split off the leading space).
      String music(String b) => b.split(' ').last;
      // F# in C major prints a sharp (no header).
      expect(
          music(scoreToBraille(Score.simple(notes: 'f#4:q'))).contains(sharp),
          isTrue);
      // F# in G major (F already sharp) prints none on the note.
      expect(
          music(scoreToBraille(Score.simple(
                  notes: 'f#4:q', keySignature: const KeySignature(1))))
              .contains(sharp),
          isFalse);
      // A natural cancelling the key prints a natural sign.
      expect(
          music(scoreToBraille(Score.simple(
                  notes: 'f4:q', keySignature: const KeySignature(1))))
              .contains(cell([1, 6])),
          isTrue);
    });

    test('accidentals carry through rests at the same written pitch', () {
      final score = Score.simple(notes: 'f#4:q f#4 r f4 | f4 f#4');
      expect(scoreToBraille(score), '⠩⠐⠻⠻⠧⠡⠻ ⠻⠩⠻');
      final octaves = Score.simple(notes: 'f#4:q f5 f#4');
      expect(scoreToBraille(octaves), '⠩⠐⠻⠨⠻⠐⠻');
      expect(scoreToBraille(Score.simple(notes: 'fn4:q f4')), '⠡⠐⠻⠻');
    });

    test('chord intervals carry and cancel their own accidentals', () {
      final score = Score.simple(notes: 'f#4+g4:q f#4+g4 f4+g4');
      expect(scoreToBraille(score), '⠐⠳⠩⠌⠳⠌⠳⠡⠌');
    });

    test('a tied accidental carries along the tie until the pitch reattacks',
        () {
      final score = Score.simple(notes: 'c#4~+e4:q | c#4~+e4:q c#4+e4 c#4+e4');
      expect(scoreToBraille(score), '⠐⠫⠩⠬⠈⠉ ⠫⠬⠈⠉⠫⠬⠫⠩⠬');
      final explicit = Score.simple(notes: 'f#4:q~ | f#4:q f#4:q');
      final last = explicit.measures.last;
      final tied = last.elements.first as NoteElement;
      expect(
        scoreToBraille(explicit.copyWith(measures: [
          explicit.measures.first,
          last.copyWith(elements: [
            tied.copyWith(showAccidental: true),
            last.elements.last,
          ]),
        ])),
        '⠩⠐⠻⠈⠉ ⠩⠻⠻',
      );
    });

    test('ABC tied accidentals and the following natural convert to braille',
        () {
      final score = scoreFromAbc('X:1\nM:2/4\nL:1/4\nK:C\n^F2- | F F |]\n');
      expect(scoreToBraille(score), '⠼⠃⠲ ⠩⠐⠟⠈⠉ ⠻⠻');
    });

    test('custom keys write their alterations on the pitches', () {
      final score = Score.simple(
        keySignature: const KeySignature.custom([
          KeyAccidental(Step.f, 1),
          KeyAccidental(Step.b, -1),
        ]),
        notes: 'f#4:q f#4 bb4 | bb4 b4',
      );
      expect(scoreToBraille(score), '⠩⠐⠻⠻⠣⠺ ⠣⠺⠡⠺');
    });

    test('dotted notes add an augmentation-dot cell', () {
      // c4:q. → octave + quarter C (value dot 6) + one aug dot (dot 3).
      expect(
          scoreToBraille(Score.simple(notes: 'c4:q.')),
          cells([
            [5],
            [1, 4, 5, 6],
            [3]
          ]));
    });

    test('breve notes and rests use distinct signs from their whole values',
        () {
      final score = Score.simple(notes: 'c4:b. r:b c4:w=5 r:w');
      const expected = '⠐⠽⠘⠉⠽⠄⠍⠅⠽⠅⠍';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('a chord writes one compound breve before its intervals and tie', () {
      final score = Score.simple(notes: 'c4+e4:b=1,5~ | c4+e4:b');
      expect(scoreToBraille(score), '⠐⠯⠘⠉⠯⠅⠬⠁⠨⠉ ⠯⠘⠉⠯⠬');
    });

    test('a 256th passage marks entry and changes back to other values', () {
      const short = NoteDuration(DurationBase.twoHundredFiftySixth);
      final score = Score(clef: Clef.treble, measures: [
        Measure([
          NoteElement.note(const Pitch(Step.c), NoteDuration.quarter),
          NoteElement.note(
            const Pitch(Step.d, alter: 1),
            const NoteDuration(DurationBase.twoHundredFiftySixth, dots: 1),
          ),
          const RestElement(short),
          NoteElement.note(const Pitch(Step.e),
              const NoteDuration(DurationBase.oneHundredTwentyEighth)),
          NoteElement.note(const Pitch(Step.f), NoteDuration.eighth),
        ]),
      ]);
      const expected = '⠐⠹⠰⠣⠂⠩⠵⠄⠍⠠⠣⠂⠋⠘⠣⠂⠛';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('a 256th passage can start on a rest and continue across bars', () {
      const short = NoteDuration(DurationBase.twoHundredFiftySixth);
      final score = Score(clef: Clef.treble, measures: [
        const Measure([RestElement(short)]),
        Measure([NoteElement.note(const Pitch(Step.c), short)]),
        const Measure([RestElement(NoteDuration.whole)]),
      ]);
      expect(scoreToBraille(score), '⠰⠣⠂⠍ ⠐⠽ ⠘⠣⠂⠍');
    });

    test('rests use the value rest signs', () {
      expect(scoreToBraille(Score.simple(notes: 'r:q')), cell([1, 2, 3, 6]));
      expect(scoreToBraille(Score.simple(notes: 'r:h')), cell([1, 3, 6]));
      expect(scoreToBraille(Score.simple(notes: 'r:w')), cell([1, 3, 4]));
      expect(scoreToBraille(Score.simple(notes: 'r:e')), cell([1, 3, 4, 6]));
    });

    test('multi-measure rests preserve their count and reset octave after four',
        () {
      final score = Score.simple(
        notes: 'c4:q | !mrest=2 | d4 | !mrest=3 | e4 | !mrest=4 | f4',
      );
      expect(scoreToBraille(score), '⠐⠹ ⠍⠍ ⠱ ⠍⠍⠍ ⠫ ⠼⠙⠍ ⠐⠻');
    });

    test('a rest anchor does not add another rest to a numbered run', () {
      final base = Score.simple(notes: 'c4:q | r:h | d4:q');
      final score = base.copyWith(measures: [
        base.measures.first,
        base.measures[1].copyWith(multiRest: 12, endRepeat: true),
        base.measures.last,
      ]);
      expect(scoreToBraille(score), '⠐⠹ ⠼⠁⠃⠍⠣⠆ ⠐⠱');
    });

    test('ABC and single-staff MusicXML import preserve a rest run in braille',
        () {
      final abc = scoreFromAbc('X:1\nM:3/4\nL:1/4\nK:C\nC3 | Z4 | D3 |]\n');
      const expected = '⠼⠉⠲ ⠐⠝⠄ ⠼⠙⠍ ⠐⠕⠄';
      expect(scoreToBraille(abc), expected);
      expect(scoreToBraille(scoreFromMusicXml(scoreToMusicXml(abc))), expected);
    });

    test('a triplet sign precedes the first rest or note of a group', () {
      final score = Score.simple(notes: '3[r:e c4+e4 d4] g4:q');
      expect(scoreToBraille(score), '⠆⠭⠐⠋⠬⠑⠳');
      final marked = Score.simple(notes: '3[c4:e d4 e4]').copyWith(
        dynamics: const [DynamicMarking('e0', DynamicLevel.p)],
      );
      expect(scoreToBraille(marked), '⠜⠏⠄⠆⠐⠙⠑⠋');
    });

    test('mixed tuplets use the lower-cell group numbers', () {
      final score = Score.simple(notes: '3[c4:e d4 e4] 5[f4:s g4 a4 b4 c5]');
      expect(scoreToBraille(score), '⠸⠒⠄⠐⠙⠑⠋⠸⠢⠄⠠⠣⠂⠿⠷⠮⠾⠽');
      final ten = Score.simple(notes: '10[c4:s d4 e4 f4 g4 a4 b4 c5 d5 e5]');
      expect(scoreToBraille(ten), startsWith('⠸⠂⠴⠄'));
    });

    test('nested triplets write the outer sign first', () {
      final base = Score.simple(notes: 'c4:s d4 e4 f4:e g4');
      final score = base.copyWith(measures: [
        base.measures.single.copyWith(tuplets: const [
          TupletSpan(0, 2, actual: 3, normal: 2),
          TupletSpan(0, 4, actual: 3, normal: 2),
        ]),
      ]);
      expect(scoreToBraille(score), '⠆⠸⠒⠄⠠⠣⠂⠐⠽⠵⠯⠘⠣⠂⠛⠓');
    });

    test('a hidden tuplet adds no sign; another voice\'s marks its part', () {
      final plain = Score.simple(notes: 'c4:e d4 e4 ; c3:e d3 e3');
      final score = plain.copyWith(measures: [
        plain.measures.single.copyWith(tuplets: const [
          TupletSpan(0, 2, actual: 3, normal: 2, hidden: true),
          TupletSpan(0, 2, actual: 3, normal: 2, voice: 1),
        ]),
      ]);
      // Voice 2 is written as an in-accord part, its triplet with it.
      expect(scoreToBraille(score),
          scoreToBraille(plain).replaceFirst('⠣⠜', '⠣⠜⠆'));
    });

    test('MusicXML triplets retain their rhythm sign in braille', () {
      final score = Score.simple(
        notes: '3[c4:e d4 e4] f4:q',
        timeSignature: const TimeSignature(2, 4),
      );
      final imported = scoreFromMusicXml(scoreToMusicXml(score));
      expect(scoreToBraille(imported), '⠼⠃⠲ ⠆⠐⠙⠑⠋⠻');
    });

    test('repeat signs and volta numbers follow the written measures', () {
      final score = Score.simple(
        notes: '!repeat c4:q | !volta=1 d4 | !volta=1 e4 !endrepeat '
            '| !volta=2 f4 | g4',
      );
      expect(scoreToBraille(score), '⠣⠶⠐⠹ ⠼⠂⠐⠱ ⠫⠣⠆ ⠼⠆⠐⠻ ⠳');
      expect(
        scoreToBraille(Score.simple(notes: 'c4:q !endrepeat | d4')),
        '⠐⠹⠣⠆ ⠐⠱',
      );
    });

    test('simile bars repeat one source bar at different lookbacks', () {
      final base = Score.simple(notes: 'c4:q | d4 | | | | | e4');
      final score = base.copyWith(measures: [
        ...base.measures.take(2),
        Measure([], measureRepeat: 2),
        Measure([], measureRepeat: 1),
        Measure([], measureRepeat: 4),
        Measure([], measureRepeat: 2),
        base.measures.last,
      ]);
      expect(scoreToBraille(score), '⠐⠹ ⠱ ⠼⠃⠼⠁ ⠶ ⠼⠙⠼⠁ ⠼⠑⠼⠁ ⠐⠫');
    });

    test('simile numbers count the measures in a compressed rest', () {
      final score = Score.simple(notes: 'c4:q | !mrest=4').copyWith(
        measures: [
          Measure([NoteElement.note(Pitch.parse('c4'), NoteDuration.quarter)]),
          Measure([], multiRest: 4),
          Measure([], measureRepeat: 2),
        ],
      );
      expect(scoreToBraille(score), '⠐⠹ ⠼⠙⠍ ⠼⠑⠼⠁');
    });

    test('MusicXML simile bars convert to braille repeat signs', () {
      final base = Score.simple(
        timeSignature: const TimeSignature(2, 4),
        notes: 'c4:h | | d4:h',
      );
      final score = base.copyWith(measures: [
        base.measures.first,
        Measure([], measureRepeat: 1),
        base.measures.last,
      ]);
      final imported = scoreFromMusicXml(scoreToMusicXml(score));
      expect(scoreToBraille(imported), '⠼⠃⠲ ⠐⠝ ⠶ ⠐⠕');
    });

    test('volta ranges and lists use lower digits and separate following rests',
        () {
      final base = Score.simple(notes: 'r:q f4');
      String ending(List<int> passes, String label) =>
          scoreToBraille(base.copyWith(measures: [
            base.measures.single.copyWith(
              volta: passes.first,
              voltaNumbers: passes,
              voltaText: label,
            ),
          ]));
      expect(ending([1, 2, 3], '1.–3.'), '⠼⠂⠤⠒⠄⠧⠐⠻');
      expect(ending([1, 3], '1., 3.'), '⠼⠂⠼⠒⠄⠧⠐⠻');
    });

    test('ABC repeat endings retain their signs when converted to braille', () {
      final imported =
          scoreFromAbc('X:1\nM:1/4\nL:1/4\nK:C\n|: C |1 D :|2 E |]\n');
      expect(scoreToBraille(imported), '⠼⠁⠲ ⠣⠶⠐⠹ ⠼⠂⠐⠱⠣⠆ ⠼⠆⠐⠫');
    });

    test('a key signature prints as a leading header', () {
      // G major = one sharp, then a space, then the music.
      final b = scoreToBraille(
          Score.simple(notes: 'c4:q', keySignature: const KeySignature(1)));
      expect(b, startsWith('${cell([1, 4, 6])} ')); // ♯ + space
      // Two flats repeat the flat sign.
      final bf = scoreToBraille(
          Score.simple(notes: 'c4:q', keySignature: const KeySignature(-2)));
      expect(
          bf,
          startsWith(cells([
            [1, 2, 6],
            [1, 2, 6]
          ])));
    });

    test('a time signature prints as number sign + upper/lower digits', () {
      final b = scoreToBraille(
          Score.simple(notes: 'c4:w', timeSignature: TimeSignature.fourFour));
      // ⠼ (number) + upper-4 + lower-4, then a space.
      expect(
          b,
          startsWith(cells([
            [3, 4, 5, 6],
            [1, 4, 5],
            [2, 5, 6]
          ])));
    });

    test('first-measure key and meter changes supply the braille header', () {
      const key = KeySignature(-2);
      const meter = TimeSignature(3, 8);
      final score = Score.simple(
        notes: 'bb4:q c5:e | !key=1 f#4:q',
        keySignature: key,
        timeSignature: meter,
        tempo: const Tempo(80),
      );
      final changed = score.copyWith(
        keySignature: const KeySignature(3),
        timeSignature: TimeSignature.cutTime,
        measures: [
          score.measures.first.copyWith(keyChange: key, timeChange: meter),
          score.measures.last,
        ],
      );
      final expected = scoreToBraille(score);
      expect(expected, startsWith('⠹⠶⠼⠓⠚ ⠣⠣⠼⠉⠦ '));
      expect(expected, contains(' ⠡⠡⠩ '));
      expect(scoreToBraille(changed), expected);
      expect(scoreToBraille(scoreFromMusicXml(scoreToMusicXml(changed))),
          expected);
    });

    test('common and cut time use different signs from numeric 4/4', () {
      final score = Score.simple(
        notes: 'c4:w | d4:w',
        timeSignature: TimeSignature.commonTime,
      );
      final changed = score.copyWith(measures: [
        score.measures.first,
        score.measures.last.copyWith(timeChange: TimeSignature.cutTime),
      ]);
      expect(scoreToBraille(changed), '⠨⠉ ⠐⠽ ⠸⠉ ⠐⠵');
    });

    test('additive and interchangeable signatures preserve their beat groups',
        () {
      final score = Score.simple(
        notes: 'c4:w',
        timeSignature: const TimeSignature(8, 8,
            components: [3, 2, 3], alternate: TimeSignature(11, 16)),
      );
      const expected = '⠼⠉⠬⠃⠬⠉⠦⠼⠁⠁⠂⠖ ⠐⠽';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('a printed decimal metronome mark keeps its dotted beat unit', () {
      final score = Score.simple(
        tempo: const Tempo(72.5, dots: 1),
        keySignature: const KeySignature(1),
        timeSignature: const TimeSignature(3, 4),
        notes: 'c4:q d4 e4',
      );
      const expected = '⠹⠄⠶⠼⠛⠃⠲⠑ ⠩⠼⠉⠲ ⠐⠹⠱⠫';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('a printed tempo at offset zero supplies the barline mark', () {
      final score = Score.simple(
        notes: 'c4:q | d4:q',
        timeSignature: const TimeSignature(1, 4),
        tempo: const Tempo(72),
      );
      final changed = score.copyWith(measures: [
        score.measures.first.copyWith(
          tempoChange: const Tempo(88),
          inlineTempos: const [
            InlineTempoChange(Fraction.zero, Tempo(80, dots: 1)),
            InlineTempoChange(Fraction.zero, Tempo(100, printed: false)),
          ],
        ),
        score.measures.last.copyWith(
          tempoChange: const Tempo(92),
          inlineTempos: const [
            InlineTempoChange(Fraction.zero, Tempo(64)),
            InlineTempoChange(Fraction.zero, Tempo(60)),
          ],
        ),
      ]);
      expect(scoreToBraille(changed), '⠹⠄⠶⠼⠓⠚ ⠼⠁⠲ ⠐⠹ ⠠⠄⠹⠶⠼⠋⠚⠠⠄ ⠐⠱');
    });

    test('an opening inline tempo survives MusicXML import and braille export',
        () {
      final score = Score.simple(notes: 'c4:q');
      final changed = score.copyWith(measures: [
        score.measures.single.copyWith(inlineTempos: const [
          InlineTempoChange(Fraction.zero, Tempo(88)),
        ]),
      ]);
      const expected = '⠹⠶⠼⠓⠓ ⠐⠹';
      expect(scoreToBraille(changed), expected);
      expect(scoreToBraille(scoreFromMusicXml(scoreToMusicXml(changed))),
          expected);
    });

    test('printed tempo changes use the written tuplet time and bar starts',
        () {
      final base = Score.simple(notes: '3[c4:e d4 e4] | f4:q g4');
      final score = base.copyWith(
        tempo: const Tempo(112, printed: false),
        measures: [
          base.measures.first.copyWith(inlineTempos: [
            InlineTempoChange(Fraction(1, 6), const Tempo(110, printed: false)),
            InlineTempoChange(Fraction(1, 12), const Tempo(96)),
          ]),
          base.measures.last.copyWith(
              tempoChange: const Tempo(84, beatUnit: DurationBase.half)),
        ],
      );
      const expected = '⠆⠐⠙ ⠠⠄⠹⠶⠼⠊⠋⠠⠄ ⠐⠑⠋ ⠠⠄⠝⠶⠼⠓⠙⠠⠄ ⠐⠻⠳';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('text directions preserve their anchors and common Latin accents', () {
      final score = Score.simple(notes: 'c4:q d4 e4').copyWith(
        annotations: const [
          Annotation('e0', 'Allegro'),
          Annotation('e1', 'più mosso'),
        ],
      );
      const expected = '⠜⠁⠇⠇⠑⠛⠗⠕⠐⠹⠐ ⠜⠏⠊⠘⠡⠥ ⠍⠕⠎⠎⠕⠜ ⠐⠱⠫';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('a MusicXML rehearsal label opens a new braille segment', () {
      final score = Score.simple(notes: 'c4:q | d4:q e4').copyWith(
        annotations: const [Annotation('e1', 'B2', rehearsal: true)],
      );
      const expected = '⠐⠹\n⠜⠠⠃⠼⠃⠜\n⠐⠱⠫';
      expect(scoreToBraille(score), expected);
      final xml = scoreToMusicXml(score);
      expect(xml, contains('<rehearsal>B2</rehearsal>'));
      final imported = scoreFromMusicXml(xml);
      expect(imported.annotations, score.annotations);
      expect(scoreToBraille(imported), expected);
    });

    test('a rehearsal label on a rest can split a measure', () {
      final score = Score.simple(notes: 'c4:q r:q d4:q').copyWith(
        annotations: const [Annotation('e1', '4', rehearsal: true)],
      );
      expect(scoreToBraille(score), '⠐⠹⠐\n⠜⠼⠙⠜\n⠧⠐⠱');
    });

    test('lead-sheet harmony aligns under notes and rests', () {
      final score = Score.simple(notes: 'c4:q r:q d4:h | e4:w').copyWith(
        chordSymbols: [
          const ChordSymbol(
              'e0', Pitch(Step.d, alter: -1), ChordSymbolKind.majorSeventh,
              bass: Pitch(Step.a, alter: -1)),
          ChordSymbol(
              'e1', const Pitch(Step.g), ChordSymbolKind.dominantSeventh,
              offset: Fraction(1, 8),
              degrees: const [ChordDegree.add(9, alter: -1)]),
          const ChordSymbol('e2', Pitch(Step.c), ChordSymbolKind.none),
        ],
      );
      final braille = scoreToBraille(score);
      final [music, harmony, nextBar] = braille.split('\n');
      expect(music, startsWith('⠼⠁ ⠐⠹⠐ '));
      expect(harmony, startsWith('   ⠠⠙⠣⠍⠁⠚⠼⠛⠌⠠⠁⠣ '));
      expect(harmony, contains('⠤⠠⠛⠼⠛⠶⠣⠼⠊⠶'));
      expect(harmony, endsWith(' ⠠⠠⠝⠉'));
      expect(harmony.indexOf('⠤'), music.indexOf('⠧'));
      expect(harmony.indexOf('⠠⠠⠝⠉'), music.indexOf('⠕'));
      expect(nextBar, startsWith('⠐'));
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), braille);
    });

    test('harmony preserves a rehearsal heading and same-note chord order', () {
      final score = Score.simple(notes: 'c4:q d4:h e4:q').copyWith(
        annotations: const [Annotation('e1', 'B', rehearsal: true)],
        chordSymbols: [
          const ChordSymbol('e0', Pitch(Step.c), ChordSymbolKind.major),
          ChordSymbol('e1', const Pitch(Step.g), ChordSymbolKind.major,
              offset: Fraction(1, 4)),
          const ChordSymbol('e1', Pitch(Step.d), ChordSymbolKind.minor),
        ],
      );
      expect(scoreToBraille(score).split('\n'), [
        '⠼⠁ ⠐⠹⠐',
        '   ⠠⠉',
        '⠜⠠⠃⠜',
        '⠐⠕⠫',
        '⠠⠙⠍⠤⠠⠛',
      ]);
    });

    test('harmony offsets follow tuplet onsets in both directions', () {
      final score = Score.simple(notes: 'c4:q r:q d4:q e4:q');
      final triplet = score.copyWith(
        measures: [
          score.measures.single.copyWith(tuplets: const [
            TupletSpan(0, 2, actual: 3, normal: 2),
          ]),
        ],
      );
      final c = ChordSymbol('e1', const Pitch(Step.c), ChordSymbolKind.major,
          offset: Fraction(-1, 12));
      final g = ChordSymbol('e0', const Pitch(Step.g), ChordSymbolKind.major,
          offset: Fraction(1, 6));
      final f = ChordSymbol('e3', const Pitch(Step.f), ChordSymbolKind.minor,
          offset: Fraction(-1, 12));
      final displaced = triplet.copyWith(chordSymbols: [c, g, f]);
      final reanchored = triplet.copyWith(chordSymbols: [
        c.copyWith(elementId: 'e0', offset: Fraction(1, 12)),
        g.copyWith(elementId: 'e1', offset: Fraction.zero),
        f.copyWith(elementId: 'e2', offset: Fraction(1, 12)),
      ]);
      final expected = scoreToBraille(reanchored);
      final [music, harmony] = expected.split('\n');
      expect(harmony.trimLeft(), startsWith('⠤⠠⠉'));
      expect(harmony.indexOf('⠠⠛'), music.indexOf('⠧'));
      expect(harmony.indexOf('⠤⠠⠋⠍'), music.indexOf('⠱'));
      expect(scoreToBraille(displaced), expected);
      expect(scoreToBraille(scoreFromMusicXml(scoreToMusicXml(displaced))),
          expected);
    });

    test('harmony can cross barlines after a pickup and a full-bar rest', () {
      final base = Score.simple(
          notes: 'c4:q | r:w | d4:q e4:q f4:q',
          timeSignature: const TimeSignature(3, 4));
      final score = base.copyWith(measures: [
        base.measures.first.copyWith(pickup: true),
        ...base.measures.skip(1),
      ]);
      final g = ChordSymbol('e0', const Pitch(Step.g), ChordSymbolKind.major,
          offset: Fraction(1, 4));
      final f = ChordSymbol('e2', const Pitch(Step.f), ChordSymbolKind.major,
          offset: Fraction(-1, 8));
      final d = ChordSymbol('e1', const Pitch(Step.d), ChordSymbolKind.minor,
          offset: Fraction(3, 4));
      final displaced = score.copyWith(chordSymbols: [g, f, d]);
      final expected = scoreToBraille(score.copyWith(chordSymbols: [
        g.copyWith(elementId: 'e1', offset: Fraction.zero),
        f.copyWith(elementId: 'e1', offset: Fraction(5, 8)),
        d.copyWith(elementId: 'e2', offset: Fraction.zero),
      ]));
      final lines = expected.split('\n');
      expect(lines[2].trimLeft(), '⠠⠛⠤⠠⠋');
      expect(lines[4].trimLeft(), '⠠⠙⠍');
      expect(scoreToBraille(displaced), expected);
    });

    test('harmony offsets count the duration of a compressed rest run', () {
      final score = Score.simple(
          notes: 'c4:h. | !mrest=2 | d4:h.',
          timeSignature: const TimeSignature(3, 4));
      final first = score.measures.first.elements.single.id!;
      final last = score.measures.last.elements.single.id!;
      final chord = ChordSymbol(
          first, const Pitch(Step.g), ChordSymbolKind.dominantSeventh,
          offset: Fraction(9, 4));
      final displaced = score.copyWith(chordSymbols: [chord]);
      final expected = scoreToBraille(score.copyWith(chordSymbols: [
        chord.copyWith(elementId: last, offset: Fraction.zero),
      ]));
      expect(expected.split('\n')[1], startsWith('⠼⠙ '));
      expect(scoreToBraille(displaced), expected);
    });

    test('harmony can align below a simile and a compressed rest sign', () {
      final base = Score.simple(notes: 'c4:q | !mrest=4 | d4:q');
      final score = base.copyWith(
        measures: [
          base.measures.first,
          Measure([], measureRepeat: 1),
          ...base.measures.skip(1),
        ],
        chordSymbols: [
          ChordSymbol(
              'e0', const Pitch(Step.g), ChordSymbolKind.dominantSeventh,
              offset: Fraction(1, 4)),
          ChordSymbol('e0', const Pitch(Step.f), ChordSymbolKind.major,
              offset: Fraction(1, 2)),
        ],
      );
      expect(scoreToBraille(score).split('\n'), [
        '⠐⠹',
        '⠼⠃ ⠶',
        '   ⠠⠛⠼⠛',
        '⠼⠉ ⠼⠙⠍',
        '   ⠠⠋',
        '⠐⠱',
      ]);
    });

    test('a chord is the top note plus downward interval signs', () {
      // C-E-G → reference G (top), a 3rd and a 5th below it.
      expect(
          scoreToBraille(Score.simple(notes: 'c4+e4+g4:q')),
          cells([
            [5], // octave-4 mark on the reference
            [1, 2, 5, 6], // G quarter (reference)
            [3, 4, 6], // 3rd (down to E)
            [3, 5], // 5th (down to C)
          ]));
    });

    test('bass and tenor chords read upward from the lowest note', () {
      const notes = 'c3+e3+g3:q';
      expect(scoreToBraille(Score.simple(clef: Clef.bass, notes: notes)),
          '⠜⠼⠇⠸⠹⠬⠔');
      expect(scoreToBraille(Score.simple(clef: Clef.tenor, notes: notes)),
          '⠜⠬⠐⠇⠸⠹⠬⠔');
      expect(
          scoreToBraille(Score.simple(clef: Clef.bass, notes: 'c3:q')), '⠸⠹');
    });

    test('an ascending chord keeps octave marks and ties on their pitches', () {
      expect(scoreToBraille(Score.simple(clef: Clef.bass, notes: 'c3+c4+c5:q')),
          '⠜⠼⠇⠸⠹⠤⠨⠤');
      expect(
          scoreToBraille(
              Score.simple(clef: Clef.bass, notes: 'c4+e4~:h c4+e4:h')),
          '⠜⠼⠇⠐⠝⠬⠈⠉⠝⠬');
    });

    test('barline clef changes switch chord direction when a chord arrives',
        () {
      final score = Score.simple(
          notes: 'c4+e4:q | !clef=bass d4:q c4+e4:q | !clef=treble c4+e4:q');
      expect(scoreToBraille(score), '⠐⠫⠬ ⠱⠜⠼⠇⠐⠹⠬ ⠜⠌⠇⠐⠫⠬');
    });

    test('inline clef changes use tuplet-adjusted time and carry forward', () {
      final score =
          Score.simple(notes: '3[c4+e4:e d4+f4 e4+g4] f4+g4:q | c4+e4:q');
      final changed = score.copyWith(measures: [
        score.measures.first.copyWith(inlineClefs: [
          InlineClefChange(Fraction(1, 2), Clef.treble),
          InlineClefChange(Fraction(1, 12), Clef.bass),
        ]),
        score.measures.last,
      ]);
      expect(scoreToBraille(changed), '⠆⠐⠋⠬⠜⠼⠇⠐⠑⠬⠋⠬⠻⠌ ⠜⠌⠇⠐⠫⠬');
    });

    test('articulations precede accidentals and follow the code order', () {
      final score = Score.simple(notes: "c#4:q_>' d4:q^ e4:q@");
      expect(scoreToBraille(score), '⠦⠨⠦⠸⠦⠩⠐⠹⠰⠦⠱⠫⠣⠇');
    });

    test('bowing, arpeggios, and pauses survive MusicXML export and import',
        () {
      final base = Score.simple(notes: 'c4+e4:q.~ | c4+e4:q');
      final first = base.measures.first.elements.single as NoteElement;
      final last = base.measures.last.elements.single as NoteElement;
      final score = base.copyWith(
        measures: [
          base.measures.first.copyWith(elements: [
            first.copyWith(
              arpeggio: Arpeggio.down,
              articulations: {
                Articulation.staccatissimo,
                Articulation.upBow,
                Articulation.fermata,
                Articulation.breath,
              },
            ),
          ]),
          base.measures.last.copyWith(elements: [
            last.copyWith(
                arpeggio: Arpeggio.up, articulations: {Articulation.downBow}),
          ]),
        ],
        breathMarks: [BreathMark(last.id!, BreathSymbol.caesura)],
      );
      const expected = '⠣⠄⠜⠅⠅⠠⠦⠐⠫⠄⠬⠨⠉⠣⠇⠜⠂ ⠣⠃⠜⠅⠫⠬⠠⠌';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('a dynamic is terminated before a staccato sign', () {
      final base = Score.simple(notes: "c4:q'");
      final score = base.copyWith(dynamics: [
        DynamicMarking(
            base.measures.single.elements.single.id!, DynamicLevel.f),
      ]);
      expect(scoreToBraille(score), '⠜⠋⠄⠦⠐⠹');
    });

    test('trills, mordents, and turns precede their written notes', () {
      final base = Score.simple(notes: r'c4:q%> d4$ e4& f4? g4');
      final bar = base.measures.single;
      final last = bar.elements.last as NoteElement;
      final score = base.copyWith(measures: [
        bar.copyWith(elements: [
          ...bar.elements.take(4),
          last.copyWith(ornament: Ornament.invertedTurn),
        ]),
      ]);
      const expected = '⠨⠦⠖⠐⠹⠐⠖⠱⠐⠖⠇⠫⠠⠲⠻⠠⠲⠇⠳';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('trill inflections stay separate from written pitch accidentals', () {
      final base = Score.simple(notes: 'eb4:q f4 e4 | d4:q d4 d4');
      final first = base.measures.first;
      final last = base.measures.last;
      final score = base.copyWith(measures: [
        first.copyWith(elements: [
          (first.elements[0] as NoteElement)
              .copyWith(ornament: Ornament.trillSharp),
          ...first.elements.skip(1),
        ]),
        last.copyWith(elements: [
          (last.elements[0] as NoteElement)
              .copyWith(ornament: Ornament.trillFlat),
          (last.elements[1] as NoteElement)
              .copyWith(ornament: Ornament.trillNatural),
          last.elements[2],
        ]),
      ]);
      const expected = '⠩⠖⠣⠐⠫⠻⠡⠫ ⠣⠖⠱⠡⠖⠱⠱';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('graces share the octave and accidental context of the measure', () {
      final score = Score.simple(notes: '{f#4}g4:q f#4 f4 | {b4,c5,d5,e5}f5:q');
      expect(scoreToBraille(score), '⠢⠩⠐⠛⠳⠻⠡⠻ ⠢⠢⠚⠙⠑⠢⠋⠻');
    });

    test('an unslashed grace tied into a chord survives MusicXML import', () {
      final base = Score.simple(notes: '{f#4}c4+f#4:q');
      final bar = base.measures.single;
      final principal = bar.elements.single as NoteElement;
      final score = base.copyWith(measures: [
        bar.copyWith(elements: [
          principal.copyWith(
            graceStyle: GraceStyle.appoggiatura,
            graceTiesToMain: {0},
          ),
        ]),
      ]);
      const expected = '⠐⠢⠩⠐⠛⠈⠉⠻⠼';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('a tuplet starts on the main note after its marked grace group', () {
      final base = Score.simple(notes: '3[{d4,e4}f4:e g4 a4]');
      final bar = base.measures.single;
      final principal = bar.elements.first as NoteElement;
      final score = base.copyWith(
        dynamics: [DynamicMarking(principal.id!, DynamicLevel.f)],
        measures: [
          bar.copyWith(elements: [
            principal.copyWith(graceStyle: GraceStyle.appoggiatura),
            ...bar.elements.skip(1),
          ]),
        ],
      );
      expect(scoreToBraille(score), '⠜⠋⠄⠢⠐⠑⠢⠋⠆⠛⠓⠊');
    });

    test('an extended trill carries over a barline and closes after a tie', () {
      final score = Score.simple(notes: 'c4:h~ | c4:q~ c4:q d4:q').copyWith(
        trillExtensions: const [TrillExtension('e0', 'e1')],
      );
      const expected = '⠖⠄⠄⠐⠝⠈⠉ ⠹⠈⠉⠜⠄⠐⠹⠱';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('a one-note trill line writes the trill sign alone', () {
      final score = Score.simple(notes: 'c4:q d4').copyWith(
        trillExtensions: const [
          TrillExtension('e0', 'e0'),
          TrillExtension('e1', 'e0'),
          TrillExtension('e1', 'missing'),
        ],
      );
      expect(scoreToBraille(score), '⠖⠐⠹⠱');
    });

    test('a trill line shares the opening trill and its auxiliary accidental',
        () {
      final base = Score.simple(notes: 'c4:q d4').copyWith(
        trillExtensions: const [TrillExtension('e0', 'e1')],
      );
      final bar = base.measures.single;
      final start = bar.elements.first as NoteElement;
      final score = base.copyWith(measures: [
        bar.copyWith(elements: [
          start.copyWith(ornament: Ornament.trillSharp),
          bar.elements.last,
        ]),
      ]);
      const expected = '⠩⠖⠄⠄⠐⠹⠱⠜⠄';
      expect(scoreToBraille(score), expected);
      final imported = scoreFromMusicXml(scoreToMusicXml(score));
      expect(imported.trillExtensions.single.auxiliaryAlter, 1);
      expect(scoreToBraille(imported), expected);
    });

    test('glissandos and portamentos follow slurs and cross barlines', () {
      final score = Score.simple(notes: 'c4:q( d4:q) | e4:q f4:q').copyWith(
        glissandos: const [Glissando('e0', 'e1')],
        portamentos: const [Portamento('e1', 'e2')],
      );
      const expected = '⠐⠹⠉⠈⠁⠱⠈⠁ ⠫⠻';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('a chord-wide glissando marks each pitch and brackets the passage',
        () {
      final score = Score.simple(notes: 'c4+e4:q f4:q | {g4}a4:q').copyWith(
        glissandos: const [Glissando('e0', 'e2')],
      );
      expect(scoreToBraille(score), '⠐⠫⠈⠁⠈⠁⠬⠈⠁⠈⠁⠻ ⠈⠁⠢⠓⠪');
    });

    test('a glissando through an empty bar uses explicit barline signs', () {
      final base = Score.simple(notes: 'c4:q | d4:q');
      final score = base.copyWith(
        measures: [base.measures.first, const Measure([]), base.measures.last],
        glissandos: const [
          Glissando('e0', 'e1'),
          Glissando('e1', 'e0'),
          Glissando('e1', 'missing'),
        ],
      );
      expect(scoreToBraille(score), '⠐⠹⠈⠁ ⠇ ⠈⠁ ⠇ ⠱');
    });

    test('fingerings follow duration dots and precede slurs and ties', () {
      final score =
          Score.simple(notes: 'c4:q.=2~( c4:q=3) {d4}e4:q=4 f4:q=0 g4:q=5');
      expect(scoreToBraille(score), '⠐⠹⠄⠃⠉⠈⠉⠹⠇⠢⠑⠫⠂⠻⠅⠳⠅');
    });

    test('chord fingerings follow the same direction as the pitches', () {
      const notes = 'c4+e4+g4:q=1,3,5';
      final treble = Score.simple(notes: notes);
      final bass = Score.simple(clef: Clef.bass, notes: notes);
      expect(scoreToBraille(treble), '⠐⠳⠅⠬⠇⠔⠁');
      expect(scoreToBraille(bass), '⠜⠼⠇⠐⠹⠁⠬⠇⠔⠅');
      expect(scoreToBraille(scoreFromMusicXml(scoreToMusicXml(treble))),
          scoreToBraille(treble));
    });

    test('a string thumb mark survives MusicXML import', () {
      final base = Score.simple(notes: 'c4:q d4:q=9');
      final bar = base.measures.single;
      final first = bar.elements.first as NoteElement;
      final score = base.copyWith(measures: [
        bar.copyWith(elements: [
          first.copyWith(fingerings: [kFingeringThumb]),
          bar.elements.last,
        ]),
      ]);
      const expected = '⠐⠹⠡⠅⠱';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('tremolo cells specify the subdivision including the written flags',
        () {
      final score = Score.simple(notes: 'c4:q d4:e e4:q f4:q g4:q');
      final bar = score.measures.single;
      final marked = score.copyWith(measures: [
        bar.copyWith(elements: [
          for (final (index, note) in bar.elements.indexed)
            (note as NoteElement).copyWith(tremolo: index == 1 ? 1 : index + 1),
        ]),
      ]);
      const expected = '⠐⠹⠘⠃⠑⠘⠇⠫⠘⠂⠻⠘⠅⠳⠘⠄';
      expect(scoreToBraille(marked), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(marked))), expected);
    });

    test('chord tremolo follows fingerings and precedes slurs and ties', () {
      final score = Score.simple(notes: 'c4+e4:q.=1,3~( c4+e4:e)');
      final bar = score.measures.single;
      final marked = score.copyWith(measures: [
        bar.copyWith(elements: [
          (bar.elements.first as NoteElement).copyWith(tremolo: 2),
          bar.elements.last,
        ]),
      ]);
      expect(scoreToBraille(marked), '⠐⠫⠄⠇⠬⠁⠘⠇⠉⠨⠉⠋⠬');
    });

    test(
        'let-ring follows fingering without carrying an accidental across bars',
        () {
      final score = Score.simple(notes: 'f#4:q.=2 | f#4:q f4').copyWith(
        laissezVibrer: const [LaissezVibrer('e0', down: true)],
      );
      expect(scoreToBraille(score), '⠩⠐⠻⠄⠃⠰⠉ ⠩⠻⠡⠻');
    });

    test('a chord let-ring is written after each tone and its fingering', () {
      final score = Score.simple(notes: 'c4+e4+g4:q=1,3,5 r:q').copyWith(
        laissezVibrer: const [LaissezVibrer('e0')],
      );
      const expected = '⠐⠳⠅⠰⠉⠬⠇⠰⠉⠔⠁⠰⠉⠧';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('pedal starts before dynamics and releases after ordinary ties', () {
      final score = Score.simple(notes: 'c4:q d4:q~ | d4:q e4:q').copyWith(
        dynamics: const [DynamicMarking('e0', DynamicLevel.p)],
        pedals: const [Pedal('e0', 'e1')],
      );
      const expected = '⠣⠉⠜⠏⠐⠹⠱⠈⠉⠡⠉ ⠱⠫';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('a shared pedal endpoint uses a single change sign', () {
      final score = Score.simple(notes: 'c4:q d4 e4 | f4:q').copyWith(
        pedals: const [
          Pedal('e0', 'e1'),
          Pedal('e1', 'e2'),
          Pedal('e3', 'e3'),
          Pedal('e3', 'missing'),
        ],
      );
      const expected = '⠣⠉⠐⠹⠡⠣⠉⠱⠫⠡⠉ ⠣⠉⠻⠡⠉';
      expect(scoreToBraille(score), expected);
      final xml = scoreToMusicXml(score);
      expect(xml, contains('<pedal type="start" line="yes"/>'));
      expect(xml, contains('<pedal type="change" line="yes"/>'));
      expect(xml, contains('<pedal type="stop" line="yes"/>'));
      expect(RegExp('<pedal type="change"').allMatches(xml), hasLength(1));
      expect(scoreToBraille(scoreFromMusicXml(xml)), expected);
    });

    test('a pedal retake on the last note keeps its final release', () {
      final score = Score.simple(notes: 'c4:q | d4:q').copyWith(
        pedals: const [Pedal('e0', 'e1'), Pedal('e1', 'e1')],
      );
      const expected = '⠣⠉⠐⠹ ⠡⠣⠉⠱⠡⠉';
      expect(scoreToBraille(score), expected);
      final xml = scoreToMusicXml(score);
      expect(
          RegExp(r'<pedal type="(\w+)"').allMatches(xml).map((mark) => mark[1]),
          ['start', 'change', 'stop']);
      final imported = scoreFromMusicXml(xml);
      expect(imported.pedals, score.pedals);
      expect(scoreToBraille(imported), expected);
    });

    test('segno, To Coda, D.S., and coda preserve written measure order', () {
      final score = Score.simple(
        notes: 'c4:q | !nav=segno d4:q e4 | !nav=toCoda f4:q | '
            '!nav=dalSegnoAlCoda g4:q | !nav=coda a4:q b4',
      );
      const expected = '⠐⠹ ⠬ ⠐⠱⠫ ⠻ ⠜⠞⠕ ⠉⠕⠙⠁⠜ '
          '⠐⠳ ⠜⠙⠄⠎⠄ ⠁⠇ ⠉⠕⠙⠁⠜ ⠬⠇ ⠐⠪⠺';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('Fine and D.C. follow the written sectional and final double bars',
        () {
      final base =
          Score.simple(notes: '!nav=fine c4:q | !nav=daCapoAlFine d4:q');
      final score = base.copyWith(measures: [
        base.measures.first.copyWith(barline: BarlineStyle.doubleBar),
        base.measures.last.copyWith(barline: BarlineStyle.finalBar),
      ]);
      const expected = '⠐⠹⠣⠅⠄ ⠜⠋⠊⠝⠑⠜ ⠐⠱⠣⠅ ⠜⠙⠄⠉⠄ ⠁⠇ ⠋⠊⠝⠑⠜';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('quarter-tone accidentals carry, change, and cancel in a measure', () {
      final base = Score.simple(notes: 'c4:q c4 c4 c4 c4 c4 c4');
      final alterations = [
        MicrotonalAccidental.halfSharp,
        MicrotonalAccidental.halfSharp,
        null,
        MicrotonalAccidental.halfFlat,
        MicrotonalAccidental.sesquiSharp,
        MicrotonalAccidental.sesquiFlat,
        null,
      ];
      final bar = base.measures.single;
      final score = base.copyWith(measures: [
        bar.copyWith(elements: [
          for (final (index, note) in bar.elements.indexed)
            (note as NoteElement).copyWith(
                pitches: [Pitch(Step.c, microtone: alterations[index])]),
        ]),
      ]);
      const expected = '⠈⠩⠐⠹⠹⠡⠹⠈⠣⠹⠸⠩⠹⠸⠣⠹⠡⠹';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('a tied microtone crosses the bar without setting accidental carry',
        () {
      const raised = Pitch(Step.c, microtone: MicrotonalAccidental.halfSharp);
      final base = Score.simple(notes: 'c4:q~ | c4:q c4 c4');
      final first = base.measures.first;
      final last = base.measures.last;
      final score = base.copyWith(measures: [
        first.copyWith(elements: [
          (first.elements.single as NoteElement).copyWith(pitches: [raised]),
        ]),
        last.copyWith(elements: [
          for (final note in last.elements.take(2))
            (note as NoteElement).copyWith(pitches: [raised]),
          last.elements.last,
        ]),
      ]);
      expect(scoreToBraille(score), '⠈⠩⠐⠹⠈⠉ ⠹⠈⠩⠹⠡⠹');
    });

    test('a microtonal unison uses the actual pitch for chord direction', () {
      final score = Score(clef: Clef.treble, measures: [
        Measure([
          const NoteElement(
            pitches: [
              Pitch(Step.c, microtone: MicrotonalAccidental.halfFlat),
              Pitch(Step.c, microtone: MicrotonalAccidental.halfSharp),
            ],
            duration: NoteDuration.quarter,
          ),
        ]),
      ]);
      expect(scoreToBraille(score), '⠈⠩⠐⠹⠈⠣⠐⠤');
    });

    test('a cross head precedes articulation and the accidental', () {
      final score = Score(clef: Clef.treble, measures: [
        Measure([
          NoteElement.note(
            const Pitch(Step.c, alter: 1),
            NoteDuration.quarter,
            notehead: NoteheadShape.x,
            articulations: const {Articulation.staccato},
            id: 'e0',
          ),
        ]),
      ]).copyWith(dynamics: const [DynamicMarking('e0', DynamicLevel.f)]);
      const expected = '⠜⠋⠄⠢⠃⠦⠩⠐⠹';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('diamond heads precede both the main note and chord intervals', () {
      final base = Score.simple(notes: 'c#4+e4:q d4:q');
      final bar = base.measures.single;
      final score = base.copyWith(measures: [
        bar.copyWith(elements: [
          (bar.elements.first as NoteElement)
              .copyWith(notehead: NoteheadShape.diamond),
          bar.elements.last,
        ]),
      ]);
      const expected = '⠢⠇⠐⠫⠢⠇⠩⠬⠱';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('MusicXML mixed heads follow chord reading order through export', () {
      const xml = '''
<score-partwise version="4.0">
  <part-list><score-part id="P1"><part-name>Test</part-name></score-part></part-list>
  <part id="P1"><measure number="1">
    <attributes><divisions>1</divisions></attributes>
    <note><pitch><step>C</step><alter>1</alter><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    <note><chord/><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead>diamond</notehead></note>
    <note><chord/><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead>x</notehead></note>
  </measure></part>
</score-partwise>
''';
      final score = scoreFromMusicXml(xml);
      final chord = score.measures.single.elements.single as NoteElement;
      expect(chord.noteheadsByPitch,
          {1: NoteheadShape.diamond, 2: NoteheadShape.x});
      const expected = '⠢⠃⠐⠳⠢⠇⠬⠩⠔';
      expect(scoreToBraille(score), expected);
      final back = scoreFromMusicXml(scoreToMusicXml(score));
      expect(back.measures.single.elements.single, chord);
      expect(scoreToBraille(back), expected);
    });

    test('an octave chord uses the octave interval sign', () {
      // C4 + C5 → reference C5, one octave below it.
      expect(
          scoreToBraille(Score.simple(notes: 'c4+c5:q')),
          cells([
            [4, 6], // octave-5 mark on the reference
            [1, 4, 5, 6], // C5 quarter (reference)
            [3, 6], // octave interval down to C4
          ]));
    });

    test('compound intervals use the preceding chord tone for octave marks',
        () {
      String chord(String notes) => scoreToBraille(Score.simple(notes: notes));
      expect(chord('c3+c5:q'), '⠨⠹⠸⠤'); // first interval spans two octaves
      expect(chord('c3+c4+c5:q'), '⠨⠹⠤⠸⠤'); // adjacent octaves
      expect(chord('g3+c4+c5:q'), '⠨⠹⠤⠼'); // G3 sits a fourth below C4
    });

    test('unisons carry their octave, including altered unisons', () {
      String chord(String notes) => scoreToBraille(Score.simple(notes: notes));
      expect(chord('c4+c4:q'), '⠐⠹⠐⠤');
      expect(chord('c4+c4+g4:q'), '⠐⠳⠔⠐⠔');
      expect(chord('c4+c#4:q'), '⠩⠐⠹⠡⠐⠤');
    });

    test('an imported ABC chord passage retains its registers and unison', () {
      final score = scoreFromAbc(
          "X:1\nM:4/4\nL:1/4\nK:C\n[Cc] [G,Cc] [CC] [A,,,,c'''] |]\n");
      expect(scoreToBraille(score), '⠼⠙⠲ ⠨⠹⠤⠹⠤⠼⠐⠹⠐⠤⠠⠠⠹⠈⠈⠬');
    });

    test('a single-note tie follows the augmentation dot across a barline', () {
      expect(
        scoreToBraille(Score.simple(notes: 'c4:q.~ | c4:e')),
        '⠐⠹⠄⠈⠉ ⠙',
      );
    });

    test('individual ties follow the written note or the tied interval', () {
      // These chords reattack E and sustain both G and C.
      final score = Score.simple(notes: 'c4~+e4+g4~:h | c4+e4+g4:h');
      expect(
        scoreToBraille(score),
        '⠐⠗⠈⠉⠬⠔⠈⠉ ⠗⠬⠔',
      );
      final lowerOnly = Score.simple(notes: 'c4~+e4:h c4+e4:h');
      expect(scoreToBraille(lowerOnly), '⠐⠏⠬⠈⠉⠏⠬');
    });

    test('a chord tie follows the last interval when every shared pitch ties',
        () {
      final identical = Score.simple(notes: 'c4+e4+g4:h~ c4+e4+g4:h');
      expect(scoreToBraille(identical), '⠐⠗⠬⠔⠨⠉⠗⠬⠔');
      // G changes to F, so only the shared C and E pitches sustain.
      final changing = Score.simple(notes: 'c4+e4+g4:h~ | c4+e4+f4:h');
      expect(scoreToBraille(changing), '⠐⠗⠬⠔⠨⠉ ⠟⠌⠼');
    });

    test('a tie needs a matching pitch in the next element of voice 1', () {
      for (final (marked, plain) in [
        ('c4:q~ r:q c4', 'c4:q r:q c4'),
        ('c4:q~ | | c4', 'c4:q | | c4'),
        ('c4:q~ | d4 ; c4', 'c4:q | d4 ; c4'),
        ('c4:q~', 'c4:q'),
      ]) {
        expect(scoreToBraille(Score.simple(notes: marked)),
            scoreToBraille(Score.simple(notes: plain)));
      }
    });

    test('dynamics reset octaves and separate an accidental from the letters',
        () {
      final score = Score.simple(notes: 'c4:q e4 f#4 r g4').copyWith(dynamics: [
        const DynamicMarking('e1', DynamicLevel.mf),
        const DynamicMarking('e2', DynamicLevel.sfz),
        const DynamicMarking('e3', DynamicLevel.pp),
      ]);
      expect(scoreToBraille(score), '⠐⠹⠜⠍⠋⠐⠫⠜⠎⠋⠵⠄⠩⠐⠻⠧⠜⠏⠏⠐⠳');
    });

    test('hairpins start before notes and end after intervals and ties', () {
      final score = Score.simple(
        notes: 'c4:q~ c4 | c4+e4:q~ c4+e4 d4 r:q e4',
      ).copyWith(hairpins: [
        const Hairpin('e0', 'e2', HairpinType.crescendo),
        const Hairpin('e3', 'e4', HairpinType.diminuendo),
      ]);
      expect(scoreToBraille(score), '⠜⠉⠐⠹⠈⠉⠹ ⠫⠬⠨⠉⠜⠒⠜⠙⠐⠫⠬⠱⠜⠲⠄⠧⠐⠫');
    });

    test('hairpins on rests enclose the affected pitched events', () {
      final score = Score.simple(notes: 'r:q c4:q r:q | d4:q r:q | r:q r:q')
          .copyWith(hairpins: const [
        Hairpin('e0', 'e4', HairpinType.crescendo),
        Hairpin('e5', 'e6', HairpinType.diminuendo),
      ]);
      const expected = '⠧⠜⠉⠐⠹⠧ ⠱⠜⠒⠄⠧ ⠧⠧';
      expect(scoreToBraille(score), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(score))), expected);
    });

    test('a further voice keeps its own marks, not those across voices', () {
      final plain = Score.simple(notes: 'c4:q d4 ; e3 f3');
      final score = plain.copyWith(dynamics: [
        const DynamicMarking('e2', DynamicLevel.f),
      ], hairpins: [
        const Hairpin('e2', 'e3', HairpinType.crescendo),
        const Hairpin('e0', 'e3', HairpinType.diminuendo),
        const Hairpin('e1', 'e0', HairpinType.crescendo),
      ], slurs: [
        const Slur('e2', 'e3'),
        const Slur('e0', 'e3'),
        const Slur('e1', 'e0'),
      ]);
      // Voice 2's f (⠜⠋), its hairpin (⠜⠉ … ⠜⠒) and its slur (⠉) are
      // written in its in-accord part; the marks between voices are not.
      expect(scoreToBraille(plain), '⠐⠹⠱⠣⠜⠸⠫⠻');
      expect(scoreToBraille(score), '⠐⠹⠱⠣⠜⠜⠋⠜⠉⠸⠫⠉⠻⠜⠒');
    });

    test('MusicXML preserves multiple dynamics at one anchor', () {
      const source = '''
<score-partwise version="4.0">
  <part-list><score-part id="P1"><part-name>Test</part-name></score-part></part-list>
  <part id="P1"><measure number="1">
    <attributes><divisions>1</divisions></attributes>
    <direction placement="above">
      <direction-type><dynamics><ppp/><sfz/></dynamics></direction-type>
      <direction-type><dynamics placement="below"><ff/></dynamics></direction-type>
    </direction>
    <direction><direction-type><dynamics><fff/></dynamics></direction-type></direction>
    <note><rest/><duration>1</duration><type>quarter</type></note>
    <note><pitch><step>C</step><octave>4</octave></pitch>
      <duration>1</duration><type>quarter</type></note>
  </measure></part>
</score-partwise>''';
      final score = scoreFromMusicXml(source);
      final restId = score.measures.single.elements.first.id!;
      expect(score.dynamics, [
        DynamicMarking(restId, DynamicLevel.ppp, above: true),
        DynamicMarking(restId, DynamicLevel.sfz, above: true),
        DynamicMarking(restId, DynamicLevel.ff),
        DynamicMarking(restId, DynamicLevel.fff),
      ]);
      final imported = scoreFromMusicXml(scoreToMusicXml(score));
      expect(imported.dynamics, score.dynamics);
      const expected = '⠧⠜⠏⠏⠏⠜⠎⠋⠵⠜⠋⠋⠜⠋⠋⠋⠐⠹';
      expect(scoreToBraille(score), expected);
      expect(scoreToBraille(imported), expected);
    });

    test('MusicXML dynamics and hairpin anchors convert to braille', () {
      final score = Score.simple(
        notes: 'c4:q d4 e4 f4',
        timeSignature: TimeSignature.fourFour,
      ).copyWith(
        dynamics: const [
          DynamicMarking('e0', DynamicLevel.p),
          DynamicMarking('e2', DynamicLevel.f),
        ],
        hairpins: const [Hairpin('e0', 'e1', HairpinType.crescendo)],
      );
      final fromXml = scoreFromMusicXml(scoreToMusicXml(score));
      expect(scoreToBraille(fromXml), '⠼⠙⠲ ⠜⠏⠜⠉⠐⠹⠱⠜⠒⠜⠋⠐⠫⠻');
    });

    test('short slurs connect notes and rests across a barline', () {
      final score = Score.simple(notes: 'c4:q( r:q | d4:q)');
      expect(scoreToBraille(score), '⠐⠹⠉⠧⠉ ⠱');
    });

    test('long slurs use brackets across barlines', () {
      final score = Score.simple(notes: 'c4:q( d4 e4 | f4 g4)');
      expect(scoreToBraille(score), '⠰⠃⠐⠹⠱⠫ ⠻⠳⠘⠆');
    });

    test('phrases that share a note use slur convergence signs', () {
      final short = Score.simple(notes: 'c4:q( d4)( e4)');
      expect(scoreToBraille(short), '⠐⠹⠠⠉⠱⠉⠫');
      final long = Score.simple(notes: 'c4:q( d4 e4 f4 g4)( a4 b4 c5 d5)');
      expect(scoreToBraille(long), '⠰⠃⠐⠹⠱⠫⠻⠰⠃⠘⠆⠳⠪⠺⠹⠱⠘⠆');
    });

    test('an enclosing slur uses brackets around a short inner phrase', () {
      final score = Score.simple(notes: 'c4:q d4 e4 f4').copyWith(
        slurs: const [Slur('e1', 'e2'), Slur('e0', 'e3')],
      );
      expect(scoreToBraille(score), '⠰⠃⠐⠹⠱⠉⠫⠻⠘⠆');
    });

    test('a long inner slur uses doubled signs within the outer brackets', () {
      final score = Score.simple(notes: 'c4:q d4 e4 f4 g4 a4 b4').copyWith(
        slurs: const [Slur('e1', 'e5'), Slur('e0', 'e6')],
      );
      expect(scoreToBraille(score), '⠰⠃⠐⠹⠱⠉⠉⠫⠻⠳⠉⠪⠺⠘⠆');
    });

    test('slurs follow chord intervals and precede the final ties', () {
      final score = Score.simple(notes: 'c4~+e4:q( c4+e4:q)').copyWith(
        hairpins: const [Hairpin('e0', 'e1', HairpinType.crescendo)],
      );
      expect(scoreToBraille(score), '⠜⠉⠐⠫⠬⠉⠈⠉⠫⠬⠜⠒');
      final long = Score.simple(notes: 'c4:q( d4 e4 f4 g4)~ g4');
      expect(scoreToBraille(long), '⠰⠃⠐⠹⠱⠫⠻⠳⠘⠆⠈⠉⠳');
    });

    test('MusicXML slur anchors convert to braille', () {
      final score = Score.simple(
        notes: 'c4:q( d4 e4 f4)',
        timeSignature: TimeSignature.fourFour,
      );
      final imported = scoreFromMusicXml(scoreToMusicXml(score));
      expect(scoreToBraille(imported), '⠼⠙⠲ ⠐⠹⠉⠱⠉⠫⠉⠻');
    });

    test('a mid-score key change prints its new signature (7.5)', () {
      final score = Score(
        clef: Clef.treble,
        measures: [
          Measure([
            NoteElement.note(
                const Pitch(Step.c, octave: 4), NoteDuration.quarter),
          ]),
          Measure([
            NoteElement.note(
                const Pitch(Step.c, octave: 4), NoteDuration.quarter),
          ], keyChange: const KeySignature(1)), // → G major, one sharp
        ],
      );
      expect(scoreToBraille(score), '⠐⠹ ⠩ ⠐⠹');
    });

    test('a key change cancels the outgoing sharps or flats', () {
      final reduced = Score.simple(
        keySignature: const KeySignature(3),
        notes: 'f#4:q | !key=1 c4:q | !key=0 f4:q',
      );
      expect(scoreToBraille(reduced), '⠩⠩⠩ ⠐⠻ ⠡⠡⠩ ⠐⠹ ⠡ ⠐⠻');
      final opposite = Score.simple(
        keySignature: const KeySignature(4),
        notes: 'f#4:q | !key=-1 bb4:q',
      );
      expect(scoreToBraille(opposite), '⠼⠙⠩ ⠐⠻ ⠼⠙⠡⠣ ⠐⠺');
    });

    test('a mid-score time change prints its new signature (7.5)', () {
      final score = Score(
        clef: Clef.treble,
        timeSignature: TimeSignature.fourFour,
        measures: [
          Measure([
            NoteElement.note(const Pitch(Step.c, octave: 4), NoteDuration.half),
          ]),
          Measure([
            NoteElement.note(const Pitch(Step.c, octave: 4), NoteDuration.half),
          ], timeChange: const TimeSignature(3, 4)),
        ],
      );
      expect(scoreToBraille(score), '⠼⠙⠲ ⠐⠝ ⠼⠉⠲ ⠐⠝');
    });

    test('measures are separated by a braille space', () {
      final braille = scoreToBraille(Score.simple(notes: 'c4:q d4 | e4:q f4'));
      final parts = braille.split(' ');
      expect(parts, hasLength(2));
      // The first note of measure 2 (E, after D) is a 2nd → no octave mark;
      // both are quarters (name dots + value dot 6).
      expect(
          parts[1],
          cells([
            [1, 2, 4, 6],
            [1, 2, 4, 5, 6]
          ]));
    });
  });

  group('edge cases', () {
    String only(Pitch p, NoteDuration d) => scoreToBraille(Score(
          clef: Clef.treble,
          measures: [
            Measure([NoteElement.note(p, d)])
          ],
        )); // no header (C major, unmetered)

    test('double sharp / double flat print the sign twice', () {
      expect(
          only(const Pitch(Step.c, alter: 2, octave: 4), NoteDuration.quarter),
          startsWith(cells([
            [1, 4, 6],
            [1, 4, 6]
          ]))); // ♯♯
      expect(
          only(const Pitch(Step.b, alter: -2, octave: 3), NoteDuration.quarter),
          startsWith(cells([
            [1, 2, 6],
            [1, 2, 6]
          ]))); // ♭♭
    });

    test('octaves 0 and 8 use the below-first and above-seventh signs', () {
      expect(only(const Pitch(Step.a, octave: 0), NoteDuration.quarter), '⠈⠈⠪');
      expect(only(const Pitch(Step.c, octave: 8), NoteDuration.quarter), '⠠⠠⠹');
      expect(scoreToBraille(Score.simple(notes: 'a0+c8:q')), '⠠⠠⠹⠈⠈⠬');
    });

    test('unmetered 16ths and 32nds use the smaller-value sign', () {
      expect(
          only(const Pitch(Step.c, octave: 4),
              const NoteDuration(DurationBase.sixteenth)),
          '⠠⠣⠂⠐⠽');
      expect(
          only(const Pitch(Step.c, octave: 4),
              const NoteDuration(DurationBase.thirtySecond)),
          '⠠⠣⠂⠐⠝');
    });

    test('complete bars distinguish adjoining halves and 32nds', () {
      final score = Score.simple(
        timeSignature: const TimeSignature(17, 32),
        notes: 'c4:h d4:t | d4:h e4:t',
      );
      expect(scoreToBraille(score), '⠼⠁⠛⠒⠆ ⠐⠝⠠⠣⠂⠕ ⠘⠣⠂⠕⠠⠣⠂⠏');
    });

    test('an eighth-note grace interrupts a smaller-value run', () {
      final score = Score.simple(notes: 'c4:t {d4}e4:t');
      expect(scoreToBraille(score), '⠠⠣⠂⠐⠝⠘⠣⠂⠢⠑⠠⠣⠂⠏');
    });

    test('an incomplete opening or closing bar marks short notes and rests',
        () {
      final pickup = Score.simple(
        timeSignature: const TimeSignature(2, 4),
        notes: 'r:t c4:t | d4:q e4:q',
      );
      expect(pickup.measures.first.pickup, isTrue);
      const expected = '⠼⠃⠲ ⠠⠣⠂⠥⠐⠝ ⠘⠣⠂⠱⠫';
      expect(scoreToBraille(pickup), expected);
      expect(
          scoreToBraille(scoreFromMusicXml(scoreToMusicXml(pickup))), expected);
      final closing = Score.simple(
        timeSignature: const TimeSignature(2, 4),
        notes: 'c4:q d4:q | e4:t',
      );
      expect(scoreToBraille(closing), '⠼⠃⠲ ⠐⠹⠱ ⠠⠣⠂⠏');
    });
  });

  group('multiPartToBraille', () {
    test('renders every part (labelled), not just the first', () {
      final mp = MultiPartScore([
        Score.simple(notes: 'c4:q'),
        Score.simple(notes: 'g4:q'),
      ]);
      final out = multiPartToBraille(mp, partNames: const ['Soprano', 'Bass']);
      expect(out, contains('Soprano'));
      expect(out, contains('Bass'));
      // Both parts' braille is present — the old first-part-only path dropped
      // the second.
      expect(out, contains(scoreToBraille(Score.simple(notes: 'c4:q'))));
      expect(out, contains(scoreToBraille(Score.simple(notes: 'g4:q'))));
    });

    test('a single-part score matches scoreToBraille exactly', () {
      final s = Score.simple(notes: 'c4:q d4 e4');
      expect(multiPartToBraille(MultiPartScore([s])), scoreToBraille(s));
    });
  });
}
