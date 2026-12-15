import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  test('reads one tempo clock across sustaining spines, grace and tuplets', () {
    final kern = [
      '**kern\t**kern',
      '*MM120\t*',
      '2c\t12e',
      '*\t*MM96.5',
      '.\t16qf',
      '.\t12g',
      '*MM75\t*',
      '.\t12a',
      '.\t4b',
      '=2\t=2',
      '*\t*MM60',
      '4d\t4cc',
      '=\t=',
      '*-\t*-',
    ].join('\n');
    for (final score in [
      scoreFromKern(kern),
      ...staffSystemFromKern(kern).staves,
    ]) {
      expect(score.tempo, const Tempo(120));
      expect(score.measures.first.inlineTempos, [
        InlineTempoChange(Fraction(1, 12), const Tempo(96.5)),
        InlineTempoChange(Fraction(1, 6), const Tempo(75)),
      ]);
      expect(score.measures.last.tempoChange, const Tempo(60));
    }
  });

  test('uses the existing rows for tempo changes on the rhythmic grid', () {
    final source = scoreFromKern('**kern\n8.c\n*MM90\n16d\n=\n*-\n');
    final kern = scoreToKern(source);
    expect(kern, contains('8.c\n*MM90\n16d'));
    expect(kern, isNot(contains('**recip')));
    expect(scoreFromKern(kern).measures.single.inlineTempos,
        [InlineTempoChange(Fraction(3, 16), const Tempo(90))]);
  });

  test('a timing spine preserves unsplit notes and parallel text', () {
    final base =
        Score.simple(notes: 'c4:h d4:h | e4:w', tempo: const Tempo(120));
    final tempos = [
      InlineTempoChange(Fraction(1, 32), const Tempo(60)),
      InlineTempoChange(Fraction(3, 8), const Tempo(75)),
      InlineTempoChange(
          Fraction(1, 2), const Tempo(100, beatUnit: DurationBase.eighth)),
    ];
    final source = base.copyWith(
      annotations: [Annotation(base.measures.first.elements.last.id!, 'Solo')],
      lyrics: [Lyric(base.measures.first.elements.last.id!, 'word')],
      measures: [
        base.measures.first.copyWith(
          tempoChange: const Tempo(100),
          inlineTempos: tempos,
        ),
        base.measures.last.copyWith(tempoChange: const Tempo(80)),
      ],
    );
    final kern = scoreToKern(source);
    expect(kern, contains('**recip\t**kern\t**text'));
    expect(kern, contains('*\t*MM60\t*\n32%11\t.\t.'));
    final score = scoreFromKern(kern);
    expect(score.tempo, const Tempo(120));
    expect(score.measures.first.tempoChange, const Tempo(100));
    expect(score.measures.first.inlineTempos, [
      ...tempos.take(2),
      InlineTempoChange(Fraction(1, 2), const Tempo(50)),
    ]);
    expect(score.measures.last.tempoChange, const Tempo(80));
    expect(score.measures.first.elements.map((e) => e.duration),
        base.measures.first.elements.map((e) => e.duration));
    expect(score.annotations.single.text, 'Solo');
    expect(score.lyrics.single.text, 'word');
  });

  test('a tempo can follow the last note of a shorter voice', () {
    final long = Score.simple(notes: 'c4:h d4:h');
    final short = Score.simple(notes: 'e4:q');
    final changes = [InlineTempoChange(Fraction(3, 8), const Tempo(90))];
    final source = long.copyWith(measures: [
      long.measures.single.copyWith(
        voice2: short.measures.single.elements,
        inlineTempos: changes,
      )
    ]);
    final kern = scoreToKern(source);
    expect(kern, contains('8\t.\t.'));
    expect(scoreFromKern(kern).measures.single.inlineTempos, changes);
  });

  test('split and multipart writers keep a tempo inside a held note', () {
    final top = Score.simple(notes: 'c4:h d4:h');
    final lower = Score.simple(notes: 'c3:q d3:q e3:h');
    final changes = [InlineTempoChange(Fraction(1, 8), const Tempo(90))];
    final lowerMeasure = lower.measures.single.copyWith(inlineTempos: changes);
    final split = lower.copyWith(measures: [
      lowerMeasure.copyWith(voice2: top.measures.single.elements),
    ]);
    final kern = scoreToKern(split);
    final measure = scoreFromKern(kern).measures.single;
    expect(measure.inlineTempos, changes);
    expect(measure.voice2, hasLength(2));

    final system = staffSystemFromKern(multiPartToKern(MultiPartScore([
      top,
      lower.copyWith(measures: [lowerMeasure])
    ])));
    expect(system.staves, hasLength(2));
    for (final score in system.staves) {
      expect(score.measures.single.inlineTempos, changes);
    }
  });
}
