// The tail of ABC 2.1 toward abcjs parity: microtones, spacers and invisible
// rests, the invisible bar, redefinable symbols and macros, emphasis.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

List<NoteElement> _notesOf(Score s) => [
      for (final m in s.measures)
        for (final e in m.elements)
          if (e is NoteElement) e,
    ];

Score _abc(String body, {String header = ''}) =>
    scoreFromAbc('X:1\nT:t\nM:4/4\nL:1/4\n${header}K:C\n$body\n');

void main() {
  group('microtones', () {
    test('^/ _/ ^3/2 _3/2 read as quarter-tone accidentals', () {
      final notes = _notesOf(_abc('^/c _/d ^3/2e _3/2f |'));
      expect([
        for (final n in notes) n.pitches.single.microtone
      ], [
        MicrotonalAccidental.halfSharp,
        MicrotonalAccidental.halfFlat,
        MicrotonalAccidental.sesquiSharp,
        MicrotonalAccidental.sesquiFlat,
      ]);
      // The microtone fully describes the alteration.
      expect(notes.every((n) => n.pitches.single.alter == 0), isTrue);
      expect(notes.first.pitches.single.step, Step.c);
      expect(notes.first.pitches.single.octave, 5);
      expect(notes.first.duration, const NoteDuration(DurationBase.quarter));
    });

    test('^1/2 is the long form of ^/', () {
      final note = _notesOf(_abc('^1/2c z3 |')).single;
      expect(note.pitches.single.microtone, MicrotonalAccidental.halfSharp);
    });

    test('a microtone carries through the bar, not past the barline', () {
      final notes = _notesOf(_abc('^/c c =c c | c z3 |'));
      expect([
        for (final n in notes) n.pitches.single.microtone
      ], [
        MicrotonalAccidental.halfSharp,
        MicrotonalAccidental.halfSharp,
        null,
        null,
        null,
      ]);
    });

    test('a microtone in a chord and a grace note', () {
      final notes = _notesOf(_abc('{_/B}[C^/E] z3 |'));
      expect(notes.first.graceNotes.single.microtone,
          MicrotonalAccidental.halfFlat);
      expect(
          notes.first.pitches.last.microtone, MicrotonalAccidental.halfSharp);
      expect(notes.first.pitches.first.microtone, isNull);
    });

    test('round-trips through the writer', () {
      final score = _abc('^/c c _3/2B ^c | _/D [^3/2E=G] {^/A}G2 |');
      final abc = scoreToAbc(score);
      expect(abc, contains('^/c'));
      expect(abc, contains('_3/2B'));
      expect(abc, contains('^3/2E'));
      final back = scoreFromAbc(abc);
      List<Pitch> pitches(Score s) => [
            for (final n in _notesOf(s)) ...[...n.graceNotes, ...n.pitches]
          ];
      expect(pitches(back), pitches(score));
    });

    test('the writer restates a semitone sign after a microtone', () {
      // ^/c then ^c in one bar: the second is a different pitch, so its sign
      // must be written even though both are "sharp" in spirit.
      final score = _abc('^/c ^c c z |');
      final back = scoreFromAbc(scoreToAbc(score));
      expect([for (final n in _notesOf(back)) n.pitches.single],
          [for (final n in _notesOf(score)) n.pitches.single]);
    });
  });

  group('spacer y and invisible rest x', () {
    test('y takes no time and leaves no element, with or without a width', () {
      final score = _abc('C y D y20 E yF |');
      final elements = score.measures.single.elements;
      expect(elements, hasLength(4));
      expect(elements.every((e) => e is NoteElement), isTrue);
      expect([for (final n in _notesOf(score)) n.pitches.single.step],
          [Step.c, Step.d, Step.e, Step.f]);
    });

    test('x is a rest that takes its time but is not printed', () {
      final elements = _abc('C x2 D |').measures.single.elements;
      expect(elements, hasLength(3));
      final rest = elements[1] as RestElement;
      expect(rest.hidden, isTrue);
      expect(rest.duration, const NoteDuration(DurationBase.half));
      // `z` stays a printed rest.
      final z = _abc('C z2 D |').measures.single.elements[1] as RestElement;
      expect(z.hidden, isFalse);
    });

    test('x round-trips as x; z stays z', () {
      final score = _abc('x C z x |');
      final abc = scoreToAbc(score);
      final body =
          abc.split('\n').skipWhile((l) => !l.startsWith('K:')).skip(1);
      expect(body.join(' '), matches(RegExp(r'^x\S* .*z\S* .*x')));
      final back = scoreFromAbc(abc).measures.single.elements;
      expect([for (final e in back) e is RestElement && e.hidden],
          [true, false, false, true]);
    });
  });

  group('invisible bar [|]', () {
    test('divides the measures and draws nothing', () {
      final score = _abc('C D E F [|] G A B c |]');
      expect(score.measures, hasLength(2));
      expect(score.measures[0].barline, BarlineStyle.none);
      expect(score.measures[0].elements, hasLength(4));
      // The closing `|]` is still a final bar line, and `[|]` is not one.
      expect(score.measures[1].barline, BarlineStyle.finalBar);
    });

    test('a chord right after it is still a chord', () {
      final score = _abc('C4 [|][CEG]4 |');
      expect(score.measures, hasLength(2));
      expect(_notesOf(score).last.pitches, hasLength(3));
    });

    test('round-trips through the writer', () {
      final score = _abc('C4 [|] D4 | E4 |]');
      final abc = scoreToAbc(score);
      expect(abc, contains('[|]'));
      expect([for (final m in scoreFromAbc(abc).measures) m.barline],
          [for (final m in score.measures) m.barline]);
    });
  });

  group('W: unaligned words', () {
    // Body `W:` lines were already kept as ScoreMetadata.words (see
    // abc_header_and_words_test.dart); ABC 2.1 also allows them in the header.
    test('a header W: is kept, in order with the body ones', () {
      final score =
          _abc('C D E F |\nW:second verse', header: 'W:first verse\n');
      expect(score.metadata.words, ['first verse', 'second verse']);
      expect(score.lyrics, isEmpty);
    });

    test('header words round-trip through the writer', () {
      final score = _abc('C D E F |', header: 'W:only verse\n');
      expect(scoreFromAbc(scoreToAbc(score)).metadata.words, ['only verse']);
    });
  });
}
