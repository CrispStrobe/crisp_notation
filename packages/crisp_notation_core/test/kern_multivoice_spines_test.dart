// A multi-voice kern staff carries its dynamics, hairpins, lyrics, chord
// symbols and figured bass in parallel spines beside the split `**kern`
// spine, as a single-voice staff does. The split-spine path wrote none of
// them, and the reader took the parallel columns at their header positions,
// so the split shifted every one onto the wrong spine.

import 'dart:math';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Two voices: voice 1 rests on some beats, where voice 2's note carries the
/// markings instead.
Score _generate(Random r) {
  final base = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'c5:q d5 e5 f5 | g5:q a5 b5 c6');
  final measures = [
    for (final (b, m) in base.measures.indexed)
      m.copyWith(
        elements: [
          for (final e in m.elements)
            r.nextInt(4) == 0 ? RestElement(e.duration, id: e.id) : e,
        ],
        voice2: [
          for (var i = 0; i < 4; i++)
            NoteElement(
                pitches: [Pitch(Step.values[r.nextInt(7)], octave: 4)],
                duration: const NoteDuration(DurationBase.quarter),
                id: 'v$b$i'),
        ],
      ),
  ];
  // The note that sounds on each beat in voice 1, else voice 2's.
  final carriers = [
    for (final (b, m) in measures.indexed)
      for (final (i, e) in m.elements.indexed)
        e is NoteElement ? e.id! : 'v$b$i',
  ];
  final chords = <ChordSymbol>[];
  final figures = <FiguredBass>[];
  final dynamics = <DynamicMarking>[];
  final lyrics = <Lyric>[];
  for (final id in carriers) {
    if (r.nextInt(3) == 0) {
      chords.add(ChordSymbol(id, Pitch(Step.values[r.nextInt(7)]),
          ChordSymbolKind.values[r.nextInt(4)]));
    }
    if (r.nextInt(4) == 0) figures.add(FiguredBass(id, const ['6', '4']));
    if (r.nextInt(4) == 0) {
      dynamics.add(DynamicMarking(id, DynamicLevel.values[r.nextInt(6)]));
    }
    for (var v = 1; v <= 2; v++) {
      if (r.nextBool()) {
        lyrics.add(Lyric(id, 'la$v', verse: v, hyphenToNext: r.nextBool()));
      }
    }
  }
  final a = r.nextInt(carriers.length - 2);
  return base.copyWith(
    measures: measures,
    chordSymbols: chords,
    figuredBass: figures,
    dynamics: dynamics,
    lyrics: lyrics,
    hairpins: [
      Hairpin(carriers[a], carriers[a + 2],
          r.nextBool() ? HairpinType.crescendo : HairpinType.diminuendo),
    ],
  );
}

/// The markings by beat (bar.beat), whichever voice holds them.
String _signature(Score s) {
  final beat = <String, String>{};
  for (final (b, m) in s.measures.indexed) {
    for (final (i, e) in m.elements.indexed) {
      beat[e.id!] = '$b.$i';
    }
    for (final (i, e) in m.voice2.indexed) {
      beat[e.id!] = '$b.$i';
    }
  }
  List<String> sorted(Iterable<String> xs) => xs.toList()..sort();
  return [
    ...sorted(
        s.chordSymbols.map((c) => 'c ${beat[c.elementId]} ${chordName(c)}')),
    ...sorted(s.figuredBass.map((f) => 'f ${beat[f.noteId]} ${f.figures}')),
    ...sorted(s.dynamics.map((d) => 'd ${beat[d.elementId]} ${d.level.name}')),
    ...sorted(s.lyrics.map((l) =>
        'l${l.verse} ${beat[l.elementId]} ${l.text}${l.hyphenToNext ? '-' : ''}')),
    ...s.hairpins
        .map((h) => 'h ${beat[h.startId]} ${beat[h.endId]} ${h.type.name}'),
  ].join('\n');
}

void main() {
  test('reads parallel spines beside a split kern spine', () {
    final s = scoreFromKern('''**kern\t**mxhm\t**dynam\t**text
*M4/4\t*\t*\t*
*^\t*\t*\t*
4cc\t4c\tC\tp <\tla-
4dd\t4c\t.\t.\tli
4r\t4c\tG7\t[\tlo
4ff\t4c\t.\t.\t.
=\t=\t=\t=\t=
*v\t*v\t*\t*\t*
*-\t*-\t*-\t*-''');
    final m = s.measures.single;
    final (n0, n1, v2) = (m.elements[0].id, m.elements[1].id, m.voice2[2].id);
    expect(s.chordSymbols.map((c) => '${c.elementId} ${chordName(c)}'),
        ['$n0 C', '$v2 G7']);
    expect(s.dynamics, [DynamicMarking(n0!, DynamicLevel.p)]);
    expect(s.hairpins, [Hairpin(n0, v2!, HairpinType.crescendo)]);
    expect(s.lyrics.map((l) => l.elementId), [n0, n1, v2]);
  });

  test('markings on two-voice scores survive a round trip', () {
    for (var seed = 0; seed < 100; seed++) {
      final score = _generate(Random(seed));
      expect(_signature(scoreFromKern(scoreToKern(score))), _signature(score),
          reason: 'seed $seed');
    }
  });
}
