// "D.C. con ripetizione": a return that takes its repeats again
// (`Score.repeatsOnReturn`, or `playbackTimeline(repeatsOnReturn:)`).
//
// By default a D.C./D.S. plays straight through and takes only the last
// ending; some scores ask for the repeats again.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// |: a [1. b :| [2. c | d D.C.
Score piece({bool repeatsOnReturn = false}) {
  final base = Score.simple(
    timeSignature: TimeSignature.fourFour,
    notes: '!repeat a4:w | !volta=1 b4:w !endrepeat | !volta=2 c4:w | d4:w',
  );
  return base.copyWith(
    measures: [
      ...base.measures.take(3),
      base.measures[3].copyWith(navigation: NavigationMark.daCapo),
    ],
    repeatsOnReturn: repeatsOnReturn,
  );
}

List<String> ids(List<PlaybackNote> notes) =>
    notes.map((n) => n.elementId).toList();

const _straight = ['e0', 'e1', 'e0', 'e2', 'e3', 'e0', 'e2', 'e3'];
const _withRepeats = [
  'e0', 'e1', 'e0', 'e2', 'e3', //
  'e0', 'e1', 'e0', 'e2', 'e3',
];

void main() {
  test('by default the return plays straight through', () {
    expect(ids(playbackTimeline(piece())), _straight);
  });

  test('the score can ask for its repeats on the return', () {
    expect(ids(playbackTimeline(piece(repeatsOnReturn: true))), _withRepeats);
  });

  test('the argument overrides the score either way', () {
    expect(ids(playbackTimeline(piece(), repeatsOnReturn: true)), _withRepeats);
    expect(
        ids(playbackTimeline(piece(repeatsOnReturn: true),
            repeatsOnReturn: false)),
        _straight);
  });

  test('playbackSchedule follows the same order', () {
    final schedule = playbackSchedule(piece(repeatsOnReturn: true));
    expect(ids(schedule.timeline), _withRepeats);
  });

  test('D.S. con rip. repeats from the segno', () {
    // a | segno |: b :| c D.S.  →  a b b c | b b c
    final base = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'a4:w | !repeat b4:w !endrepeat | c4:w',
    );
    final score = base.copyWith(measures: [
      base.measures[0],
      base.measures[1].copyWith(navigation: NavigationMark.segno),
      base.measures[2].copyWith(navigation: NavigationMark.dalSegno),
    ]);
    expect(ids(playbackTimeline(score, repeatsOnReturn: true)),
        ['e0', 'e1', 'e1', 'e2', 'e1', 'e1', 'e2']);
    expect(ids(playbackTimeline(score)), ['e0', 'e1', 'e1', 'e2', 'e1', 'e2']);
  });

  test('MusicXML writes and reads "con rip."', () {
    final xml = scoreToMusicXml(piece(repeatsOnReturn: true));
    expect(xml, contains('<words>D.C. con rip.</words>'));
    final back = scoreFromMusicXml(xml);
    expect(back.repeatsOnReturn, isTrue);
    expect(back.measures[3].navigation, NavigationMark.daCapo);
    expect(ids(playbackTimeline(back)), _withRepeats);
  });

  test('a plain D.C. leaves the flag off', () {
    final back = scoreFromMusicXml(scoreToMusicXml(piece()));
    expect(back.repeatsOnReturn, isFalse);
    expect(back.measures[3].navigation, NavigationMark.daCapo);
  });

  test('other wordings are recognised', () {
    for (final words in ['D.C. con ripetizione', 'D.C. with repeats']) {
      final xml = scoreToMusicXml(piece(repeatsOnReturn: true))
          .replaceFirst('D.C. con rip.', words);
      final back = scoreFromMusicXml(xml);
      expect(back.repeatsOnReturn, isTrue, reason: words);
      expect(back.measures[3].navigation, NavigationMark.daCapo, reason: words);
    }
  });
}
