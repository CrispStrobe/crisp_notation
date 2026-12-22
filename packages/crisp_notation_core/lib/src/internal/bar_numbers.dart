/// Bar-number arithmetic shared by `Score.barNumberAt` and the format readers
/// — not exported from the package entrypoint.
library;

import '../model/measure.dart';

/// The number a counted (non-pickup) bar placed at [end] of [measures] would
/// get from the running count alone: one past the last counted bar before it,
/// a multi-measure rest counting every bar it stands for, and a bar's own
/// [Measure.number] restarting the count. 1 when no counted bar precedes it.
int runningBarNumber(List<Measure> measures, int end) {
  var counted = 0;
  for (var i = end - 1; i >= 0; i--) {
    final m = measures[i];
    if (m.pickup) continue;
    final span = m.multiRest ?? 1;
    if (m.number case final n?) return n + counted + span;
    counted += span;
  }
  return counted + 1;
}

/// The displayed number of `measures[index]`, or null for a pickup.
int? barNumberIn(List<Measure> measures, int index) {
  final m = measures[index];
  if (m.pickup) return null;
  return m.number ?? runningBarNumber(measures, index);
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
