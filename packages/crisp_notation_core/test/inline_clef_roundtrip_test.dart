import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Mid-measure clef changes (`Measure.inlineClefs`) round-trip through MusicXML.
/// The reader already parsed a mid-measure `<clef>` into an [InlineClefChange] at
/// the position it appears; the writer now emits `<attributes><clef>` at each
/// change's onset, so export → import preserves them.
void main() {
  NoteElement q(Step step, {int octave = 4, String? id}) =>
      NoteElement.note(Pitch(step, octave: octave), NoteDuration.quarter,
          id: id);

  test('a mid-measure clef change survives export → import', () {
    // 4/4 bar of four quarters; the clef flips to bass at onset 1/2 (after two
    // quarters — right before the third note).
    final score = Score(
      clef: Clef.treble,
      timeSignature: TimeSignature.fourFour,
      measures: [
        Measure(
          [
            q(Step.c, id: 'a'),
            q(Step.d, id: 'b'),
            q(Step.e, id: 'c'),
            q(Step.f, id: 'd')
          ],
          inlineClefs: [InlineClefChange(Fraction(1, 2), Clef.bass)],
        ),
      ],
    );

    final xml = scoreToMusicXml(score);
    // The mid-measure clef is emitted as its own attributes block.
    expect(xml, contains('<attributes><clef><sign>F</sign><line>4</line>'));

    final parsed = scoreFromMusicXml(xml);
    expect(parsed.measures, hasLength(1));
    expect(
      parsed.measures[0].inlineClefs,
      [InlineClefChange(Fraction(1, 2), Clef.bass)],
      reason: 'onset and clef both survive the round-trip',
    );
  });

  test('an inline clef at offset zero opens the measure', () {
    final score = Score(clef: Clef.treble, measures: [
      Measure([q(Step.c)],
          clefChange: Clef.alto,
          inlineClefs: const [InlineClefChange(Fraction.zero, Clef.bass)]),
      Measure([], voice2: [
        q(Step.d)
      ], inlineClefs: const [
        InlineClefChange(Fraction.zero, Clef.tenor),
      ]),
    ]);

    final xml = scoreToMusicXml(score);
    final firstNote = xml.indexOf('<note>');
    expect(
        xml.substring(0, firstNote), contains('<sign>F</sign><line>4</line>'));
    final secondBar = xml.substring(xml.indexOf('<measure number="2">'));
    expect(secondBar.substring(0, secondBar.indexOf('<note>')),
        contains('<sign>C</sign><line>4</line>'));
    expect(RegExp(r'<clef>').allMatches(xml), hasLength(2));
    final imported = scoreFromMusicXml(xml);
    expect(imported.clef, Clef.bass);
    expect(imported.measures.last.clefChange, Clef.tenor);
    expect(imported.measures.last.elements, isEmpty);
    expect(imported.measures.expand((measure) => measure.inlineClefs), isEmpty);
  });

  test('MusicXML keeps clef times between notes and in secondary voices', () {
    final firstChange = InlineClefChange(Fraction(1, 12), Clef.bass);
    final secondChange = InlineClefChange(Fraction(3, 8), Clef.alto);
    final score = Score(clef: Clef.treble, measures: [
      Measure([
        NoteElement.note(const Pitch(Step.c), NoteDuration.half, id: 'a'),
        NoteElement.note(const Pitch(Step.d), NoteDuration.half, id: 'b'),
      ], inlineClefs: [
        firstChange
      ]),
      Measure([], voice2: [
        NoteElement.note(const Pitch(Step.e), NoteDuration.whole, id: 'c'),
      ], inlineClefs: [
        secondChange
      ]),
    ]);

    final xml = scoreToMusicXml(score);
    expect(xml, contains('<divisions>6</divisions>'));
    final compact = xml.replaceAll(RegExp(r'\s+'), '');
    expect(
        compact,
        contains('<backup><duration>10</duration></backup>'
            '<attributes><clef><sign>F</sign><line>4</line></clef></attributes>'
            '<forward><duration>10</duration></forward>'));
    expect(
        compact,
        contains('<forward><duration>9</duration></forward>'
            '<attributes><clef><sign>C</sign><line>3</line></clef></attributes>'
            '<backup><duration>9</duration></backup>'));
    final imported = scoreFromMusicXml(xml);
    expect(imported.measures.first.inlineClefs, [firstChange]);
    expect(imported.measures.last.inlineClefs, [secondChange]);
    expect(
        playbackTimeline(imported)
            .map((note) => (note.voice, note.start, note.duration)),
        [
          (0, Fraction.zero, Fraction(1, 2)),
          (0, Fraction(1, 2), Fraction(1, 2)),
          (1, Fraction(1, 1), Fraction(1, 1)),
        ]);
  });

  test('MusicXML reads clefs in score order after a voice backup', () {
    const xml = '''
<score-partwise version="4.0">
  <part-list><score-part id="P1"><part-name>Test</part-name></score-part></part-list>
  <part id="P1">
    <measure number="1">
      <attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
      <note><pitch><step>C</step><octave>4</octave></pitch>
        <duration>4</duration><voice>1</voice><type>whole</type></note>
      <backup><duration>1</duration></backup>
      <attributes><clef><sign>F</sign><line>4</line></clef></attributes>
      <backup><duration>2</duration></backup>
      <attributes><clef><sign>F</sign><line>4</line></clef></attributes>
      <note><unpitched/><duration>1</duration><voice>2</voice><type>quarter</type></note>
      <attributes><clef><sign>C</sign><line>3</line></clef></attributes>
      <note><unpitched/><duration>1</duration><voice>2</voice><type>quarter</type></note>
    </measure>
    <measure number="2">
      <note><unpitched/><duration>1</duration><voice>1</voice><type>quarter</type></note>
    </measure>
  </part>
</score-partwise>''';
    final score = scoreFromMusicXml(xml);
    final [first, second] = score.measures;
    expect(score.clef, Clef.treble);
    expect(first.inlineClefs, [
      InlineClefChange(Fraction(1, 4), Clef.bass),
      InlineClefChange(Fraction(1, 2), Clef.alto),
      InlineClefChange(Fraction(3, 4), Clef.bass),
    ]);
    expect(
        first.voice2
            .whereType<NoteElement>()
            .map((note) => note.pitches.single),
        [Clef.bass.pitchAt(4), Clef.alto.pitchAt(4)]);
    expect((second.elements.single as NoteElement).pitches.single,
        Clef.bass.pitchAt(4));
    final roundTrip = scoreFromMusicXml(scoreToMusicXml(score));
    expect(roundTrip.measures.first.inlineClefs, first.inlineClefs);
  });

  test(
      'a bar with no inline clef emits none (byte-identity for the common case)',
      () {
    final score = Score(
      clef: Clef.treble,
      measures: [
        Measure([q(Step.c, id: 'a'), q(Step.d, id: 'b')]),
      ],
    );
    final xml = scoreToMusicXml(score);
    // Only the leading attributes clef, never a mid-measure one.
    expect('<attributes>'.allMatches(xml).length, 1);
    expect(scoreFromMusicXml(xml).measures[0].inlineClefs, isEmpty);
  });
}
