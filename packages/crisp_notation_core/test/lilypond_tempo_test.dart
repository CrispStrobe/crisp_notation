import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// `\tempo` was WRITE-ONLY: the writer had always emitted it and the reader
/// had no case for it at all, so every LilyPond file in the corpus lost its
/// tempo on import.
///
/// A round trip of our own output cannot see a write-only field unless
/// something compares it, and nothing did — the cross-format signature checks
/// notes, and under `--rich` the mark channels, but never `Score.tempo`.
void main() {
  Score read(String body) =>
      scoreFromLilyPond('\\score { \\new Staff { $body } \\layout {} }');

  group('reads a tempo mark', () {
    test('bare', () {
      final s = read(r'\tempo 4 = 96 c4 d4 e4 f4');
      expect(s.tempo?.bpm, 96);
      expect(s.tempo?.beatUnit, DurationBase.quarter);
      expect(s.tempo?.dots, 0);
    });

    test('with a text label, where the mark is a SIBLING not an argument', () {
      // The parser's sibling split: the label takes the argument slot, so the
      // `4 = 96` assignment lands as the next node instead.
      final s = read(r'\tempo "Allegro" 4 = 96 c4 d4 e4 f4');
      expect(s.tempo?.bpm, 96);
      expect(s.tempo?.beatUnit, DurationBase.quarter);
    });

    test('a dotted beat unit keeps its dot', () {
      // A dotted quarter at 60 is not a quarter at 60 — dropping the dot makes
      // the piece half again too slow.
      final s = read(r'\tempo 4. = 60 c4 d4 e4 f4');
      expect(s.tempo?.beatUnit, DurationBase.quarter);
      expect(s.tempo?.dots, 1);
      expect(s.tempo?.quarterBpm, 90);
    });

    test('a half-note beat unit', () {
      final s = read(r'\tempo 2 = 40 c4 d4 e4 f4');
      expect(s.tempo?.beatUnit, DurationBase.half);
      expect(s.tempo?.quarterBpm, 80);
    });

    test('a label alone sets no metronome mark', () {
      // `\tempo "Andante"` states no bpm, and inventing one would be worse
      // than leaving it unset.
      expect(read(r'\tempo "Andante" c4 d4 e4 f4').tempo, isNull);
    });

    test('a later mark is a measure tempo change, not the initial tempo', () {
      final s = read(r'\time 4/4 c4 d4 e4 f4 | \tempo 2 = 40 g4 a4 b4 c4');
      expect(s.tempo, isNull);
      expect(s.measures[1].tempoChange?.bpm, 40);
      expect(s.measures[0].tempoChange, isNull);
    });

    test('a tempo after a full bar applies to the next bar without a barcheck',
        () {
      final score = read(r'c1 \tempo 4 = 90 d1');
      expect(score.tempo, isNull);
      expect(score.measures.first.inlineTempos, isEmpty);
      expect(score.measures.last.tempoChange, const Tempo(90));
    });

    test('tempo offsets count the tuplet rhythm from the start of a pickup',
        () {
      final score = read(r'''
\time 4/4 \partial 4 \tempo 4 = 120
\tuplet 3/2 { c8 \tempo 4 = 60 d e } | f1
''');
      expect(score.tempo, const Tempo(120));
      expect(score.measures.first.inlineTempos,
          [InlineTempoChange(Fraction(1, 12), const Tempo(60))]);
      final schedule = playbackSchedule(score);
      expect(schedule.tempoMap.secondsAt(schedule.timeline.last.start),
          closeTo(5 / 6, 1e-9));
    });

    test('keeps tempo changes from a parallel voice at their shared onset', () {
      final score = read(r'<< { c1 } \\ { s4 \tempo 4 = 60 d2. } >> | e1');
      expect(score.measures.first.inlineTempos,
          [InlineTempoChange(Fraction(1, 4), const Tempo(60))]);
      expect(score.measures.last.inlineTempos, isEmpty);
    });

    test('notes are unaffected', () {
      expect(read(r'\tempo 4 = 96 c4 d4 e4 f4').measures.single.elements,
          hasLength(4));
    });
  });

  test('a tempo survives a round trip', () {
    final s = Score(
      clef: Clef.treble,
      tempo: const Tempo(96, beatUnit: DurationBase.quarter, dots: 1),
      measures: [
        Measure(<MusicElement>[
          NoteElement(
              id: 'e0',
              pitches: const [Pitch(Step.c, octave: 4)],
              duration: const NoteDuration(DurationBase.quarter)),
        ]),
      ],
    );
    final back = scoreFromLilyPond(scoreToLilyPond(s));
    expect(back.tempo?.quarterBpm, s.tempo!.quarterBpm);
  });

  test('LilyPond exports off-note tempos without splitting a held note', () {
    final base = Score.simple(notes: 'c4:h d4:h', tempo: const Tempo(120));
    final written = [
      InlineTempoChange(Fraction(1, 32), const Tempo(60, printed: false)),
      InlineTempoChange(Fraction(3, 8),
          const Tempo(80, beatUnit: DurationBase.eighth, dots: 1)),
    ];
    final source = base.copyWith(measures: [
      base.measures.single.copyWith(inlineTempos: written),
    ]);
    final back = scoreFromLilyPond(scoreToLilyPond(source));
    expect(back.measures.single.inlineTempos, written);
    expect(back.measures.single.elements.map((e) => e.duration),
        [NoteDuration.half, NoteDuration.half]);
    final original = playbackSchedule(source);
    final result = playbackSchedule(back);
    expect(
        result.tempoMap.secondsAt(result.timeline.last.start),
        closeTo(
            original.tempoMap.secondsAt(original.timeline.last.start), 1e-9));
  });

  test('LilyPond keeps an inline tempo in an otherwise empty bar', () {
    final change = InlineTempoChange(Fraction(1, 2), const Tempo(60));
    final source = Score(
      clef: Clef.treble,
      timeSignature: TimeSignature.fourFour,
      tempo: const Tempo(120),
      measures: [
        Measure(const [], inlineTempos: [change]),
        Score.simple(notes: 'c4:w').measures.single,
      ],
    );
    final back = scoreFromLilyPond(scoreToLilyPond(source));
    expect(back.measures.first.inlineTempos, [change]);
    final schedule = playbackSchedule(back);
    final note = schedule.timeline.singleWhere((event) => !event.isRest);
    expect(schedule.tempoMap.secondsAt(note.start), 3);
  });
}
