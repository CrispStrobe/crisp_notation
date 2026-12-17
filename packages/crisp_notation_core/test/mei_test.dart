import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// The MEI subset codec: an `<mei>` document ↔ [Score] for the shared musical
/// data. A subset-only score writes and reads back exactly; documented losses
/// (features MEI-or-crisp_notation cannot express in the subset) are asserted.
void main() {
  test('exact round-trip: clef, key, meter, chords, rests, dots', () {
    final source = Score.simple(
      clef: Clef.bass,
      keySignature: const KeySignature(-3),
      timeSignature: TimeSignature.fourFour,
      notes: 'c3+e3+g3:h. r:q | e2:q f2 g2:q. a2:e',
    );
    expect(scoreFromMei(scoreToMei(source)), source);
  });

  test('exact round-trip: two voices (layers)', () {
    final source = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'c5:q d5 e5 f5 ; c4:h g4:h',
    );
    expect(scoreFromMei(scoreToMei(source)), source);
  });

  test('MEI keeps pedal retakes and final releases across a barline', () {
    final score = Score.simple(notes: 'c4:q | d4:q').copyWith(
      pedals: const [Pedal('e0', 'e1'), Pedal('e1', 'e1')],
    );
    final xml = scoreToMei(score);
    expect(xml, contains('<pedal startid="#e0" dir="down"/>'));
    expect(xml, contains('<pedal startid="#e1" dir="bounce"/>'));
    expect(xml, contains('<pedal startid="#e1" dir="up"/>'));
    final back = scoreFromMei(xml);
    expect(back.pedals, score.pedals);
    expect(scoreToBraille(back), scoreToBraille(score));
  });

  test('MEI pedals stay on their staff and legacy spans still import', () {
    final upper = Score.simple(notes: 'c5:q | d5:q');
    final lower = Score.simple(notes: 'c3:q | d3:q').copyWith(
      pedals: const [Pedal('e0', 'e1')],
    );
    final xml = multiPartToMei(MultiPartScore([upper, lower]));
    expect(xml, contains('<pedal startid="#p1_e0" dir="down"/>'));
    expect(xml, contains('<pedal startid="#p1_e1" dir="up"/>'));
    for (final input in [
      xml,
      xml
          .replaceFirst('<pedal startid="#p1_e0" dir="down"/>',
              '<pedal startid="#p1_e0" endid="#p1_e1" dir="down"/>')
          .replaceFirst('<pedal startid="#p1_e1" dir="up"/>', ''),
    ]) {
      final [top, bottom] = multiPartScoreFromMei(input).parts;
      expect(top.pedals, isEmpty);
      expect(bottom.pedals, [
        Pedal(bottom.measures.first.elements.single.id!,
            bottom.measures.last.elements.single.id!),
      ]);
    }
  });

  test('MEI resolves timestamped pedals by staff, layer, and beat', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="3" meter.unit="8">
      <staffGrp><staffDef n="1" lines="5"/><staffDef n="2" lines="5"/></staffGrp>
    </scoreDef>
    <section>
      <measure n="1">
        <staff n="1"><layer n="1"><mRest/></layer></staff>
        <staff n="2"><layer n="2">
          <note pname="c" oct="3" dur="8"/><note pname="d" oct="3" dur="8"/>
          <note pname="e" oct="3" dur="8"/>
        </layer></staff>
        <pedal staff="2" layer="2" tstamp="1.5" dir="down"/>
        <pedal staff="2" layer="2" tstamp="2" dir="bounce"/>
      </measure>
      <measure n="2">
        <staff n="1"><layer n="1"><mRest/></layer></staff>
        <staff n="2"><layer n="2"><note pname="f" oct="3" dur="8"/></layer></staff>
        <pedal staff="2" layer="2" tstamp="1" dir="up"/>
      </measure>
    </section>
  </score></mdiv></body></music>
</mei>''';
    final [upper, lower] = multiPartScoreFromMei(xml).parts;
    expect(upper.pedals, isEmpty);
    final notes = lower.measures.first.voice2;
    expect(lower.pedals, [
      Pedal(notes[0].id!, notes[1].id!),
      Pedal(notes[1].id!, notes[2].id!),
    ]);
  });

  test('MEI preserves glissandi, octave brackets, and trills across barlines',
      () {
    final score = Score.simple(notes: 'c4:q | d4:q | e4:q').copyWith(
      glissandos: const [Glissando('e0', 'e1')],
      portamentos: const [Portamento('e1', 'e2')],
      ottavas: const [Ottava('e0', 'e1'), Ottava('e1', 'e2', down: true)],
      trillExtensions: const [TrillExtension('e0', 'e2')],
    );
    final xml = scoreToMei(score);
    expect(xml, contains('<gliss startid="#e0" endid="#e1" lform="wavy"/>'));
    expect(xml, contains('<gliss startid="#e1" endid="#e2" lform="solid"/>'));
    expect(xml, contains('endid="#e1" dis="8" dis.place="above"'));
    expect(xml, contains('endid="#e2" dis="8" dis.place="below"'));
    expect(xml, contains('<trill startid="#e0" endid="#e2"/>'));
    expect(scoreFromMei(xml), score);

    final plain = Score.simple(notes: 'c5:q | d5:q | e5:q');
    final [upper, lower] = multiPartScoreFromMei(
      multiPartToMei(MultiPartScore([plain, score])),
    ).parts;
    expect(upper.glissandos, isEmpty);
    expect(upper.portamentos, isEmpty);
    expect(upper.ottavas, isEmpty);
    expect(upper.trillExtensions, isEmpty);
    final ids =
        lower.measures.map((measure) => measure.elements.single.id!).toList();
    expect(lower.glissandos, [Glissando(ids[0], ids[1])]);
    expect(lower.portamentos, [Portamento(ids[1], ids[2])]);
    expect(lower.ottavas, [
      Ottava(ids[0], ids[1]),
      Ottava(ids[1], ids[2], down: true),
    ]);
    expect(lower.trillExtensions, [TrillExtension(ids[0], ids[2])]);
  });

  test('MEI controls can reference rests in single and multipart scores', () {
    final score = Score.simple(notes: 'r:q | c4:q').copyWith(
      annotations: const [Annotation('e0', 'dolce')],
      dynamics: const [DynamicMarking('e0', DynamicLevel.pp)],
      pedals: const [Pedal('e0', 'e1')],
      ottavas: const [Ottava('e0', 'e1')],
    );
    final xml = scoreToMei(score);
    expect(xml, contains('<rest xml:id="e0" dur="4"/>'));
    expect(scoreFromMei(xml), score);

    final other = Score.simple(notes: 'c5:q | d5:q');
    final multipart = multiPartToMei(MultiPartScore([other, score]));
    expect(multipart, contains('<rest xml:id="p1_e0" dur="4"/>'));
    final [upper, lower] = multiPartScoreFromMei(multipart).parts;
    expect(upper.annotations, isEmpty);
    expect(upper.dynamics, isEmpty);
    expect(upper.pedals, isEmpty);
    expect(upper.ottavas, isEmpty);
    final rest = lower.measures.first.elements.single.id!;
    final note = lower.measures.last.elements.single.id!;
    expect(lower.annotations, [Annotation(rest, 'dolce')]);
    expect(lower.dynamics, [DynamicMarking(rest, DynamicLevel.pp)]);
    expect(lower.pedals, [Pedal(rest, note)]);
    expect(lower.ottavas, [Ottava(rest, note)]);
  });

  test('MEI distinguishes rehearsal labels and preserves expression placement',
      () {
    final score = Score.simple(notes: 'c4:q | r:q d4:q e4:q').copyWith(
      annotations: const [
        Annotation('e0', 'dolce', placement: AnnotationPlacement.below),
        Annotation('e1', 'B2', rehearsal: true, bold: true),
      ],
      dynamics: const [DynamicMarking('e1', DynamicLevel.pp, above: true)],
      hairpins: const [
        Hairpin('e2', 'e3', HairpinType.crescendo, above: true),
      ],
    );
    final xml = scoreToMei(score);
    expect(xml, contains('<reh place="above" startid="#e1">'));
    expect(xml, contains('<dynam startid="#e1" place="above">pp</dynam>'));
    expect(
        xml,
        contains(
            '<hairpin form="cres" startid="#e2" endid="#e3" place="above"/>'));
    final imported = scoreFromMei(xml);
    expect(imported, score);
    expect(scoreToBraille(imported).split('\n'), contains('⠜⠠⠃⠼⠃⠜'));

    final plain = Score.simple(notes: 'c5:q | d5:q');
    final [upper, lower] = multiPartScoreFromMei(
      multiPartToMei(MultiPartScore([plain, score])),
    ).parts;
    expect(upper.annotations, isEmpty);
    expect(upper.dynamics, isEmpty);
    expect(upper.hairpins, isEmpty);
    expect(lower.annotations.last.rehearsal, isTrue);
    expect(lower.annotations.last.bold, isTrue);
    expect(lower.dynamics.single.above, isTrue);
    expect(lower.hairpins.single.above, isTrue);
  });

  test('MEI resolves timestamped expressions on the specified staff and layer',
      () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="3" meter.unit="8">
      <staffGrp><staffDef n="1" lines="5"/><staffDef n="2" lines="5"/></staffGrp>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1"><mRest/></layer></staff>
      <staff n="2">
        <layer n="1"><space dur="8"/><rest dur="8"/><note pname="f" oct="3" dur="8"/></layer>
        <layer n="2">
          <tuplet num="3" numbase="2">
            <note pname="c" oct="3" dur="8"/><note pname="d" oct="3" dur="8"/>
            <note pname="e" oct="3" dur="8"/>
          </tuplet>
          <rest dur="8"/>
        </layer>
      </staff>
      <reh staff="2" tstamp="1"><rend fontweight="bold">B2</rend></reh>
      <dir staff="2" layer="1" tstamp="2" place="below">dolce</dir>
      <dynam staff="2" layer="2" tstamp="2" place="above">pp</dynam>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    final [upper, lower] = multiPartScoreFromMei(xml).parts;
    expect(upper.annotations, isEmpty);
    expect(upper.dynamics, isEmpty);
    final measure = lower.measures.single;
    final rest = measure.elements[1].id!;
    expect(lower.annotations, [
      Annotation(rest, 'B2', rehearsal: true, bold: true),
      Annotation(rest, 'dolce', placement: AnnotationPlacement.below),
    ]);
    expect(lower.dynamics, [
      DynamicMarking(measure.voice2[1].id!, DynamicLevel.pp, above: true),
    ]);
    expect(scoreToBraille(lower).split('\n'), contains('⠜⠠⠃⠼⠃⠜'));
  });

  test('MEI harmony preserves off-beat positions on the addressed layer', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="3" meter.unit="8">
      <staffGrp><staffDef n="1" lines="5"/><staffDef n="2" lines="5"/></staffGrp>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1"><rest dur="4" dots="1"/></layer></staff>
      <staff n="2">
        <layer n="1"><rest dur="4" dots="1"/></layer>
        <layer n="2">
          <tuplet num="3" numbase="2">
            <note pname="c" oct="3" dur="8"/><note pname="d" oct="3" dur="8"/>
            <note pname="e" oct="3" dur="8"/>
          </tuplet>
          <rest xml:id="bassrest" dur="8"/>
        </layer>
      </staff>
      <harm staff="2" layer="2" tstamp="2">G7/B</harm>
      <harm startid="#bassrest">C</harm>
      <harm staff="2" layer="2" tstamp="3.5">Am</harm>
      <harm startid="#bassrest"><fb><f>6</f></fb></harm>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    void check(MultiPartScore score) {
      final [upper, lower] = score.parts;
      final layer = lower.measures.single.voice2;
      expect(upper.chordSymbols, isEmpty);
      expect(lower.chordSymbols.map(chordName), ['G7/B', 'C', 'Am']);
      expect(lower.chordSymbols.map((chord) => chord.elementId),
          [layer[1].id, layer.last.id, layer.last.id]);
      expect(lower.chordSymbols.map((chord) => chord.offset),
          [Fraction(1, 24), Fraction.zero, Fraction(1, 16)]);
      expect(lower.figuredBass.single.figures, ['6']);
    }

    final score = multiPartScoreFromMei(xml);
    check(score);
    final exported = multiPartToMei(score);
    expect(
        exported, contains('<harm staff="2" layer="2" tstamp="2">G7/B</harm>'));
    expect(
        exported, contains('<harm staff="2" layer="2" tstamp="3.5">Am</harm>'));
    check(multiPartScoreFromMei(exported));
  });

  test('single-staff MEI keeps harmony shifted past its original note', () {
    final source = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'c4:q d4:q e4:h',
    ).copyWith(chordSymbols: [
      const ChordSymbol('e0', Pitch(Step.c, octave: 4), ChordSymbolKind.major),
      ChordSymbol(
          'e0', const Pitch(Step.g, octave: 4), ChordSymbolKind.dominantSeventh,
          offset: Fraction(3, 8)),
    ]);
    final exported = scoreToMei(source);
    expect(
        exported, contains('<harm staff="1" layer="1" tstamp="2.5">G7</harm>'));
    final back = scoreFromMei(exported);
    expect(back.chordSymbols.map(chordName), ['C', 'G7']);
    expect(
        back.chordSymbols.last.elementId, back.measures.single.elements[1].id);
    expect(back.chordSymbols.last.offset, Fraction(1, 8));
    expect(scoreToBraille(back), scoreToBraille(source));
    expect(
        scoreToBraille(back),
        isNot(scoreToBraille(
            source.copyWith(chordSymbols: [source.chordSymbols.first]))));
  });

  test('MEI reads styled chord labels in their written order', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"/></staffGrp>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1">
        <note pname="c" oct="4" dur="4"/><note pname="d" oct="4" dur="4"/>
        <note pname="e" oct="4" dur="4"/><note pname="f" oct="4" dur="4"/>
      </layer></staff>
      <harm tstamp="1.5">C<rend>♯</rend><rend>m<rend rend="sup">7</rend></rend>/<rend>G♯</rend></harm>
      <harm tstamp="2">
        <rend>F</rend>
        <seg>maj<rend rend="sup">7</rend></seg>
      </harm>
      <harm tstamp="3">
        G
        <rend rend="sup">7(♭9)</rend>
        /<rend>B</rend>
      </harm>
      <harm tstamp="4">F<rend>ine</rend></harm>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';

    void check(Score score) {
      final symbols = score.chordSymbols;
      final notes = score.measures.single.elements;
      expect(symbols.map(chordName), ['C#m7/G#', 'Fmaj7', 'G7(b9)/B']);
      expect(symbols.map((symbol) => symbol.elementId),
          [notes[0].id, notes[1].id, notes[2].id]);
      expect(symbols.map((symbol) => symbol.offset),
          [Fraction(1, 8), Fraction.zero, Fraction.zero]);
    }

    final score = scoreFromMei(xml);
    check(score);
    check(scoreFromMei(scoreToMei(score)));
    check(scoreFromMusicXml(scoreToMusicXml(score)));
  });

  test('MEI chord labels recognize SMuFL accidental symbols', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"/></staffGrp>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1">
        <note pname="c" oct="4" dur="4"/><note pname="d" oct="4" dur="4"/>
        <note pname="e" oct="4" dur="4"/><note pname="f" oct="4" dur="4"/>
      </layer></staff>
      <harm tstamp="1.5">E<symbol glyph.auth="smufl" glyph.name="accidentalFlat"/><rend>m7</rend>/G<symbol glyph.num="#xE260"/></harm>
      <harm tstamp="2">F<symbol glyph.auth="smufl" glyph.num="U+E263"/>7/A<symbol glyph.name="accidentalDoubleFlat"/></harm>
      <harm tstamp="3">C<symbol glyph.name="accidentalNatural"/>7(<symbol glyph.name="accidentalSharp"/>11)</harm>
      <harm tstamp="4">G<symbol glyph.auth="smufl" glyph.name="accidentalQuarterToneFlatStein"/></harm>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';

    void check(Score score) {
      final symbols = score.chordSymbols;
      expect(symbols.map((symbol) => (symbol.root.step, symbol.root.alter)),
          [(Step.e, -1), (Step.f, 2), (Step.c, 0)]);
      expect(symbols.map((symbol) => (symbol.bass?.step, symbol.bass?.alter)),
          [(Step.g, -1), (Step.a, -2), (null, null)]);
      expect(symbols.map((symbol) => symbol.quality), [
        ChordSymbolKind.minorSeventh,
        ChordSymbolKind.dominantSeventh,
        ChordSymbolKind.dominantSeventh,
      ]);
      expect(symbols.last.degrees, [const ChordDegree.add(11, alter: 1)]);
      expect(symbols.first.offset, Fraction(1, 8));
    }

    final score = scoreFromMei(xml);
    check(score);
    check(scoreFromMei(scoreToMei(score)));
    check(scoreFromMusicXml(scoreToMusicXml(score)));
  });

  test('MEI chord labels recognize SMuFL qualities, groups and bass slash', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="7" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"/></staffGrp>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1">
        <note pname="c" oct="4" dur="4"/><note pname="d" oct="4" dur="4"/>
        <note pname="e" oct="4" dur="4"/><note pname="f" oct="4" dur="4"/>
        <note pname="g" oct="4" dur="4"/><note pname="a" oct="4" dur="4"/>
        <note pname="b" oct="4" dur="4"/>
      </layer></staff>
      <harm tstamp="1">C<symbol glyph.name="csymDiminished"/>7</harm>
      <harm tstamp="2">F<symbol glyph.num="#xE871"/>7<symbol glyph.name="csymAlteredBassSlash"/>A<symbol glyph.num="U+ED60"/></harm>
      <harm tstamp="3">G<rend><symbol glyph.name="csymMajorSeventh"/>7</rend><symbol glyph.name="csymParensLeftTall"/>#11<symbol glyph.name="csymParensRightTall"/></harm>
      <harm tstamp="4">A<symbol glyph.name="csymMajorSeventh"/></harm>
      <harm tstamp="5">B<symbol glyph.name="csymMinor"/>9</harm>
      <harm tstamp="6">D<symbol glyph.name="csymAugmented"/>7</harm>
      <harm tstamp="7">E<symbol glyph.num="U+E873"/>9</harm>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';

    void check(Score score) {
      final symbols = score.chordSymbols;
      expect(symbols.map((symbol) => symbol.quality), [
        ChordSymbolKind.diminishedSeventh,
        ChordSymbolKind.halfDiminishedSeventh,
        ChordSymbolKind.majorSeventh,
        ChordSymbolKind.majorSeventh,
        ChordSymbolKind.minorNinth,
        ChordSymbolKind.augmentedSeventh,
        ChordSymbolKind.majorNinth,
      ]);
      expect(symbols[1].bass, const Pitch(Step.a, alter: -1, octave: 4));
      expect(symbols[2].degrees, [const ChordDegree.add(11, alter: 1)]);
    }

    final score = scoreFromMei(xml);
    check(score);
    check(scoreFromMei(scoreToMei(score)));
    check(scoreFromMusicXml(scoreToMusicXml(score)));
  });

  test('MEI imports local chord references with a label or named pitches', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"/><staffDef n="2" lines="5"/></staffGrp>
      <chordTable>
        <chordDef xml:id="voiced">
          <chordMember oct="3" pname="e"/>
          <chordMember oct="3" pname="g" accid.ges="s"/>
          <chordMember oct="4" pname="c" accid.ges="s"/>
          <chordMember tab.fret="x"/>
        </chordDef>
        <chordDef xml:id="named" label="F#m7/A">
          <chordMember oct="2" pname="a"/>
          <chordMember oct="3" pname="e"/>
          <chordMember oct="4" pname="c" accid.ges="s"/>
          <chordMember oct="4" pname="f" accid.ges="s"/>
        </chordDef>
        <chordDef xml:id="relative">
          <chordMember inth="P1"/>
          <chordMember inth="M3"/>
          <chordMember inth="P5"/>
        </chordDef>
      </chordTable>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1"><note pname="c" oct="5" dur="1"/></layer></staff>
      <staff n="2"><layer n="1">
        <note pname="e" oct="3" dur="4"/><note pname="a" oct="3" dur="4"/>
        <note xml:id="third" pname="g" oct="3" dur="4"/><note pname="f" oct="3" dur="4"/>
      </layer></staff>
      <harm staff="2" tstamp="1.5" chordref="#voiced"/>
      <harm staff="2" tstamp="2" chordref="#named"/>
      <harm startid="#third" chordref="#voiced">G7</harm>
      <harm staff="2" tstamp="4" chordref="#voiced"/>
      <harm staff="2" tstamp="4" chordref="#relative"/>
      <harm staff="2" tstamp="4" chordref="another.mei#named"/>
      <harm staff="2" tstamp="4" chordref="#missing"/>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    void check(MultiPartScore score) {
      final [upper, lower] = score.parts;
      expect(upper.chordSymbols, isEmpty);
      expect(lower.chordSymbols.map(chordName),
          ['C#m/E', 'F#m7/A', 'G7', 'C#m/E']);
      expect(lower.chordSymbols.map((chord) => chord.elementId),
          lower.measures.single.elements.map((event) => event.id));
      expect(lower.chordSymbols.map((chord) => chord.offset),
          [Fraction(1, 8), Fraction.zero, Fraction.zero, Fraction.zero]);
    }

    final score = multiPartScoreFromMei(xml);
    check(score);
    check(multiPartScoreFromMei(multiPartToMei(score)));
    check(multiPartScoreFromMusicXml(multiPartToMusicXml(score)));
  });

  test('MEI resolves chord-member intervals above the named bass', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"/></staffGrp>
      <chordTable>
        <chordDef xml:id="inversion">
          <chordMember pname="e" oct="3"/>
          <chordMember inth="m3"/>
          <chordMember inth="m6"/>
          <chordMember inth="P8"/>
          <chordMember inth="m10"/>
        </chordDef>
        <chordDef xml:id="mixed">
          <chordMember pname="g" oct="4"/>
          <chordMember inth="P1"/>
          <chordMember pname="c" oct="3"/>
          <chordMember inth="M10"/>
        </chordDef>
        <chordDef xml:id="ninth">
          <chordMember pname="g" oct="2"/>
          <chordMember inth="M3"/>
          <chordMember inth="P5"/>
          <chordMember inth="m7"/>
          <chordMember inth="M9"/>
        </chordDef>
        <chordDef xml:id="badQuality">
          <chordMember pname="c" oct="3"/>
          <chordMember inth="M3"/>
          <chordMember inth="M5"/>
        </chordDef>
        <chordDef xml:id="unspellable">
          <chordMember pname="c" accid.ges="ss" oct="3"/>
          <chordMember inth="A1"/>
          <chordMember inth="P5"/>
        </chordDef>
      </chordTable>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1">
        <note pname="e" oct="3" dur="4"/><note pname="c" oct="3" dur="4"/>
        <note pname="g" oct="3" dur="4"/><note pname="c" oct="3" dur="4"/>
      </layer></staff>
      <harm tstamp="1" chordref="#inversion"/>
      <harm tstamp="2" chordref="#mixed"/>
      <harm tstamp="3.5" chordref="#ninth"/>
      <harm tstamp="4" chordref="#badQuality"/>
      <harm tstamp="4" chordref="#unspellable"/>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    void check(Score score) {
      final symbols = score.chordSymbols;
      expect(symbols.map(chordName), ['C/E', 'C', 'G9']);
      expect(symbols.map((symbol) => symbol.elementId),
          score.measures.single.elements.take(3).map((event) => event.id));
      expect(symbols.last.offset, Fraction(1, 8));
    }

    final score = scoreFromMei(xml);
    check(score);
    check(scoreFromMei(scoreToMei(score)));
    check(scoreFromMusicXml(scoreToMusicXml(score)));
  });

  test('MEI resolves local copies of chord definitions and members', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"/></staffGrp>
      <chordTable>
        <chordDef xml:id="alias" copyof="#otherAlias"/>
        <chordDef xml:id="otherAlias" copyof="#target"/>
        <chordDef xml:id="target">
          <chordMember pname="g" oct="2"/>
          <chordMember copyof="#thirdAlias"/>
          <chordMember copyof="#fifth"/>
          <chordMember inth="m7"/>
        </chordDef>
        <chordDef xml:id="source">
          <chordMember pname="c" oct="3"/>
          <chordMember xml:id="thirdAlias" copyof="#third"/>
          <chordMember xml:id="fifth" inth="P5"/>
          <chordMember xml:id="third" inth="M3"/>
        </chordDef>
        <chordDef xml:id="cycle" copyof="#cycleTarget"/>
        <chordDef xml:id="cycleTarget" copyof="#cycle"/>
        <chordDef xml:id="wrongType" copyof="#third"/>
        <chordDef xml:id="unknown" copyof="#missing"/>
        <chordDef xml:id="external" copyof="other.mei#target"/>
        <chordDef xml:id="memberCycle">
          <chordMember pname="c" oct="3"/>
          <chordMember xml:id="self" copyof="#self"/>
          <chordMember inth="P5"/>
        </chordDef>
      </chordTable>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1">
        <note pname="g" oct="3" dur="4"/><note pname="g" oct="3" dur="4"/>
        <note pname="c" oct="3" dur="4"/><note pname="c" oct="3" dur="4"/>
      </layer></staff>
      <harm tstamp="1.5" chordref="#alias"/>
      <harm tstamp="2" chordref="#otherAlias"/>
      <harm tstamp="3" chordref="#source"/>
      <harm tstamp="4" chordref="#cycle"/>
      <harm tstamp="4" chordref="#wrongType"/>
      <harm tstamp="4" chordref="#unknown"/>
      <harm tstamp="4" chordref="#external"/>
      <harm tstamp="4" chordref="#memberCycle"/>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    void check(Score score) {
      expect(score.chordSymbols.map(chordName), ['G7', 'G7', 'C']);
      expect(score.chordSymbols.map((chord) => chord.elementId),
          score.measures.single.elements.take(3).map((event) => event.id));
      expect(score.chordSymbols.first.offset, Fraction(1, 8));
    }

    final score = scoreFromMei(xml);
    check(score);
    check(scoreFromMei(scoreToMei(score)));
    check(scoreFromMusicXml(scoreToMusicXml(score)));
  });

  test('MEI identifies fretted chord definitions using each staff tuning', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp>
        <staffDef n="1" lines="5"><tuning tuning.standard="guitar.standard"/></staffDef>
        <staffDef n="2" lines="5">
          <tuning>
            <course n="5" pname="a" oct="2" accid="f"/>
            <course n="3" pname="g" oct="3" accid="f"/>
            <course n="1" pname="e" oct="4" accid="f"/>
            <course n="4" pname="d" oct="3" accid="f"/>
            <course n="2" pname="b" oct="3" accid="f"/>
          </tuning>
        </staffDef>
        <staffDef n="3" lines="5"/>
      </staffGrp>
      <chordTable>
        <chordDef xml:id="shape">
          <chordMember tab.course="1" tab.fret="0"/>
          <chordMember tab.course="2" tab.fret="1"/>
          <chordMember tab.course="3" tab.fret="o"/>
          <chordMember tab.course="4" tab.fret="2"/>
          <chordMember tab.string="5" tab.fret="3"/>
          <chordMember tab.course="6" tab.fret="x"/>
        </chordDef>
        <chordDef xml:id="missingCourse">
          <chordMember tab.course="2" tab.fret="1"/>
          <chordMember tab.course="3" tab.fret="0"/>
          <chordMember tab.course="4" tab.fret="2"/>
          <chordMember tab.course="8" tab.fret="1"/>
        </chordDef>
      </chordTable>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
      <staff n="2"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
      <staff n="3"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
      <harm staff="1" tstamp="1" chordref="#shape"/>
      <harm staff="2" tstamp="1.5" chordref="#shape"/>
      <harm staff="3" tstamp="1" chordref="#shape"/>
      <harm staff="1" tstamp="2" chordref="#missingCourse"/>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    void check(MultiPartScore score) {
      final [standard, custom, untuned] = score.parts;
      expect(standard.chordSymbols.map(chordName), ['C']);
      expect(custom.chordSymbols.map(chordName), ['B']);
      expect(custom.chordSymbols.single.offset, Fraction(1, 8));
      expect(untuned.chordSymbols, isEmpty);
    }

    final score = multiPartScoreFromMei(xml);
    check(score);
    expect(scoreFromMei(xml).chordSymbols.map(chordName), ['C']);
    check(multiPartScoreFromMei(multiPartToMei(score)));
    check(multiPartScoreFromMusicXml(multiPartToMusicXml(score)));
  });

  test('MEI reads legacy staff tuning and tuning local to a chord shape', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5" tab.strings="ef4 bf3 gf3 df3 af2 ef2"/></staffGrp>
      <chordTable>
        <chordDef xml:id="staffTuning">
          <chordMember tab.course="1" tab.fret="0"/>
          <chordMember tab.course="2" tab.fret="1"/>
          <chordMember tab.course="3" tab.fret="0"/>
          <chordMember tab.course="4" tab.fret="2"/>
          <chordMember tab.course="5" tab.fret="3"/>
        </chordDef>
        <chordDef xml:id="chordTuning" tab.courses="c3f3g3">
          <chordMember tab.course="1" tab.fret="0"/>
          <chordMember tab.course="2" tab.fret="2"/>
          <chordMember tab.course="3" tab.fret="9"/>
        </chordDef>
        <chordDef xml:id="suffixTuning" tab.strings="e4fb3fg3fd3fa2f">
          <chordMember tab.course="1" tab.fret="0"/>
          <chordMember tab.course="2" tab.fret="1"/>
          <chordMember tab.course="3" tab.fret="0"/>
          <chordMember tab.course="4" tab.fret="2"/>
          <chordMember tab.course="5" tab.fret="3"/>
        </chordDef>
        <chordDef xml:id="invalidTuning" tab.courses="invalid">
          <chordMember tab.course="1" tab.fret="0"/>
          <chordMember tab.course="2" tab.fret="1"/>
          <chordMember tab.course="3" tab.fret="0"/>
          <chordMember tab.course="4" tab.fret="2"/>
          <chordMember tab.course="5" tab.fret="3"/>
        </chordDef>
      </chordTable>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
      <harm tstamp="1" chordref="#staffTuning"/>
      <harm tstamp="2" chordref="#chordTuning"/>
      <harm tstamp="3" chordref="#suffixTuning"/>
      <harm tstamp="4" chordref="#invalidTuning"/>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    void check(Score score) {
      expect(score.chordSymbols.map(chordName), ['B', 'C', 'B']);
      expect(score.chordSymbols.map((chord) => chord.offset),
          [Fraction.zero, Fraction(1, 4), Fraction(1, 2)]);
    }

    final score = scoreFromMei(xml);
    check(score);
    check(scoreFromMei(scoreToMei(score)));
    check(scoreFromMusicXml(scoreToMusicXml(score)));
  });

  test('MEI applies retuning to later chord references on that staff', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp>
        <staffDef n="1" lines="5"><tuning tuning.standard="guitar.standard"/></staffDef>
        <staffDef n="2" lines="5"><tuning tuning.standard="guitar.standard"/></staffDef>
      </staffGrp>
      <chordTable><chordDef xml:id="shape">
        <chordMember tab.course="1" tab.fret="0"/>
        <chordMember tab.course="2" tab.fret="1"/>
        <chordMember tab.course="3" tab.fret="0"/>
        <chordMember tab.course="4" tab.fret="2"/>
        <chordMember tab.course="5" tab.fret="3"/>
        <chordMember tab.course="6" tab.fret="0"/>
      </chordDef></chordTable>
    </scoreDef>
    <section>
      <measure n="1">
        <staff n="1"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
        <staff n="2"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
        <harm staff="1" tstamp="1" chordref="#shape"/><harm staff="2" tstamp="1" chordref="#shape"/>
      </measure>
      <scoreDef><staffGrp><staffDef n="2"><tuning><course n="6" pname="c" oct="2"/></tuning></staffDef></staffGrp></scoreDef>
      <measure n="2">
        <staff n="1"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
        <staff n="2"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
        <harm staff="1" tstamp="1" chordref="#shape"/><harm staff="2" tstamp="1.5" chordref="#shape"/>
      </measure>
      <scoreDef><staffGrp><staffDef n="2" lines="5"/></staffGrp></scoreDef>
      <measure n="3">
        <staff n="1"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
        <staff n="2"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
        <harm staff="1" tstamp="1" chordref="#shape"/><harm staff="2" tstamp="1" chordref="#shape"/>
      </measure>
      <scoreDef><staffGrp><staffDef n="2"><tuning tuning.standard="guitar.standard"/></staffDef></staffGrp></scoreDef>
      <measure n="4">
        <staff n="1"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
        <staff n="2"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
        <harm staff="1" tstamp="1" chordref="#shape"/><harm staff="2" tstamp="1" chordref="#shape"/>
      </measure>
    </section>
  </score></mdiv></body></music>
</mei>''';
    void check(MultiPartScore score) {
      final [upper, lower] = score.parts;
      expect(upper.chordSymbols.map(chordName), ['C/E', 'C/E', 'C/E', 'C/E']);
      expect(lower.chordSymbols.map(chordName), ['C/E', 'C', 'C', 'C/E']);
      expect(lower.chordSymbols[1].offset, Fraction(1, 8));
    }

    final score = multiPartScoreFromMei(xml);
    check(score);
    check(multiPartScoreFromMei(multiPartToMei(score)));
    check(multiPartScoreFromMusicXml(multiPartToMusicXml(score)));
  });

  test('MEI resolves the named guitar and lute course tunings', () {
    Score scoreWith(String preset, List<(int, int)> positions,
        {String extraCourse = ''}) {
      final members = [
        for (final (course, fret) in positions)
          '<chordMember tab.course="$course" tab.fret="$fret"/>',
      ].join();
      return scoreFromMei('''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5">
        <tuning tuning.standard="$preset">$extraCourse</tuning>
      </staffDef></staffGrp>
      <chordTable><chordDef xml:id="shape">$members</chordDef></chordTable>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
      <harm tstamp="1" chordref="#shape"/>
    </measure></section>
  </score></mdiv></body></music>
</mei>''');
    }

    const shapes = [
      ('guitar.standard', [(6, 0), (3, 1), (2, 0)], 'E'),
      ('guitar.drop.D', [(6, 0), (5, 0), (4, 4)], 'D'),
      ('guitar.open.D', [(6, 0), (5, 0), (3, 0)], 'D'),
      ('guitar.open.G', [(6, 0), (5, 0), (2, 0)], 'G/D'),
      ('guitar.open.A', [(6, 0), (5, 0), (2, 0)], 'A/E'),
      ('lute.renaissance.6', [(5, 0), (4, 2), (3, 7)], 'C'),
      ('lute.baroque.d.major', [(6, 0), (5, 0), (4, 0)], 'D/A'),
      ('lute.baroque.d.minor', [(6, 0), (5, 0), (4, 0)], 'Dm/A'),
    ];
    for (final (preset, positions, name) in shapes) {
      final score = scoreWith(preset, positions);
      expect(score.chordSymbols.map(chordName), [name], reason: preset);
      expect(
          scoreFromMei(scoreToMei(score)).chordSymbols.map(chordName), [name],
          reason: preset);
    }

    const extraBass = [(7, 0), (6, 0), (4, 0)];
    expect(scoreWith('lute.baroque.d.major', extraBass).chordSymbols, isEmpty);
    final extended = scoreWith('lute.baroque.d.major', extraBass,
        extraCourse: '<course n="7" pname="d" oct="2"/>');
    expect(extended.chordSymbols.map(chordName), ['D']);
  });

  test('MEI imports fretted notes and tab groups as pitched notation', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="6" notationtype="tab.guitar">
        <tuning tuning.standard="guitar.standard"/>
      </staffDef></staffGrp>
    </scoreDef>
    <section>
      <measure n="1"><staff n="1"><layer n="1">
        <tabGrp dur="4"><tabDurSym/>
          <note xml:id="open" tab.course="6" tab.fret="0"/>
          <note tab.course="5" tab.fret="2"/>
          <note tab.course="4" tab.fret="x"/>
        </tabGrp>
        <beam>
          <tabGrp dur="8" dots="1"><note tab.course="1" tab.fret="0"/></tabGrp>
          <tabGrp dur="16"><note tab.course="1" tab.fret="x"/></tabGrp>
        </beam>
        <note dur="4" tab.string="3" tab.fret="4"/>
        <tabGrp dur="4"><note tab.course="8" tab.fret="0"/></tabGrp>
      </layer></staff><harm startid="#open">E</harm></measure>
      <scoreDef><staffGrp><staffDef n="1"><tuning><course n="6" pname="d" oct="2"/></tuning></staffDef></staffGrp></scoreDef>
      <measure n="2"><staff n="1"><layer n="1">
        <tabGrp dur="1">
          <note tab.course="6" tab.fret="0"/>
          <note pname="f" accid.ges="s" oct="3"/>
        </tabGrp>
      </layer></staff></measure>
    </section>
  </score></mdiv></body></music>
</mei>''';
    void check(Score score) {
      final [first, second] = score.measures;
      expect(first.totalDuration, Fraction(1, 1));
      expect(first.elements.map((event) => event.duration.toFraction()), [
        Fraction(1, 4),
        Fraction(3, 16),
        Fraction(1, 16),
        Fraction(1, 4),
        Fraction(1, 4)
      ]);
      expect(
          first.elements.whereType<NoteElement>().map((note) => note.pitches), [
        [Pitch.parse('e2'), Pitch.parse('b2')],
        [Pitch.parse('e4')],
        [Pitch.parse('b3')]
      ]);
      expect(first.elements[2], isA<RestElement>());
      expect(first.elements[4], isA<RestElement>());
      expect((second.elements.single as NoteElement).pitches,
          [Pitch.parse('d2'), Pitch.parse('f#3')]);
      expect(score.chordSymbols.single.elementId, first.elements.first.id);
    }

    final score = scoreFromMei(xml);
    check(score);
    check(scoreFromMei(scoreToMei(score)));
    check(scoreFromMusicXml(scoreToMusicXml(score)));
  });

  test('MEI keeps referenced fretboard grids on their event anchors', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"/><staffDef n="2" lines="5"/></staffGrp>
      <chordTable>
        <chordDef xml:id="shape" tab.pos="5">
          <chordMember tab.course="1" tab.fret="o"/>
          <chordMember tab.course="2" tab.fret="6" tab.fing="2"/>
          <chordMember tab.course="3" tab.fret="7" tab.fing="3"/>
          <chordMember tab.string="5" tab.fret="5" tab.fing="1"/>
          <chordMember tab.course="6" tab.fret="x"/>
        </chordDef>
        <chordDef xml:id="alias" copyof="#shape"/>
      </chordTable>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
      <staff n="2"><layer n="1">
        <note pname="e" oct="3" dur="4"/>
        <note xml:id="second" pname="f" oct="3" dur="4"/>
        <note pname="g" oct="3" dur="4"/><note pname="a" oct="3" dur="4"/>
      </layer></staff>
      <harm staff="2" tstamp="1.5" chordref="#alias"/>
      <harm startid="#second" chordref="#shape" rendgrid="gridtext">Dm</harm>
      <harm staff="2" tstamp="3" chordref="#shape" rendgrid="text">G7</harm>
      <harm staff="2" tstamp="4" chordref="#shape" rendgrid="grid"/>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    final [upper, lower] = multiPartScoreFromMei(xml).parts;
    final notes = lower.measures.single.elements;
    expect(upper.chordDiagrams, isEmpty);
    expect(lower.chordSymbols.map(chordName), ['Dm', 'G7']);
    expect(lower.chordDiagrams.map((diagram) => diagram.elementId),
        [notes[0].id, notes[1].id, notes[3].id]);
    for (final diagram in lower.chordDiagrams) {
      expect(
          diagram.diagram,
          const ChordDiagram([0, 6, 7, -1, 5, -1],
              fingers: [null, 2, 3, null, 1, null], baseFret: 5));
    }
  });

  test('MEI identifies fretted chord pitches from the declared barre', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"><tuning tuning.standard="guitar.standard"/></staffDef></staffGrp>
      <chordTable>
        <chordDef xml:id="shape">
          <chordMember xml:id="first" tab.course="1"/>
          <chordMember xml:id="third" tab.course="3" tab.fret="2"/>
          <chordMember tab.course="4" tab.fret="3"/>
          <chordMember tab.course="5" tab.fret="x"/>
          <chordMember tab.course="6" tab.fret="1"/>
          <barre startid="#first" endid="#third" fret="1"/>
        </chordDef>
        <chordDef xml:id="muted">
          <chordMember xml:id="mutedFirst" tab.course="1"/>
          <chordMember tab.course="2" tab.fret="x"/>
          <chordMember xml:id="mutedThird" tab.course="3" tab.fret="2"/>
          <barre startid="#mutedFirst" endid="#mutedThird" fret="1"/>
        </chordDef>
      </chordTable>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1"><note pname="f" oct="3" dur="1"/></layer></staff>
      <harm tstamp="1.5" chordref="#shape"/>
      <harm tstamp="3" chordref="#muted"/>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    final score = scoreFromMei(xml);
    expect(score.chordSymbols.map(chordName), ['F']);
    expect(score.chordSymbols.single.offset, Fraction(1, 8));
    expect(score.chordDiagrams.first.diagram.frets, [1, 1, 2, 3, -1, 1]);
    expect(score.chordDiagrams.last.diagram.frets, [1, -1, 2, -1, -1, -1]);
    final roundTrip = scoreFromMei(scoreToMei(score));
    expect(roundTrip.chordSymbols, score.chordSymbols);
    expect(scoreFromMusicXml(scoreToMusicXml(score)).chordSymbols,
        score.chordSymbols);
  });

  test('MEI anchors chord entries exactly on recurring tuplet subdivisions',
      () {
    final seed = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'c4:w | d4:e e4:e r:e f4:h.',
    );
    final [first, second] = seed.measures;
    final source = seed.copyWith(
      measures: [
        first,
        second.copyWith(tuplets: const [
          TupletSpan(0, 2, actual: 3, normal: 2),
        ]),
      ],
      chordSymbols: [
        ChordSymbol(first.elements.single.id!, const Pitch(Step.c),
            ChordSymbolKind.major,
            offset: Fraction(13, 12)),
        ChordSymbol(second.elements.first.id!, const Pitch(Step.g),
            ChordSymbolKind.dominantSeventh,
            offset: Fraction(1, 6)),
      ],
    );

    void checkXml(String xml, {String prefix = ''}) {
      final measures = xml.split('</measure>');
      expect(measures[0], isNot(contains('<harm')));
      expect(
          measures[1],
          contains(
              '<harm startid="#$prefix${second.elements[1].id}">C</harm>'));
      expect(
          measures[1],
          contains(
              '<harm startid="#$prefix${second.elements[2].id}">G7</harm>'));
    }

    void checkScore(Score score) {
      final events = score.measures.last.elements;
      expect(score.chordSymbols.map((chord) => chord.elementId),
          [events[1].id, events[2].id]);
      expect(score.chordSymbols.map((chord) => chord.offset),
          [Fraction.zero, Fraction.zero]);
      expect(scoreToBraille(score), scoreToBraille(source));
    }

    final single = scoreToMei(source);
    checkXml(single);
    checkScore(scoreFromMei(single));
    final multipart = multiPartToMei(MultiPartScore([
      Score.simple(timeSignature: TimeSignature.fourFour, notes: 'a5:w | b5:w'),
      source,
    ]));
    checkXml(multipart, prefix: 'p1_');
    final [upper, lower] = multiPartScoreFromMei(multipart).parts;
    expect(upper.chordSymbols, isEmpty);
    checkScore(lower);
  });

  test('MEI imports explicit chord lengths and preserves playback gaps', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="6" meter.unit="8">
      <staffGrp><staffDef n="1" lines="5"/></staffGrp>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1"><note pname="c" oct="4" dur="2" dots="1"/></layer></staff>
      <harm tstamp="1.5" dur="4" dur.metrical="1.5">C</harm>
      <harm tstamp="4" dur.metrical="invalid" dur="8 16">Dm</harm>
      <harm tstamp="6" dur.metrical="0">G7</harm>
      <harm tstamp="6.5">Am</harm>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    void check(Score score) {
      expect(score.chordSymbols.map(chordName), ['C', 'Dm', 'G7', 'Am']);
      expect(score.chordSymbols.map((chord) => chord.duration),
          [Fraction(3, 16), Fraction(3, 16), Fraction.zero, null]);
      final voiced = playbackTimeline(score, voiceChordSymbols: true)
          .where((note) => note.chordPitches != null);
      expect(voiced.map((note) => note.start),
          [Fraction(1, 16), Fraction(3, 8), Fraction(11, 16)]);
      expect(voiced.map((note) => note.duration),
          [Fraction(3, 16), Fraction(3, 16), Fraction(1, 16)]);
    }

    final score = scoreFromMei(xml);
    check(score);
    final exported = scoreToMei(score);
    expect(exported, contains('tstamp="1.5" dur.metrical="1.5">C</harm>'));
    expect(exported, contains('tstamp="6" dur.metrical="0">G7</harm>'));
    expect(exported, contains('tstamp="6.5">Am</harm>'));
    check(scoreFromMei(exported));
  });

  test('MEI imports chord end beats across a pickup and meter change', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"/></staffGrp>
    </scoreDef>
    <section>
      <measure n="0" metcon="false">
        <staff n="1"><layer n="1"><note pname="c" oct="4" dur="4"/></layer></staff>
        <harm tstamp="1.5" tstamp2="1m + 2.5">C</harm>
      </measure>
      <measure n="1">
        <staff n="1"><layer n="1">
          <meterSig count="6" unit="8"/>
          <note pname="d" oct="4" dur="4"/>
          <note xml:id="second" pname="e" oct="4" dur="2"/>
        </layer></staff>
        <harm startid="#second" tstamp2="4.5">F</harm>
        <harm tstamp="5" tstamp2="0m+7" dur.metrical="0.5">Am</harm>
        <harm tstamp="6" tstamp2="0m+5">G7</harm>
        <harm tstamp="6.5" tstamp2="2m+1">Dm</harm>
      </measure>
    </section>
  </score></mdiv></body></music>
</mei>''';
    void check(Score score) {
      expect(score.chordSymbols.map(chordName), ['C', 'F', 'Am', 'G7', 'Dm']);
      expect(score.chordSymbols.map((chord) => chord.duration),
          [Fraction(5, 16), Fraction(3, 16), Fraction(1, 16), null, null]);
      final voiced = playbackTimeline(score, voiceChordSymbols: true)
          .where((note) => note.chordPitches != null)
          .toList();
      expect(voiced[0].start, Fraction(1, 8));
      expect(voiced[0].end, Fraction(7, 16));
      expect(voiced[1].start, Fraction(1, 2));
      expect(voiced[1].end, Fraction(11, 16));
    }

    final score = scoreFromMei(xml);
    check(score);
    final exported = scoreToMei(score);
    expect(exported, contains('tstamp="1.5" dur.metrical="1.25">C</harm>'));
    check(scoreFromMei(exported));
  });

  test('MEI uses gestural chord beats as a fallback on the addressed staff',
      () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="3" meter.unit="8">
      <staffGrp><staffDef n="1" lines="5"/><staffDef n="2" lines="5"/></staffGrp>
    </scoreDef>
    <section>
      <measure n="1">
        <staff n="1"><layer n="1"><rest dur="4" dots="1"/></layer></staff>
        <staff n="2">
          <layer n="1"><rest dur="4" dots="1"/></layer>
          <layer n="2"><note pname="c" oct="3" dur="8"/><note pname="d" oct="3" dur="4"/></layer>
        </staff>
        <harm staff="2" layer="2" tstamp.ges="1.5" tstamp2.ges="1m+1.5">C</harm>
        <harm staff="2" layer="2" tstamp="2.5" tstamp.ges="1.5" tstamp2="0m+3.5" tstamp2.ges="1m+2">F</harm>
        <harm staff="2" layer="2" tstamp="invalid" tstamp.ges="3" tstamp2="invalid" tstamp2.ges="0m+3.5">Am</harm>
        <dynam staff="2" layer="2" tstamp.ges="1.5">pp</dynam>
      </measure>
      <measure n="2">
        <staff n="1"><layer n="1"><rest dur="4" dots="1"/></layer></staff>
        <staff n="2"><layer n="2"><note xml:id="second" pname="e" oct="3" dur="4" dots="1"/></layer></staff>
        <harm startid="#second" staff="2" tstamp.ges="2" tstamp2.ges="0m+2">G7</harm>
      </measure>
    </section>
  </score></mdiv></body></music>
</mei>''';
    void check(MultiPartScore score) {
      final [upper, lower] = score.parts;
      expect(upper.chordSymbols, isEmpty);
      expect(lower.dynamics, isEmpty);
      expect(lower.chordSymbols.map(chordName), ['C', 'F', 'Am', 'G7']);
      final [first, second] = lower.measures;
      expect(lower.chordSymbols.map((chord) => chord.elementId), [
        first.voice2.first.id,
        first.voice2.last.id,
        first.voice2.last.id,
        second.voice2.single.id,
      ]);
      expect(lower.chordSymbols.map((chord) => chord.offset),
          [Fraction(1, 16), Fraction(1, 16), Fraction(1, 8), Fraction.zero]);
      expect(lower.chordSymbols.map((chord) => chord.duration),
          [Fraction(3, 8), Fraction(1, 8), Fraction(1, 16), Fraction(1, 8)]);
    }

    final score = multiPartScoreFromMei(xml);
    check(score);
    final exported = multiPartToMei(score);
    expect(exported, contains('tstamp="1.5" dur.metrical="3">C</harm>'));
    check(multiPartScoreFromMei(exported));
  });

  test('MEI exports positive and negative chord offsets across barlines', () {
    final seed = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'c4:q | d4:q e4:q f4:q | g4:h.',
    );
    final [pickup, middle, last] = seed.measures;
    final fromPickup = pickup.elements.single.id!;
    final fromLast = last.elements.single.id!;
    final source = seed.copyWith(
      measures: [
        pickup.copyWith(pickup: true),
        middle.copyWith(timeChange: const TimeSignature(6, 8)),
        last,
      ],
      chordSymbols: [
        ChordSymbol(fromPickup, const Pitch(Step.g), ChordSymbolKind.major,
            offset: Fraction(5, 16), duration: Fraction(1, 16)),
        ChordSymbol(fromLast, const Pitch(Step.f), ChordSymbolKind.major,
            offset: Fraction(-3, 4)),
        ChordSymbol(fromLast, const Pitch(Step.c), ChordSymbolKind.major,
            offset: Fraction(2, 1)),
      ],
    );
    final xml = scoreToMei(source);
    final measures = xml.split('</measure>');
    expect(measures[0], isNot(contains('<harm')));
    expect(measures[1], contains('tstamp="1.5" dur.metrical="0.5">G</harm>'));
    expect(measures[1], contains('tstamp="1">F</harm>'));
    expect(measures[2], contains('<harm startid="#$fromLast">C</harm>'));

    final back = scoreFromMei(xml);
    final anchor = back.measures[1].elements.first.id;
    expect(back.chordSymbols.map(chordName), ['G', 'F', 'C']);
    expect(back.chordSymbols.map((chord) => chord.elementId),
        [anchor, anchor, back.measures[2].elements.single.id]);
    expect(back.chordSymbols.first.duration, Fraction(1, 16));
    expect(back.chordSymbols.map((chord) => chord.offset),
        [Fraction(1, 16), Fraction.zero, Fraction.zero]);
    expect(
      scoreToBraille(
          back.copyWith(chordSymbols: back.chordSymbols.take(2).toList())),
      scoreToBraille(
          source.copyWith(chordSymbols: source.chordSymbols.take(2).toList())),
    );
  });

  test('multipart MEI keeps the source staff and layer across barlines', () {
    final upper = Score.simple(
        timeSignature: TimeSignature.fourFour, notes: 'c5:q | d5:w');
    final lower = Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'c3:q ; e3:e f3:e | d3:w ; g3:q a3:h.');
    final multipart = MultiPartScore([
      upper.copyWith(measures: [
        upper.measures.first.copyWith(pickup: true),
        upper.measures.last,
      ]),
      lower.copyWith(chordSymbols: [
        ChordSymbol(lower.measures.first.voice2.last.id!, const Pitch(Step.d),
            ChordSymbolKind.minor,
            offset: Fraction(1, 2)),
      ]),
    ]);
    final xml = multiPartToMei(multipart);
    final measures = xml.split('</measure>');
    expect(measures[0], isNot(contains('<harm')));
    expect(measures[1],
        contains('<harm staff="2" layer="2" tstamp="2.5">Dm</harm>'));
    final [actualUpper, actualLower] = multiPartScoreFromMei(xml).parts;
    expect(actualUpper.chordSymbols, isEmpty);
    final chord = actualLower.chordSymbols.single;
    expect(chord.elementId, actualLower.measures.last.voice2.last.id);
    expect(chord.offset, Fraction(1, 8));
  });

  test('MEI keeps a timestamp after the last event of a short layer', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"/></staffGrp>
    </scoreDef>
    <section><measure n="1">
      <staff n="1">
        <layer n="1"><note pname="c" oct="4" dur="1"/></layer>
        <layer n="2"><note pname="e" oct="3" dur="4"/><rest dur="8"/></layer>
      </staff>
      <harm layer="2" tstamp="3.5">G7</harm>
      <harm layer="2" tstamp="5">C</harm>
      <harm layer="3" tstamp="4">F</harm>
      <dynam layer="2" tstamp="3.5">pp</dynam>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    void check(Score score) {
      final chord = score.chordSymbols.single;
      expect(chordName(chord), 'G7');
      expect(chord.elementId, score.measures.single.voice2.last.id);
      expect(chord.offset, Fraction(3, 8));
      expect(score.dynamics, isEmpty);
    }

    final score = scoreFromMei(xml);
    check(score);
    final exported = scoreToMei(score);
    expect(
        exported, contains('<harm staff="1" layer="2" tstamp="3.5">G7</harm>'));
    check(scoreFromMei(exported));
    check(
        scoreFromMei(xml.replaceFirst(' meter.count="4" meter.unit="4"', '')));
  });

  test('multipart MEI moves a chord to trailing silence after a barline', () {
    final upper = Score.simple(
        timeSignature: TimeSignature.fourFour, notes: 'c5:w | d5:w');
    final lower = Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'c3:w ; g3:h | d3:w ; a3:q');
    final multipart = MultiPartScore([
      upper,
      lower.copyWith(chordSymbols: [
        ChordSymbol(lower.measures.first.voice2.single.id!, const Pitch(Step.d),
            ChordSymbolKind.minor,
            offset: Fraction(13, 8), duration: Fraction(1, 8)),
      ]),
    ]);
    final exported = multiPartToMei(multipart);
    final measures = exported.split('</measure>');
    expect(measures[0], isNot(contains('<harm')));
    expect(
        measures[1],
        contains(
            '<harm staff="2" layer="2" tstamp="3.5" dur.metrical="0.5">Dm</harm>'));
    final [actualUpper, actualLower] = multiPartScoreFromMei(exported).parts;
    expect(actualUpper.chordSymbols, isEmpty);
    final chord = actualLower.chordSymbols.single;
    expect(chord.elementId, actualLower.measures.last.voice2.single.id);
    expect(chord.offset, Fraction(5, 8));
    final voiced = playbackTimeline(actualLower, voiceChordSymbols: true)
        .singleWhere((note) => note.chordPitches != null);
    expect(voiced.start, Fraction(13, 8));
    expect(voiced.duration, Fraction(1, 8));
  });

  test('MEI imports figured-bass beats in the indicated staff and layer', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="5" meter.unit="8">
      <staffGrp><staffDef n="1" lines="5"/><staffDef n="2" lines="5"/></staffGrp>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1"><note pname="c" oct="5" dur="2"/></layer></staff>
      <staff n="2">
        <layer n="1"><note pname="e" oct="4" dur="2"/></layer>
        <layer n="2">
          <tuplet num="3" numbase="2">
            <note pname="c" oct="3" dur="8"/><note pname="d" oct="3" dur="8"/><rest dur="8"/>
          </tuplet>
          <note pname="e" oct="3" dur="8"/><note xml:id="bass" pname="g" oct="3" dur="8"/><rest dur="8"/>
        </layer>
      </staff>
      <harm staff="2" layer="2" tstamp="2"><fb><f><rend>6</rend></f><f>4</f></fb></harm>
      <harm staff="2" layer="2" tstamp.ges="2.5"><fb><f>5</f></fb></harm>
      <harm startid="#bass"><fb><f>7</f></fb></harm>
      <harm staff="2" layer="2" tstamp="5"><fb><f>9</f></fb></harm>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';

    void checkFigures(Score score) {
      final layer = score.measures.single.voice2;
      expect(score.chordSymbols, isEmpty);
      expect(score.figuredBass, [
        FiguredBass(layer[1].id!, ['6', '4']),
        FiguredBass(layer[3].id!, ['5']),
        FiguredBass(layer[4].id!, ['7']),
      ]);
    }

    final score = multiPartScoreFromMei(xml);
    expect(score.parts.first.figuredBass, isEmpty);
    checkFigures(score.parts.last);
    final exported = multiPartToMei(score);
    expect(exported, contains('<fb><f>6</f><f>4</f></fb>'));
    final roundTrip = multiPartScoreFromMei(exported);
    expect(roundTrip.parts.first.figuredBass, isEmpty);
    checkFigures(roundTrip.parts.last);
    checkFigures(scoreFromMusicXml(scoreToMusicXml(score.parts.last)));
  });

  test('MEI span timestamps use the meters of both endpoint measures', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"/></staffGrp>
    </scoreDef>
    <section>
      <measure n="1">
        <staff n="1"><layer n="1">
          <note xml:id="first" pname="c" oct="4" dur="4"/>
          <note pname="d" oct="4" dur="4"/><note pname="e" oct="4" dur="2"/>
        </layer></staff>
        <hairpin staff="1" tstamp="2" tstamp2="1m+3" form="cres" place="above"/>
        <hairpin startid="#first" tstamp2="0m+2" form="dim"/>
        <hairpin staff="1" tstamp="1" tstamp2="4m+1" form="cres"/>
        <slur staff="1" tstamp="3" tstamp2="1m+2" curvedir="below"/>
        <slur startid="#first" tstamp2="0m+2" curvedir="above"/>
        <gliss staff="1" tstamp="3" tstamp2="1m+2" lform="wavy"/>
        <gliss startid="#first" tstamp2="0m+2" lform="solid"/>
        <octave staff="1" tstamp="2" tstamp2="1m+1" dis="8" dis.place="below"/>
      </measure>
      <measure n="2">
        <staff n="1"><layer n="1">
          <meterSig count="3" unit="8"/>
          <note pname="f" oct="4" dur="8"/><note pname="g" oct="4" dur="8"/>
          <note pname="a" oct="4" dur="8"/>
        </layer></staff>
      </measure>
    </section>
  </score></mdiv></body></music>
</mei>''';
    final score = scoreFromMei(xml);
    final [first, second] = score.measures;
    expect(score.hairpins, [
      Hairpin(
          first.elements[1].id!, second.elements[2].id!, HairpinType.crescendo,
          above: true),
      Hairpin(
          first.elements[0].id!, first.elements[1].id!, HairpinType.diminuendo),
    ]);
    expect(score.slurs, [
      Slur(first.elements[2].id!, second.elements[1].id!,
          placement: SlurPlacement.below),
      Slur(first.elements[0].id!, first.elements[1].id!,
          placement: SlurPlacement.above),
    ]);
    expect(score.glissandos, [
      Glissando(first.elements[2].id!, second.elements[1].id!),
    ]);
    expect(score.portamentos, [
      Portamento(first.elements[0].id!, first.elements[1].id!),
    ]);
    expect(score.ottavas, [
      Ottava(first.elements[1].id!, second.elements[0].id!, down: true),
    ]);
    final imported = scoreFromMei(scoreToMei(score));
    expect(imported.hairpins, score.hairpins);
    expect(imported.slurs, score.slurs);
    expect(imported.glissandos, score.glissandos);
    expect(imported.portamentos, score.portamentos);
    expect(imported.ottavas, score.ottavas);
    expect(scoreToBraille(imported), scoreToBraille(score));
  });

  test('MEI imports timed trill lines and keeps upper accidentals', () {
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="2" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5"/></staffGrp>
    </scoreDef>
    <section>
      <measure n="1">
        <staff n="1"><layer n="1">
          <note pname="c" oct="4" dur="4"/>
          <note xml:id="short" pname="d" oct="4" dur="4"/>
        </layer></staff>
        <trill staff="1" tstamp="1" tstamp2="1m+1" accidupper="ff"/>
        <trill startid="#short" accidupper="n"/>
      </measure>
      <measure n="2">
        <staff n="1"><layer n="1"><note pname="e" oct="4" dur="2"/></layer></staff>
      </measure>
    </section>
  </score></mdiv></body></music>
</mei>''';
    final score = scoreFromMei(xml);
    final [first, second] = score.measures;
    expect((first.elements.first as NoteElement).ornament, isNull);
    expect(
        (first.elements.last as NoteElement).ornament, Ornament.trillNatural);
    expect(score.trillExtensions, [
      TrillExtension(first.elements.first.id!, second.elements.first.id!,
          auxiliaryAlter: -2),
    ]);
    final written = scoreToMei(score);
    expect(written, contains('endid="#e2" accidupper="ff"'));
    expect(written, contains('<trill startid="#e1" accidupper="n"/>'));
    expect(scoreFromMei(written), score);
    expect(scoreToBraille(score), contains('⠣⠣⠖'));
  });

  test('MEI writes one trill control when an ornament starts the extension',
      () {
    final first = NoteElement.note(const Pitch(Step.c), NoteDuration.quarter,
        id: 'a', ornament: Ornament.trillSharp);
    final second =
        NoteElement.note(const Pitch(Step.d), NoteDuration.quarter, id: 'b');
    final score = Score(
      clef: Clef.treble,
      measures: [
        Measure([first]),
        Measure([second])
      ],
      trillExtensions: const [TrillExtension('a', 'b')],
    );
    final xml = scoreToMei(score);
    expect('<trill '.allMatches(xml), hasLength(1));
    expect(xml, contains('<trill startid="#a" endid="#b" accidupper="s"/>'));
  });

  test('exact round-trip: ties across a barline', () {
    final source = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'c4:h~ c4:h~ | c4:w',
    );
    expect(scoreFromMei(scoreToMei(source)), source);
  });

  test('exact round-trip: mid-score clef / key / time changes', () {
    final source = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'c4:q d4 e4 f4 | !clef=bass !key=3 !time=3/4 c3:q d3 e3',
    );
    expect(scoreFromMei(scoreToMei(source)), source);
  });

  test('exact round-trip: common time (MEI keeps the symbol)', () {
    final source = Score.simple(
      timeSignature: TimeSignature.commonTime,
      notes: 'c4:w',
    );
    final back = scoreFromMei(scoreToMei(source));
    expect(back.timeSignature, TimeSignature.commonTime); // symbol preserved
    expect(back, source);
  });

  test('exact round-trip: additive meter', () {
    final source = Score.simple(
      timeSignature: TimeSignature.additive([3, 2], 8),
      notes: 'c4:e d4 e4 f4 g4',
    );
    final back = scoreFromMei(scoreToMei(source));
    expect(back.timeSignature, TimeSignature.additive([3, 2], 8));
  });

  test('exact round-trip: pickup measure', () {
    final source = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'g4:q | c5:q d5 e5 f5 | g5:w',
    );
    expect(source.measures.first.pickup, isTrue);
    final back = scoreFromMei(scoreToMei(source));
    expect(back.measures.first.pickup, isTrue);
    expect(back, source);
  });

  test('enharmonic spelling survives via accid.ges (C# stays C#, not Db)', () {
    final source = Score.simple(notes: 'c#4:q db4:q');
    final names = scoreFromMei(scoreToMei(source))
        .measures
        .single
        .elements
        .whereType<NoteElement>()
        .map((n) => n.pitches.single.toString())
        .toList();
    expect(names, ['C#4', 'Db4']);
  });

  test('reads a hand-written MEI document (real-file shape)', () {
    const mei = '''
<?xml version="1.0" encoding="UTF-8"?>
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <meiHead><fileDesc><titleStmt><title>x</title></titleStmt></fileDesc></meiHead>
  <music><body><mdiv><score>
    <scoreDef keysig="1s" meter.count="3" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5" clef.shape="G" clef.line="2"/></staffGrp>
    </scoreDef>
    <section>
      <measure n="1"><staff n="1"><layer n="1">
        <note pname="c" oct="4" dur="4"/>
        <rest dur="4"/>
        <note pname="f" oct="4" dur="8" dots="1" accid.ges="s"/>
        <chord dur="8"><note pname="g" oct="4"/><note pname="b" oct="4"/></chord>
      </layer></staff></measure>
    </section>
  </score></mdiv></body></music>
</mei>''';
    final score = scoreFromMei(mei);
    expect(score.clef, Clef.treble);
    expect(score.keySignature.fifths, 1);
    expect(score.timeSignature, TimeSignature.threeFour);
    final elements = score.measures.single.elements;
    expect(elements, hasLength(4));
    expect((elements[0] as NoteElement).pitches.single, const Pitch(Step.c));
    expect(elements[1], isA<RestElement>());
    expect((elements[2] as NoteElement).pitches.single,
        const Pitch(Step.f, alter: 1));
    expect(
        elements[2].duration, const NoteDuration(DurationBase.eighth, dots: 1));
    expect((elements[3] as NoteElement).pitches, hasLength(2));
  });

  group('multi-staff (staffSystemFromMei)', () {
    const quartet = '''
<?xml version="1.0" encoding="UTF-8"?>
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <meiHead><fileDesc><titleStmt><title>x</title></titleStmt></fileDesc></meiHead>
  <music><body><mdiv><score>
    <scoreDef keysig="0" meter.count="4" meter.unit="4">
      <staffGrp symbol="bracket">
        <staffDef n="1" lines="5" clef.shape="G" clef.line="2" label="Violin"/>
        <staffDef n="2" lines="5" clef.shape="C" clef.line="3" label="Viola"/>
        <staffDef n="3" lines="5" clef.shape="F" clef.line="4" label="Cello"/>
      </staffGrp>
    </scoreDef>
    <section>
      <measure n="1">
        <staff n="1"><layer n="1"><note pname="c" oct="5" dur="1"/></layer></staff>
        <staff n="2"><layer n="1"><note pname="e" oct="4" dur="1"/></layer></staff>
        <staff n="3"><layer n="1"><note pname="c" oct="3" dur="1"/></layer></staff>
      </measure>
      <measure n="2">
        <staff n="1"><layer n="1"><note pname="d" oct="5" dur="1"/></layer></staff>
        <staff n="2"><layer n="1"><note pname="f" oct="4" dur="1"/></layer></staff>
        <staff n="3"><layer n="1"><note pname="d" oct="3" dur="1"/></layer></staff>
      </measure>
    </section>
  </score></mdiv></body></music>
</mei>''';

    test('reads every staffDef into an aligned staff, in order', () {
      final sys = staffSystemFromMei(quartet);
      expect(sys.staves, hasLength(3));
      expect(sys.staves[0].clef, Clef.treble);
      expect(sys.staves[1].clef, Clef.alto);
      expect(sys.staves[2].clef, Clef.bass);
      // Each staff read its own <staff n="…"> content across both measures.
      expect(sys.staves[0].measures, hasLength(2));
      expect(
          (sys.staves[0].measures.first.elements.single as NoteElement)
              .pitches
              .single
              .octave,
          5);
      expect(
          (sys.staves[2].measures.first.elements.single as NoteElement)
              .pitches
              .single
              .octave,
          3);
    });

    test('per-staff instrument labels and disjoint id spaces', () {
      final sys = staffSystemFromMei(quartet);
      expect(sys.staves[0].metadata.instrument, 'Violin');
      expect(sys.staves[2].metadata.instrument, 'Cello');
      // Ids do not collide across staves.
      final id0 = sys.staves[0].measures.first.elements.single.id;
      final id2 = sys.staves[2].measures.first.elements.single.id;
      expect(id0, isNot(id2));
    });

    test('a staffGrp symbol becomes a bracket over its staves', () {
      final sys = staffSystemFromMei(quartet);
      expect(sys.brackets,
          contains(const StaffBracket(0, 2, kind: StaffBracketKind.bracket)));
    });

    test('multiPartScoreFromMei bridges into a paginating document', () {
      final doc = multiPartScoreFromMei(quartet);
      expect(doc.parts, hasLength(3));
      expect(doc.measureCount, 2);
      expect(doc.effectiveBarlineGroups, const [BarlineGroup(0, 2)]);
    });

    test('a single-staff document still yields a one-staff system', () {
      final sys = staffSystemFromMei('''
<?xml version="1.0" encoding="UTF-8"?>
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <meiHead><fileDesc><titleStmt><title>x</title></titleStmt></fileDesc></meiHead>
  <music><body><mdiv><score>
    <scoreDef keysig="0" meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5" clef.shape="G" clef.line="2"/></staffGrp>
    </scoreDef>
    <section>
      <measure n="1"><staff n="1"><layer n="1">
        <note pname="c" oct="4" dur="1"/>
      </layer></staff></measure>
    </section>
  </score></mdiv></body></music>
</mei>''');
      expect(sys.staves, hasLength(1));
      expect(sys.staves.single.clef, Clef.treble);
    });
  });

  test('keysig strings map to fifths (2s → +2, 3f → -3, 0 → 0)', () {
    expect(meiKeySig(const KeySignature(2)), '2s');
    expect(meiKeySig(const KeySignature(-3)), '3f');
    expect(meiKeySig(const KeySignature(0)), '0');
  });

  test('rejects a non-MEI document', () {
    expect(() => scoreFromMei('<score-partwise/>'), throwsFormatException);
  });

  test('round-trips a slur (re-anchored across regenerated ids)', () {
    final source = Score(
      clef: Clef.treble,
      measures: [
        Measure([
          NoteElement(
              pitches: [const Pitch(Step.c, octave: 4)],
              duration: NoteDuration.quarter,
              id: 'a'),
          NoteElement(
              pitches: [const Pitch(Step.d, octave: 4)],
              duration: NoteDuration.quarter,
              id: 'b'),
          NoteElement(
              pitches: [const Pitch(Step.e, octave: 4)],
              duration: NoteDuration.quarter,
              id: 'c'),
        ]),
      ],
      slurs: const [Slur('a', 'c')],
    );
    final xml = scoreToMei(source);
    expect(xml, contains('<slur startid="#a" endid="#c"/>'));
    final back = scoreFromMei(xml);
    expect(back.slurs.length, 1);
    final ids = back.measures.single.elements.map((e) => e.id).toList();
    expect(back.slurs.single.startId, ids.first);
    expect(back.slurs.single.endId, ids.last);
  });

  test('round-trips grace notes (write <note grace> then read back)', () {
    final source = Score(clef: Clef.treble, measures: [
      Measure([
        NoteElement(
            pitches: [const Pitch(Step.c, octave: 5)],
            duration: NoteDuration.quarter,
            graceNotes: [const Pitch(Step.b, octave: 4)],
            id: 'a'),
        NoteElement(
            pitches: [const Pitch(Step.d, octave: 5)],
            duration: NoteDuration.quarter,
            graceNotes: [const Pitch(Step.e, octave: 5)],
            graceStyle: GraceStyle.appoggiatura,
            id: 'b'),
      ]),
    ]);
    final mei = scoreToMei(source);
    expect(mei, contains('grace="unacc"'));
    expect(mei, contains('grace="acc"'));
    final notes =
        scoreFromMei(mei).measures.single.elements.cast<NoteElement>();
    expect(notes.first.graceNotes.single, const Pitch(Step.b, octave: 4));
    expect(notes.first.graceStyle, GraceStyle.acciaccatura);
    expect(notes.last.graceNotes.single, const Pitch(Step.e, octave: 5));
    expect(notes.last.graceStyle, GraceStyle.appoggiatura);
  });

  test('round-trips a tuplet (<tuplet num numbase>)', () {
    final source = Score(
      clef: Clef.treble,
      measures: [
        Measure([
          for (final s in ['c', 'd', 'e'])
            NoteElement(
                pitches: [Pitch(Step.values.byName(s), octave: 5)],
                duration: NoteDuration.eighth,
                id: s),
        ], tuplets: const [
          TupletSpan(0, 2, actual: 3, normal: 2)
        ]),
      ],
    );
    final xml = scoreToMei(source);
    expect(xml, contains('<tuplet num="3" numbase="2">'));
    expect(scoreFromMei(xml).measures.single.tuplets,
        const [TupletSpan(0, 2, actual: 3, normal: 2)]);
  });

  // A minimal MEI wrapper around one measure body (staff 1 / layer 1).
  String meiWith(String layerBody,
          {String? extraSection, String? extraChild}) =>
      '''
<mei xmlns="http://www.music-encoding.org/ns/mei">
 <music><body><mdiv><score>
  <scoreDef><staffGrp><staffDef n="1" clef.shape="G" clef.line="2"/></staffGrp></scoreDef>
  <section>
   <measure n="1"><staff n="1"><layer n="1">$layerBody</layer></staff>${extraChild ?? ''}</measure>
  </section>${extraSection ?? ''}
 </score></mdiv></body></music>
</mei>''';

  test('reads notes inside a <beam> (they are not dropped)', () {
    // Beams are visual grouping only — Baroque scores are almost entirely
    // beamed, so dropping beamed notes lost ~90% of the music (hardening G14).
    final xml = meiWith('<beam>'
        '<note pname="c" oct="5" dur="8"/><note pname="d" oct="5" dur="8"/>'
        '<note pname="e" oct="5" dur="8"/><note pname="f" oct="5" dur="8"/>'
        '</beam>');
    final notes = scoreFromMei(xml)
        .measures
        .single
        .elements
        .whereType<NoteElement>()
        .toList();
    expect(notes, hasLength(4));
    expect(notes.map((n) => n.pitches.single.step.name), ['c', 'd', 'e', 'f']);
  });

  test('reads notes inside a <beam> nested in a <beam>', () {
    final xml = meiWith('<beam><note pname="c" oct="5" dur="8"/>'
        '<beam><note pname="d" oct="5" dur="16"/>'
        '<note pname="e" oct="5" dur="16"/></beam></beam>');
    expect(
        scoreFromMei(xml)
            .measures
            .single
            .elements
            .whereType<NoteElement>()
            .length,
        3);
  });

  test('folds a <note grace> into the next note, not a full note', () {
    // A grace note must ornament the following principal note, not occupy the
    // measure as a full-duration note (which over-fills the bar — hardening
    // G16). MEI grace="unacc" = acciaccatura, "acc" = appoggiatura.
    final xml = meiWith(
      '<note grace="unacc" pname="b" oct="4" dur="16"/>'
      '<note pname="c" oct="5" dur="4"/>'
      '<note grace="acc" pname="d" oct="5" dur="16"/>'
      '<note pname="e" oct="5" dur="4"/>',
    );
    final notes = scoreFromMei(xml)
        .measures
        .single
        .elements
        .whereType<NoteElement>()
        .toList();
    // Two principal notes only; the graces are attached, not standalone.
    expect(notes, hasLength(2));
    expect(notes[0].pitches.single.step.name, 'c');
    expect(notes[0].graceNotes.single.step.name, 'b');
    expect(notes[0].graceStyle, GraceStyle.acciaccatura);
    expect(notes[1].pitches.single.step.name, 'e');
    expect(notes[1].graceNotes.single.step.name, 'd');
    expect(notes[1].graceStyle, GraceStyle.appoggiatura);
  });

  test('applies a <tupletSpan> control event (by note id) as a tuplet', () {
    // Professionally-encoded MEI expresses tuplets as a <tupletSpan> referencing
    // its first/last note by id, not a wrapping <tuplet> — without this the
    // notes keep their nominal, unscaled duration (hardening G17).
    final xml = meiWith(
      '<note xml:id="n1" pname="c" oct="5" dur="8"/>'
      '<note xml:id="n2" pname="d" oct="5" dur="8"/>'
      '<note xml:id="n3" pname="e" oct="5" dur="8"/>',
      extraChild: '<tupletSpan staff="1" num="3" numbase="2" '
          'startid="#n1" endid="#n3"/>',
    );
    final m = scoreFromMei(xml).measures.single;
    expect(m.tuplets, hasLength(1));
    expect(m.tuplets.single.startIndex, 0);
    expect(m.tuplets.single.endIndex, 2);
    expect(m.tuplets.single.actual, 3);
    expect(m.tuplets.single.normal, 2);
    // The tuplet scales the three eighths to 1/3 quarter each (effective dur).
    expect(m.effectiveDurationAt(0).toDouble(), closeTo(1 / 12, 1e-9));
  });

  test('a tuplet stated twice (<tuplet> AND <tupletSpan>) is read once', () {
    // The MEI sample encodings' Schubert "Lindenbaum" wraps a triplet in a
    // <tuplet> and also names it with a <tupletSpan> over the same notes. Both
    // became tuplets, overlapping — invalid in the model, so layout threw.
    final xml = meiWith(
      '<tuplet num="3" numbase="2">'
      '<note xml:id="n1" pname="c" oct="5" dur="8"/>'
      '<note xml:id="n2" pname="d" oct="5" dur="8"/>'
      '<note xml:id="n3" pname="e" oct="5" dur="8"/>'
      '</tuplet>',
      extraChild: '<tupletSpan staff="1" num="3" numbase="2" '
          'startid="#n1" endid="#n3"/>',
    );
    final tuplets = scoreFromMei(xml).measures.single.tuplets;
    expect(tuplets, hasLength(1), reason: 'one triplet, not two overlapping');
    expect((tuplets.single.startIndex, tuplets.single.endIndex), (0, 2));
  });

  test('reads measures from every <section>, not just the first', () {
    // A chorale commonly has one <section> per verse; reading only the first
    // dropped every later verse (hardening G15).
    final xml = meiWith(
      '<note pname="c" oct="5" dur="4"/>',
      extraSection: '<section>'
          '<measure n="2"><staff n="1"><layer n="1">'
          '<note pname="d" oct="5" dur="4"/></layer></staff></measure>'
          '</section>'
          '<section>'
          '<measure n="3"><staff n="1"><layer n="1">'
          '<note pname="e" oct="5" dur="4"/></layer></staff></measure>'
          '</section>',
    );
    expect(scoreFromMei(xml).measures, hasLength(3));
  });

  test('a staff absent from a measure reads empty, not another staff (G19)',
      () {
    // Two staves; measure 2 omits <staff n="2">. Staff 2 must read an empty
    // bar there, not fall back to staff 1's notes (which duplicated them).
    const xml = '''
<mei xmlns="http://www.music-encoding.org/ns/mei">
 <music><body><mdiv><score>
  <scoreDef><staffGrp>
    <staffDef n="1" clef.shape="G" clef.line="2"/>
    <staffDef n="2" clef.shape="F" clef.line="4"/>
  </staffGrp></scoreDef>
  <section>
   <measure n="1">
     <staff n="1"><layer n="1"><note pname="c" oct="5" dur="4"/></layer></staff>
     <staff n="2"><layer n="1"><note pname="c" oct="3" dur="4"/></layer></staff>
   </measure>
   <measure n="2">
     <staff n="1"><layer n="1"><note pname="d" oct="5" dur="4"/></layer></staff>
   </measure>
  </section>
 </score></mdiv></body></music>
</mei>''';
    final sys = staffSystemFromMei(xml);
    expect(sys.staves, hasLength(2));
    final bass = sys.staves[1];
    // Staff 2: C3 in bar 1, and NO notes in bar 2 (not a duplicate of the D5).
    expect(
        bass.measures[0].elements
            .whereType<NoteElement>()
            .single
            .pitches
            .single,
        const Pitch(Step.c, octave: 3));
    expect(bass.measures[1].elements.whereType<NoteElement>(), isEmpty);
  });

  test('an ornament on a note with no id still round-trips', () {
    // Regression: the ornament control event needs a startid, so the writer
    // skipped it when the note had no xml:id — silently dropping the ornament.
    // The writer now gives an ornamented, id-less note a deterministic
    // position-derived id and anchors the control event to it.
    NoteElement orn(Step s, Ornament o) => NoteElement(
          pitches: [Pitch(s, octave: 4)],
          duration: const NoteDuration(DurationBase.half),
          ornament: o,
        );
    final score = Score(
      clef: Clef.treble,
      measures: [
        Measure([orn(Step.c, Ornament.trill), orn(Step.d, Ornament.mordent)]),
      ],
    );
    final notes = scoreFromMei(scoreToMei(score))
        .measures
        .first
        .elements
        .whereType<NoteElement>()
        .toList();
    // Both ornaments survive AND land on the right note (distinct anchors).
    expect(notes[0].ornament, Ornament.trill);
    expect(notes[1].ornament, Ornament.mordent);
  });

  test('multiPartToMei keeps every part (not just the first)', () {
    NoteElement note(Step s, int o, {String? id, Ornament? orn}) => NoteElement(
          pitches: [Pitch(s, octave: o)],
          duration: const NoteDuration(DurationBase.whole),
          id: id,
          ornament: orn,
        );
    final flute = Score(
      clef: Clef.treble,
      dynamics: [const DynamicMarking('f0', DynamicLevel.ff)],
      measures: [
        Measure([note(Step.g, 4, id: 'f0', orn: Ornament.trill)]),
        Measure([note(Step.a, 4)]),
      ],
    );
    final cello = Score(
      clef: Clef.bass,
      lyrics: const [Lyric('c0', 'la')],
      measures: [
        Measure([note(Step.c, 3, id: 'c0')]),
        Measure([note(Step.d, 3)]),
      ],
    );
    final back =
        multiPartScoreFromMei(multiPartToMei(MultiPartScore([flute, cello])));
    expect(back.parts, hasLength(2), reason: 'both parts survive');
    expect(back.parts.map((p) => p.clef).toSet(), {Clef.treble, Clef.bass},
        reason: 'each part keeps its own clef');
    final notes = back.parts
        .expand((p) => p.measures.expand((m) => m.elements))
        .whereType<NoteElement>()
        .toList();
    expect(notes, hasLength(4), reason: 'all four notes across both parts');
    // Per-part markings survive with part-prefixed ids (no cross-part clash).
    expect(notes.any((n) => n.ornament == Ornament.trill), isTrue);
    expect(back.parts.any((p) => p.dynamics.isNotEmpty), isTrue);
    expect(back.parts.any((p) => p.lyrics.isNotEmpty), isTrue);
  });
}
