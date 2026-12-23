import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// §2.9 with several voices and accidentals: on a system, every staff's
/// heads at an onset stand in one column. Seeded random bars, two staves of
/// three voices each, chords with seconds, accidentals of every kind.
///
/// A head is measured on its NORMAL side, beside its stem: a chord's second
/// puts one head across the stem (left of a down stem, right of an up one),
/// and a voice a second from another moves aside, as engravers set them.
void main() {
  final meta = SmuflMetadata.fromJson(jsonDecode(
      File('../crisp_notation/assets/smufl/bravura_metadata.json')
          .readAsStringSync()) as Map<String, Object?>);
  final settings = LayoutSettings(metadata: meta);
  final headWidth = meta.bBoxOf('noteheadBlack').width;

  const q = NoteDuration.quarter, e = NoteDuration.eighth;
  const h = NoteDuration.half;
  const steps = ['c', 'd', 'e', 'f', 'g', 'a', 'b'];
  const accidentals = ['', '#', 'b', 'n', '##', 'bb'];

  /// Onset → the staff's column: its leftmost normal-side head.
  Map<Fraction, double> columnsOf(ScoreLayout staff, Measure bar) {
    final heads = <String, List<double>>{};
    final normal = <String, double>{};
    for (final g in staff.primitives.whereType<GlyphPrimitive>()) {
      if (g.elementId != null && g.smuflName.startsWith('notehead')) {
        (heads[g.elementId!] ??= []).add(g.position.x);
      }
    }
    for (final l in staff.primitives.whereType<LinePrimitive>()) {
      if (l.elementId == null || l.from.x != l.to.x) continue;
      if ((l.to.y - l.from.y).abs() <= 2) continue;
      // A down stem's normal heads start at it; an up stem's end at it.
      normal[l.elementId!] =
          l.to.y > l.from.y ? l.from.x : l.from.x - headWidth;
    }
    double headOf(String id) {
      final xs = heads[id]!;
      final stem = normal[id];
      if (stem == null) return xs.reduce(min);
      return xs.reduce((a, b) => (a - stem).abs() <= (b - stem).abs() ? a : b);
    }

    final out = <Fraction, double>{};
    for (final voice in [bar.elements, bar.voice2, bar.voice3]) {
      var t = Fraction.zero;
      for (final el in voice) {
        out[t] = min(out[t] ?? double.infinity, headOf(el.id!));
        t = t + el.duration.toFraction();
      }
    }
    return out;
  }

  test('heads share a column across staves, whatever the accidentals', () {
    final r = Random(2026);
    var id = 0;
    List<NoteElement> voice(int lo, int hi, List<NoteDuration> rhythm) => [
          for (final d in rhythm)
            NoteElement(
                id: 'n${id++}',
                duration: d,
                pitches: [
                  for (var k = 0; k < 1 + r.nextInt(2); k++)
                    Pitch.parse('${steps[r.nextInt(7)]}'
                        '${accidentals[r.nextInt(accidentals.length)]}'
                        '${lo + r.nextInt(hi - lo + 1)}'),
                ].toSet().toList()),
        ];
    for (var trial = 0; trial < 60; trial++) {
      final upper = Measure(voice(5, 5, [q, q, q, q]),
          voice2: voice(4, 4, [e, e, q, h]), voice3: voice(4, 5, [h, q, e, e]));
      final lower = Measure(voice(3, 3, [e, e, q, h]),
          voice2: voice(2, 2, [q, q, q, q]),
          voice3: voice(2, 3, [e, e, e, e, h]));
      Score staff(Clef clef, Measure bar) => Score(
          clef: clef, timeSignature: TimeSignature.fourFour, measures: [bar]);
      final l = layoutStaffSystem(
          StaffSystem([staff(Clef.treble, upper), staff(Clef.bass, lower)]),
          settings);
      final a = columnsOf(l.staves[0], upper);
      final b = columnsOf(l.staves[1], lower);
      for (final onset in a.keys.where(b.containsKey)) {
        expect(a[onset], closeTo(b[onset]!, 1e-6),
            reason: 'trial $trial, onset $onset');
      }
    }
  });
}
