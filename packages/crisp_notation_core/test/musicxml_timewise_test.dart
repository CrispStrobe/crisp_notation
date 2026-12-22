// `score-timewise` MusicXML: measures hold parts instead of parts holding
// measures. The readers accepted only `score-partwise` and threw on the rest.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

const _attributes = '<attributes><divisions>1</divisions>'
    '<key><fifths>-1</fifths></key>'
    '<time><beats>2</beats><beat-type>4</beat-type></time>'
    '<clef><sign>G</sign><line>2</line></clef></attributes>';

String _note(String step, int octave) =>
    '<note><pitch><step>$step</step><octave>$octave</octave></pitch>'
    '<duration>1</duration><voice>1</voice><type>quarter</type></note>';

const _partList = '<part-list>'
    '<score-part id="P1"><part-name>Flute</part-name></score-part>'
    '<score-part id="P2"><part-name>Oboe</part-name></score-part>'
    '</part-list>';

// The same two-part, two-bar piece written both ways.
final _bars = {
  'P1': [
    '$_attributes${_note('C', 5)}${_note('D', 5)}',
    '${_note('E', 5)}${_note('F', 5)}',
  ],
  'P2': [
    '$_attributes${_note('A', 4)}${_note('B', 4)}',
    '${_note('C', 5)}${_note('A', 4)}',
  ],
};

final _partwise = '<?xml version="1.0"?><score-partwise version="4.0">'
    '<work><work-title>Duet</work-title></work>$_partList'
    '${[
  for (final MapEntry(key: id, value: bars) in _bars.entries)
    '<part id="$id">${[
      for (var m = 0; m < bars.length; m++)
        '<measure number="${m + 1}">${bars[m]}</measure>',
    ].join()}</part>',
].join()}</score-partwise>';

final _timewise = '<?xml version="1.0"?><score-timewise version="4.0">'
    '<work><work-title>Duet</work-title></work>$_partList'
    '${[
  for (var m = 0; m < 2; m++)
    '<measure number="${m + 1}">${[
      for (final MapEntry(key: id, value: bars) in _bars.entries)
        '<part id="$id">${bars[m]}</part>',
    ].join()}</measure>',
].join()}</score-timewise>';

void main() {
  test('a timewise part reads like its partwise twin', () {
    for (final part in [0, 1]) {
      expect(scoreFromMusicXml(_timewise, partIndex: part),
          scoreFromMusicXml(_partwise, partIndex: part));
    }
    final oboe = scoreFromMusicXml(_timewise, partIndex: 1);
    expect(oboe.measures, hasLength(2));
    expect(oboe.keySignature, const KeySignature(-1));
    expect(oboe.metadata.title, 'Duet');
  });

  test('every timewise part becomes a staff', () {
    final system = staffSystemFromMusicXml(_timewise);
    expect(system, staffSystemFromMusicXml(_partwise));
    expect(system.staves, hasLength(2));
  });

  test('a timewise document reads as a grand staff', () {
    expect(
        grandStaffFromMusicXml(_timewise), grandStaffFromMusicXml(_partwise));
  });

  test('another root is still rejected', () {
    expect(() => scoreFromMusicXml('<opus/>'), throwsFormatException);
  });
}
