// MEI `<scoreDef>` page attributes: paper, margins and the staff size
// (`vu.height`, half a staff space) read into and written from PageSetup.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

String _mei(String attributes) => '''<?xml version="1.0" encoding="UTF-8"?>
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
<music><body><mdiv><score>
<scoreDef meter.count="4" meter.unit="4" $attributes><staffGrp>
<staffDef n="1" lines="5" clef.shape="G" clef.line="2"/></staffGrp></scoreDef>
<section><measure n="1"><staff n="1"><layer n="1">
<note pname="c" oct="5" dur="1"/></layer></staff></measure></section>
</score></mdiv></body></music></mei>''';

void main() {
  test('reads paper, margins and staff size in absolute units', () {
    final page = scoreFromMei(_mei('page.width="21cm" page.height="297mm" '
            'page.topmar="10mm" page.botmar="12mm" page.leftmar="1in" '
            'page.rightmar="36pt" vu.height="0.875mm"'))
        .metadata
        .pageSetup!;
    expect(page.width, 210);
    expect(page.height, 297);
    expect(page.staffSpace, 1.75);
    expect(page.marginTop, 10);
    expect(page.marginBottom, 12);
    expect(page.marginLeft, closeTo(25.4, 1e-9));
    expect(page.marginRight, closeTo(12.7, 1e-9));
  });

  test('virtual units scale by vu.height', () {
    final page = scoreFromMei(
            _mei('page.width="240" page.height="340vu" vu.height="1mm"'))
        .metadata
        .pageSetup!;
    expect((page.width, page.height, page.staffSpace), (240, 340, 2));
    expect(page.marginTop, 15);
  });

  test('no page without a paper size or a staff size', () {
    expect(scoreFromMei(_mei('')).metadata.pageSetup, isNull);
    expect(
        scoreFromMei(_mei('page.width="210mm" page.height="297mm"'))
            .metadata
            .pageSetup,
        isNull);
    expect(
        scoreFromMei(_mei('page.width="0mm" page.height="297mm" '
                'vu.height="1mm"'))
            .metadata
            .pageSetup,
        isNull);
  });

  test('a page setup round-trips', () {
    const page = PageSetup(
        width: 215.9,
        height: 279.4,
        staffSpace: 1.764,
        marginTop: 12.5,
        marginBottom: 10,
        marginLeft: 14,
        marginRight: 14);
    final score = Score.simple(notes: 'c5:w');
    final withPage =
        score.copyWith(metadata: score.metadata.copyWith(pageSetup: page));
    final mei = scoreToMei(withPage);
    expect(mei, contains('vu.height="0.882mm"'));
    expect(scoreFromMei(mei).metadata.pageSetup, page);
    final both = multiPartToMei(MultiPartScore([withPage, withPage]));
    for (final part in multiPartScoreFromMei(both).parts) {
      expect(part.metadata.pageSetup, page);
    }
  });

  test('a score without a page writes no page attributes', () {
    expect(scoreToMei(Score.simple(notes: 'c5:w')), isNot(contains('page.')));
  });
}
