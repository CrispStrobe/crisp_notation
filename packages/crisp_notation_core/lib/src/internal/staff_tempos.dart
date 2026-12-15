import '../model/measure.dart';
import '../model/score.dart';
import '../theory/fraction.dart';
import '../theory/tempo.dart';

/// Combines the tempo events of aligned staves into one clock. The uppermost
/// staff takes precedence when events at the same onset disagree.
Map<int, Map<Fraction, Tempo>> mergeStaffTempoChanges(List<Score> staves) {
  final bars = <int, Map<Fraction, Tempo>>{};
  for (final staff in staves.reversed) {
    for (final (index, measure) in staff.measures.indexed) {
      if (measure.tempoChange case final tempo?) {
        (bars[index] ??= {})[Fraction.zero] = tempo;
      }
      for (final change in measure.inlineTempos) {
        (bars[index] ??= {})[change.onset] = change.tempo;
      }
    }
  }
  return bars;
}

/// Gives every staff the same opening tempo and aligned tempo changes.
List<Score> shareStaffTempoChanges(List<Score> staves) {
  if (staves.length < 2) return staves;
  final initial = staves.map((staff) => staff.tempo).nonNulls.firstOrNull;
  final changes = mergeStaffTempoChanges(staves);
  if (initial == null && changes.isEmpty) return staves;
  return [
    for (final staff in staves)
      staff.copyWith(
        tempo: initial,
        measures: [
          for (final (index, measure) in staff.measures.indexed)
            if (changes[index] case final tempos?)
              withMeasureTempoChanges(measure, tempos)
            else
              measure,
        ],
      ),
  ];
}

/// Applies the events at offsets from the start of this measure.
Measure withMeasureTempoChanges(Measure measure, Map<Fraction, Tempo> tempos) {
  final onsets = tempos.keys.where((onset) => onset != Fraction.zero).toList()
    ..sort();
  return measure.copyWith(
    tempoChange: tempos[Fraction.zero],
    inlineTempos: [
      for (final onset in onsets) InlineTempoChange(onset, tempos[onset]!),
    ],
  );
}
