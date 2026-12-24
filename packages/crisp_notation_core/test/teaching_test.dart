import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  Score drill(String notes) =>
      Score.simple(timeSignature: TimeSignature.fourFour, notes: notes);
  test('closed first position and technical strings survive MusicXML', () {
    final input = drill('d3:q f3 g3 a3');
    final out =
        teachingEdition(input, BowedInstrument.cello, romanStrings: true)!;
    expect(out.stops.map((s) => s.finger), [0, 2, 4, 0]);
    expect(out.score.annotations.map((a) => a.text), ['II', 'I']);
    final round = scoreFromMusicXml(scoreToMusicXml(out.score));
    expect(round.tabVoicings.map((v) => v.strings.single), [1, 1, 1, 0]);
    expect(
        round.measures.single.elements
            .whereType<NoteElement>()
            .map((n) => n.fingerings.single),
        [0, 2, 4, 0]);
    expect(input.annotations, isEmpty);
  });
  test('tied notes keep their string and only one bow and finger', () {
    final out = teachingEdition(
        drill('a3:h~ a3:h').copyWith(lyrics: const [Lyric('e0', 'hold')]),
        BowedInstrument.cello,
        bowings: true)!;
    expect(out.stops.first, out.stops.last);
    expect(out.score.lyrics.single.extender, isTrue);
    final notes = out.score.measures.single.elements.cast<NoteElement>();
    expect(notes.first.articulations, contains(Articulation.downBow));
    expect(notes.last.fingerings, isEmpty);
    expect(notes.last.articulations, isEmpty);
  });
  test('range bounds, second position and register search', () {
    final high = drill('e4:w');
    expect(teachingEdition(high, BowedInstrument.cello), isNull);
    expect(
        teachingEdition(high, BowedInstrument.cello, maxPosition: 2)!
            .stops
            .single
            .position,
        2);
    for (final instrument in BowedInstrument.values) {
      final result =
          teachingEdition(drill('c6:w'), instrument, transpose: true)!;
      expect(result.stops.single.finger, 0);
      expect(result.shift, lessThan(0));
      expect(result.score.clef, instrument.clef);
      expect(result.score.transposition?.octaves,
          instrument == BowedInstrument.bass ? 1 : null);
    }
    expect(
        teachingEdition(drill('c2:h c6:h'), BowedInstrument.cello,
            transpose: true),
        isNull);
    expect(() => teachingEdition(drill('c3+e3:w'), BowedInstrument.cello),
        throwsFormatException);
  });

  test('a slur takes one bow and an explicit up bow sets the next direction',
      () {
    final input =
        drill('d3:q e3 f3 g3').copyWith(slurs: [const Slur('e0', 'e2')]);
    final notes = teachingEdition(input, BowedInstrument.cello, bowings: true)!
        .score
        .measures
        .single
        .elements
        .cast<NoteElement>();
    expect(notes[0].articulations, contains(Articulation.downBow));
    expect(notes[1].articulations, isEmpty);
    expect(notes[2].articulations, isEmpty);
    expect(notes[3].articulations, contains(Articulation.upBow));
    final override = input.copyWith(measures: [
      input.measures.first.copyWith(elements: [
        notes.first.copyWith(articulations: {Articulation.upBow}),
        ...notes.skip(1).map((n) => n.copyWith(articulations: {}))
      ])
    ]);
    expect(
        (teachingEdition(override, BowedInstrument.cello, bowings: true)!
                .score
                .measures
                .first
                .elements
                .last as NoteElement)
            .articulations,
        contains(Articulation.downBow));
  });
  test('word boundaries span bars independently for each verse', () {
    final input = drill('d3:w | e3:h f3').copyWith(lyrics: const [
      Lyric('e0', 'a', hyphenToNext: true),
      Lyric('e0', 'one', verse: 2),
      Lyric('e1', 'b', hyphenToNext: true),
      Lyric('e1', 'two', verse: 2),
      Lyric('e2', 'c')
    ]);
    final xml = scoreToMusicXml(input);
    expect(RegExp(r'<syllabic>([a-z]+)').allMatches(xml).map((m) => m[1]),
        ['begin', 'single', 'middle', 'single', 'end']);
  });
  test('voice selection retains only its lyrics and rejects missing bars', () {
    final input = drill('d3:w ; a3:w')
        .copyWith(lyrics: const [Lyric('e0', 'one'), Lyric('e1', 'two')]);
    final picked = teachingVoice(input, 2);
    expect(picked.lyrics.single.text, 'two');
    expect(picked.measures.single.voice2, isEmpty);
    expect(() => teachingVoice(input, 3), throwsFormatException);
    expect(
        () => teachingEdition(picked, BowedInstrument.cello,
            transpose: true, semitones: 1),
        throwsFormatException);
  });
}
