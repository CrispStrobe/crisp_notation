// Flutter-tonguing (NoteElement.flutterTongue): tremolo strokes marked
// "flz.", through every codec that has a way to say it.

import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  final base = Score.simple(notes: 'c5:h d5:h');
  final first = base.measures.first.elements.first as NoteElement;
  Score withNote(NoteElement n) => base.copyWith(measures: [
        base.measures.first.copyWith(elements: [
          n,
          ...base.measures.first.elements.skip(1),
        ]),
      ]);
  final flutter = withNote(first.copyWith(flutterTongue: true));
  NoteElement firstOf(Score s) =>
      s.measures.first.elements.first as NoteElement;

  test('a value of the note', () {
    expect(first.copyWith(flutterTongue: true), isNot(first));
    expect(first.copyWith(flutterTongue: true).toString(), contains('flz.'));
  });

  for (final (name, write, read, spelled, strokes) in [
    (
      'MusicXML',
      scoreToMusicXml,
      (String x) => scoreFromMusicXml(x),
      '<other-technical>flz.</other-technical>',
      3
    ),
    ('MEI', scoreToMei, (String x) => scoreFromMei(x), 'stem.mod="z"', null),
    (
      'MuseScore',
      scoreToMscx,
      (String x) => scoreFromMscx(x),
      '<subtype>buzzroll</subtype>',
      null
    ),
    (
      'LilyPond',
      scoreToLilyPond,
      (String x) => scoreFromLilyPond(x),
      ':32^"flz."',
      3
    ),
  ]) {
    test('$name carries it', () {
      final text = write(flutter);
      expect(text, contains(spelled));
      final back = firstOf(read(text));
      expect(back.flutterTongue, isTrue);
      // MEI's `z` and MuseScore's buzz roll carry no stroke count.
      expect(back.tremolo, strokes);
      expect(read(text).annotations, isEmpty);
    });
  }

  test('a plain tremolo stays plain', () {
    final tremolo = withNote(first.copyWith(tremolo: 2));
    for (final read in [
      scoreFromMusicXml(scoreToMusicXml(tremolo)),
      scoreFromMei(scoreToMei(tremolo)),
      scoreFromMscx(scoreToMscx(tremolo)),
      scoreFromLilyPond(scoreToLilyPond(tremolo)),
    ]) {
      expect(firstOf(read).flutterTongue, isFalse);
      expect(firstOf(read).tremolo, 2);
    }
  });

  test('it is drawn as three strokes and "flz." above', () {
    final settings = LayoutSettings(
        metadata: SmuflMetadata.fromJson(jsonDecode(
            File('../crisp_notation/assets/smufl/bravura_metadata.json')
                .readAsStringSync()) as Map<String, Object?>));
    final layout = const LayoutEngine().layout(flutter, settings);
    expect(
        layout.primitives
            .whereType<GlyphPrimitive>()
            .where((g) => g.smuflName == SmuflGlyph.tremoloStrokes(3)),
        hasLength(1));
    final text = layout.primitives
        .whereType<TextPrimitive>()
        .singleWhere((t) => t.text == 'flz.');
    expect(text.italic, isTrue);
    expect(text.position.y, lessThan(0));
  });
}
