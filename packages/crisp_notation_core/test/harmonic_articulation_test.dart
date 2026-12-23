// A string harmonic (Articulation.harmonic): a small circle above the note,
// SMuFL stringsHarmonic, through every codec that has a sign for it.

import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  final base = Score.simple(notes: 'e5:q d5:q c5:q b4:q');
  final first = base.measures.first.elements.first as NoteElement;
  final score = base.copyWith(measures: [
    base.measures.first.copyWith(elements: [
      first.copyWith(articulations: {Articulation.harmonic}),
      ...base.measures.first.elements.skip(1),
    ]),
  ]);
  Set<Articulation> marks(Score s) =>
      (s.measures.first.elements.first as NoteElement).articulations;

  for (final (name, write, read, spelled) in [
    (
      'MusicXML',
      scoreToMusicXml,
      (String x) => scoreFromMusicXml(x),
      '<harmonic><natural/></harmonic>'
    ),
    ('MEI', scoreToMei, (String x) => scoreFromMei(x), 'artic="harm"'),
    (
      'MuseScore',
      scoreToMscx,
      (String x) => scoreFromMscx(x),
      'stringsHarmonic'
    ),
    (
      'LilyPond',
      scoreToLilyPond,
      (String x) => scoreFromLilyPond(x),
      r'\flageolet'
    ),
    ('kern', scoreToKern, (String x) => scoreFromKern(x), '4eeo'),
  ]) {
    test('$name carries it', () {
      final text = write(score);
      expect(text, contains(spelled));
      expect(marks(read(text)), {Articulation.harmonic});
    });
  }

  test('it is drawn above the staff as stringsHarmonic', () {
    final settings = LayoutSettings(
        metadata: SmuflMetadata.fromJson(jsonDecode(
            File('../crisp_notation/assets/smufl/bravura_metadata.json')
                .readAsStringSync()) as Map<String, Object?>));
    final layout = const LayoutEngine().layout(score, settings);
    final circle = layout.primitives
        .whereType<GlyphPrimitive>()
        .singleWhere((g) => g.smuflName == 'stringsHarmonic');
    // Above the staff (y < 0), whichever way the stem goes.
    expect(circle.position.y, lessThan(0));
  });

  test('ABC, which has no sign for it, leaves it out', () {
    expect(marks(scoreFromAbc(scoreToAbc(score))), isEmpty);
  });
}
