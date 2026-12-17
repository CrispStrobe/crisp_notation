import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

late final LayoutSettings settings;

/// The filled fingering dots (round-capped, zero-length lines).
Iterable<LinePrimitive> dots(ScoreLayout l) => l.primitives
    .whereType<LinePrimitive>()
    .where((p) => p.round && p.from == p.to);

Iterable<String> texts(ScoreLayout l) =>
    l.primitives.whereType<TextPrimitive>().map((t) => t.text);

void main() {
  setUpAll(() {
    final source = File('../crisp_notation/assets/smufl/bravura_metadata.json')
        .readAsStringSync();
    settings = LayoutSettings(
      metadata:
          SmuflMetadata.fromJson(jsonDecode(source) as Map<String, Object?>),
    );
  });

  test('an open C chord: dots, open/muted markers and a name', () {
    // High-e first: e0 B1 G0 D2 A3 lowE-x.
    final layout = layoutChordDiagram(
      const ChordDiagram([0, 1, 0, 2, 3, -1], name: 'C'),
      settings,
    );
    expect(dots(layout), hasLength(3)); // B, D, A fretted
    expect(texts(layout).where((t) => t == 'o'), hasLength(2)); // G, high e
    expect(texts(layout).where((t) => t == 'x'), hasLength(1)); // low E
    expect(texts(layout), contains('C'));
  });

  test('the nut is a thick top line at base fret 1', () {
    final layout =
        layoutChordDiagram(const ChordDiagram([0, 0, 0, 0, 0, 0]), settings);
    final horizontals = layout.primitives
        .whereType<LinePrimitive>()
        .where((l) => l.from.y == l.to.y && !l.round)
        .toList();
    final topLine = horizontals.reduce((a, b) => a.from.y < b.from.y ? a : b);
    // The nut is noticeably thicker than the ordinary fret lines.
    expect(topLine.thickness, greaterThan(settings.staffLineThickness * 2));
  });

  test('a higher position shows a base-fret label and no thick nut', () {
    final layout = layoutChordDiagram(
      const ChordDiagram([5, 7, 7, 7, 5, -1], name: 'D', baseFret: 5),
      settings,
    );
    expect(texts(layout), contains('5fr'));
    final horizontals = layout.primitives
        .whereType<LinePrimitive>()
        .where((l) => l.from.y == l.to.y && !l.round);
    expect(
      horizontals.every((l) => l.thickness <= settings.staffLineThickness * 2),
      isTrue,
    );
  });

  test('a barre draws one horizontal round line and replaces its dots', () {
    final layout = layoutChordDiagram(
      const ChordDiagram([1, 1, 2, 3, 3, 1], name: 'F', barreFret: 1),
      settings,
    );
    final barre = layout.primitives
        .whereType<LinePrimitive>()
        .where((p) => p.round && p.from.y == p.to.y && p.from.x != p.to.x);
    expect(barre, hasLength(1));
    // The three fret-1 strings are covered by the barre, leaving dots only on
    // frets 2 and 3 (G at 2; D, A at 3) → 3 individual dots.
    expect(dots(layout), hasLength(3));
  });

  test('MEI partial barre covers its courses and leaves outside dots', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"/></staffGrp>
      <chordTable><chordDef xml:id="shape" tab.pos="5">
        <chordMember tab.course="1" tab.fret="5"/>
        <chordMember xml:id="near" tab.course="2"/>
        <chordMember tab.course="3" tab.fret="7"/>
        <chordMember xml:id="far" tab.course="4"/>
        <chordMember tab.course="5" tab.fret="o"/>
        <chordMember tab.course="6" tab.fret="x"/>
        <barre startid="#missing" endid="#near" fret="5"/>
        <barre startid="#far" endid="#near" fret="5"/>
      </chordDef></chordTable>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1"><note pname="e" oct="3" dur="1"/></layer></staff>
      <harm tstamp="1" chordref="#shape" rendgrid="grid"/>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    final score = scoreFromMei(xml);
    final diagram = score.chordDiagrams.single.diagram;
    expect(diagram.barreFret, 5);
    expect(diagram.barreStrings, (1, 3));
    expect(diagram.frets, [5, 5, 7, 5, 0, -1]);

    final layout = layoutChordDiagram(diagram, settings);
    final lines = layout.primitives.whereType<LinePrimitive>();
    final barre = lines.singleWhere((line) =>
        line.round && line.from.y == line.to.y && line.from.x != line.to.x);
    final courses = lines
        .where((line) => line.from.x == line.to.x && !line.round)
        .map((line) => line.from.x)
        .toList()
      ..sort();
    expect(barre.from.x, courses[2]);
    expect(barre.to.x, courses[4]);
    final markers = dots(layout);
    expect(markers, hasLength(2));
    expect(
        markers.any(
            (dot) => dot.from.x == courses[5] && dot.from.y == barre.from.y),
        isTrue);
  });

  test('MEI exports diagrams with fingering and a partial barre', () {
    const diagram = ChordDiagram([5, 5, 7, 5, 0, -1],
        name: 'F & friends',
        fingers: [1, null, 3, null, null, null],
        baseFret: 5,
        barreFret: 5,
        barreStrings: (1, 3));
    const fullBarre = ChordDiagram([1, 1, 2, 3, 3, 1], barreFret: 1);
    final seed = Score.simple(
        timeSignature: TimeSignature.fourFour, notes: 'f4:q a4:q c5:h');
    final source = seed.copyWith(
      measures: [
        Measure([
          (seed.measures.single.elements.first as NoteElement)
              .copyWith(id: 'grid0'),
          ...seed.measures.single.elements.skip(1),
        ]),
      ],
      chordSymbols: const [
        ChordSymbol('grid0', Pitch(Step.f), ChordSymbolKind.major),
      ],
      chordDiagrams: const [
        PlacedChordDiagram('grid0', diagram),
        PlacedChordDiagram('e1', diagram),
        PlacedChordDiagram('e2', fullBarre),
      ],
    );

    void check(Score score) {
      final notes = score.measures.single.elements;
      expect(score.chordSymbols.map(chordName), ['F']);
      expect(score.chordDiagrams, [
        PlacedChordDiagram(notes[0].id!, diagram),
        PlacedChordDiagram(notes[1].id!, diagram),
        PlacedChordDiagram(notes[2].id!, fullBarre),
      ]);
    }

    final single = scoreToMei(source);
    expect(RegExp(r'<chordDef ').allMatches(single), hasLength(2));
    expect(RegExp('xml:id="grid0"').allMatches(single), hasLength(1));
    expect(single, contains('label="F &amp; friends"'));
    expect(single, contains('tab.course="6" tab.fing="x"'));
    check(scoreFromMei(single));
    check(scoreFromMusicXml(scoreToMusicXml(scoreFromMei(single))));
    final parts = multiPartScoreFromMei(multiPartToMei(MultiPartScore([
      Score.simple(timeSignature: TimeSignature.fourFour, notes: 'e5:w'),
      source,
    ]))).parts;
    expect(parts.first.chordDiagrams, isEmpty);
    check(parts.last);
  });

  test('MusicXML imports and exports a frame attached to a chord symbol', () {
    const xml = '''
<score-partwise version="4.0">
  <part-list><score-part id="P1"><part-name>Guitar</part-name></score-part></part-list>
  <part id="P1"><measure number="1">
    <attributes><divisions>1</divisions></attributes>
    <harmony>
      <root><root-step>F</root-step></root><kind>major</kind>
      <frame unplayed="x">
        <frame-strings>6</frame-strings><frame-frets>3</frame-frets><first-fret>5</first-fret>
        <frame-note><string>5</string><fret>0</fret></frame-note>
        <frame-note><string>4</string><fret>5</fret><barre type="start"/></frame-note>
        <frame-note><string>3</string><fret>7</fret><fingering>3</fingering></frame-note>
        <frame-note><string>2</string><fret>5</fret><fingering>1</fingering><barre type="stop"/></frame-note>
        <frame-note><string>1</string><fret>5</fret></frame-note>
      </frame>
    </harmony>
    <note><pitch><step>F</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note>
  </measure></part>
</score-partwise>
''';
    const diagram = ChordDiagram([5, 5, 7, 5, 0, -1],
        fingers: [null, 1, 3, null, null, null],
        baseFret: 5,
        fretSpan: 3,
        barreFret: 5,
        barreStrings: (1, 3));

    void check(Score score) {
      final id = score.measures.single.elements.single.id!;
      expect(chordName(score.chordSymbols.single), 'F');
      expect(score.chordSymbols.single.elementId, id);
      expect(score.chordDiagrams.single, PlacedChordDiagram(id, diagram));
    }

    final imported = scoreFromMusicXml(xml);
    check(imported);
    final exported = scoreToMusicXml(imported);
    expect(RegExp(r'<harmony>').allMatches(exported), hasLength(1));
    expect(exported, contains('<frame-frets>3</frame-frets>'));
    expect(exported,
        contains('<string>4</string><fret>5</fret><barre type="start"/>'));
    expect(exported, contains('<fingering>1</fingering><barre type="stop"/>'));
    check(scoreFromMusicXml(exported));
    final parts =
        multiPartScoreFromMusicXml(multiPartToMusicXml(MultiPartScore([
      Score.simple(timeSignature: TimeSignature.fourFour, notes: 'e5:w'),
      imported,
    ]))).parts;
    expect(parts.first.chordDiagrams, isEmpty);
    check(parts.last);
  });

  test('finger numbers render below the grid', () {
    final layout = layoutChordDiagram(
      const ChordDiagram([0, 1, 0, 2, 3, -1],
          name: 'C', fingers: [null, 1, null, 2, 3, null]),
      settings,
    );
    expect(texts(layout), containsAll(['1', '2', '3']));
  });

  test('renders through the SVG emitter', () {
    final svg = scoreToSvg(
      layoutChordDiagram(
          const ChordDiagram([0, 1, 0, 2, 3, -1], name: 'C'), settings),
    );
    expect(svg, contains('<svg'));
    expect(svg, contains('stroke-linecap="round"')); // the dots
  });

  test('a placed diagram renders above the notation staff over its note', () {
    final base = Score.simple(notes: 'c4:q d4');
    final score = Score(
      clef: base.clef,
      measures: base.measures,
      chordDiagrams: const [
        PlacedChordDiagram('e0', ChordDiagram([0, 1, 0, 2, 3, -1], name: 'C')),
      ],
    );
    final layout = const LayoutEngine().layout(score, settings);
    expect(texts(layout), contains('C'));
    expect(dots(layout), hasLength(3)); // the diagram's fingering dots
    expect(layout.top, lessThan(-3.0)); // the block sits well above the staff
  });

  test('a placed diagram renders above the tab staff', () {
    final base = Score.simple(notes: 'e2:q');
    final score = Score(
      clef: base.clef,
      measures: base.measures,
      chordDiagrams: const [
        PlacedChordDiagram('e0', ChordDiagram([0, 1, 0, 2, 3, -1], name: 'Em')),
      ],
    );
    final layout =
        const TabLayoutEngine().layout(score, Tuning.standardGuitar, settings);
    expect(texts(layout), contains('Em'));
    expect(dots(layout), hasLength(3));
    expect(layout.top, lessThan(-3.0));
  });

  test('a diagram on an unknown note id is skipped, not fatal', () {
    final base = Score.simple(notes: 'c4:q');
    final score = Score(
      clef: base.clef,
      measures: base.measures,
      chordDiagrams: const [
        PlacedChordDiagram('nope', ChordDiagram([0, 0, 0, 0, 0, 0])),
      ],
    );
    // A dangling chord diagram is skipped, not fatal.
    expect(() => const LayoutEngine().layout(score, settings), returnsNormally);
  });

  test('value semantics', () {
    const a = ChordDiagram([0, 1, 0, 2, 3, -1], name: 'C');
    const b = ChordDiagram([0, 1, 0, 2, 3, -1], name: 'C');
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a == const ChordDiagram([0, 1, 0, 2, 3, 0], name: 'C'), isFalse);
  });
}
