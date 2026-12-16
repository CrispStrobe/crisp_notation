import '../model/element.dart';
import '../model/measure.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';

/// The written clock treats a lone whole rest as a full bar in any meter.
Fraction meiEventDuration(
    Measure measure, int voice, int index, Fraction? capacity) {
  final layer = measure.voiceAt(voice);
  final event = layer[index];
  if (capacity != null &&
      layer.length == 1 &&
      event is RestElement &&
      !event.hidden &&
      event.duration.base == DurationBase.whole &&
      event.duration.dots == 0) {
    return capacity;
  }
  return measure.effectiveDurationAt(index, voice: voice);
}
