import '../model/measure.dart';

/// Groups adjacent Guitar Pro beats that share the same tuplet ratio.
List<TupletSpan> groupGpTuplets(List<(int, int)?> ratios, int voice) {
  final spans = <TupletSpan>[];
  var start = -1;
  (int, int)? cur;
  void close(int end) {
    final c = cur;
    if (start >= 0 && c != null && end >= start) {
      spans.add(
        TupletSpan(start, end, actual: c.$1, normal: c.$2, voice: voice),
      );
    }
    start = -1;
    cur = null;
  }

  for (var i = 0; i < ratios.length; i++) {
    final r = ratios[i];
    if (r == null) {
      close(i - 1);
    } else if (cur == null) {
      start = i;
      cur = r;
    } else if (r != cur) {
      close(i - 1);
      start = i;
      cur = r;
    }
  }
  close(ratios.length - 1);
  return spans;
}
