import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Fine microtones: a cents offset on a pitch (`Pitch.cents`) and an
/// accidental sign of its own (`Pitch.accidentalGlyph`, e.g. Sagittal).
/// Quarter tones were the finest step; a MusicXML `<alter>-0.14</alter>` was
/// rounded to a natural and its sign was lost.
late final LayoutSettings settings;

const _commaDown =
    Pitch(Step.e, cents: -22, accidentalGlyph: 'accSagittal5CommaDown');

Score scoreOf(List<Pitch> pitches) {
  final base = Score.simple(
    timeSignature: TimeSignature.fourFour,
    notes: 'c4:q d4 e4 f4',
  );
  final notes = base.measures.first.elements.cast<NoteElement>();
  return base.copyWith(measures: [
    Measure([
      for (var i = 0; i < notes.length; i++)
        i < pitches.length
            ? NoteElement(
                pitches: [pitches[i]],
                duration: notes[i].duration,
                id: notes[i].id)
            : notes[i],
    ]),
  ]);
}

List<Pitch> pitchesOf(Score score) => [
      for (final m in score.measures)
        for (final e in m.elements.whereType<NoteElement>()) ...e.pitches,
    ];

void main() {
  setUpAll(() {
    final source = File('../crisp_notation/assets/smufl/bravura_metadata.json')
        .readAsStringSync();
    settings = LayoutSettings(
        metadata:
            SmuflMetadata.fromJson(jsonDecode(source) as Map<String, Object?>));
  });

  group('model', () {
    test('cents add to the quarter tone in centsOffset', () {
      expect(const Pitch(Step.c, cents: -14).centsOffset, -14);
      expect(
          const Pitch(Step.c,
                  microtone: MicrotonalAccidental.halfSharp, cents: 3)
              .centsOffset,
          53);
      expect(const Pitch(Step.c).centsOffset, 0);
    });

    test('cents and the sign take part in equality', () {
      expect(const Pitch(Step.e, cents: -22), isNot(const Pitch(Step.e)));
      expect(_commaDown, isNot(const Pitch(Step.e, cents: -22)));
      expect(
          _commaDown,
          const Pitch(Step.e,
              cents: -22, accidentalGlyph: 'accSagittal5CommaDown'));
      expect(_commaDown.hashCode, isNot(const Pitch(Step.e).hashCode));
      expect(const Pitch(Step.e, cents: -22).toString(), 'E4-22c');
    });

    test('a fine pitch always shows its accidental', () {
      expect(const Pitch(Step.c).alwaysShowsAccidental, isFalse);
      expect(const Pitch(Step.c, cents: 5).alwaysShowsAccidental, isTrue);
      expect(_commaDown.alwaysShowsAccidental, isTrue);
    });

    test('transposition keeps the offset and the sign', () {
      final up = _commaDown.transposeBy(Interval.majorSecond);
      expect(up.step, Step.f);
      expect(up.alter, 1);
      expect(up.cents, -22);
      expect(up.accidentalGlyph, 'accSagittal5CommaDown');
    });
  });

  group('layout', () {
    test('the sign of its own is drawn, even on a natural', () {
      final layout =
          const LayoutEngine().layout(scoreOf([_commaDown]), settings);
      final signs = layout.primitives
          .whereType<GlyphPrimitive>()
          .where((g) => g.smuflName == 'accSagittal5CommaDown');
      expect(signs, hasLength(1));
    });

    test('a cents offset alone shows the accidental', () {
      final layout = const LayoutEngine()
          .layout(scoreOf([const Pitch(Step.c, cents: -14)]), settings);
      final naturals = layout.primitives
          .whereType<GlyphPrimitive>()
          .where((g) => g.smuflName == 'accidentalNatural');
      expect(naturals, hasLength(1));
    });
  });

  group('MusicXML', () {
    test('a decimal alter is a semitone and cents', () {
      final xml = scoreToMusicXml(scoreOf([
        const Pitch(Step.c, cents: -14),
        const Pitch(Step.d, alter: 1, cents: 20),
      ]));
      expect(xml, contains('<alter>-0.14</alter>'));
      expect(xml, contains('<alter>1.2</alter>'));
      final back = scoreFromMusicXml(xml).measures.first.elements;
      expect((back[0] as NoteElement).pitches.single,
          const Pitch(Step.c, cents: -14));
      expect((back[1] as NoteElement).pitches.single,
          const Pitch(Step.d, alter: 1, cents: 20));
    });

    test('quarter tones still read as microtonal accidentals', () {
      final xml = scoreToMusicXml(scoreOf([
        const Pitch(Step.c, microtone: MicrotonalAccidental.halfSharp),
      ]));
      expect(xml, contains('<alter>0.5</alter>'));
      expect(
          (scoreFromMusicXml(xml).measures.first.elements.first as NoteElement)
              .pitches
              .single,
          const Pitch(Step.c, microtone: MicrotonalAccidental.halfSharp));
    });

    test('a SMuFL sign round-trips as <accidental smufl>', () {
      final score = scoreOf([_commaDown]);
      final xml = scoreToMusicXml(score);
      expect(
          xml,
          contains(
              '<accidental smufl="accSagittal5CommaDown">other</accidental>'));
      final back = scoreFromMusicXml(xml);
      expect(back.measures.first.elements.first,
          score.measures.first.elements.first);
    });
  });

  group('MEI', () {
    test('cents ride on a cents:N type, with the sign as an <accid>', () {
      final score = scoreOf([
        const Pitch(Step.c, cents: -14),
        const Pitch(Step.d,
            microtone: MicrotonalAccidental.halfSharp, cents: 6),
        _commaDown,
      ]);
      final mei = scoreToMei(score);
      expect(mei, contains('type="cents:-14"'));
      expect(pitchesOf(scoreFromMei(mei)), pitchesOf(score));
    });
  });

  group('LilyPond', () {
    final score = scoreOf([
      const Pitch(Step.c, octave: 5, cents: -14),
      const Pitch(Step.d, alter: -1, cents: 20),
      const Pitch(Step.e, microtone: MicrotonalAccidental.halfFlat, cents: 10),
      const Pitch(Step.f, alter: 1, accidentalGlyph: 'accSagittal5CommaUp'),
    ]);

    test('cents are a Scheme pitch, the sign a markup of its own', () {
      final ly = scoreToLilyPond(score);
      expect(ly, contains(r'$(ly:make-pitch 1 0 -7/100)!4'));
      expect(ly, contains(r'$(ly:make-pitch 0 1 -2/5)!4'));
      // The sign drawn: a natural for a bare offset, the Sagittal one here.
      expect(ly, contains(r'\char ##xE261 $(ly:make-pitch 1 0'));
      expect(ly, contains(r"\char ##xE302 fis'!4"));
      expect(pitchesOf(scoreFromLilyPond(ly)), pitchesOf(score));
    });

    test('in a chord, under relative octaves', () {
      final s = scoreFromLilyPond(r'''\relative c' { c4
  <\tweak Accidental.text \markup \char ##xE302 $(ly:make-pitch -1 2 -11/100)! g>4
  cih4 d4 }''');
      final [_, chord, quarter, _] = s.measures.first.elements;
      expect((chord as NoteElement).pitches, [
        const Pitch(Step.e, cents: -22, accidentalGlyph: 'accSagittal5CommaUp'),
        const Pitch(Step.g),
      ]);
      // A quarter tone was respelt plain by \relative.
      expect((quarter as NoteElement).pitches.single,
          const Pitch(Step.c, microtone: MicrotonalAccidental.halfSharp));
    });

    test("a chord tone's tweak value is no pitch", () {
      final chord =
          scoreFromLilyPond(r"{ <c' \tweak NoteHead.style #'cross e'>1 }")
              .measures
              .first
              .elements
              .single as NoteElement;
      expect(chord.pitches, [const Pitch(Step.c), const Pitch(Step.e)]);
    });
  });

  group('MIDI', () {
    bool hasBend(List<int> bytes, int value) {
      final lsb = value & 0x7F, msb = value >> 7;
      for (var i = 0; i + 2 < bytes.length; i++) {
        if (bytes[i] == 0xE0 && bytes[i + 1] == lsb && bytes[i + 2] == msb) {
          return true;
        }
      }
      return false;
    }

    test('a fine pitch bends its channel and the next note resets it', () {
      final bytes = scoreToMidi(scoreOf([const Pitch(Step.c, cents: -14)]));
      expect(hasBend(bytes, (8192 - 14 * 8192 / 200).round()), isTrue);
      expect(hasBend(bytes, 8192), isTrue);
    });

    test('a quarter tone now sounds as a bend too', () {
      final bytes = scoreToMidi(scoreOf([
        const Pitch(Step.c, microtone: MicrotonalAccidental.halfSharp),
      ]));
      expect(hasBend(bytes, 8192 + 2048), isTrue);
    });

    test('a tempered score has no bends', () {
      final bytes = scoreToMidi(scoreOf(const []));
      // No bend away from the centre, and none back to it.
      expect(hasBend(bytes, 8192), isFalse);
    });
  });

  group('MIDI import', () {
    test('a bend before a note reads back as its cents', () {
      final score = scoreOf([
        const Pitch(Step.c, cents: -14),
        const Pitch(Step.d),
        const Pitch(Step.e, cents: 31),
      ]);
      final back = pitchesOf(scoreFromMidi(scoreToMidi(score)));
      expect([for (final p in back) p.midiNumber], [60, 62, 64, 65]);
      expect([for (final p in back) p.cents], [-14, 0, 31, 0]);
    });

    test('a quarter tone reads back on its key, beyond it on the next', () {
      final back = pitchesOf(scoreFromMidi(scoreToMidi(scoreOf([
        const Pitch(Step.c, microtone: MicrotonalAccidental.halfSharp),
        const Pitch(Step.c, microtone: MicrotonalAccidental.sesquiSharp),
      ]))));
      // +50 stays on C; +150 is a C♯ (one key up) bent by +50.
      expect((back[0].midiNumber, back[0].centsOffset), (60, 50));
      expect((back[1].midiNumber, back[1].centsOffset), (61, 50));
    });
  });
}
