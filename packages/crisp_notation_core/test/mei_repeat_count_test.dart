// MEI repeat counts ride `<expansion plist>`: the repeated section is listed
// once per pass. Repeat barlines alone cannot say "play three times".

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

Score _counted(int times) {
  final s = Score.simple(
      timeSignature: TimeSignature.fourFour, notes: 'c5:w | d5:w | e5:w');
  return s.copyWith(measures: [
    s.measures[0].copyWith(startRepeat: true),
    s.measures[1].copyWith(endRepeat: true, repeatTimes: times),
    s.measures[2],
  ]);
}

void main() {
  test('a section played three times is listed three times', () {
    final mei = scoreToMei(_counted(3));
    expect(mei, contains('<expansion plist="#r1 #r1 #r1 #r2"/>'));
    expect(mei, contains('<section xml:id="r1">'));
    expect(scoreFromMei(mei).measures[1].repeatTimes, 3);
  });

  test('a plain repeat writes no expansion', () {
    final mei = scoreToMei(_counted(2));
    expect(mei, isNot(contains('<expansion')));
    expect(scoreFromMei(mei).measures[1].repeatTimes, isNull);
  });

  test('a multi-staff score carries the count too', () {
    final part = _counted(4);
    final mei = multiPartToMei(MultiPartScore([part, part]));
    expect(mei, contains('<expansion plist="#r1 #r1 #r1 #r1 #r2"/>'));
    for (final p in multiPartScoreFromMei(mei).parts) {
      expect(p.measures[1].repeatTimes, 4);
    }
  });

  test('a hand-written expansion is read', () {
    final mei = '''<?xml version="1.0" encoding="UTF-8"?>
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
<music><body><mdiv><score>
<scoreDef meter.count="4" meter.unit="4"><staffGrp>
<staffDef n="1" lines="5" clef.shape="G" clef.line="2"/></staffGrp></scoreDef>
<section>
<expansion plist="#A #A #A #A #A"/>
<section xml:id="A">
<measure n="1" left="rptstart" right="rptend"><staff n="1"><layer n="1">
<note pname="c" oct="5" dur="1"/></layer></staff></measure>
</section>
</section>
</score></mdiv></body></music></mei>''';
    expect(scoreFromMei(mei).measures.single.repeatTimes, 5);
  });
}
