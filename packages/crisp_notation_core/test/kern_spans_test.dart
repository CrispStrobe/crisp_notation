// Humdrum spans: hairpins in the `**dynam` spine (`<`/`>` start, `[`/`]`
// end), ottavas (`*8va` … `*X8va`, `*8ba` … `*X8ba`) and pedals (`*ped`,
// `*Xped`) as interpretations, glissandos as `H` … `h` on their notes. All
// were dropped by the kern codec.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

List<String> ids(Score s) => [
      for (final m in s.measures)
        for (final e in m.elements) e.id!
    ];

void main() {
  test('reads hairpins, ottavas, pedals and glissandos', () {
    final s = scoreFromKern('''**kern\t**dynam
*M4/4\t*
4c\tp <
4d\t.
4e\t[
*ped\t*
4f\t>
=\t=
*8va\t*
4gH\t.
4ah\t]
*X8va\t*
*Xped\t*
4b\t.
4cc\t.
=\t=
*-\t*-''');
    final n = ids(s);
    expect(s.dynamics, [DynamicMarking(n[0], DynamicLevel.p)]);
    expect(s.hairpins, [
      Hairpin(n[0], n[2], HairpinType.crescendo),
      Hairpin(n[3], n[5], HairpinType.diminuendo),
    ]);
    expect(s.ottavas, [Ottava(n[4], n[5])]);
    expect(s.pedals, [Pedal(n[3], n[6])]);
    expect(s.glissandos, [Glissando(n[4], n[5])]);
  });

  test('every span round-trips through the writer', () {
    final base = Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'c5:q d5 e5 f5 | g5:q a5 b5 c6');
    final n = ids(base);
    final score = base.copyWith(
      dynamics: [DynamicMarking(n[0], DynamicLevel.mf)],
      hairpins: [
        Hairpin(n[0], n[2], HairpinType.crescendo),
        Hairpin(n[2], n[4], HairpinType.diminuendo),
      ],
      ottavas: [Ottava(n[4], n[6], down: true)],
      pedals: [Pedal(n[1], n[5])],
      glissandos: [Glissando(n[6], n[7])],
    );
    final kern = scoreToKern(score);
    expect(kern, contains('*8ba'));
    expect(kern, contains('*Xped'));
    final back = scoreFromKern(kern);
    final m = ids(back);
    String at(String id) => '${m.indexOf(id)}';
    expect([for (final h in back.hairpins) '${at(h.startId)}-${at(h.endId)}'],
        ['0-2', '2-4']);
    expect(back.ottavas.map((o) => '${at(o.startId)}-${at(o.endId)}'), ['4-6']);
    expect(back.ottavas.single.down, isTrue);
    expect(back.pedals.map((p) => '${at(p.startId)}-${at(p.endId)}'), ['1-5']);
    expect(
        back.glissandos.map((g) => '${at(g.startId)}-${at(g.endId)}'), ['6-7']);
    expect(back.dynamics.single.level, DynamicLevel.mf);
  });

  test('a score without spans is written as before', () {
    final score = Score.simple(notes: 'c4:q d4 e4 f4');
    expect(scoreToKern(score), isNot(contains('**dynam')));
  });
  test('ottavas, pedals and glissandos survive a two-voice score', () {
    // The split-spine path wrote none of them.
    final base = Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'c5:q d5 e5 f5 | g5:q a5 b5 c6');
    final score = base.copyWith(measures: [
      for (final (b, m) in base.measures.indexed)
        m.copyWith(voice2: [
          for (var i = 0; i < 4; i++)
            NoteElement(
                pitches: [Pitch(Step.c, octave: 4)],
                duration: const NoteDuration(DurationBase.quarter),
                id: 'v$b$i'),
        ]),
    ]);
    final n = ids(score);
    final spanned = score.copyWith(
      ottavas: [Ottava(n[0], n[2])],
      pedals: [Pedal('v01', 'v11')],
      glissandos: [Glissando(n[5], n[6]), Glissando('v12', 'v13')],
    );
    final kern = scoreToKern(spanned);
    expect(kern, contains('*8va\t*8va'));
    expect(kern, contains('*ped\t*ped'));

    // Ottavas and pedals are interpretations across every sub-spine, so
    // they come back on voice 1 at the same onset; glissandos keep their
    // voice.
    String sig(Score s) {
      final at = <String, String>{};
      final onset = <String, String>{};
      for (final (b, m) in s.measures.indexed) {
        for (final (i, e) in m.elements.indexed) {
          at[e.id!] = '$b.1.$i';
          onset[e.id!] = '$b.$i';
        }
        for (final (i, e) in m.voice2.indexed) {
          at[e.id!] = '$b.2.$i';
          onset[e.id!] = '$b.$i';
        }
      }
      return [
        for (final o in s.ottavas) 'o ${onset[o.startId]} ${onset[o.endId]}',
        for (final p in s.pedals) 'p ${onset[p.startId]} ${onset[p.endId]}',
        for (final g in s.glissandos) 'g ${at[g.startId]} ${at[g.endId]}',
      ].join(', ');
    }

    expect(sig(scoreFromKern(kern)), sig(spanned));
  });
}
