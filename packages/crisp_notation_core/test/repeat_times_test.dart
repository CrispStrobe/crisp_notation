// A repeat played more than twice — `Measure.repeatTimes`.
//
// MusicXML `<repeat times="3">`, MuseScore `<endRepeat>3</endRepeat>` and
// LilyPond `\repeat volta 3` all say how often a section is played. Every
// `:|` used to repeat once, so a "play 3 times" vamp played twice.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

Score threeTimes() {
  final base = Score.simple(
    timeSignature: TimeSignature.fourFour,
    notes: '!repeat a4:w | b4:w !endrepeat | c4:w',
  );
  return base.copyWith(measures: [
    base.measures[0],
    base.measures[1].copyWith(repeatTimes: 3),
    base.measures[2],
  ]);
}

List<String> orderOf(Score score) =>
    playbackTimeline(score).map((n) => n.elementId).toList();

void main() {
  test('a repeat with repeatTimes plays its section that often', () {
    expect(orderOf(threeTimes()), ['e0', 'e1', 'e0', 'e1', 'e0', 'e1', 'e2']);
  });

  test('a lone end repeat honours repeatTimes too', () {
    final base = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'a4:w !endrepeat | b4:w',
    );
    final score = base.copyWith(measures: [
      base.measures[0].copyWith(repeatTimes: 4),
      base.measures[1],
    ]);
    expect(orderOf(score), ['e0', 'e0', 'e0', 'e0', 'e1']);
  });

  test('nested repeats use their own closing bar counts', () {
    final base = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: '!repeat a4:w | !repeat b4:w !endrepeat | c4:w !endrepeat | d4:w',
    );
    final score = base.copyWith(measures: [
      base.measures[0],
      base.measures[1].copyWith(repeatTimes: 3),
      base.measures[2],
      base.measures[3],
    ]);
    expect(orderOf(score),
        ['e0', 'e1', 'e1', 'e1', 'e2', 'e0', 'e1', 'e1', 'e1', 'e2', 'e3']);
  });

  test('a counted repeat can exceed six visits per written bar', () {
    final base = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: '!repeat a4:w !endrepeat | b4:w',
    );
    final score = base.copyWith(measures: [
      base.measures[0].copyWith(repeatTimes: 120),
      base.measures[1],
    ]);
    expect(orderOf(score), [...List.filled(120, 'e0'), 'e1']);
  });

  test('without repeatTimes a repeat still plays twice', () {
    final score = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: '!repeat a4:w !endrepeat | b4:w',
    );
    expect(score.measures[0].repeatTimes, isNull);
    expect(orderOf(score), ['e0', 'e0', 'e1']);
  });

  test('repeatTimes takes part in measure equality', () {
    final m = threeTimes().measures[1];
    expect(m, isNot(m.copyWith(repeatTimes: 4)));
    expect(m, m.copyWith());
  });

  test('MusicXML reads and writes <repeat times>', () {
    final xml = scoreToMusicXml(threeTimes());
    expect(xml, contains('<repeat direction="backward" times="3"/>'));
    final back = scoreFromMusicXml(xml);
    expect(back.measures[1].repeatTimes, 3);
    expect(orderOf(back).length, 7);
  });

  test('MusicXML times="2" reads as the default', () {
    final xml =
        scoreToMusicXml(threeTimes()).replaceFirst('times="3"', 'times="2"');
    expect(scoreFromMusicXml(xml).measures[1].repeatTimes, isNull);
  });

  test('MuseScore reads and writes the <endRepeat> count', () {
    final mscx = scoreToMscx(threeTimes());
    expect(mscx, contains('<endRepeat>3</endRepeat>'));
    expect(scoreFromMscx(mscx).measures[1].repeatTimes, 3);
  });

  test(r'LilyPond \repeat volta 3 plays its body three times', () {
    final score =
        scoreFromLilyPond(r"{ \time 4/4 \repeat volta 3 { c'1 } d'1 }");
    final closing = score.measures.firstWhere((m) => m.endRepeat);
    expect(closing.repeatTimes, 3);
    expect(orderOf(score).length, 4);
  });

  test(r'LilyPond \repeat volta 2 keeps the default', () {
    final score =
        scoreFromLilyPond(r"{ \time 4/4 \repeat volta 2 { c'1 } d'1 }");
    expect(score.measures.firstWhere((m) => m.endRepeat).repeatTimes, isNull);
  });

  test('endings that name a later pass still raise the count', () {
    // |: a [1.-3. b :| [4. c  — the endings say four passes, repeatTimes 3.
    final base = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: '!repeat a4:w | !volta=1 b4:w !endrepeat | !volta=4 c4:w',
    );
    final score = base.copyWith(measures: [
      base.measures[0],
      base.measures[1].copyWith(voltaNumbers: [1, 2, 3], repeatTimes: 3),
      base.measures[2],
    ]);
    expect(orderOf(score), ['e0', 'e1', 'e0', 'e1', 'e0', 'e1', 'e0', 'e2']);
  });

  test(r'LilyPond writes a counted section as \repeat volta N', () {
    final ly = scoreToLilyPond(threeTimes());
    expect(ly, contains(r'\repeat volta 3 {'));
    final back = scoreFromLilyPond(ly);
    expect(back.measures[1].repeatTimes, 3);
    expect(orderOf(back).length, orderOf(threeTimes()).length);
  });

  test('LilyPond keeps barlines for a twice-played section', () {
    final score = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: '!repeat a4:w | b4:w !endrepeat | c4:w',
    );
    expect(scoreToLilyPond(score), isNot(contains(r'\repeat volta')));
  });

  test('Humdrum lists a counted section that many times', () {
    final kern = scoreToKern(threeTimes());
    expect(kern, contains('*>[A,A,A,B]'));
    final back = scoreFromKern(kern);
    expect(back.measures[1].repeatTimes, 3);
    expect(orderOf(back).length, orderOf(threeTimes()).length);
  });

  test('Humdrum without a count writes no expansion list', () {
    final score = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: '!repeat a4:w | b4:w !endrepeat | c4:w',
    );
    expect(scoreToKern(score), isNot(contains('*>[')));
  });

  test('ABC spells a counted section with a colon per pass', () {
    final abc = scoreToAbc(threeTimes());
    expect(abc, contains('|::'));
    expect(abc, contains('::|'));
    final back = scoreFromAbc(abc);
    expect(back.measures[1].repeatTimes, 3);
    expect(orderOf(back).length, orderOf(threeTimes()).length);
    // Four passes take three colons.
    expect(
        scoreFromAbc('X:1\nM:4/4\nL:1/4\nK:C\n|:CDEF:::|G4|]\n')
            .measures
            .first
            .repeatTimes,
        4);
  });
}
