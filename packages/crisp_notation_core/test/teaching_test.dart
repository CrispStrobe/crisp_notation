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
    final out = teachingEdition(drill('a3:h~ a3:h'), BowedInstrument.cello,
        bowings: true)!;
    expect(out.stops.first, out.stops.last);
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
}
