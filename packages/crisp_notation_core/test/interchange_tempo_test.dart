import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Score-model lacuna implemented: a structured metronome mark (`Tempo` — bpm +
/// beat unit + dots) is now a first-class `Score` field. A quarter-note tempo
/// round-trips through every reader; the beat unit/dots survive where the
/// format encodes them (MusicXML/MEI/LilyPond). kern (`*MM`) and MuseScore
/// (`<tempo>`) store a quarter-note-per-minute equivalent, so only quarter-beat
/// tempi round-trip through them exactly (documented).
void main() {
  group('MusicXML <sound tempo>', _soundTempoTests);

  final plain = Score.simple(notes: 'c4:q d4', tempo: const Tempo(120));
  final dotted = Score.simple(
    notes: 'c4:q d4',
    tempo: const Tempo(80, dots: 1),
  );

  test('quarter-note tempo round-trips through every reader', () {
    const t = Tempo(120);
    expect(scoreFromMusicXml(scoreToMusicXml(plain)).tempo, t);
    expect(scoreFromMei(scoreToMei(plain)).tempo, t);
    expect(scoreFromMscx(scoreToMscx(plain)).tempo, t);
    expect(scoreFromKern(scoreToKern(plain)).tempo, t);
  });

  test('MusicXML and MEI keep a dotted-quarter beat unit', () {
    const t = Tempo(80, dots: 1);
    expect(scoreFromMusicXml(scoreToMusicXml(dotted)).tempo, t);
    expect(scoreFromMei(scoreToMei(dotted)).tempo, t);
  });

  test('MEI timestamps follow a changed meter and distinguish hidden tempos',
      () {
    final source = Score.simple(
      notes: 'c4:w | d4:h.',
      tempo: const Tempo(122.5, printed: false),
      timeSignature: TimeSignature.fourFour,
    );
    final changes = [
      InlineTempoChange(Fraction(1, 32), const Tempo(60, printed: false)),
      InlineTempoChange(Fraction(3, 16),
          const Tempo(70, beatUnit: DurationBase.eighth, dots: 1)),
    ];
    final score = source.copyWith(measures: [
      source.measures.first,
      source.measures.last.copyWith(
        timeChange: const TimeSignature(6, 8),
        inlineTempos: changes,
      ),
    ]);
    final mei = scoreToMei(score);
    expect(mei, contains('<tempo tstamp="1.25" midi.bpm="60"/>'));
    expect(
        mei,
        contains(
            '<tempo tstamp="2.5" mm="70" mm.unit="8" mm.dots="1" midi.bpm="52.5">'));
    expect(mei, contains('glyph.name="metNote8thUp"'));
    final restored = scoreFromMei(mei);
    expect(restored.tempo, source.tempo);
    expect(restored.measures.last.inlineTempos, changes);
  });

  test('MEI preserves a tempo anchored to a tuplet note on a lower staff', () {
    const mei = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4" mm="120">
      <staffGrp><staffDef n="1" lines="5"/><staffDef n="2" lines="5"/></staffGrp>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1"><note pname="c" oct="5" dur="1"/></layer></staff>
      <staff n="2"><layer n="1">
        <tuplet num="3" numbase="2">
          <note pname="c" oct="4" dur="8"/>
          <note xml:id="beat" pname="d" oct="4" dur="8"/>
          <note pname="e" oct="4" dur="8"/>
        </tuplet>
        <note pname="f" oct="4" dur="2" dots="1"/>
      </layer></staff>
      <tempo startid="#beat" staff="1" mm="60" mm.unit="4"/>
    </measure></section>
  </score></mdiv></body></music>
</mei>
''';
    final expected = [
      InlineTempoChange(Fraction(1, 12), const Tempo(60)),
    ];
    final multipart = multiPartScoreFromMei(mei);
    final top = multipart.parts.first;
    final exported = multiPartToMei(MultiPartScore([
      top.copyWith(measures: [
        top.measures.single.copyWith(inlineTempos: []),
      ]),
      multipart.parts.last,
    ]));
    expect(RegExp(r'<tempo ').allMatches(exported), hasLength(1));
    expect(exported, contains('<tempo startid="#p1_'));
    for (final score in [
      ...multipart.parts,
      ...multiPartScoreFromMei(exported).parts,
      scoreFromMei(mei),
      scoreFromMei(exported),
    ]) {
      expect(score.measures.single.inlineTempos, expected);
      expect(tempoMapOf(score).secondsAt(Fraction(1, 4)), closeTo(5 / 6, 1e-9));
    }
  });

  test('MEI reads a gestural timestamp and microseconds per quarter note', () {
    final score = scoreFromMei('''
<mei><music><body><mdiv><score>
  <scoreDef meter.count="4" meter.unit="4" mm="120"/>
  <section><measure n="1">
    <staff n="1"><layer n="1"><note pname="d" oct="4" dur="1"/></layer></staff>
    <tempo tstamp.ges="2.5" midi.mspb="1000000"/>
  </measure></section>
</score></mdiv></body></music></mei>
''');
    expect(score.measures.single.inlineTempos,
        [InlineTempoChange(Fraction(3, 8), const Tempo(60, printed: false))]);
  });

  test('LilyPond emits a tempo mark', () {
    expect(scoreToLilyPond(plain), contains('\\tempo 4 = 120'));
    expect(scoreToLilyPond(dotted), contains('\\tempo 4. = 80'));
  });

  test('no tempo round-trips as null through every reader', () {
    final none = Score.simple(notes: 'c4:q');
    for (final back in [
      scoreFromMusicXml(scoreToMusicXml(none)),
      scoreFromMei(scoreToMei(none)),
      scoreFromMscx(scoreToMscx(none)),
      scoreFromKern(scoreToKern(none)),
    ]) {
      expect(back.tempo, isNull);
    }
  });
}

/// MusicXML states a tempo two independent ways: `<metronome>` is the mark the
/// score PRINTS, `<sound tempo="…">` is what a player should do. The reader used
/// to look only at `<metronome>`, so a file carrying just the playback attribute
/// — which plenty of exporters write, with no printed mark — imported with no
/// tempo at all.
///
/// Round-trip tests could never catch it: our own writer emits BOTH, so our own
/// files always read back fine. Only other tools' files were affected.
void _soundTempoTests() {
  /// A one-note part whose single `<direction>` is [direction].
  String docWith(String direction, {String extraMeasures = ''}) => '''
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="3.1">
  <part-list><score-part id="P1"><part-name>P</part-name></score-part></part-list>
  <part id="P1">
    <measure number="1">
      <attributes><divisions>1</divisions>
        <key><fifths>0</fifths></key>
        <clef><sign>G</sign><line>2</line></clef>
      </attributes>
      $direction
      <note><pitch><step>C</step><octave>4</octave></pitch>
        <duration>4</duration><type>whole</type></note>
    </measure>$extraMeasures
  </part>
</score-partwise>
''';

  test('<sound tempo> alone is read as the initial tempo', () {
    final score = scoreFromMusicXml(
      docWith('<direction><sound tempo="132"/></direction>'),
    );
    expect(score.tempo, isNotNull, reason: '<sound tempo> was ignored');
    expect(score.tempo!.quarterBpm, closeTo(132, 1e-9));
  });

  test('a printed <metronome> wins when a file carries both', () {
    // They can legitimately disagree — a swing mark printed as quarter=120 while
    // playback is told 96 — and the score should read as what it PRINTS.
    final score = scoreFromMusicXml(
      docWith('''
      <direction placement="above">
        <direction-type><metronome>
          <beat-unit>quarter</beat-unit><per-minute>120</per-minute>
        </metronome></direction-type>
        <sound tempo="96"/>
      </direction>'''),
    );
    expect(score.tempo!.quarterBpm, closeTo(120, 1e-9));
  });

  test('a <sound> with no tempo attribute is not a tempo', () {
    // <sound> also carries dynamics, coda jumps, damper pedal…
    final score = scoreFromMusicXml(
      docWith('<direction><sound dynamics="70"/></direction>'),
    );
    expect(score.tempo, isNull);
  });

  test('a nonsense or non-positive tempo is ignored, not imported as 0', () {
    for (final bad in ['0', '-40', 'presto']) {
      final score = scoreFromMusicXml(
        docWith('<direction><sound tempo="$bad"/></direction>'),
      );
      expect(score.tempo, isNull, reason: 'tempo="$bad"');
    }
  });

  test(
    '<sound tempo> in a later measure is a tempo CHANGE, not the initial',
    () {
      // Same rule the metronome path already follows: measure 0 sets the score
      // tempo, anything later is that measure's change.
      final score = scoreFromMusicXml(
        docWith(
          '<direction><sound tempo="100"/></direction>',
          extraMeasures: '''
    <measure number="2">
      <direction><sound tempo="60"/></direction>
      <note><pitch><step>D</step><octave>4</octave></pitch>
        <duration>4</duration><type>whole</type></note>
    </measure>''',
        ),
      );
      expect(score.tempo!.quarterBpm, closeTo(100, 1e-9));
      expect(score.measures.length, 2);
      expect(score.measures[1].tempoChange, isNotNull);
      expect(score.measures[1].tempoChange!.quarterBpm, closeTo(60, 1e-9));
    },
  );

  test('a score with only a later <sound tempo> keeps it as a change', () {
    // The bug the metronome path had already been fixed for: a change in a
    // score with no initial tempo must not be relocated to bar 1.
    final score = scoreFromMusicXml(
      docWith(
        '',
        extraMeasures: '''
    <measure number="2">
      <direction><sound tempo="60"/></direction>
      <note><pitch><step>D</step><octave>4</octave></pitch>
        <duration>4</duration><type>whole</type></note>
    </measure>''',
      ),
    );
    expect(score.tempo, isNull, reason: 'relocated a change to bar 1');
    expect(score.measures[1].tempoChange!.quarterBpm, closeTo(60, 1e-9));
  });

  test('our own writer still round-trips (it emits both)', () {
    final s = Score.simple(notes: 'c4:q d4', tempo: const Tempo(96));
    expect(scoreFromMusicXml(scoreToMusicXml(s)).tempo, const Tempo(96));
  });
}
