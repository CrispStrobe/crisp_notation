/// Tuplet helpers shared by the format readers — not exported from the
/// package entrypoint.
library;

import '../model/measure.dart';

/// Adds [span], a tuplet just closed, to [spans]. A tuplet closes after the
/// ones nested inside it, but [TupletSpan.outermostFirst] keeps the list order
/// of two over the same notes, so one closing over exactly an inner one's
/// notes goes ahead of it — a duplet inside a triplet must not read back as a
/// triplet inside a duplet.
void addClosedTuplet(List<TupletSpan> spans, TupletSpan span) {
  final inner = spans.indexWhere((o) =>
      o.voice == span.voice &&
      o.startIndex == span.startIndex &&
      o.endIndex == span.endIndex);
  spans.insert(inner < 0 ? spans.length : inner, span);
}
