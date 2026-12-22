import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:crisp_notation_core/src/musicxml/xml_reader.dart';
import 'package:test/test.dart';

/// MEI `<beam>`: the writer states the beam groups a score has (stated
/// groups, feathered beams, forced slants) and the reader keeps them. The
/// reader used to unwrap every `<beam>` and let the meter regroup the notes,
/// so a vocal line's flagged eighths came back beamed and a feathered beam
/// came back plain.
void main() {
  late final LayoutSettings settings;

  setUpAll(() {
    final source = File('../crisp_notation/assets/smufl/bravura_metadata.json')
        .readAsStringSync();
    settings = LayoutSettings(
        metadata:
            SmuflMetadata.fromJson(jsonDecode(source) as Map<String, Object?>));
  });

  NoteElement eighth(String id) => NoteElement(
        pitches: const [Pitch(Step.c, octave: 5)],
        duration: NoteDuration.eighth,
        id: id,
      );

  /// One 4/4 bar of eight eighths, `a0` … `a7`.
  Score bar({
    List<BeamSpan> spans = const [],
    bool explicit = false,
    List<FeatheredBeam> fans = const [],
    List<BeamSlant> slants = const [],
    List<TupletSpan> tuplets = const [],
  }) =>
      Score(
        clef: Clef.treble,
        timeSignature: TimeSignature.fourFour,
        measures: [
          Measure([for (var i = 0; i < 8; i++) eighth('a$i')],
              tuplets: tuplets),
        ],
        beamSpans: spans,
        beamsExplicit: explicit,
        featheredBeams: fans,
        beamSlants: slants,
      );

  /// The layer of the first staff of the first measure, parsed — which also
  /// proves the document is well-formed.
  XmlNode firstLayer(String mei) =>
      parseXml(mei).descendants.firstWhere((n) => n.name == 'layer');

  /// The xml:ids of the notes under [node], in document order.
  List<String> noteIds(XmlNode node) => [
        for (final n in node.descendants)
          if (n.name == 'note' && n.attributes['xml:id'] != null)
            n.attributes['xml:id']!,
      ];

  List<XmlNode> beamsIn(XmlNode node) =>
      node.descendants.where((n) => n.name == 'beam').toList();

  /// (bar, voice, index) of every element id, to compare groups across a
  /// round trip that renumbers the ids.
  Map<String, (int, int, int)> positions(Score s) => {
        for (final (b, m) in s.measures.indexed)
          for (var v = 0; v < 4; v++)
            for (final (i, e) in m.voiceAt(v).indexed)
              if (e.id != null) e.id!: (b, v, i),
      };

  String doc(String measures, {String meter = '4'}) =>
      '''<?xml version="1.0" encoding="UTF-8"?>
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
<music><body><mdiv><score>
<scoreDef keysig="0" meter.count="$meter" meter.unit="4">
<staffGrp><staffDef n="1" lines="5" clef.shape="G" clef.line="2"/></staffGrp>
</scoreDef>
<section>$measures</section>
</score></mdiv></body></music></mei>''';

  String n(String id, [String dur = '8']) =>
      '<note xml:id="$id" pname="c" oct="5" dur="$dur"/>';

  String measure(int number, String layer, {String controls = ''}) =>
      '<measure n="$number"><staff n="1"><layer n="1">$layer</layer></staff>'
      '$controls</measure>';

  ScoreLayout layoutOf(Score s) => const LayoutEngine().layout(s, settings);

  int flags(Score s) => layoutOf(s)
      .primitives
      .whereType<GlyphPrimitive>()
      .where((g) => g.smuflName.startsWith('flag'))
      .length;

  int beams(Score s) =>
      layoutOf(s).primitives.whereType<BeamPrimitive>().length;

  group('writer', () {
    test('each stated group is one <beam> around exactly its notes', () {
      final mei = scoreToMei(bar(explicit: true, spans: const [
        BeamSpan('a0', 'a2'),
        BeamSpan('a3', 'a5'),
      ]));
      final groups = beamsIn(firstLayer(mei));
      expect(groups.map(noteIds), [
        ['a0', 'a1', 'a2'],
        ['a3', 'a4', 'a5'],
      ]);
      // a6 and a7 stay outside any beam: the score flags them.
      expect(noteIds(firstLayer(mei)), hasLength(8));
    });

    test('a score that leaves beaming to the meter writes no <beam>', () {
      // Its spans (if any) are not applied, so writing them would claim a
      // grouping the score does not draw.
      final mei = scoreToMei(bar(spans: const [BeamSpan('a0', 'a2')]));
      expect(beamsIn(firstLayer(mei)), isEmpty);
    });

    test('a feathered beam is <beam form>, even with meter beaming', () {
      final mei = scoreToMei(bar(fans: const [
        FeatheredBeam('a0', 'a3'),
        FeatheredBeam('a4', 'a7', beginBeams: 4, endBeams: 1),
      ]));
      final groups = beamsIn(firstLayer(mei));
      expect([for (final g in groups) g.attributes['form']], ['acc', 'rit']);
      expect(groups.map(noteIds).first, ['a0', 'a1', 'a2', 'a3']);
    });

    test('a slant is <beam slope>: the rise in staff spaces, upward', () {
      final mei = scoreToMei(bar(slants: const [
        BeamSlant('a0', 'a3', slant: 1.5), // falls 1.5 spaces
        BeamSlant('a4', 'a7'), // horizontal
      ]));
      final groups = beamsIn(firstLayer(mei));
      expect([for (final g in groups) g.attributes['slope']], ['-1.5', '0']);
    });

    test('a stated group over a fan\'s notes merges into one <beam>', () {
      final mei = scoreToMei(bar(
        explicit: true,
        spans: const [BeamSpan('a0', 'a3')],
        fans: const [FeatheredBeam('a0', 'a3')],
      ));
      final groups = beamsIn(firstLayer(mei));
      expect(groups, hasLength(1));
      expect(groups.single.attributes['form'], 'acc');
    });

    test('a beam inside a tuplet nests inside it', () {
      final mei = scoreToMei(bar(
        explicit: true,
        spans: const [BeamSpan('a0', 'a1')],
        tuplets: const [TupletSpan(0, 2, actual: 3, normal: 2)],
      ));
      final tuplet = firstLayer(mei).children.first;
      expect(tuplet.name, 'tuplet');
      expect(tuplet.children.first.name, 'beam');
      expect(noteIds(tuplet.children.first), ['a0', 'a1']);
      expect(noteIds(tuplet), ['a0', 'a1', 'a2']);
    });

    test('a tuplet inside a beam nests inside it', () {
      final mei = scoreToMei(bar(
        explicit: true,
        spans: const [BeamSpan('a0', 'a4')],
        tuplets: const [TupletSpan(1, 3, actual: 3, normal: 2)],
      ));
      final beam = firstLayer(mei).children.first;
      expect(beam.name, 'beam');
      expect(
          [for (final c in beam.children) c.name], ['note', 'tuplet', 'note']);
      expect(noteIds(beam), ['a0', 'a1', 'a2', 'a3', 'a4']);
    });

    test('a beam over exactly a tuplet\'s notes sits inside the <tuplet>', () {
      final mei = scoreToMei(bar(
        explicit: true,
        spans: const [BeamSpan('a0', 'a2')],
        tuplets: const [TupletSpan(0, 2, actual: 3, normal: 2)],
      ));
      final tuplet = firstLayer(mei).children.first;
      expect(tuplet.name, 'tuplet');
      expect(tuplet.children.single.name, 'beam');
    });

    test('a beam that crosses a tuplet boundary is left out', () {
      // a0–a2 under one beam with a tuplet over a1–a3 cannot nest in XML.
      final mei = scoreToMei(bar(
        explicit: true,
        spans: const [BeamSpan('a0', 'a2'), BeamSpan('a4', 'a5')],
        tuplets: const [TupletSpan(1, 3, actual: 3, normal: 2)],
      ));
      final layer = firstLayer(mei);
      expect(beamsIn(layer).map(noteIds), [
        ['a4', 'a5'],
      ]);
      expect(layer.descendants.where((n) => n.name == 'tuplet'), hasLength(1));
      expect(scoreFromMei(mei).measures.single.elements, hasLength(8));
    });
  });

  group('reader', () {
    test('each <beam> becomes a BeamSpan from its first to its last note', () {
      final score = scoreFromMei(doc(measure(
          1,
          '<beam>${n('x0')}${n('x1')}${n('x2')}</beam>'
          '<beam><rest dur="8"/>${n('x3')}${n('x4')}</beam>'
          '${n('x5')}${n('x6')}${n('x7')}')));
      final at = positions(score);
      expect(score.beamsExplicit, isTrue);
      expect([
        for (final s in score.beamSpans) (at[s.startId], at[s.endId])
      ], [
        ((0, 0, 0), (0, 0, 2)),
        // A rest opening the beam is not its first note.
        ((0, 0, 4), (0, 0, 5)),
      ]);
    });

    test('a beam reaches its notes through a nested tuplet', () {
      final score = scoreFromMei(doc(measure(
          1,
          '<beam>${n('x0')}<tuplet num="3" numbase="2">'
          '${n('x1', '16')}${n('x2', '16')}${n('x3', '16')}</tuplet></beam>'
          '<tuplet num="3" numbase="2"><beam>${n('y0')}${n('y1')}</beam>'
          '${n('y2')}</tuplet>'
          '${n('z0', '4')}${n('z1', '4')}')));
      final at = positions(score);
      expect([
        for (final s in score.beamSpans) (at[s.startId], at[s.endId])
      ], [
        ((0, 0, 0), (0, 0, 3)),
        ((0, 0, 4), (0, 0, 5)),
      ]);
      expect(score.measures.single.tuplets, hasLength(2));
    });

    test('a beam nested in a beam adds no group of its own', () {
      final score = scoreFromMei(doc(measure(
          1,
          '<beam>${n('x0')}<beam>${n('x1')}${n('x2')}</beam>${n('x3')}</beam>'
          '${n('z0', '2')}')));
      expect(score.beamSpans, hasLength(1));
    });

    test('@form="acc"/"rit" is a feathered beam, 1→4 and 4→1', () {
      final score = scoreFromMei(doc(measure(
          1,
          '<beam form="acc">${n('x0')}${n('x1')}${n('x2')}${n('x3')}</beam>'
          '<beam form="rit">${n('y0')}${n('y1')}${n('y2')}${n('y3')}</beam>')));
      expect([for (final f in score.featheredBeams) (f.beginBeams, f.endBeams)],
          [(1, 4), (4, 1)]);
      // Only feathered beams: the rest of the music still beams by meter,
      // as a MusicXML part whose only beams are fanned does.
      expect(score.beamsExplicit, isFalse);
      expect(score.beamSpans, isEmpty);
    });

    test('@slope is a forced slant', () {
      final score = scoreFromMei(doc(measure(
          1,
          '<beam slope="-1.5">${n('x0')}${n('x1')}</beam>'
          '<beam slope="0">${n('y0')}${n('y1')}</beam>'
          '${n('z0', '2')}')));
      expect([for (final s in score.beamSlants) s.slant], [1.5, 0.0]);
    });

    test(
        'a <beamSpan> within a bar is a group, over a barline a '
        'CrossMeasureBeam', () {
      final score = scoreFromMei(doc(measure(
            1,
            '${n('x0')}${n('x1')}${n('x2')}${n('x3')}'
            '${n('x4', '4')}${n('x5', '4')}',
            controls: '<beamSpan startid="#x0" endid="#x2"/>'
                '<beamSpan startid="#x5" endid="#y0"/>',
          ) +
          measure(2, '${n('y0', '2')}${n('y1', '2')}')));
      final at = positions(score);
      expect(score.beamsExplicit, isTrue);
      expect([
        for (final s in score.beamSpans) (at[s.startId], at[s.endId])
      ], [
        ((0, 0, 0), (0, 0, 2)),
      ]);
      expect([
        for (final c in score.crossMeasureBeams) (at[c.startId], at[c.endId])
      ], [
        ((0, 0, 5), (1, 0, 0)),
      ]);
    });

    test('an imported unbeamed eighth pair keeps its flags', () {
      // A file that states beams beams only where it says: the first pair
      // is under a <beam>, the second is not and is drawn with two flags.
      final score = scoreFromMei(doc(
          measure(
              1,
              '<beam>${n('x0')}${n('x1')}</beam>${n('x2')}${n('x3')}'
              '${n('z0', '2')}'),
          meter: '4'));
      expect(score.beamsExplicit, isTrue);
      expect(beams(score), 1);
      expect(flags(score), 2);
    });

    test('a file with no <beam> still beams by the meter', () {
      final score = scoreFromMei(doc(measure(
          1,
          '${n('x0')}${n('x1')}${n('x2')}${n('x3')}'
          '${n('z0', '2')}')));
      expect(score.beamsExplicit, isFalse);
      expect(flags(score), 0);
    });
  });

  group('round trip', () {
    List<((int, int, int)?, (int, int, int)?)> spansAt(Score s) {
      final at = positions(s);
      return [for (final b in s.beamSpans) (at[b.startId], at[b.endId])];
    }

    test('stated groups and beamsExplicit survive MEI', () {
      final source = bar(explicit: true, spans: const [
        BeamSpan('a0', 'a2'),
        BeamSpan('a5', 'a7'),
      ]);
      final back = scoreFromMei(scoreToMei(source));
      expect(back.beamsExplicit, isTrue);
      expect(spansAt(back), spansAt(source));
      expect(flags(back), flags(source));
      expect(beams(back), beams(source));
    });

    test('feathered beams survive MEI without stating the rest', () {
      final source = bar(fans: const [
        FeatheredBeam('a0', 'a3'),
        FeatheredBeam('a4', 'a7', beginBeams: 4, endBeams: 1),
      ]);
      final back = scoreFromMei(scoreToMei(source));
      final at = positions(back);
      expect(back.beamsExplicit, isFalse);
      expect([
        for (final f in back.featheredBeams)
          (at[f.startId], at[f.endId], f.beginBeams, f.endBeams)
      ], [
        ((0, 0, 0), (0, 0, 3), 1, 4),
        ((0, 0, 4), (0, 0, 7), 4, 1),
      ]);
    });

    test('a slant survives MEI', () {
      final source = bar(slants: const [BeamSlant('a0', 'a3', slant: -2)]);
      final back = scoreFromMei(scoreToMei(source));
      final at = positions(back);
      expect([
        for (final s in back.beamSlants) (at[s.startId], at[s.endId], s.slant)
      ], [
        ((0, 0, 0), (0, 0, 3), -2.0),
      ]);
    });

    test('stated groups around and inside tuplets survive MEI', () {
      final source = bar(
        explicit: true,
        spans: const [BeamSpan('a0', 'a4'), BeamSpan('a5', 'a6')],
        tuplets: const [
          TupletSpan(1, 3, actual: 3, normal: 2),
          TupletSpan(5, 7, actual: 3, normal: 2),
        ],
      );
      final back = scoreFromMei(scoreToMei(source));
      expect(spansAt(back), spansAt(source));
      expect(back.measures.single.tuplets, hasLength(2));
    });

    test('a beam over a barline survives MEI as a <beamSpan>', () {
      final source = Score(
        clef: Clef.treble,
        timeSignature: TimeSignature.fourFour,
        measures: [
          Measure([
            NoteElement(
                pitches: const [Pitch(Step.c, octave: 5)],
                duration: const NoteDuration(DurationBase.half, dots: 1),
                id: 'h0'),
            eighth('a0'),
            eighth('a1'),
          ]),
          Measure([
            eighth('b0'),
            eighth('b1'),
            NoteElement(
                pitches: const [Pitch(Step.c, octave: 5)],
                duration: const NoteDuration(DurationBase.half, dots: 1),
                id: 'h1'),
          ]),
        ],
        beamsExplicit: true,
        crossMeasureBeams: const [CrossMeasureBeam('a1', 'b0')],
      );
      final mei = scoreToMei(source);
      expect(mei, contains('<beamSpan startid="#a1" endid="#b0"/>'));
      final back = scoreFromMei(mei);
      final at = positions(back);
      expect([
        for (final c in back.crossMeasureBeams) (at[c.startId], at[c.endId])
      ], [
        ((0, 0, 2), (1, 0, 0)),
      ]);
    });
  });
}
