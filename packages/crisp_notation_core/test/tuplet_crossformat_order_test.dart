// Two tuplet details every codec must agree on, found sweeping corpus
// MuseScore and kern files:
//
// - A mid-bar clef after a triplet stands where the triplet ENDS. Writers
//   and readers that timed it by written values put it before the triplet's
//   last note (MEI, MuseScore) or read it back there (LilyPond).
// - A duplet inside a triplet over the same notes stays one: the outer one
//   closes last, and readers listed it after the inner, so it read back as
//   a triplet inside a duplet.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

final _codecs = <String, (String Function(Score), Score Function(String))>{
  'MusicXML': (scoreToMusicXml, (x) => scoreFromMusicXml(x)),
  'MuseScore': (scoreToMscx, (x) => scoreFromMscx(x)),
  'MEI': (scoreToMei, (x) => scoreFromMei(x)),
  'LilyPond': (scoreToLilyPond, (x) => scoreFromLilyPond(x)),
  'kern': (scoreToKern, (x) => scoreFromKern(x)),
  'ABC': (scoreToAbc, (x) => scoreFromAbc(x)),
};

void main() {
  final triplet = Score.simple(
      timeSignature: const TimeSignature(2, 4), notes: 'c4:e d4:e e4:e g3:q');
  final bar = triplet.measures.first.copyWith(
    tuplets: const [TupletSpan(0, 2, actual: 3, normal: 2)],
    inlineClefs: [InlineClefChange(Fraction(1, 4), Clef.bass)],
  );
  final withClef = triplet.copyWith(measures: [bar]);

  final nested = Score.simple(
      timeSignature: const TimeSignature(2, 4), notes: 'c4:q d4:e e4:e');
  final duplet = nested.copyWith(measures: [
    nested.measures.first.copyWith(tuplets: const [
      TupletSpan(1, 2, actual: 3, normal: 2),
      TupletSpan(1, 2, actual: 2, normal: 3),
    ]),
  ]);

  // Files written by other programs, the clef after the triplet's last note.
  test('MEI reads a clef after a triplet where the triplet ends', () {
    final s = scoreFromMei('''
<mei xmlns="http://www.music-encoding.org/ns/mei"><music><body><mdiv><score>
<scoreDef meter.count="2" meter.unit="4"><staffGrp><staffDef n="1" lines="5" clef.shape="G" clef.line="2"/></staffGrp></scoreDef>
<section><measure n="1"><staff n="1"><layer n="1">
<tuplet num="3" numbase="2"><note dur="8" pname="c" oct="4"/><note dur="8" pname="d" oct="4"/><note dur="8" pname="e" oct="4"/></tuplet>
<clef shape="F" line="4"/><note dur="4" pname="g" oct="3"/>
</layer></staff></measure></section></score></mdiv></body></music></mei>''');
    expect(s.measures.first.inlineClefs, bar.inlineClefs);
  });

  test('MuseScore reads a clef after a triplet where the triplet ends', () {
    final s = scoreFromMscx('''
<museScore version="4.20"><Score><Part><Staff id="1"/></Part>
<Staff id="1"><Measure><voice>
<TimeSig><sigN>2</sigN><sigD>4</sigD></TimeSig>
<Tuplet><normalNotes>2</normalNotes><actualNotes>3</actualNotes><baseNote>eighth</baseNote></Tuplet>
<Chord><durationType>eighth</durationType><Note><pitch>60</pitch><tpc>14</tpc></Note></Chord>
<Chord><durationType>eighth</durationType><Note><pitch>62</pitch><tpc>16</tpc></Note></Chord>
<Chord><durationType>eighth</durationType><Note><pitch>64</pitch><tpc>18</tpc></Note></Chord>
<endTuplet/>
<Clef><concertClefType>F</concertClefType><transposingClefType>F</transposingClefType></Clef>
<Chord><durationType>quarter</durationType><Note><pitch>55</pitch><tpc>15</tpc></Note></Chord>
</voice></Measure></Staff></Score></museScore>''');
    expect(s.measures.first.inlineClefs, bar.inlineClefs);
  });

  for (final MapEntry(key: name, value: (write, read)) in _codecs.entries) {
    if (name != 'ABC') {
      test('$name keeps a clef after a triplet where the triplet ends', () {
        expect(
            read(write(withClef)).measures.first.inlineClefs, bar.inlineClefs);
      });
    }
    if (name != 'kern') {
      test('$name keeps a duplet inside a triplet over the same notes', () {
        expect(read(write(duplet)).measures.first.tuplets,
            duplet.measures.first.tuplets);
      });
    }
  }
}
