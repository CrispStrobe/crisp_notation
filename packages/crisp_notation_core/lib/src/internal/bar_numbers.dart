/// Bar-number arithmetic shared by `Score.barNumberAt` and the format readers
/// — not exported from the package entrypoint.
library;

import '../model/measure.dart';

// Scores treat their measure lists as immutable. Index each list once so
// writers and system layout do not repeatedly walk the preceding bars.
final _barNumbers = Expando<List<int?>>('bar numbers');

/// The displayed number of `measures[index]`, or null for a pickup.
int? barNumberIn(List<Measure> measures, int index) =>
    (_barNumbers[measures] ??= _indexBarNumbers(measures))[index];

List<int?> _indexBarNumbers(List<Measure> measures) {
  final numbers = List<int?>.filled(measures.length, null);
  var next = 1;
  for (final (index, measure) in measures.indexed) {
    if (measure.pickup) continue;
    final number = measure.number ?? next;
    numbers[index] = number;
    next = number + (measure.multiRest ?? 1);
  }
  return numbers;
}

/// The bar number a source states as [label] (MusicXML `<measure number>`,
/// MEI `@n`): a whole number of at least 1, else null — a label such as "12a"
/// or "X1" names a bar without numbering it.
int? statedBarNumber(String? label) {
  final n = int.tryParse(label?.trim() ?? '');
  return n != null && n >= 1 ? n : null;
}

/// [measures] keeping each [Measure.number] only where it breaks the running
/// count. A reader sets the number every bar of its source states; this
/// leaves an override only where the source numbering jumps or restarts, so a
/// file numbered 1..n imports with no overrides at all. A pickup's number is
/// dropped: it stays unnumbered.
List<Measure> keepBreakingBarNumbers(List<Measure> measures) {
  if (!measures.any((m) => m.number != null)) return measures;
  final out = <Measure>[];
  var next = 1; // the running count: what the next counted bar would read
  for (final m in measures) {
    final stated = m.number;
    if (m.pickup) {
      out.add(stated == null ? m : _withoutNumber(m));
      continue;
    }
    final keep = stated != null && stated != next;
    out.add(keep || stated == null ? m : _withoutNumber(m));
    next = (keep ? stated : next) + (m.multiRest ?? 1);
  }
  return out;
}

Measure _withoutNumber(Measure m) => Measure(
      m.elements,
      voice2: m.voice2,
      voice3: m.voice3,
      voice4: m.voice4,
      tuplets: m.tuplets,
      clefChange: m.clefChange,
      inlineClefs: m.inlineClefs,
      keyChange: m.keyChange,
      timeChange: m.timeChange,
      tempoChange: m.tempoChange,
      inlineTempos: m.inlineTempos,
      startRepeat: m.startRepeat,
      endRepeat: m.endRepeat,
      repeatTimes: m.repeatTimes,
      volta: m.volta,
      voltaNumbers: m.voltaNumbers,
      voltaText: m.voltaText,
      voltaOpenEnd: m.voltaOpenEnd,
      voltaContinued: m.voltaContinued,
      multiRest: m.multiRest,
      measureRepeat: m.measureRepeat,
      sectionLabel: m.sectionLabel,
      navigation: m.navigation,
      barline: m.barline,
      pickup: m.pickup,
      actualDuration: m.actualDuration,
    );
