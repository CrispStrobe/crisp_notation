import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Humdrum `**kern` — a single-spine subset codec. A subset-only score writes
/// and reads back exactly; documented losses are asserted separately.
void main() {
  test('exact round-trip: clef, key, meter, chords, rests, dots', () {
    final source = Score.simple(
      clef: Clef.bass,
      keySignature: const KeySignature(-3),
      timeSignature: TimeSignature.fourFour,
      notes: 'c3+e3+g3:h. r:q | e2:q f2 g2:q. a2:e',
    );
    expect(scoreFromKern(scoreToKern(source)), source);
  });

  test('a tuplet in a multi-voice measure keeps its ratio through kern', () {
    // Regression: the multi-voice spine path wrote voice-1 tuplet notes with
    // their plain reciprocal (an eighth as `8`, not the triplet `12`), so the
    // sub-spine drifted and the sounding total inflated. A triplet in voice 1
    // over a sustained voice 2 must keep its ratio. (IDs are relabelled by the
    // reader's spine-interleave order, so this checks content, not id-equality.)
    final source = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: '3[c4:e d4 e4] f4:q g4:h ; c3:w',
    );
    final kern = scoreToKern(source);
    expect(kern, contains('12c'), reason: 'triplet eighth uses reciprocal 12');
    expect(kern, isNot(contains('\n8c')), reason: 'not a plain eighth');
    final back = scoreFromKern(kern);
    final mb = back.measures.first;
    // the tuplet survived, and so the sounding total is unchanged
    expect(mb.tuplets, [const TupletSpan(0, 2, actual: 3, normal: 2)]);
    expect(mb.totalDuration, source.measures.first.totalDuration);
    expect(mb.voice2.single, isA<NoteElement>()); // voice 2 preserved
  });

  test('exact round-trip: ties across a barline', () {
    final source = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'c4+e4:h~ c4+e4:h~ | c4+e4:w',
    );
    expect(scoreFromKern(scoreToKern(source)), source);
  });

  test('chord subtokens keep individual ties through all writer paths', () {
    final lead = scoreFromKern('''
**kern
*M2/4
2c [2e
=
2g 2e_
=
2g 2e]
*-
''');
    final e = Pitch.parse('e4');
    void expectTies(Iterable<MusicElement> elements) {
      final chords = elements.cast<NoteElement>().toList();
      expect(chords.map((note) => note.tiedPitches), [
        {e},
        {e},
        <Pitch>{},
      ]);
      expect(chords.every((note) => !note.tieToNext), isTrue);
    }

    expectTies(lead.measures.expand((m) => m.elements));
    final bass = Score.simple(
        timeSignature: const TimeSignature(2, 4),
        notes: 'g3:h~ | g3:h~ | g3:h');
    final split = Score(
      clef: lead.clef,
      timeSignature: lead.timeSignature,
      measures: [
        for (var m = 0; m < lead.measures.length; m++)
          Measure(bass.measures[m].elements, voice2: lead.measures[m].elements),
      ],
    );
    final withLyrics = lead.copyWith(
        lyrics: [Lyric(lead.measures.first.elements.first.id!, 'la')]);
    for (final encoded in [
      scoreToKern(lead),
      scoreToKern(withLyrics),
      scoreToKern(split),
      multiPartToKern(MultiPartScore([lead, bass])),
    ]) {
      expect(encoded, contains('2c [2e'));
      expect(encoded, contains('2g 2e_'));
      expect(encoded, contains('2g 2e]'));
    }
    expect(scoreFromKern(scoreToKern(lead)), lead);
    expectTies(scoreFromKern(scoreToKern(withLyrics))
        .measures
        .expand((m) => m.elements));
    final splitBack = scoreFromKern(scoreToKern(split));
    expectTies(splitBack.measures.expand((m) => m.voice2));
    expect(
        splitBack.measures
            .expand((m) => m.elements)
            .cast<NoteElement>()
            .map((note) => note.tieToNext),
        [true, true, false]);
    final multi =
        multiPartScoreFromKern(multiPartToKern(MultiPartScore([lead, bass])));
    final chordPart = multi.parts.singleWhere((part) =>
        (part.measures.first.elements.first as NoteElement).pitches.length ==
        2);
    expectTies(chordPart.measures.expand((m) => m.elements));
  });

  test('a chord-wide tie only writes endpoints for pitches in both chords', () {
    final source = Score.simple(
      notes: 'c4+e4:h~ d4+e4:h',
      timeSignature: TimeSignature.fourFour,
    );
    final kern = scoreToKern(source);
    expect(kern, contains('\n2c [2e\n2d 2e]\n'));
    final notes =
        scoreFromKern(kern).measures.single.elements.cast<NoteElement>();
    expect(notes.first.tiedPitches, {Pitch.parse('e4')});
    expect(notes.last.hasOutgoingTie, isFalse);
  });

  test('exact round-trip: mid-score clef / key / time changes', () {
    final source = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'c4:q d4 e4 f4 | !clef=bass !key=3 !time=3/4 c3:q d3 e3',
    );
    expect(scoreFromKern(scoreToKern(source)), source);
  });

  test('exact round-trip: common time keeps its symbol', () {
    final source = Score.simple(
      timeSignature: TimeSignature.commonTime,
      notes: 'c4:w',
    );
    final back = scoreFromKern(scoreToKern(source));
    expect(back.timeSignature, TimeSignature.commonTime);
    expect(back, source);
  });

  test('exact round-trip: additive meter', () {
    final source = Score.simple(
      timeSignature: TimeSignature.additive([3, 2], 8),
      notes: 'c4:e d4 e4 f4 g4',
    );
    expect(scoreFromKern(scoreToKern(source)).timeSignature,
        TimeSignature.additive([3, 2], 8));
  });

  test('exact round-trip: pickup detected from a short first bar', () {
    final source = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'g4:q | c5:q d5 e5 f5 | g5:w',
    );
    expect(source.measures.first.pickup, isTrue);
    final back = scoreFromKern(scoreToKern(source));
    expect(back.measures.first.pickup, isTrue);
    expect(back, source);
  });

  test('enharmonic spelling survives (C# stays C#, not Db)', () {
    final source = Score.simple(notes: 'c#4:q db4:q');
    final names = scoreFromKern(scoreToKern(source))
        .measures
        .single
        .elements
        .whereType<NoteElement>()
        .map((n) => n.pitches.single.toString())
        .toList();
    expect(names, ['C#4', 'Db4']);
  });

  test('octave letters: case + repetition', () {
    // C4 = "c", C5 = "cc", C3 = "C", C2 = "CC".
    final kern = scoreToKern(Score.simple(notes: 'c4:q c5 c3 c2'));
    expect(kern, contains('4c\n'));
    expect(kern, contains('4cc\n'));
    expect(kern, contains('4C\n'));
    expect(kern, contains('4CC\n'));
  });

  test('reads a hand-written kern document', () {
    const kern = '''
**kern
*clefG2
*k[f#]
*M3/4
4c
4r
8.f#
4g 4b
=
2cc
4dd
==
*-
''';
    final score = scoreFromKern(kern);
    expect(score.clef, Clef.treble);
    expect(score.keySignature.fifths, 1);
    expect(score.timeSignature, TimeSignature.threeFour);
    expect(score.measures, hasLength(2));
    final first = score.measures.first.elements;
    expect(first, hasLength(4));
    expect((first[0] as NoteElement).pitches.single, const Pitch(Step.c));
    expect(first[1], isA<RestElement>());
    expect((first[2] as NoteElement).pitches.single,
        const Pitch(Step.f, alter: 1));
    expect(first[2].duration, const NoteDuration(DurationBase.eighth, dots: 1));
    expect((first[3] as NoteElement).pitches, hasLength(2)); // chord
  });

  test('rejects a non-kern document', () {
    expect(() => scoreFromKern('<score-partwise/>'), throwsFormatException);
  });

  group('tuplets', () {
    test('reads a triplet reciprocal as a TupletSpan of written notes', () {
      final score = scoreFromKern('**kern\n*clefG2\n6cc\n6dd\n6ee\n*-');
      final measure = score.measures.single;
      expect(measure.tuplets, [const TupletSpan(0, 2, actual: 3, normal: 2)]);
      // Written value is a quarter (recip 4); the ratio scales the sounding time.
      for (final e in measure.elements) {
        expect((e as NoteElement).duration.base, DurationBase.quarter);
      }
    });

    test('eighth-triplet reciprocal 12 also reads as 3:2', () {
      final m = scoreFromKern('**kern\n*clefG2\n12cc\n12dd\n12ee\n*-')
          .measures
          .single;
      expect(m.tuplets, [const TupletSpan(0, 2, actual: 3, normal: 2)]);
      expect(
          (m.elements.first as NoteElement).duration.base, DurationBase.eighth);
    });

    test('round-trips a slur through kern (( and ))', () {
      final source = Score(
        clef: Clef.treble,
        measures: [
          Measure([
            NoteElement(
                pitches: [const Pitch(Step.c, octave: 4)],
                duration: NoteDuration.quarter,
                id: 'a'),
            NoteElement(
                pitches: [const Pitch(Step.d, octave: 4)],
                duration: NoteDuration.quarter,
                id: 'b'),
            NoteElement(
                pitches: [const Pitch(Step.e, octave: 4)],
                duration: NoteDuration.quarter,
                id: 'c'),
          ]),
        ],
        slurs: const [Slur('a', 'c')],
      );
      final kern = scoreToKern(source);
      expect(kern, contains('(4c'));
      expect(kern, contains('4e)'));
      final back = scoreFromKern(kern);
      expect(back.slurs.length, 1);
      final ids = back.measures.single.elements.map((e) => e.id).toList();
      expect(back.slurs.single.startId, ids.first);
      expect(back.slurs.single.endId, ids.last);
    });

    test('round-trips a triplet through kern (recip 6 out and back)', () {
      final source = Score(
        clef: Clef.treble,
        measures: [
          Measure(
            [
              NoteElement(
                  pitches: [const Pitch(Step.c, octave: 5)],
                  duration: NoteDuration.quarter,
                  id: 'a'),
              NoteElement(
                  pitches: [const Pitch(Step.d, octave: 5)],
                  duration: NoteDuration.quarter,
                  id: 'b'),
              NoteElement(
                  pitches: [const Pitch(Step.e, octave: 5)],
                  duration: NoteDuration.quarter,
                  id: 'c'),
            ],
            tuplets: const [TupletSpan(0, 2, actual: 3, normal: 2)],
          ),
        ],
      );
      final kern = scoreToKern(source);
      expect(kern, contains('6cc'));
      final measure = scoreFromKern(kern).measures.single;
      expect(measure.tuplets, source.measures.single.tuplets);
      expect(measure.elements.length, 3);
    });

    test('two voices round-trip through split sub-spines (*^ … *v)', () {
      final source = Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'c5:q d5 e5 f5 ; c4:h g4:h | g5:q a5 b5 c6 ; e4:h d4:h',
      );
      final kern = scoreToKern(source);
      expect(kern, contains('*^')); // spine split for the second voice
      expect(kern, contains('*v\t*v')); // merged back at the end
      final back = scoreFromKern(kern);
      int notes(Score s) => s.measures
          .expand((m) => [...m.elements, ...m.voice2])
          .whereType<NoteElement>()
          .length;
      expect(notes(back), notes(source)); // 12 notes, none dropped
      expect(back.measures.first.voice2.whereType<NoteElement>().length, 2);
      expect(back.measures.last.voice2.whereType<NoteElement>().length, 2);
    });

    test('four voices round-trip through nested split sub-spines', () {
      final source = Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'c5:q d5 e5 f5 ; a4:q b4 c5 d5 '
            '; e4:q f4 g4 a4 ; c4:q d4 e4 f4',
      );
      final back = scoreFromKern(scoreToKern(source));
      final m = back.measures.first;
      int n(List<MusicElement> v) => v.whereType<NoteElement>().length;
      expect(n(m.elements), 4); // voice 1
      expect(n(m.voice2), 4);
      expect(n(m.voice3), 4); // was dropped before
      expect(n(m.voice4), 4); // was dropped before
    });

    test('a single-voice score stays a single spine (no *^)', () {
      final kern = scoreToKern(Score.simple(notes: 'c4:q d4 e4 f4'));
      expect(kern, isNot(contains('*^')));
    });

    test('a left staff splitting (*^) does not shift the right staff (G18)',
        () {
      // Staff 1 (left) splits into two voices mid-piece; staff 2 (right, bass)
      // then sits in column 2, not 1. The reader must follow that shift.
      const doc = '**kern\t**kern\n'
          '*clefG2\t*clefF4\n'
          '4c\t4CC\n'
          '*^\t*\n'
          '4d\t4e\t4DD\n'
          '*v\t*v\t*\n'
          '4f\t4FF\n'
          '*-\t*-\n';
      final system = staffSystemFromKern(doc);
      expect(system.staves, hasLength(2));
      // Rightmost kern spine is on top; the bass staff is the lower one.
      final bass = system.staves.last;
      final bassSteps = bass.measures
          .expand((m) => m.elements)
          .whereType<NoteElement>()
          .map((n) => n.pitches.single.step.name)
          .toList();
      // The bass staff keeps its own C, D, F — not the treble split-voice `e`
      // it would have grabbed from the wrong (unshifted) column before the fix.
      expect(bassSteps, ['c', 'd', 'f']);
    });

    test('grace notes round-trip (q / qq)', () {
      final source = Score(clef: Clef.treble, measures: [
        Measure([
          NoteElement(
              pitches: [const Pitch(Step.c, octave: 5)],
              duration: NoteDuration.quarter,
              graceNotes: [const Pitch(Step.b, octave: 4)],
              id: 'a'),
          NoteElement(
              pitches: [const Pitch(Step.d, octave: 5)],
              duration: NoteDuration.quarter,
              graceNotes: [const Pitch(Step.e, octave: 5)],
              graceStyle: GraceStyle.appoggiatura,
              id: 'b'),
        ]),
      ]);
      final kern = scoreToKern(source);
      expect(kern, contains('q')); // grace marker present
      final notes =
          scoreFromKern(kern).measures.single.elements.cast<NoteElement>();
      expect(notes.first.graceNotes.single, const Pitch(Step.b, octave: 4));
      expect(notes.first.graceStyle, GraceStyle.acciaccatura);
      expect(notes.last.graceNotes.single, const Pitch(Step.e, octave: 5));
      expect(notes.last.graceStyle, GraceStyle.appoggiatura);
    });
  });

  test('multiPartToKern keeps every part, time-merging differing rhythms', () {
    NoteElement note(Step s, int o, DurationBase d) =>
        NoteElement(pitches: [Pitch(s, octave: o)], duration: NoteDuration(d));
    // Flute: q q h | w   —   Cello: w | h h  (deliberately different rhythms so
    // the spines must be time-merged, not just concatenated).
    final flute = Score(
      clef: Clef.treble,
      timeSignature: TimeSignature.fourFour,
      measures: [
        Measure([
          note(Step.g, 5, DurationBase.quarter),
          note(Step.a, 5, DurationBase.quarter),
          note(Step.b, 5, DurationBase.half),
        ]),
        Measure([note(Step.c, 6, DurationBase.whole)]),
      ],
    );
    final cello = Score(
      clef: Clef.bass,
      timeSignature: TimeSignature.fourFour,
      measures: [
        Measure([note(Step.c, 3, DurationBase.whole)]),
        Measure([
          note(Step.g, 2, DurationBase.half),
          note(Step.c, 3, DurationBase.half),
        ]),
      ],
    );
    final sys =
        staffSystemFromKern(multiPartToKern(MultiPartScore([flute, cello])));
    expect(sys.staves, hasLength(2), reason: 'both parts survive');
    final treble = sys.staves.firstWhere((s) => s.clef == Clef.treble);
    final bass = sys.staves.firstWhere((s) => s.clef == Clef.bass);
    List<String> pitches(Score s) => s.measures
        .expand((m) => m.elements.whereType<NoteElement>())
        .map((e) => e.pitches.single.toString())
        .toList();
    // Each part's own rhythm survives the merge (sustains read as one note).
    expect(pitches(treble), ['G5', 'A5', 'B5', 'C6']);
    expect(pitches(bass), ['C3', 'G2', 'C3']);
  });

  test('breve/long/maxima durations (0, 00, 000) parse — early-music kern', () {
    // `0` = breve, `00` = long, `000` = maxima in Humdrum, all exact.
    //
    // These all used to collapse onto `breve` because the model stopped there,
    // which HALVED every long. They appear across the NIFC Polish early-music
    // corpus (anonymous masses), so the error was widespread and silent.
    const kern = '**kern\n*M4/4\n0c\n00d\n000e\n0r\n00.r\n=\n*-\n';
    final score = scoreFromKern(kern);
    final notes =
        score.measures.expand((m) => m.elements).whereType<NoteElement>();
    expect(notes.map((e) => e.pitches.single.step), [Step.c, Step.d, Step.e],
        reason: 'all three long notes kept');
    expect(
      notes.map((e) => e.duration.base),
      [DurationBase.breve, DurationBase.long, DurationBase.maxima],
      reason: '0 = breve, 00 = long, 000 = maxima',
    );
    expect(notes.first.duration.toFraction(), Fraction(2, 1));
    expect(notes.elementAt(1).duration.toFraction(), Fraction(4, 1));
    expect(notes.elementAt(2).duration.toFraction(), Fraction(8, 1));
  });
}
