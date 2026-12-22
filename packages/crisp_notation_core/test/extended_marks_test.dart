import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// The long tail of ornaments and techniques: spiccato, stress, unstress,
/// soft accent, snap pizzicato, stopped, open, double/triple tonguing, and
/// the schleifer, Haydn and vertical-turn ornaments.
const _newArticulations = [
  Articulation.spiccato,
  Articulation.stress,
  Articulation.unstress,
  Articulation.softAccent,
  Articulation.snapPizzicato,
  Articulation.stopped,
  Articulation.open,
  Articulation.doubleTongue,
  Articulation.tripleTongue,
];

const _newOrnaments = [
  Ornament.schleifer,
  Ornament.haydn,
  Ornament.verticalTurn,
];

late final SmuflMetadata metadata;

Score _one({Set<Articulation> articulations = const {}, Ornament? ornament}) =>
    Score(
      clef: Clef.treble,
      timeSignature: TimeSignature.fourFour,
      measures: [
        Measure([
          NoteElement(
            pitches: [const Pitch(Step.b, octave: 4)],
            duration: const NoteDuration(DurationBase.whole),
            id: 'n0',
            articulations: articulations,
            ornament: ornament,
          ),
        ]),
      ],
    );

NoteElement _note(Score score) =>
    score.measures.expand((m) => m.elements).whereType<NoteElement>().single;

List<GlyphPrimitive> _glyphs(Score score) => const LayoutEngine()
    .layout(score, LayoutSettings(metadata: metadata))
    .primitives
    .whereType<GlyphPrimitive>()
    .toList();

void main() {
  setUpAll(() {
    final source = File('../crisp_notation/assets/smufl/bravura_metadata.json')
        .readAsStringSync();
    metadata =
        SmuflMetadata.fromJson(jsonDecode(source) as Map<String, Object?>);
  });

  group('model', () {
    test('a note carrying the new marks is a value', () {
      final a = _one(
          articulations: {Articulation.spiccato}, ornament: Ornament.haydn);
      final b = _one(
          articulations: {Articulation.spiccato}, ornament: Ornament.haydn);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(_one(articulations: {Articulation.staccatissimo})));
      expect(_one(ornament: Ornament.verticalTurn),
          isNot(_one(ornament: Ornament.turn)));
    });

    test('the new ornaments are not trill variants', () {
      for (final o in _newOrnaments) {
        expect(o.trillAccidentalAlter, isNull, reason: '$o');
      }
    });
  });

  group('glyphs', () {
    test('every new mark names a glyph in the bundled font', () {
      for (final a in _newArticulations) {
        for (final above in [true, false]) {
          final glyph = SmuflGlyph.articulationGlyph(a, above: above);
          expect(metadata.bBoxOf(glyph).width, greaterThan(0), reason: glyph);
        }
      }
      for (final o in _newOrnaments) {
        final glyph = SmuflGlyph.ornamentGlyph(o);
        expect(metadata.bBoxOf(glyph).width, greaterThan(0), reason: glyph);
      }
    });

    test('spiccato is the stroke, not the staccatissimo wedge', () {
      expect(
          SmuflGlyph.articulationGlyph(Articulation.spiccato, above: true),
          isNot(SmuflGlyph.articulationGlyph(Articulation.staccatissimo,
              above: true)));
    });
  });

  group('layout', () {
    test('each new articulation draws its glyph', () {
      for (final a in _newArticulations) {
        final names = _glyphs(_one(articulations: {a})).map((g) => g.smuflName);
        expect(
          names.any((n) =>
              n == SmuflGlyph.articulationGlyph(a, above: true) ||
              n == SmuflGlyph.articulationGlyph(a, above: false)),
          isTrue,
          reason: '$a not drawn',
        );
      }
    });

    test('each new ornament draws its glyph above the note', () {
      for (final o in _newOrnaments) {
        final glyphs = _glyphs(_one(ornament: o));
        final glyph = glyphs
            .where((g) => g.smuflName == SmuflGlyph.ornamentGlyph(o))
            .single;
        expect(glyph.position.y, lessThan(0), reason: '$o');
      }
    });

    test('stopped and open sit above the staff whatever the stem', () {
      // A high note stems down, a low one up; both put the mark above.
      for (final step in [Step.a, Step.d]) {
        for (final a in [Articulation.stopped, Articulation.open]) {
          final score = Score(
            clef: Clef.treble,
            measures: [
              Measure([
                NoteElement(
                  pitches: [Pitch(step, octave: step == Step.a ? 5 : 4)],
                  duration: const NoteDuration(DurationBase.whole),
                  id: 'n0',
                  articulations: {a},
                ),
              ]),
            ],
          );
          final glyph = _glyphs(score).singleWhere((g) =>
              g.smuflName == SmuflGlyph.articulationGlyph(a, above: true));
          expect(glyph.position.y, lessThan(0), reason: '$a on $step');
        }
      }
    });

    test('a stem-up note puts a stress mark below', () {
      final score = Score(
        clef: Clef.treble,
        measures: [
          Measure([
            NoteElement(
              pitches: [const Pitch(Step.d, octave: 4)],
              duration: const NoteDuration(DurationBase.quarter),
              id: 'n0',
              articulations: const {Articulation.stress},
            ),
          ]),
        ],
      );
      expect(
          _glyphs(score).map((g) => g.smuflName), contains('articStressBelow'));
    });
  });

  group('MusicXML', () {
    const tags = {
      Articulation.spiccato: '<articulations><spiccato/></articulations>',
      Articulation.stress: '<articulations><stress/></articulations>',
      Articulation.unstress: '<articulations><unstress/></articulations>',
      Articulation.softAccent: '<articulations><soft-accent/></articulations>',
      Articulation.snapPizzicato: '<technical><snap-pizzicato/></technical>',
      Articulation.stopped: '<technical><stopped/></technical>',
      Articulation.open: '<technical><open/></technical>',
      Articulation.doubleTongue: '<technical><double-tongue/></technical>',
      Articulation.tripleTongue: '<technical><triple-tongue/></technical>',
    };
    for (final a in _newArticulations) {
      test('$a writes ${tags[a]} and round-trips', () {
        final score = _one(articulations: {a});
        final xml = scoreToMusicXml(score);
        expect(xml, contains(tags[a]));
        expect(_note(scoreFromMusicXml(xml)).articulations, {a});
      });
    }

    const ornamentTags = {
      Ornament.schleifer: '<schleifer/>',
      Ornament.haydn: '<haydn/>',
      Ornament.verticalTurn: '<vertical-turn/>',
    };
    for (final o in _newOrnaments) {
      test('$o writes ${ornamentTags[o]} and round-trips', () {
        final xml = scoreToMusicXml(_one(ornament: o));
        expect(xml, contains('<ornaments>${ornamentTags[o]}</ornaments>'));
        expect(_note(scoreFromMusicXml(xml)).ornament, o);
      });
    }

    test('several new marks on one note survive together', () {
      final score = _one(
        articulations: {
          Articulation.stress,
          Articulation.snapPizzicato,
          Articulation.upBow,
          Articulation.staccato,
        },
        ornament: Ornament.schleifer,
      );
      final back = _note(scoreFromMusicXml(scoreToMusicXml(score)));
      expect(back.articulations, _note(score).articulations);
      expect(back.ornament, Ornament.schleifer);
    });
  });

  group('MEI', () {
    const tokens = {
      Articulation.spiccato: 'spicc',
      Articulation.stress: 'stress',
      Articulation.unstress: 'unstress',
      Articulation.softAccent: 'acc-soft',
      Articulation.snapPizzicato: 'snap',
      Articulation.stopped: 'stop',
      Articulation.open: 'open',
      Articulation.doubleTongue: 'dbltongue',
      Articulation.tripleTongue: 'trpltongue',
    };
    for (final a in _newArticulations) {
      test('$a writes @artic="${tokens[a]}" and round-trips', () {
        final mei = scoreToMei(_one(articulations: {a}));
        expect(mei, contains('artic="${tokens[a]}"'));
        expect(_note(scoreFromMei(mei)).articulations, {a});
      });
    }

    for (final o in _newOrnaments) {
      test('$o writes an <ornam> naming its glyph and round-trips', () {
        final mei = scoreToMei(_one(ornament: o));
        expect(mei, contains('glyph.name="${SmuflGlyph.ornamentGlyph(o)}"'));
        expect(_note(scoreFromMei(mei)).ornament, o);
      });
    }

    test('an <ornam> naming another glyph is ignored', () {
      final mei = scoreToMei(_one(ornament: Ornament.haydn))
          .replaceAll('ornamentHaydn', 'ornamentZigZagLineNoRightEnd');
      expect(_note(scoreFromMei(mei)).ornament, isNull);
    });
  });

  group('MuseScore', () {
    test('every new mark round-trips', () {
      for (final a in _newArticulations) {
        final score = _one(articulations: {a});
        expect(_note(scoreFromMscx(scoreToMscx(score))).articulations, {a},
            reason: '$a');
      }
      for (final o in _newOrnaments) {
        expect(_note(scoreFromMscx(scoreToMscx(_one(ornament: o)))).ornament, o,
            reason: '$o');
      }
    });
  });

  group('LilyPond', () {
    const scripts = {
      Articulation.softAccent: r'\espressivo',
      Articulation.snapPizzicato: r'\snappizzicato',
      Articulation.stopped: r'\stopped',
      Articulation.open: r'\open',
    };
    for (final MapEntry(key: a, value: script) in scripts.entries) {
      test('$a writes $script and reads back', () {
        final ly = scoreToLilyPond(_one(articulations: {a}));
        expect(ly, contains(script));
        expect(_note(scoreFromLilyPond(ly)).articulations, {a});
      });
    }

    test(r'the Haydn ornament is \haydnturn', () {
      final ly = scoreToLilyPond(_one(ornament: Ornament.haydn));
      expect(ly, contains(r'\haydnturn'));
      expect(_note(scoreFromLilyPond(ly)).ornament, Ornament.haydn);
    });

    test('marks with no LilyPond script are dropped, not substituted', () {
      final ly = scoreToLilyPond(_one(
        articulations: {Articulation.spiccato, Articulation.stress},
        ornament: Ornament.schleifer,
      ));
      final note = _note(scoreFromLilyPond(ly));
      expect(note.articulations, isEmpty);
      expect(note.ornament, isNull);
    });
  });

  group('ABC', () {
    const decorations = {
      Articulation.snapPizzicato: '!snap!',
      Articulation.stopped: '!plus!',
      Articulation.open: '!open!',
    };
    for (final MapEntry(key: a, value: deco) in decorations.entries) {
      test('$a writes $deco and reads back', () {
        final abc = scoreToAbc(_one(articulations: {a}));
        expect(abc, contains(deco));
        expect(_note(scoreFromAbc(abc)).articulations, {a});
      });
    }

    test('!+! is the same as !plus!', () {
      const abc = 'X:1\nL:1/4\nK:C\n!+!B4|\n';
      expect(_note(scoreFromAbc(abc)).articulations, {Articulation.stopped});
    });

    test('marks with no ABC decoration are dropped, not substituted', () {
      final abc = scoreToAbc(_one(
        articulations: {Articulation.doubleTongue},
        ornament: Ornament.verticalTurn,
      ));
      final note = _note(scoreFromAbc(abc));
      expect(note.articulations, isEmpty);
      expect(note.ornament, isNull);
    });
  });

  test('kern and braille drop the new ornaments rather than trill them', () {
    for (final o in _newOrnaments) {
      final kern = scoreToKern(_one(ornament: o));
      expect(_note(scoreFromKern(kern)).ornament, isNull, reason: '$o');
      expect(scoreToBraille(_one(ornament: o)), scoreToBraille(_one()),
          reason: '$o');
    }
  });
}
