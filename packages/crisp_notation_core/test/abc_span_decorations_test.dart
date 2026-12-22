// ABC spans written as start/end decorations: ABC 2.1's hairpins
// (`!crescendo(!`/`!<(!` … `!crescendo)!`/`!<)!`) and trill lines
// (`!trill(!` … `!trill)!`), and the abcm2ps/abcjs ottavas (`!8va(!`,
// `!8vb(!`), pedals (`!ped!` … `!ped-up!`) and slides (`!-(!` … `!-)!`).
// All were skipped, so the writer had nothing to write either.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

Score tune(String body) => scoreFromAbc('X:1\nM:4/4\nL:1/4\nK:C\n$body\n');

List<String> ids(Score s) => [
      for (final m in s.measures)
        for (final e in m.elements) e.id!
    ];

void main() {
  test('hairpins in both spellings', () {
    final s = tune('!crescendo(!C D !crescendo)!E !>(!F | G !>)!A B c|]');
    final n = ids(s);
    expect(s.hairpins, [
      Hairpin(n[0], n[2], HairpinType.crescendo),
      Hairpin(n[3], n[5], HairpinType.diminuendo),
    ]);
  });

  test('trill lines, ottavas, pedals and slides', () {
    final s = tune(
        '!trill(!C D !trill)!E F | !8va(!G A !8va)!B c | !ped!C D !ped-up!E !-(!F | !-)!G A B c|]');
    final n = ids(s);
    expect(s.trillExtensions, [TrillExtension(n[0], n[2])]);
    expect(s.ottavas, [Ottava(n[4], n[6])]);
    expect(s.pedals, [Pedal(n[8], n[10])]);
    expect(s.glissandos, [Glissando(n[11], n[12])]);
  });

  test('8vb reads as an ottava down', () {
    final s = tune('!8vb(!C D !8vb)!E F|]');
    expect(s.ottavas.single.down, isTrue);
  });

  test('an unmatched end is ignored', () {
    expect(tune('C D !<)!E F|]').hairpins, isEmpty);
  });

  test('every span round-trips through the writer', () {
    final base = Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'c5:q d5 e5 f5 | g5:q a5 b5 c6');
    final n = ids(base);
    final score = base.copyWith(
      hairpins: [
        Hairpin(n[0], n[2], HairpinType.crescendo),
        Hairpin(n[2], n[4], HairpinType.diminuendo),
      ],
      trillExtensions: [TrillExtension(n[5], n[6])],
      ottavas: [Ottava(n[4], n[7], down: true)],
      pedals: [Pedal(n[0], n[3])],
      glissandos: [Glissando(n[6], n[7])],
    );
    final abc = scoreToAbc(score);
    expect(abc, contains('!<)!!>(!'));
    final back = scoreFromAbc(abc);
    final m = ids(back);
    String at(String id) => '${m.indexOf(id)}';
    expect([for (final h in back.hairpins) '${at(h.startId)}-${at(h.endId)}'],
        ['0-2', '2-4']);
    expect(back.trillExtensions.map((t) => '${at(t.startId)}-${at(t.endId)}'),
        ['5-6']);
    expect(back.ottavas.single.down, isTrue);
    expect(back.pedals.map((p) => '${at(p.startId)}-${at(p.endId)}'), ['0-3']);
    expect(
        back.glissandos.map((g) => '${at(g.startId)}-${at(g.endId)}'), ['6-7']);
  });
}
