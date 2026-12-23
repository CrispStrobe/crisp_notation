// MusicXML `<defaults>`: the page a file sets its music on — paper, staff
// size, margins and system/staff distances (`ScoreMetadata.pageSetup`). They
// were ignored on import and never written.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

// A MuseScore-style A4 page at a 7 mm staff (1.75 mm a space): 40 tenths are
// 7 mm, so a tenth is 0.175 mm.
const _defaults = '''
  <defaults>
    <scaling><millimeters>7</millimeters><tenths>40</tenths></scaling>
    <page-layout>
      <page-height>1697.14</page-height><page-width>1200</page-width>
      <page-margins type="even"><left-margin>50</left-margin><right-margin>50</right-margin><top-margin>50</top-margin><bottom-margin>50</bottom-margin></page-margins>
      <page-margins type="odd"><left-margin>85.7143</left-margin><right-margin>85.7143</right-margin><top-margin>85.7143</top-margin><bottom-margin>114.286</bottom-margin></page-margins>
    </page-layout>
    <system-layout><system-distance>121</system-distance><top-system-distance>70</top-system-distance></system-layout>
    <staff-layout><staff-distance>65</staff-distance></staff-layout>
  </defaults>''';

String _document(String defaults) => '''<?xml version="1.0"?>
<score-partwise version="4.0">
$defaults
  <part-list><score-part id="P1"><part-name>Music</part-name></score-part></part-list>
  <part id="P1"><measure number="1">
    <attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
    <note><pitch><step>C</step><octave>5</octave></pitch><duration>4</duration><type>whole</type></note>
  </measure></part>
</score-partwise>''';

void main() {
  test('reads the paper, staff size and odd-page margins', () {
    final page = scoreFromMusicXml(_document(_defaults)).metadata.pageSetup!;
    expect(page.staffSpace, closeTo(1.75, 1e-9));
    expect(page.width, closeTo(210, 1e-9));
    expect(page.height, closeTo(297, 1e-2));
    expect(page.marginLeft, closeTo(15, 1e-3));
    expect(page.marginBottom, closeTo(20, 1e-3));
    expect(page.systemDistance, closeTo(12.1, 1e-9));
    expect(page.topSystemDistance, closeTo(7, 1e-9));
    expect(page.staffDistance, closeTo(6.5, 1e-9));
  });

  test('gives the layout its page in staff spaces', () {
    final page = scoreFromMusicXml(_document(_defaults)).metadata.pageSetup!;
    expect(page.paper, PaperSize(page.width, page.height));
    expect(page.spatium.millimetres, closeTo(1.75, 1e-9));
    final metrics = page.metrics;
    expect(metrics.width, closeTo(120, 1e-9)); // 210 mm / 1.75 mm
    expect(metrics.marginLeft, closeTo(15 / 1.75, 1e-3));
  });

  test('round-trips through the writer', () {
    final score = scoreFromMusicXml(_document(_defaults));
    final xml = scoreToMusicXml(score);
    expect(xml, contains('<scaling><millimeters>7</millimeters>'));
    final back = scoreFromMusicXml(xml).metadata.pageSetup!;
    final page = score.metadata.pageSetup!;
    for (final (a, b) in [
      (back.width, page.width),
      (back.height, page.height),
      (back.staffSpace, page.staffSpace),
      (back.marginTop, page.marginTop),
      (back.marginBottom, page.marginBottom),
      (back.systemDistance!, page.systemDistance!),
      (back.staffDistance!, page.staffDistance!),
    ]) {
      expect(a, closeTo(b, 1e-3));
    }
  });

  test('writes <defaults> before the part list, only when set', () {
    final score = scoreFromMusicXml(_document(_defaults));
    final xml = scoreToMusicXml(score);
    expect(
        xml.indexOf('</identification>'), lessThan(xml.indexOf('<defaults>')));
    expect(xml.indexOf('</defaults>'), lessThan(xml.indexOf('<part-list>')));
    final plain = scoreFromMusicXml(_document(''));
    expect(plain.metadata.pageSetup, isNull);
    expect(scoreToMusicXml(plain), isNot(contains('<defaults>')));
  });

  test('a scaling without a page size is not a page', () {
    final score = scoreFromMusicXml(_document(
        '<defaults><scaling><millimeters>7</millimeters><tenths>40</tenths>'
        '</scaling></defaults>'));
    expect(score.metadata.pageSetup, isNull);
  });

  test('unusable page defaults leave the score readable', () {
    for (final defaults in [
      _defaults.replaceFirst('<tenths>40', '<tenths>NaN'),
      _defaults.replaceFirst('<page-width>1200', '<page-width>Infinity'),
      _defaults.replaceFirst('<page-width>1200', '<page-width>100'),
    ]) {
      final score = scoreFromMusicXml(_document(defaults));
      expect(score.metadata.pageSetup, isNull);
      expect(score.measures.single.elements.single, isA<NoteElement>());
    }
  });

  test('page setup takes part in metadata equality', () {
    const a = ScoreMetadata(
        pageSetup: PageSetup(width: 210, height: 297, staffSpace: 1.75));
    const b = ScoreMetadata(
        pageSetup: PageSetup(width: 216, height: 279, staffSpace: 1.75));
    expect(a, isNot(b));
    expect(a, a.copyWith());
    expect(a.isEmpty, isTrue); // layout, not a header
  });
}
