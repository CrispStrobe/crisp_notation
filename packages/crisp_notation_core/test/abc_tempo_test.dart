import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// A `Q:` used to be VISIBLE and INAUDIBLE.
///
/// The reader rendered it as a text annotation — which is what the layout
/// draws, since nothing in it draws [Tempo] — but never set `Score.tempo`, and
/// the writer emitted no `Q:` at all. So an imported ABC tune printed its
/// metronome mark and then played at the default tempo, and an export dropped
/// the mark entirely.
void main() {
  Score read(String q) =>
      scoreFromAbc('X:1\n${q.isEmpty ? '' : '$q\n'}L:1/4\nK:C\nC D E F|\n');

  group('Q: reaches the model', () {
    test('a plain metronome mark', () {
      expect(read('Q:1/4=120').tempo, const Tempo(120));
    });

    test('a bare number is a quarter, which is what ABC says it is', () {
      expect(read('Q:120').tempo, const Tempo(120));
    });

    test('a labelled mark keeps the mark', () {
      expect(read('Q:"Allegro" 1/4=120').tempo, const Tempo(120));
    });

    test('3/8 is a DOTTED QUARTER, not three eighths', () {
      // Three eighths is not a beat unit the model can name, and rounding it
      // to an eighth would make the piece three times too fast.
      final t = read('Q:3/8=60').tempo!;
      expect(t.beatUnit, DurationBase.quarter);
      expect(t.dots, 1);
      expect(t.quarterBpm, 90);
    });

    test('no Q: sets no tempo', () {
      expect(read('').tempo, isNull);
    });
  });

  group('the printed mark is unchanged', () {
    test('the display annotation still says what it always said', () {
      expect(read('Q:1/4=120').annotations.map((a) => a.text), ['♩ = 120']);
      expect(read('Q:"Allegro" 1/4=120').annotations.map((a) => a.text),
          ['Allegro ♩ = 120']);
    });
  });

  group('the writer emits Q: without printing the mark twice', () {
    String qLine(String q) => scoreToAbc(read(q))
        .split('\n')
        .firstWhere((l) => l.startsWith('Q:'), orElse: () => '');

    test('a tempo becomes a Q: field', () {
      expect(qLine('Q:1/4=120'), 'Q:1/4=120');
      expect(qLine('Q:3/8=60'), 'Q:3/8=60');
    });

    test('a bare number is normalised to the explicit form', () {
      expect(qLine('Q:120'), 'Q:1/4=120');
    });

    test('the label survives the round trip through Q:', () {
      // `Tempo` cannot hold the label, so it rides in the Q: field itself
      // rather than being left behind in the annotation.
      expect(qLine('Q:"Allegro" 1/4=120'), 'Q:"Allegro" 1/4=120');
    });

    test('the derived annotation is NOT also written into the body', () {
      // It is regenerated on the next read; writing it too would print the
      // metronome mark twice, once from Q: and once as body text.
      final abc = scoreToAbc(read('Q:1/4=120'));
      expect(abc, isNot(contains('"♩ = 120"')));
      expect(abc, isNot(contains(r'"^♩ = 120"')));
    });

    test('an ordinary annotation on the first note is NOT suppressed', () {
      final s = scoreFromAbc('X:1\nQ:1/4=120\nL:1/4\nK:C\n"^rit."C D E F|\n');
      final abc = scoreToAbc(s);
      expect(abc, contains('Q:1/4=120'));
      expect(abc, contains('rit.'));
    });

    test('a score with no tempo writes no Q:', () {
      expect(qLine(''), '');
    });
  });

  _multipleAnnotationsTest();

  test('inline and body-line Q fields follow the musical cursor', () {
    final score = scoreFromAbc('''
X:1
M:4/4
L:1/4
Q:120
K:C
C>[Q:"Slower [solo]" 1/4=90]D
Q:1/4=60
E F|
''');
    expect(score.tempo, const Tempo(120));
    expect(score.annotations.map((annotation) => annotation.text),
        contains('Slower [solo]'));
    expect(score.measures.single.inlineTempos, [
      InlineTempoChange(Fraction(3, 8), const Tempo(90)),
      InlineTempoChange(Fraction(1, 2), const Tempo(60)),
    ]);
  });

  test('a body Q before the first named voice creates no extra staff', () {
    final layout = staffSystemFromAbc('''
X:1
M:4/4
L:1/4
K:C
Q:1/4=90
V:melody
C D E F|
''');
    expect(layout.staves.single.measures.single.tempoChange, const Tempo(90));
  });

  test('ABC keeps tempo events during a held note by tying its fragments', () {
    final base = Score.simple(
      notes: 'c4:h d4:h',
      tempo: const Tempo(120),
      timeSignature: TimeSignature.fourFour,
    );
    final tempos = [
      InlineTempoChange(Fraction(1, 32), const Tempo(60)),
      InlineTempoChange(Fraction(3, 8), const Tempo(75)),
    ];
    final source = base.copyWith(measures: [
      base.measures.single.copyWith(inlineTempos: tempos),
    ]);
    final back = scoreFromAbc(scoreToAbc(source));
    final measure = back.measures.single;
    expect(measure.inlineTempos, tempos);
    final notes = measure.elements.whereType<NoteElement>();
    expect(notes.map((note) => note.tieToNext), [true, true, false, false]);
    final schedule = playbackSchedule(back);
    expect(schedule.tempoMap.secondsAt(schedule.timeline.last.start),
        closeTo(1.8375, 1e-9));
    final midi = scoreFromMidi(scoreToMidi(back));
    expect(midi.measures.single.elements.first.duration, NoteDuration.half);
  });

  test('tempo-split chord fragments only use individual ties at the end', () {
    final base = scoreFromAbc('X:1\nM:4/4\nL:1/4\nK:C\n[CE-]2 [CE]2 |]\n');
    final tempo = InlineTempoChange(Fraction(1, 4), const Tempo(75));
    final score = base.copyWith(measures: [
      base.measures.single.copyWith(inlineTempos: [tempo]),
    ]);
    final abc = scoreToAbc(score, unitLength: Fraction(1, 4));
    expect(abc, contains('[CE]-[Q:1/4=75][CE-]'));
    final back = scoreFromAbc(abc);
    expect(back.measures.single.inlineTempos, [tempo]);
    final notes = back.measures.single.elements.cast<NoteElement>();
    expect(notes.map((n) => n.tieToNext), [true, false, false]);
    expect(notes[1].tiedPitches, {Pitch.parse('e4')});
  });

  test('a tempo inside a tuplet preserves ratios and lyric alignment', () {
    final base = scoreFromAbc('''
X:1
M:4/4
L:1/8
Q:120
K:C
(3CDE F6|
w:one two three four
''');
    final change = InlineTempoChange(Fraction(1, 24), const Tempo(60));
    final source = base.copyWith(measures: [
      base.measures.single.copyWith(inlineTempos: [change]),
    ]);
    final abc = scoreToAbc(source);
    expect(abc, contains('(3:2:4'));
    expect(abc, contains('w:one * two three four'));
    final back = scoreFromAbc(abc);
    expect(back.measures.single.inlineTempos, [change]);
    final events = playbackTimeline(back);
    expect(events.map((event) => event.start), [
      Fraction.zero,
      Fraction(1, 24),
      Fraction(1, 12),
      Fraction(1, 6),
      Fraction(1, 4)
    ]);
    expect(back.lyrics.map((lyric) => lyric.elementId), [
      events[0].elementId,
      events[2].elementId,
      events[3].elementId,
      events[4].elementId
    ]);
  });

  test('a tempo inside a compressed rest keeps the following note on time', () {
    final source = Score(
      clef: Clef.treble,
      timeSignature: TimeSignature.fourFour,
      tempo: const Tempo(120),
      measures: [
        Measure(const [],
            multiRest: 3,
            inlineTempos: [
              InlineTempoChange(Fraction(5, 4), const Tempo(60)),
            ]),
        Score.simple(notes: 'c4:w').measures.single,
      ],
    );
    final schedule = playbackSchedule(scoreFromAbc(scoreToAbc(source)));
    final note = schedule.timeline.singleWhere((event) => !event.isRest);
    expect(note.start, Fraction(3, 1));
    expect(schedule.tempoMap.secondsAt(note.start), 9.5);
  });

  test('multipart ABC exports changes on its first voice and inherits them',
      () {
    final source = multiPartScoreFromAbc('''
X:1
M:4/4
L:1/4
Q:120
V:melody
V:bass clef=bass
K:C
V:melody
C4|
V:bass
C, [Q:1/4=60] D,3|
''');
    final changes = [InlineTempoChange(Fraction(1, 4), const Tempo(60))];
    expect(source.parts.first.measures.single.inlineTempos, changes);
    final abc = multiPartScoreToAbc(source);
    expect(RegExp(r'\[Q:1/4=60\]').allMatches(abc), hasLength(1));
    expect(abc.indexOf('[Q:1/4=60]'), lessThan(abc.indexOf('\nV:2\n')));
    final back = multiPartScoreFromAbc(abc);
    for (final part in back.parts) {
      expect(part.measures.single.inlineTempos, changes);
    }
  });

  test('tempo and annotations are both stable over a round trip', () {
    for (final q in [
      'Q:1/4=120',
      'Q:"Allegro" 1/4=120',
      'Q:3/8=60',
      'Q:120',
      '',
    ]) {
      final once = read(q);
      final twice = scoreFromAbc(scoreToAbc(once));
      expect(twice.tempo, once.tempo, reason: q);
      expect(twice.annotations.map((a) => a.text),
          once.annotations.map((a) => a.text),
          reason: q);
    }
  });
}

void _multipleAnnotationsTest() {
  test('a note carrying SEVERAL annotations keeps them all', () {
    // The writer's map was keyed id -> String, so a second annotation on the
    // same note overwrote the first. A note with both a tempo mark and a
    // direction on it is the ordinary case that makes it visible.
    final s = Score(
      clef: Clef.treble,
      measures: [
        Measure(<MusicElement>[
          NoteElement(
              id: 'e0',
              pitches: const [Pitch(Step.c, octave: 4)],
              duration: const NoteDuration(DurationBase.quarter)),
        ]),
      ],
      annotations: const [
        Annotation('e0', 'rit.'),
        Annotation('e0', 'dolce'),
      ],
    );
    final back = scoreFromAbc(scoreToAbc(s));
    expect(back.annotations.map((a) => a.text), ['rit.', 'dolce']);
  });
}
