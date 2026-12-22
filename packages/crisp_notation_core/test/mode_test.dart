import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  test('the modes run from Lydian (brightest) to Locrian', () {
    expect(DiatonicMode.values.map((m) => m.brightness),
        [39, 38, 37, 36, 35, 34, 33]);
  });

  test('each mode lowers one degree of the one before', () {
    for (var i = 1; i < DiatonicMode.values.length; i++) {
      final brighter = DiatonicMode.values[i - 1].semitoneOffsets;
      final darker = DiatonicMode.values[i].semitoneOffsets;
      final diffs = [
        for (var d = 0; d < 7; d++) brighter[d] - darker[d],
      ];
      expect(diffs.where((x) => x == 1), hasLength(1));
      expect(diffs.where((x) => x != 0 && x != 1), isEmpty);
    }
  });

  test('Ionian and Aeolian are the major and natural minor scales', () {
    expect(DiatonicMode.ionian.semitoneOffsets,
        Scale.semitoneOffsetsFor(ScaleType.major));
    expect(DiatonicMode.aeolian.semitoneOffsets,
        Scale.semitoneOffsetsFor(ScaleType.naturalMinor));
  });

  test('a mode is found from its degrees, in any order or octave', () {
    expect(DiatonicMode.of([10, 0, 2, 3, 5, 7, 9]), DiatonicMode.dorian);
    expect(DiatonicMode.of([12, 14, 16, 18, 19, 21, 23]), DiatonicMode.lydian);
    expect(DiatonicMode.of(Scale.semitoneOffsetsFor(ScaleType.harmonicMinor)),
        isNull);
    expect(DiatonicMode.of([0, 2, 4]), isNull);
  });

  test('brightness places the minor scales among the modes', () {
    expect(scaleBrightness(Scale.semitoneOffsetsFor(ScaleType.harmonicMinor)),
        DiatonicMode.dorian.brightness);
    expect(scaleBrightness(Scale.semitoneOffsetsFor(ScaleType.melodicMinor)),
        DiatonicMode.mixolydian.brightness);
    // Octaves fold and a repeated degree counts once.
    expect(scaleBrightness([0, 12, 4, 16, 7]), 11);
  });
}
