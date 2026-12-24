import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

import 'support/consumer_bowed_instrument.dart';

void main() {
  test('teaching API coexists with an unprefixed consumer BowedInstrument', () {
    expect(BowedInstrument.cello.name, BowedTeachingInstrument.cello.name);
  });
  Score drill(String notes) =>
      Score.simple(timeSignature: TimeSignature.fourFour, notes: notes);
  test('target signature chooses a playable octave with correct spelling', () {
    final song =
        drill('eb4:q f4 g4 ab4').copyWith(keySignature: const KeySignature(-3));
    final out = teachingEdition(song, BowedTeachingInstrument.cello,
        targetKey: const KeySignature(2))!;
    expect(out.shift, -13);
    expect(out.score.keySignature.fifths, 2);
    expect(out.stops.map((s) => s.finger), [0, 1, 3, 4]);
    expect(
        out.score.measures.single.elements
            .whereType<NoteElement>()
            .elementAt(2)
            .pitches
            .single,
        const Pitch(Step.f, alter: 1, octave: 3));
    expect(
        () => teachingEdition(song, BowedTeachingInstrument.cello,
            targetKey: const KeySignature(2), transpose: true),
        throwsFormatException);
    expect(
        () => teachingEdition(song, BowedTeachingInstrument.cello,
            targetKey: const KeySignature.custom([])),
        throwsFormatException);
  });
  test('enharmonic target changes spelling at equal sounding pitch', () {
    final song = drill('gb3:w').copyWith(keySignature: const KeySignature(-6));
    final out = teachingEdition(song, BowedTeachingInstrument.cello,
        targetKey: const KeySignature(6))!;
    expect(out.shift, 0);
    expect(out.score.keySignature.fifths, 6);
    expect(
        (out.score.measures.single.elements.single as NoteElement)
            .pitches
            .single,
        const Pitch(Step.f, alter: 1, octave: 3));
  });
  test('all standard signature pairs retain the tonic letter and alteration',
      () {
    const tonics = [
      'cb',
      'gb',
      'db',
      'ab',
      'eb',
      'bb',
      'f',
      'c',
      'g',
      'd',
      'a',
      'e',
      'b',
      'f#',
      'c#'
    ];
    for (final (i, from) in tonics.indexed) {
      final song =
          drill('${from}4:w').copyWith(keySignature: KeySignature(i - 7));
      for (final (j, to) in tonics.indexed) {
        final out = teachingEdition(song, BowedTeachingInstrument.cello,
            maxPosition: 2, targetKey: KeySignature(j - 7))!;
        Pitch tonic(Score s) =>
            (s.measures.single.elements.single as NoteElement).pitches.single;
        final pitch = tonic(out.score), expected = tonic(drill('${to}3:w'));
        expect((
          out.score.keySignature.fifths,
          pitch.step,
          pitch.alter,
          pitch.midiNumber
        ), (
          j - 7,
          expected.step,
          expected.alter,
          tonic(song).midiNumber + out.shift
        ), reason: '$from to $to');
      }
    }
  });
  test('attack counts ignore ties and crossings reset after rests', () {
    final song = drill('d3:h g3:h~ | g3:q r:q d3:q a3:q');
    final out = teachingEdition(song, BowedTeachingInstrument.cello)!;
    final stats = teachingStats(out);
    expect(stats.attacksByFinger, [3, 0, 0, 0, 1]);
    expect(stats.crossings, 1);
    expect(stats.stringsUsed, 2);
    expect(teachingEdition(song, BowedTeachingInstrument.cello, maxFinger: 3),
        isNull);
  });
  test('finger limit applies during search and respects locked digits', () {
    const cello = BowedTeachingInstrument.cello;
    final song = drill('g3:w');
    expect(
        teachingEdition(song, cello, maxFinger: 0, transpose: true)!
            .stops
            .single
            .finger,
        0);
    expect(() => teachingEdition(song, cello, maxFinger: 5), throwsRangeError);
    expect(() => teachingEdition(song, cello, maxFinger: -1), throwsRangeError);
    final locked = drill('a4:w=4');
    expect(
        teachingEdition(locked, BowedTeachingInstrument.violin,
            keepFingering: true, maxFinger: 3),
        isNull);
    expect(
        teachingEdition(locked, BowedTeachingInstrument.violin, maxFinger: 3)!
            .stops
            .single
            .finger,
        0);
  });
  test('closed first position and technical strings survive MusicXML', () {
    final input = drill('d3:q f3 g3 a3');
    final out = teachingEdition(input, BowedTeachingInstrument.cello,
        romanStrings: true)!;
    expect(out.stops.map((s) => s.finger), [0, 2, 4, 0]);
    expect(out.score.annotations.map((a) => a.text), ['II', 'I']);
    final round = scoreFromMusicXml(scoreToMusicXml(out.score));
    expect(round.tabVoicings.map((v) => v.strings.single), [1, 1, 1, 0]);
    expect(
        round.measures.single.elements
            .whereType<NoteElement>()
            .map((n) => n.fingerings.single),
        [0, 2, 4, 0]);
    expect(input.annotations, isEmpty);
  });
  test('tied notes keep their string and only one bow and finger', () {
    final out = teachingEdition(
        drill('a3:h~ a3:h').copyWith(lyrics: const [Lyric('e0', 'hold')]),
        BowedTeachingInstrument.cello,
        bowings: true)!;
    expect(out.stops.first, out.stops.last);
    expect(out.score.lyrics.single.extender, isTrue);
    final notes = out.score.measures.single.elements.cast<NoteElement>();
    expect(notes.first.articulations, contains(Articulation.downBow));
    expect(notes.last.fingerings, isEmpty);
    expect(notes.last.articulations, isEmpty);
  });
  test('range bounds, second position and register search', () {
    final high = drill('e4:w');
    expect(teachingEdition(high, BowedTeachingInstrument.cello), isNull);
    expect(
        teachingEdition(high, BowedTeachingInstrument.cello, maxPosition: 2)!
            .stops
            .single
            .position,
        2);
    for (final instrument in BowedTeachingInstrument.values) {
      final result =
          teachingEdition(drill('c6:w'), instrument, transpose: true)!;
      expect(result.stops.single.finger, 0);
      expect(result.shift, lessThan(0));
      expect(result.score.clef, instrument.clef);
      expect(result.score.transposition?.octaves,
          instrument == BowedTeachingInstrument.bass ? 1 : null);
    }
    expect(
        teachingEdition(drill('c2:h c6:h'), BowedTeachingInstrument.cello,
            transpose: true),
        isNull);
    expect(
        () => teachingEdition(drill('c3+e3:w'), BowedTeachingInstrument.cello),
        throwsFormatException);
  });

  test('a slur takes one bow and an explicit up bow sets the next direction',
      () {
    final input =
        drill('d3:q e3 f3 g3').copyWith(slurs: [const Slur('e0', 'e2')]);
    final notes =
        teachingEdition(input, BowedTeachingInstrument.cello, bowings: true)!
            .score
            .measures
            .single
            .elements
            .cast<NoteElement>();
    expect(notes[0].articulations, contains(Articulation.downBow));
    expect(notes[1].articulations, isEmpty);
    expect(notes[2].articulations, isEmpty);
    expect(notes[3].articulations, contains(Articulation.upBow));
    final override = input.copyWith(measures: [
      input.measures.first.copyWith(elements: [
        notes.first.copyWith(articulations: {Articulation.upBow}),
        ...notes.skip(1).map((n) => n.copyWith(articulations: {}))
      ])
    ]);
    expect(
        (teachingEdition(override, BowedTeachingInstrument.cello,
                    bowings: true)!
                .score
                .measures
                .first
                .elements
                .last as NoteElement)
            .articulations,
        contains(Articulation.downBow));
  });
  test('word boundaries span bars independently for each verse', () {
    final input = drill('d3:w | e3:h f3').copyWith(lyrics: const [
      Lyric('e0', 'a', hyphenToNext: true),
      Lyric('e0', 'one', verse: 2),
      Lyric('e1', 'b', hyphenToNext: true),
      Lyric('e1', 'two', verse: 2),
      Lyric('e2', 'c')
    ]);
    final xml = scoreToMusicXml(input);
    expect(RegExp(r'<syllabic>([a-z]+)').allMatches(xml).map((m) => m[1]),
        ['begin', 'single', 'middle', 'single', 'end']);
  });
  test('voice selection retains only its lyrics and rejects missing bars', () {
    final input = drill('d3:w ; a3:w')
        .copyWith(lyrics: const [Lyric('e0', 'one'), Lyric('e1', 'two')]);
    final picked = teachingVoice(input, 2);
    expect(picked.lyrics.single.text, 'two');
    expect(picked.measures.single.voice2, isEmpty);
    expect(() => teachingVoice(input, 3), throwsFormatException);
    expect(
        () => teachingEdition(picked, BowedTeachingInstrument.cello,
            transpose: true, semitones: 1),
        throwsFormatException);
  });

  test('rest filling keeps a pickup and a missing middle bar in time', () {
    final input = drill('c3:q ; d3:q | c3:w | c3:w ; a3:h');
    expect(() => teachingVoice(input, 2), throwsFormatException);
    final solo = teachingVoice(input, 2, fillRests: true);
    expect(solo.measures.map((m) => m.totalDuration),
        [Fraction(1, 4), Fraction(1, 1), Fraction(1, 1)]);
    expect(solo.measures[1].elements.single, isA<RestElement>());
    expect(solo.measures.last.elements.last.duration, NoteDuration.half);
    expect(
        () => teachingVoice(input, 3, fillRests: true), throwsFormatException);
  });
  test('nonbinary gaps use exact time modification through MusicXML', () {
    final song = drill('c3:q ; d3:e').copyWith(measures: [
      drill('c3:q ; d3:e').measures.first.copyWith(
          tuplets: const [TupletSpan(0, 0, actual: 3, normal: 2, voice: 1)])
    ]);
    final solo = teachingVoice(song, 2, fillRests: true);
    expect(solo.measures.first.totalDuration, Fraction(1, 4));
    expect(
        scoreFromMusicXml(scoreToMusicXml(solo)).measures.first.totalDuration,
        Fraction(1, 4));
  });
  test('a marked violin fourth finger takes priority over an open string', () {
    final song = drill('a4:w=4');
    final out = teachingEdition(song, BowedTeachingInstrument.violin,
        keepFingering: true)!;
    expect(out.stops.single.finger, 4);
    expect(out.stops.single.string, 3);
    final impossible = song.copyWith(tabVoicings: const [
      TabVoicing('e0', [1])
    ]);
    expect(
        teachingEdition(impossible, BowedTeachingInstrument.violin,
            keepFingering: true),
        isNull);
    expect(
        teachingEdition(impossible, BowedTeachingInstrument.violin)!
            .stops
            .single
            .finger,
        0);
  });
  test('reapplying lessons keeps one string cue per entrance', () {
    final song = drill('d3:q d3 r:q d3');
    final out = teachingEdition(song, BowedTeachingInstrument.cello)!;
    final again = teachingEdition(out.score, BowedTeachingInstrument.cello,
        keepFingering: true)!;
    expect(again.score.annotations.map((a) => a.elementId), ['e0', 'e3']);
    expect(
        again.score.measures.single.elements
            .whereType<NoteElement>()
            .map((n) => n.fingerings.single),
        [0, 0, 0]);
  });
}
