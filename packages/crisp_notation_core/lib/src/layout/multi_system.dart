/// Line breaking: wrap a score into systems of a target width.
library;

import 'dart:math';

import '../model/element.dart';
import '../model/measure.dart';
import '../model/score.dart';
import '../theory/clef.dart';
import '../theory/key_signature.dart';
import '../theory/time_signature.dart';
import 'grand_staff.dart';
import 'layout_engine.dart';
import 'layout_settings.dart';
import 'score_layout.dart';
import 'staff_system.dart';

/// Stretches a system to fill [maxWidth]: returns the layout for the largest
/// spacing stretch whose width still fits.
///
/// [render] lays the system out at a given stretch and [widthOf] reads that
/// layout's width; [initial] is the already-rendered unstretched (1.0) layout,
/// which the caller has checked to be narrower than [maxWidth].
///
/// **Why not a plain bisection.** `width(stretch)` is monotone non-decreasing
/// but only *piecewise*-linear: every advance is
/// `max(ideal * stretch, minNoteGap, lyricReserve)` (see `LayoutEngine`), so
/// the floors flatten the curve in places and it is linear in between. A fixed
/// 24-step bisection ignores that shape and pays 24 **full system layouts** per
/// system — which measured as the single dominant cost of line-breaking a
/// large score (turning justification off made layout 3-25x faster).
///
/// This uses the Illinois variant of *regula falsi*, which fits the shape: on a
/// linear stretch of the curve it lands on the root in one step, while the
/// retained-endpoint halving keeps it from stalling on the flat parts — and it
/// never leaves the bracket, so it keeps bisection's guarantee. Typical cost is
/// ~3-5 layouts instead of 24, for the same accepted result.
///
/// Accepts exactly what the bisection accepted: the widest candidate that still
/// fits, stopping once it is within [tolerance] of [maxWidth].
/// How far short of the margin a justified line may end (staff spaces).
const _justifyTolerance = 0.05;

T _stretchToFit<T>({
  required T Function(double stretch) render,
  required double Function(T layout) widthOf,
  required T initial,
  required double maxWidth,
  double minStretch = 1.0,
  double maxStretch = 4.0,
  int maxIterations = 24,
  double tolerance = _justifyTolerance,
}) {
  // f(stretch) = width - maxWidth. f(min) < 0 by the caller's guard.
  var a = minStretch;
  var fa = widthOf(initial) - maxWidth;
  var best = initial;

  // If even the widest stretch fits, take it — nothing to search for.
  final widest = render(maxStretch);
  var fb = widthOf(widest) - maxWidth;
  if (fb <= 0) return widest;
  var b = maxStretch;

  var retained = 0; // -1 = kept `a` last time, 1 = kept `b`
  for (var i = 0; i < maxIterations; i++) {
    final denom = fb - fa;
    // Regula falsi, falling back to bisection on a flat segment (denominator
    // ~0) or if the secant ever lands outside the bracket.
    var s = denom.abs() < 1e-12 ? (a + b) / 2 : b - fb * (b - a) / denom;
    if (!(s > a && s < b)) s = (a + b) / 2;

    final candidate = render(s);
    final f = widthOf(candidate) - maxWidth;
    if (f <= 0) {
      best = candidate;
      a = s;
      fa = f;
      if (-f < tolerance) break; // fits, and close enough to the target
      if (retained == -1) fb /= 2; // Illinois: deflate the stale endpoint
      retained = -1;
    } else {
      b = s;
      fb = f;
      if (retained == 1) fa /= 2;
      retained = 1;
    }
    if ((b - a).abs() < 1e-9) break;
  }
  return best;
}

/// The last bar of the next line, from [start], chosen for the whole rest of
/// the piece rather than greedily: the breaks that make the lines most even.
///
/// Greedy filling (each line takes bars until the next does not fit) leaves
/// the leftovers to the lines after it — a nearly empty line, a lone bar —
/// and every non-final line is then stretched to the margin. Here each line's
/// cost is its underfill squared, plus a little per line; a last line may be
/// short, but a last line of one bar or two is discouraged. [widthOf] is the
/// estimated natural width of bars `first..last` on one line. A line never
/// crosses a [hardBreaks] start; crossing a [softBreaks] start (a source's
/// own line break) costs extra, so it is kept unless the lines around it come
/// out badly. Lines are bounded by [maxWidth], so this is linear in practice.
int _planNextLine({
  required int start,
  required int count,
  required double Function(int first, int last) widthOf,
  required double maxWidth,
  Set<int> hardBreaks = const {},
  Set<int> softBreaks = const {},
  double firstLineIndent = 0,
  double squeeze = 1.0,
}) {
  const perLine = 4.0, crossSoft = 15.0;
  final best = List<double>.filled(count + 1, double.infinity);
  final next = List<int>.filled(count + 1, count - 1);
  best[count] = 0;
  for (var i = count - 1; i >= start; i--) {
    var crossed = 0.0;
    // The piece's first line is indented (instrument names in front of it).
    final limit = i == 0 ? maxWidth - firstLineIndent : maxWidth;
    for (var j = i; j < count; j++) {
      if (j > i && softBreaks.contains(j)) crossed += crossSoft;
      final w = widthOf(i, j);
      // A line may run a little over at natural spacing ([squeeze]): its
      // spacing is then tightened to fit, at a price that grows fast.
      if (j > i && w > limit * squeeze) break;
      final fill = w / limit;
      final double cost;
      if (w > limit) {
        cost = 400 * (fill - 1) * (fill - 1);
      } else if (j == count - 1) {
        // The last line: short is fine, a lone bar or two less so.
        cost = fill < 0.35 && count - start > 1 ? 40 * (0.35 - fill) : 0;
      } else {
        cost = 100 * (1 - fill) * (1 - fill);
      }
      final total = cost + perLine + crossed + best[j + 1];
      if (total < best[i]) {
        best[i] = total;
        next[i] = j;
      }
      if (hardBreaks.contains(j + 1)) break;
    }
  }
  return next[start];
}

/// The bar holding a score's first syllable, and whether its lyrics have
/// more than one verse — verse numbers print once, where the lyrics begin.
(int?, bool) _lyricStart(Score score) {
  if (score.lyrics.isEmpty) return (null, false);
  final ids = {for (final l in score.lyrics) l.elementId};
  final multi = score.lyrics.map((l) => l.verse).toSet().length >= 2;
  for (var i = 0; i < score.measures.length; i++) {
    final m = score.measures[i];
    for (final v in [m.elements, m.voice2, m.voice3, m.voice4]) {
      if (v.any((e) => ids.contains(e.id))) return (i, multi);
    }
  }
  return (null, multi);
}

/// The tightest a line's spacing may be squeezed to fit one more bar, as a
/// fraction of its natural spacing.
const _minSqueeze = 0.88;

/// One system (line) of a broken score.
class SystemLayout {
  /// The laid-out line.
  final ScoreLayout layout;

  /// Index of the first original measure on this system.
  final int firstMeasure;

  /// Index of the last original measure on this system (inclusive).
  final int lastMeasure;

  /// The bar number printed at the system's start ([Score.barNumberAt] of
  /// [firstMeasure]), or null when it opens on a pickup.
  final int? firstBarNumber;

  /// Creates a system layout.
  const SystemLayout({
    required this.layout,
    required this.firstMeasure,
    required this.lastMeasure,
    this.firstBarNumber,
  });

  @override
  String toString() => 'SystemLayout(measures $firstMeasure..$lastMeasure, '
      'width ${layout.width})';
}

/// A score broken into systems.
class MultiSystemLayout {
  /// The systems, top to bottom.
  final List<SystemLayout> systems;

  /// The width every non-final system was justified to.
  final double maxWidth;

  /// Creates a multi-system layout.
  const MultiSystemLayout({required this.systems, required this.maxWidth});

  /// Total height in staff spaces when systems are stacked [systemGap]
  /// spaces apart (bounding box to bounding box), or [systemDistance] apart
  /// when given (see [gapAfter]).
  double heightWith(double systemGap, {double? systemDistance}) {
    var height = 0.0;
    for (var i = 0; i < systems.length; i++) {
      height += systems[i].layout.height;
      if (i + 1 < systems.length) {
        height += gapAfter(i, systemGap, systemDistance: systemDistance);
      }
    }
    return height;
  }

  /// The gap in staff spaces between the bounding boxes of system [i] and the
  /// next.
  ///
  /// [systemGap] alone; or, with [systemDistance], whatever sets the bottom
  /// staff line of one system that far above the top line of the next, opened
  /// up to [systemGap] wherever their ink would come closer.
  double gapAfter(int i, double systemGap, {double? systemDistance}) {
    final above = systems[i].layout;
    final below = systems[i + 1].layout;
    return _systemGapBetween(
      inkBelow: above.top + above.height - 4,
      inkAbove: -below.top,
      systemGap: systemGap,
      systemDistance: systemDistance,
    );
  }

  @override
  String toString() => 'MultiSystemLayout(${systems.length} systems)';
}

/// Breaks [score] into systems no wider than [maxWidth] staff spaces and
/// justifies every system except the last to exactly that width
/// (via uniform spacing stretch; disable with [justify]). Set [justifyLast] to
/// stretch the final system too, so every line ends on the same right margin.
///
/// [spacingStretch] widens the note spacing of every system, the last
/// included, before any justification; justification only stretches further.
/// With [drawTimeSignature] false the first system leaves out its time
/// signature, which still governs beaming; explicit changes are still drawn.
///
/// Every system restates the clef and key signature current at its first
/// measure; the time signature appears only on the first system and at
/// explicit changes. Non-final systems close with a plain thin barline;
/// only the last carries the end-of-score barline. Slurs whose endpoints cross a
/// break render as per-system continuation segments; dynamics and hairpins whose
/// endpoints fall on different systems are dropped (ties degrade gracefully on
/// their own).
/// A measure wider than [maxWidth] gets its own (overwide) system rather
/// than failing. [systemBreaks] holds measure indices that must **begin** a new
/// system — an explicit line break before each — regardless of remaining width.
MultiSystemLayout layoutSystems(
  Score score,
  LayoutSettings settings, {
  required double maxWidth,
  bool justify = true,
  bool justifyLast = false,
  double spacingStretch = 1.0,
  bool drawTimeSignature = true,
  Set<int> systemBreaks = const {},
  bool showNoteNames = false,
  bool showNoteOctaves = false,
  NoteNameStyle noteNameStyle = NoteNameStyle.letter,
  Map<String, List<int>> extraFingerings = const {},
}) {
  const engine = LayoutEngine();
  if (maxWidth <= 0) {
    throw ArgumentError.value(maxWidth, 'maxWidth', 'must be positive');
  }

  // A score with no measures lays out to no systems (an empty page) — the width
  // maths below reads measureRegions.last / .first, which an empty score lacks.
  if (score.measures.isEmpty) {
    return MultiSystemLayout(systems: const [], maxWidth: maxWidth);
  }

  // Natural widths of every measure, plus the running clef/key/time state
  // at each measure start.
  final natural =
      engine.layout(score, settings, spacingStretch: spacingStretch);
  final measureCount = score.measures.length;
  final (clefAt, keyAt, timeAt) = _stateArrays(score);

  // The time signature is drawn on the first system and where a system
  // starts on an explicit change (the change glyph moves into the leading
  // segment).
  bool drawTimeFor(int firstMeasure) =>
      (firstMeasure == 0 && drawTimeSignature) ||
      score.measures[firstMeasure].timeChange != null;

  // The system's leading segment (clef/key/time restatement) is re-laid
  // per system; measure a one-measure probe for its exact width.
  double leadingWidthFor(int firstMeasure) {
    final probe = engine.layout(
      _slice(score, firstMeasure, firstMeasure, clefAt, keyAt, timeAt),
      settings,
      drawTimeSignature: drawTimeFor(firstMeasure),
      spacingStretch: spacingStretch,
    );
    return probe.measureRegions.first.startX;
  }

  // Cumulative positions from the natural layout are exact for everything
  // between measure starts (barlines, repeat signs, inline changes).
  final finalBarAllowance = natural.width - natural.measureRegions.last.endX;

  // The leading segment depends only on the clef, key and meter in force and
  // whether the meter is restated, so a few probes serve every line start.
  final leadingCache = <String, double>{};
  double leadingAt(int first) => leadingCache.putIfAbsent(
      '${clefAt[first]}|${keyAt[first]}|${timeAt[first]}|'
      '${drawTimeFor(first)}',
      () => leadingWidthFor(first));
  double widthOf(int first, int last) =>
      leadingAt(first) +
      (natural.measureRegions[last].endX -
          natural.measureRegions[first].startX) +
      finalBarAllowance;

  final (lyricStart, _) = _lyricStart(score);
  final systems = <SystemLayout>[];
  var start = 0;
  while (start < measureCount) {
    // The line's bars, planned for the whole rest of the piece. The first
    // measure always goes on the line, even overwide.
    var end = _planNextLine(
      start: start,
      count: measureCount,
      widthOf: widthOf,
      maxWidth: maxWidth,
      hardBreaks: systemBreaks,
    );
    final drawTime = drawTimeFor(start);
    var slice = _slice(score, start, end, clefAt, keyAt, timeAt);
    var layout = engine.layout(slice, settings,
        numberVerses:
            lyricStart == null || (lyricStart >= start && lyricStart <= end),
        spacingStretch: spacingStretch,
        drawTimeSignature: drawTime,
        finalBarline: end == measureCount - 1,
        showNoteNames: showNoteNames,
        showNoteOctaves: showNoteOctaves,
        noteNameStyle: noteNameStyle,
        extraFingerings: extraFingerings);
    // Safety trim: if the estimate was ever optimistic, push measures to
    // the next system rather than overflow.
    while (layout.width > maxWidth && end > start) {
      end--;
      slice = _slice(score, start, end, clefAt, keyAt, timeAt);
      layout = engine.layout(slice, settings,
          numberVerses:
              lyricStart == null || (lyricStart >= start && lyricStart <= end),
          spacingStretch: spacingStretch,
          drawTimeSignature: drawTime,
          finalBarline: end == measureCount - 1,
          showNoteNames: showNoteNames,
          showNoteOctaves: showNoteOctaves,
          noteNameStyle: noteNameStyle,
          extraFingerings: extraFingerings);
    }
    final isLastSystem = end == measureCount - 1;
    if (justify && (justifyLast || !isLastSystem) && layout.width < maxWidth) {
      // Stretch the uniform spacing to hit maxWidth. Every option of the
      // unstretched render carries over (note names were lost here, on every
      // justified line).
      final stretchOf = Map<ScoreLayout, double>.identity();
      ScoreLayout render(double stretch, {bool pad = false}) {
        final l = engine.layout(slice, settings,
            numberVerses: lyricStart == null ||
                (lyricStart >= start && lyricStart <= end),
            spacingStretch: stretch,
            drawTimeSignature: drawTime,
            finalBarline: false,
            targetWidth: pad ? maxWidth : null,
            showNoteNames: showNoteNames,
            showNoteOctaves: showNoteOctaves,
            noteNameStyle: noteNameStyle,
            extraFingerings: extraFingerings);
        stretchOf[l] = stretch;
        return l;
      }

      layout = _stretchToFit<ScoreLayout>(
        render: render,
        widthOf: (l) => l.width,
        initial: layout,
        maxWidth: maxWidth,
        minStretch: spacingStretch,
      );
      // What the widest spacing still leaves is padded, so the right margin
      // stays straight.
      if (layout.width < maxWidth - _justifyTolerance) {
        layout = render(stretchOf[layout] ?? spacingStretch, pad: true);
      }
    }
    systems.add(
      SystemLayout(
          layout: layout,
          firstMeasure: start,
          lastMeasure: end,
          firstBarNumber: score.barNumberAt(start)),
    );
    start = end + 1;
  }
  return MultiSystemLayout(systems: systems, maxWidth: maxWidth);
}

/// One system (line) of a wrapped grand staff.
class GrandStaffSystem {
  /// The laid-out grand-staff line (upper + lower).
  final GrandStaffLayout layout;

  /// Index of the first original measure on this system.
  final int firstMeasure;

  /// Index of the last original measure on this system (inclusive).
  final int lastMeasure;

  /// The bar number printed at the system's start ([Score.barNumberAt] of
  /// [firstMeasure]), or null when it opens on a pickup.
  final int? firstBarNumber;

  /// Creates a grand-staff system.
  const GrandStaffSystem({
    required this.layout,
    required this.firstMeasure,
    required this.lastMeasure,
    this.firstBarNumber,
  });
}

/// A grand staff broken into systems.
class GrandStaffSystems {
  /// The systems, top to bottom.
  final List<GrandStaffSystem> systems;

  /// The target width in staff spaces.
  final double maxWidth;

  /// Creates a wrapped grand staff.
  const GrandStaffSystems({required this.systems, required this.maxWidth});

  /// Total height in staff spaces when systems are stacked [systemGap] spaces
  /// apart (bounding box to bounding box), or [systemDistance] apart when
  /// given (see [gapAfter]).
  double heightWith(double systemGap, {double? systemDistance}) {
    var height = 0.0;
    for (var i = 0; i < systems.length; i++) {
      height += systems[i].layout.height;
      if (i + 1 < systems.length) {
        height += gapAfter(i, systemGap, systemDistance: systemDistance);
      }
    }
    return height;
  }

  /// The gap in staff spaces between the bounding boxes of system [i] and the
  /// next.
  ///
  /// [systemGap] alone; or, with [systemDistance], whatever sets the lower
  /// staff's bottom line that far above the next system's upper top line,
  /// opened up to [systemGap] wherever their ink would come closer.
  double gapAfter(int i, double systemGap, {double? systemDistance}) {
    final above = systems[i].layout.lower;
    final below = systems[i + 1].layout.upper;
    return _systemGapBetween(
      inkBelow: above.top + above.height - 4,
      inkAbove: -below.top,
      systemGap: systemGap,
      systemDistance: systemDistance,
    );
  }
}

/// The bounding-box gap that sets two systems [systemDistance] apart, staff
/// line to staff line, given how far their ink reaches past those lines, and
/// never less than [systemGap].
double _systemGapBetween({
  required double inkBelow,
  required double inkAbove,
  required double systemGap,
  double? systemDistance,
}) =>
    systemDistance == null
        ? systemGap
        : max(systemGap, systemDistance - inkBelow - inkAbove);

/// Breaks a two-staff [grandStaff] into systems no wider than [maxWidth] staff
/// spaces, packing measures by the wider of the two staves so barlines stay
/// aligned, then laying out each system as its own [layoutGrandStaff] (upper +
/// lower). The time signature is drawn only on the first system (and at
/// explicit changes); every non-final system closes with a plain barline.
///
/// Every non-final system is justified to [maxWidth] (disable with [justify])
/// via a **shared note-spacing stretch across both staves** — binary-searched
/// so the slack becomes note spacing, not end-padding, and barlines stay
/// aligned. (Onset columns are still spaced per staff, not gridded across the
/// two — that is a separate, deeper spacing feature.)
///
/// [spacingStretch] widens the note spacing of every system, the last
/// included, before any justification; justification only stretches further.
/// With [drawTimeSignature] false the first system leaves out its time
/// signature, which still governs beaming; explicit changes are still drawn.
///
/// Cross-staff beams are not carried onto wrapped systems (use a single-system
/// [layoutGrandStaff] for those). Throws if the staves disagree on measure
/// count or [maxWidth] is not positive.
GrandStaffSystems layoutGrandStaffSystems(
  GrandStaff grandStaff,
  LayoutSettings settings, {
  required double maxWidth,
  double staffGap = 4.0,
  bool justify = true,
  double spacingStretch = 1.0,
  bool drawTimeSignature = true,
  bool gridAlign = true,
  bool showNoteNames = false,
  bool showNoteOctaves = false,
  NoteNameStyle noteNameStyle = NoteNameStyle.letter,
}) {
  if (maxWidth <= 0) {
    throw ArgumentError.value(maxWidth, 'maxWidth', 'must be positive');
  }
  final upper = grandStaff.upper;
  final lower = grandStaff.lower;
  if (upper.measures.length != lower.measures.length) {
    throw ArgumentError('Grand staff staves must have the same measure count '
        '(${upper.measures.length} vs ${lower.measures.length})');
  }
  const engine = LayoutEngine();
  final naturalU = engine.layout(upper, settings,
      spacingStretch: spacingStretch, drawTimeSignature: drawTimeSignature);
  final naturalL = engine.layout(lower, settings,
      spacingStretch: spacingStretch, drawTimeSignature: drawTimeSignature);
  final n = upper.measures.length;

  double measureWidth(ScoreLayout layout, int i) =>
      layout.measureRegions[i].endX - layout.measureRegions[i].startX;
  final combined = [
    for (var i = 0; i < n; i++)
      max(measureWidth(naturalU, i), measureWidth(naturalL, i)),
  ];
  double leadingOf(ScoreLayout layout) => layout.measureRegions.isEmpty
      ? layout.width
      : layout.measureRegions.first.startX;
  final leadEstimate = max(leadingOf(naturalU), leadingOf(naturalL));

  final upperState = _stateArrays(upper);
  final lowerState = _stateArrays(lower);

  final prefix = <double>[0];
  for (final w in combined) {
    prefix.add(prefix.last + w);
  }
  final lyricStart = [_lyricStart(upper).$1, _lyricStart(lower).$1]
      .nonNulls
      .fold<int?>(null, (a, b) => a == null || b < a ? b : a);
  final systems = <GrandStaffSystem>[];
  var start = 0;
  while (start < n) {
    final end = _planNextLine(
      start: start,
      count: n,
      widthOf: (a, b) => leadEstimate + prefix[b + 1] - prefix[a],
      maxWidth: maxWidth,
    );
    final drawTime = (start == 0 && drawTimeSignature) ||
        upper.measures[start].timeChange != null ||
        lower.measures[start].timeChange != null;
    final isLast = end == n - 1;
    final gs = GrandStaff(
      upper: _slice(
          upper, start, end, upperState.$1, upperState.$2, upperState.$3),
      lower: _slice(
          lower, start, end, lowerState.$1, lowerState.$2, lowerState.$3),
    );
    final stretchOf = Map<GrandStaffLayout, double>.identity();
    GrandStaffLayout render(double stretch, {bool pad = false}) {
      final l = layoutGrandStaff(
        numberVerses:
            lyricStart == null || (lyricStart >= start && lyricStart <= end),
        gs,
        settings,
        staffGap: staffGap,
        drawTimeSignature: drawTime,
        finalBarline: isLast,
        spacingStretch: stretch,
        gridAlign: gridAlign,
        showNoteNames: showNoteNames,
        showNoteOctaves: showNoteOctaves,
        noteNameStyle: noteNameStyle,
        targetWidth: pad ? maxWidth : null,
      );
      stretchOf[l] = stretch;
      return l;
    }

    var layout = render(spacingStretch);
    // Justify non-final systems: binary-search a single spacing stretch (shared
    // by both staves, so barlines stay aligned) up to [maxWidth].
    if (justify && !isLast && layout.width < maxWidth) {
      layout = _stretchToFit<GrandStaffLayout>(
        render: render,
        widthOf: (l) => l.width,
        initial: layout,
        maxWidth: maxWidth,
        minStretch: spacingStretch,
      );
      // What the widest spacing still leaves is padded, so the right margin
      // stays straight.
      if (layout.width < maxWidth - _justifyTolerance) {
        layout = render(stretchOf[layout] ?? spacingStretch, pad: true);
      }
    }
    systems.add(GrandStaffSystem(
        layout: layout,
        firstMeasure: start,
        lastMeasure: end,
        firstBarNumber: grandStaff.upper.barNumberAt(start)));
    start = end + 1;
  }
  return GrandStaffSystems(systems: systems, maxWidth: maxWidth);
}

/// One system (line) of a wrapped multi-part [StaffSystem] document.
class StaffSystemSystem {
  /// The laid-out system line (all parts, aligned).
  final StaffSystemLayout layout;

  /// Index of the first original measure on this system.
  final int firstMeasure;

  /// Index of the last original measure on this system (inclusive).
  final int lastMeasure;

  /// The document part each of [layout]'s staves shows, top to bottom, when
  /// some parts are hidden on this system (hide-empty, or a partial staff with
  /// nothing here); null when every part is shown.
  final List<int>? partIndices;

  /// How far right of the others this system starts, in staff spaces: the
  /// first system's indent, where its instrument names stand.
  final double indent;

  /// The bar number printed at the system's start ([Score.barNumberAt] of
  /// [firstMeasure]), or null when it opens on a pickup.
  final int? firstBarNumber;

  /// Creates a multi-part system.
  const StaffSystemSystem({
    required this.layout,
    required this.firstMeasure,
    required this.lastMeasure,
    this.partIndices,
    this.indent = 0,
    this.firstBarNumber,
  });

  /// The document part shown by staff [staff] of this system's [layout].
  int partIndexOf(int staff) => partIndices?[staff] ?? staff;
}

/// An N-part [StaffSystem] document (Workshop contract C6) broken into systems.
class StaffSystemSystems {
  /// The systems, top to bottom.
  final List<StaffSystemSystem> systems;

  /// The target width in staff spaces.
  final double maxWidth;

  /// Creates a wrapped multi-part document.
  const StaffSystemSystems({required this.systems, required this.maxWidth});

  /// Total height in staff spaces when systems are stacked [systemGap] spaces
  /// apart (bounding box to bounding box).
  double heightWith(double systemGap) {
    var height = 0.0;
    for (final system in systems) {
      height += system.layout.height;
    }
    return height + systemGap * (systems.length - 1);
  }
}

/// Breaks an N-part [document] into systems no wider than [maxWidth] staff
/// spaces — the multi-part counterpart of [layoutGrandStaffSystems]. Measures
/// are packed by the widest part so barlines stay aligned across every part,
/// then each system is laid out with [layoutStaffSystem] (its brackets and
/// barline connectors intact). The time signature is drawn only on the first
/// system (and at explicit changes); every non-final system closes with a plain
/// barline and, unless [justify] is false, is stretched to fill [maxWidth] via
/// a shared note-spacing stretch (so slack becomes note spacing and barlines
/// stay aligned).
///
/// With [hideEmptyStaves], a part whose measures over a system's range are
/// entirely rests (or a multi-measure rest) is dropped from that system — the
/// standard orchestral space-saver. The first system always shows every part
/// (so the full instrumentation reads once), and a system that would otherwise
/// be blank keeps all its parts. Brackets and barline groups clip to the parts
/// that remain.
///
/// Throws if the parts disagree on measure count or [maxWidth] is not positive.
StaffSystemSystems layoutStaffSystemSystems(
  StaffSystem document,
  LayoutSettings settings, {
  required double maxWidth,
  double staffGap = 4.0,
  bool justify = true,
  bool justifyLast = false,
  bool gridAlign = true,
  bool hideEmptyStaves = false,
  Set<int> systemBreaks = const {},
  bool showNoteNames = false,
  bool showNoteOctaves = false,
  NoteNameStyle noteNameStyle = NoteNameStyle.letter,
  double firstSystemIndent = 0,
}) {
  if (maxWidth <= 0) {
    throw ArgumentError.value(maxWidth, 'maxWidth', 'must be positive');
  }
  if (firstSystemIndent < 0 || firstSystemIndent >= maxWidth) {
    throw ArgumentError.value(
        firstSystemIndent, 'firstSystemIndent', 'must be in [0, maxWidth)');
  }
  final parts = document.staves;
  final n = parts.first.measures.length;
  for (final p in parts) {
    if (p.measures.length != n) {
      throw ArgumentError('all parts must have the same measure count');
    }
  }
  const engine = LayoutEngine();
  final naturals = [for (final p in parts) engine.layout(p, settings)];
  double measureWidth(ScoreLayout l, int i) =>
      l.measureRegions[i].endX - l.measureRegions[i].startX;
  final combined = [
    for (var i = 0; i < n; i++)
      naturals.map((l) => measureWidth(l, i)).reduce(max),
  ];
  double leadingOf(ScoreLayout l) =>
      l.measureRegions.isEmpty ? l.width : l.measureRegions.first.startX;
  final leadEstimate = naturals.map(leadingOf).reduce(max);
  final states = [for (final p in parts) _stateArrays(p)];
  final hardBreaks = {...systemBreaks, ...document.pageBreaks};
  final sourceBreaks = document.systemBreaks.difference(hardBreaks);

  // The parts to show on the system covering [start]..[end]: with hide-empty,
  // parts silent throughout the range are dropped — except on the first system
  // and unless every part is silent (a blank system keeps them all).
  List<int> visibleFor(int start, int end) {
    // A partial staff (ossia, divisi) or a cutaway one appears only where
    // it has notes, on every system including the first.
    final clipped = document.clippedStaves;
    final all = [
      for (var i = 0; i < parts.length; i++)
        if (!clipped.contains(i) || !_isSilentRange(parts[i], start, end)) i,
    ];
    if (all.isEmpty) all.add(0);
    if (!hideEmptyStaves || start == 0) return all;
    final shown = [
      for (var i = 0; i < parts.length; i++)
        if (!_isSilentRange(parts[i], start, end)) i,
    ];
    if (shown.isEmpty || shown.length == all.length) return all;
    return shown;
  }

  // The per-system document over just [visible] parts, with brackets and
  // barline groups clipped to those parts (so a hidden staff neither carries
  // nor bridges a connector).
  StaffSystem buildSysDoc(int start, int end, List<int> visible) {
    List<int> remap(int first, int last) => [
          for (var p = 0; p < visible.length; p++)
            if (visible[p] >= first && visible[p] <= last) p,
        ];
    final brackets = <StaffBracket>[];
    for (final b in document.brackets) {
      final pos = remap(b.first, b.last);
      if (pos.isNotEmpty) {
        brackets.add(StaffBracket(pos.first, pos.last, kind: b.kind));
      }
    }
    final groups = <BarlineGroup>[];
    for (final g in document.barlineGroups) {
      final pos = remap(g.first, g.last);
      if (pos.isNotEmpty) groups.add(BarlineGroup(pos.first, pos.last));
    }
    return StaffSystem(
      [
        for (final pi in visible)
          _slice(parts[pi], start, end, states[pi].$1, states[pi].$2,
              states[pi].$3),
      ],
      brackets: brackets,
      connectBarlines: document.connectBarlines,
      barlineGroups: groups,
      partialStaves: {
        for (var p = 0; p < visible.length; p++)
          if (document.partialStaves.contains(visible[p])) p,
      },
      cutawayStaves: {
        for (var p = 0; p < visible.length; p++)
          if (document.cutawayStaves.contains(visible[p])) p,
      },
      cueStaves: {
        for (var p = 0; p < visible.length; p++)
          if (document.cueStaves.contains(visible[p])) p,
      },
      crossStaffChords: document.crossStaffChords,
    );
  }

  final prefix = <double>[0];
  for (final w in combined) {
    prefix.add(prefix.last + w);
  }
  final lyricStart = [for (final p in parts) _lyricStart(p).$1]
      .nonNulls
      .fold<int?>(null, (a, b) => a == null || b < a ? b : a);
  final systems = <StaffSystemSystem>[];
  var start = 0;
  while (start < n) {
    final indent = start == 0 ? firstSystemIndent : 0.0;
    final lineWidth = maxWidth - indent;
    var end = _planNextLine(
      start: start,
      count: n,
      widthOf: (a, b) => leadEstimate + prefix[b + 1] - prefix[a],
      maxWidth: maxWidth,
      hardBreaks: hardBreaks,
      softBreaks: sourceBreaks,
      firstLineIndent: firstSystemIndent,
      squeeze: 1 / _minSqueeze,
    );
    late StaffSystemLayout layout;
    var visible = const <int>[];
    while (true) {
      // Polymeter: restate the time signature at a system start if *any*
      // staff's own meter changes there (not just part 0), so a per-staff
      // meter change is never dropped at a wrap boundary. Each staff still
      // draws its own meter.
      final drawTime =
          start == 0 || parts.any((p) => p.measures[start].timeChange != null);
      final isLast = end == n - 1;
      // Visibility is decided per system here (with the first-system /
      // all-silent rules); the reduced [sysDoc] then lays out with hide-empty
      // off.
      visible = visibleFor(start, end);
      final sysDoc = buildSysDoc(start, end, visible);
      final stretchOf = Map<StaffSystemLayout, double>.identity();
      StaffSystemLayout render(double stretch, {bool pad = false}) {
        final l = layoutStaffSystem(
          numberVerses:
              lyricStart == null || (lyricStart >= start && lyricStart <= end),
          sysDoc,
          settings,
          staffGap: staffGap,
          gridAlign: gridAlign,
          drawTimeSignature: drawTime,
          finalBarline: isLast,
          targetWidth: pad ? lineWidth : null,
          spacingStretch: stretch,
          showNoteNames: showNoteNames,
          showNoteOctaves: showNoteOctaves,
          noteNameStyle: noteNameStyle,
        );
        stretchOf[l] = stretch;
        return l;
      }

      // Unjustified, only a lone bar is padded out to the margin.
      layout = render(1.0, pad: !justify && !isLast && end == start);
      // A line just over the width tightens its spacing (never its ink
      // floors) rather than give up a bar, as engravers squeeze a line.
      var squeezed = false;
      if (layout.width > lineWidth && end > start) {
        final tight = render(_minSqueeze);
        if (tight.width <= lineWidth) {
          layout = _stretchToFit<StaffSystemLayout>(
            render: render,
            widthOf: (l) => l.width,
            initial: tight,
            maxWidth: lineWidth,
            minStretch: _minSqueeze,
            maxStretch: 1.0,
          );
          squeezed = true;
        }
      }
      if (justify &&
          (justifyLast || !isLast) &&
          !squeezed &&
          layout.width < lineWidth) {
        layout = _stretchToFit<StaffSystemLayout>(
          render: render,
          widthOf: (l) => l.width,
          initial: layout,
          maxWidth: lineWidth,
        );
        // What the widest spacing still leaves (a lone whole note cannot
        // spread to the margin) is padded, so the right margin stays
        // straight; the last bar runs on to the moved barline.
        if (layout.width < lineWidth - _justifyTolerance) {
          layout = render(stretchOf[layout]!, pad: true);
        }
      }
      if (layout.width <= lineWidth || end == start) break;
      end--;
    }
    systems.add(StaffSystemSystem(
      layout: layout,
      firstMeasure: start,
      lastMeasure: end,
      partIndices: visible.length == parts.length ? null : visible,
      indent: indent,
      firstBarNumber: document.staves.first.barNumberAt(start),
    ));
    start = end + 1;
  }
  return StaffSystemSystems(systems: systems, maxWidth: maxWidth);
}

/// Whether [part] is silent across measures [start]..[end]: every voice-1 and
/// voice-2 element is a rest (a multi-measure rest counts as silent).
bool _isSilentRange(Score part, int start, int end) {
  for (var i = start; i <= end; i++) {
    final measure = part.measures[i];
    if (measure.multiRest != null) continue;
    for (final element in measure.elements) {
      if (element is! RestElement) return false;
    }
    for (final element in measure.voice2) {
      if (element is! RestElement) return false;
    }
  }
  return true;
}

/// The running clef/key/time state at each measure start of [score].
(List<Clef>, List<KeySignature>, List<TimeSignature?>) _stateArrays(
    Score score) {
  final n = score.measures.length;
  final clefAt = List<Clef>.filled(n + 1, score.clef);
  final keyAt = List<KeySignature>.filled(n + 1, score.keySignature);
  final timeAt = List<TimeSignature?>.filled(n + 1, score.timeSignature);
  var clef = score.clef;
  var key = score.keySignature;
  var time = score.timeSignature;
  for (var i = 0; i < n; i++) {
    final m = score.measures[i];
    clef = m.clefChange ?? clef;
    key = m.keyChange ?? key;
    time = m.timeChange ?? time;
    clefAt[i] = clef;
    keyAt[i] = key;
    timeAt[i] = time;
    for (final inline in m.inlineClefs) {
      clef = inline.clef;
    }
    clefAt[i + 1] = clef;
    keyAt[i + 1] = key;
    timeAt[i + 1] = time;
  }
  return (clefAt, keyAt, timeAt);
}

/// A sub-score of measures [first]..[last] with the correct starting
/// state and only the spans that fit entirely inside the slice.
Score _slice(
  Score score,
  int first,
  int last,
  List<Clef> clefAt,
  List<KeySignature> keyAt,
  List<TimeSignature?> timeAt,
) {
  final measures = <Measure>[];
  for (var i = first; i <= last; i++) {
    var measure = score.measures[i];
    if (i == first &&
        (measure.clefChange != null ||
            measure.keyChange != null ||
            measure.timeChange != null)) {
      // The change is expressed by the system's leading state instead.
      measure = Measure(
        measure.elements,
        voice2: measure.voice2,
        voice3: measure.voice3,
        voice4: measure.voice4,
        tuplets: measure.tuplets,
        clefChange: null,
        inlineClefs: measure.inlineClefs,
        keyChange: null,
        timeChange: null,
        tempoChange: measure.tempoChange,
        inlineTempos: measure.inlineTempos,
        startRepeat: measure.startRepeat,
        endRepeat: measure.endRepeat,
        repeatTimes: measure.repeatTimes,
        volta: measure.volta,
        voltaNumbers: measure.voltaNumbers,
        voltaText: measure.voltaText,
        voltaOpenEnd: measure.voltaOpenEnd,
        voltaContinued: measure.voltaContinued,
        multiRest: measure.multiRest,
        measureRepeat: measure.measureRepeat,
        navigation: measure.navigation,
        sectionLabel: measure.sectionLabel,
        barline: measure.barline,
        pickup: measure.pickup,
        number: measure.number,
        actualDuration: measure.actualDuration,
      );
    }
    // An ending that crosses the system break is one bracket in two parts:
    // the first left open at the system's end, the rest a plain line from
    // the next system's start — no second label, no hooks at the break.
    if (i == first &&
        i > 0 &&
        score.measures[i - 1].voltaContinuesInto(measure)) {
      measure = measure.copyWith(voltaContinued: true);
    }
    if (i == last &&
        i + 1 < score.measures.length &&
        measure.voltaContinuesInto(score.measures[i + 1])) {
      measure = measure.copyWith(voltaOpenEnd: true);
    }
    measures.add(measure);
  }

  final ids = <String>{
    for (final measure in measures) ...[
      for (final element in measure.elements)
        if (element.id != null) element.id!,
      for (final element in measure.voice2)
        if (element.id != null) element.id!,
      for (final element in measure.voice3)
        if (element.id != null) element.id!,
      for (final element in measure.voice4)
        if (element.id != null) element.id!,
    ],
  };
  final allNoteIds = _noteIdsInOrder(score.measures);
  final sliceNoteIds = _noteIdsInOrder(measures);
  final globalIndex = {
    for (var i = 0; i < allNoteIds.length; i++) allNoteIds[i]: i,
  };
  final sliceIndices = [
    for (final id in sliceNoteIds)
      if (globalIndex[id] != null) globalIndex[id]!,
  ];
  final sliceStart = sliceIndices.isEmpty ? null : sliceIndices.reduce(min);
  final sliceEnd = sliceIndices.isEmpty ? null : sliceIndices.reduce(max);
  return Score(
    clef: clefAt[first],
    keySignature: keyAt[first],
    // The time signature shows on the first system and where it changes.
    // Kept even when not drawn — beaming windows derive from it.
    timeSignature: timeAt[first],
    measures: measures,
    slurs: _slurSegmentsForSlice(
      score.slurs,
      ids,
      sliceNoteIds,
      globalIndex,
      sliceStart,
      sliceEnd,
    ),
    dynamics: [
      for (final marking in score.dynamics)
        if (ids.contains(marking.elementId)) marking,
    ],
    hairpins: [
      for (final hairpin in score.hairpins)
        if (ids.contains(hairpin.startId) && ids.contains(hairpin.endId))
          hairpin,
    ],
    lyrics: [
      for (final lyric in score.lyrics)
        if (ids.contains(lyric.elementId)) lyric,
    ],
    annotations: [
      for (final annotation in score.annotations)
        if (ids.contains(annotation.elementId)) annotation,
    ],
    // Chord symbols anchor to a note id exactly as annotations do, and
    // `_layoutAnnotations` THROWS on an id it cannot resolve — so they have to
    // be filtered to this slice, not merely forwarded. Omitting them here made
    // them vanish from every multi-system, grand-staff, multi-part and paged
    // render, which is every score view an app puts in front of a reader; only
    // the single-system `StaffView` path ever showed them.
    chordSymbols: [
      for (final symbol in score.chordSymbols)
        if (ids.contains(symbol.elementId)) symbol,
    ],
    glissandos: [
      for (final gliss in score.glissandos)
        if (ids.contains(gliss.startId) && ids.contains(gliss.endId)) gliss,
    ],
    pedals: [
      for (final pedal in score.pedals)
        if (ids.contains(pedal.startId) && ids.contains(pedal.endId)) pedal,
    ],
    featheredBeams: [
      for (final fb in score.featheredBeams)
        if (ids.contains(fb.startId) && ids.contains(fb.endId)) fb,
    ],
    beamSlants: [
      for (final bs in score.beamSlants)
        if (ids.contains(bs.startId) && ids.contains(bs.endId)) bs,
    ],
    beamSpans: [
      for (final span in score.beamSpans)
        if (ids.contains(span.startId) && ids.contains(span.endId)) span,
    ],
    // A beam over a barline stays when both its ends are on this system (it
    // cannot cross a line break). Dropped here, every multi-system render
    // lost it.
    crossMeasureBeams: [
      for (final cb in score.crossMeasureBeams)
        if (ids.contains(cb.startId) && ids.contains(cb.endId)) cb,
    ],
    // A system with no stated group in it still flags its notes rather than
    // beaming them by the meter.
    beamsExplicit: score.beamsExplicit,
    sectionOrder: score.sectionOrder,
    repeatsOnReturn: score.repeatsOnReturn,
    bends: [
      for (final bend in score.bends)
        if (ids.contains(bend.noteId)) bend,
    ],
    vibratos: [
      for (final vibrato in score.vibratos)
        if (ids.contains(vibrato.noteId)) vibrato,
    ],
    palmMutes: [
      for (final pm in score.palmMutes)
        if (ids.contains(pm.startId) && ids.contains(pm.endId)) pm,
    ],
    letRings: [
      for (final lr in score.letRings)
        if (ids.contains(lr.startId) && ids.contains(lr.endId)) lr,
    ],
    tabNoteMarks: [
      for (final tm in score.tabNoteMarks)
        if (ids.contains(tm.noteId)) tm,
    ],
    tabVoicings: [
      for (final tv in score.tabVoicings)
        if (ids.contains(tv.noteId)) tv,
    ],
    taps: [
      for (final tap in score.taps)
        if (ids.contains(tap.noteId)) tap,
    ],
    tremoloBars: [
      for (final tb in score.tremoloBars)
        if (ids.contains(tb.noteId)) tb,
    ],
    chordDiagrams: [
      for (final cd in score.chordDiagrams)
        if (ids.contains(cd.elementId)) cd,
    ],
    transposition: score.transposition,
    metadata: score.metadata,
    // The opening tempo belongs to the first system only; a later system
    // would otherwise restate it at its start.
    tempo: first == 0 ? score.tempo : null,
  );
}

List<String> _noteIdsInOrder(List<Measure> measures) => [
      for (final measure in measures)
        for (final voice in measure.voices)
          for (final element in voice)
            if (element is NoteElement && element.id != null) element.id!,
    ];

List<Slur> _slurSegmentsForSlice(
  List<Slur> slurs,
  Set<String> ids,
  List<String> sliceNoteIds,
  Map<String, int> globalIndex,
  int? sliceStart,
  int? sliceEnd,
) {
  if (sliceStart == null || sliceEnd == null) return const [];
  final out = <Slur>[];
  for (final slur in slurs) {
    final start = globalIndex[slur.startId];
    final end = globalIndex[slur.endId];
    if (start == null || end == null || end <= start) continue;
    if (end < sliceStart || start > sliceEnd) continue;
    final containsStart = ids.contains(slur.startId);
    final containsEnd = ids.contains(slur.endId);
    if (!containsStart && !containsEnd) continue;

    final startId = containsStart
        ? slur.startId
        : sliceNoteIds.firstWhere(
            (id) => (globalIndex[id] ?? -1) >= start,
            orElse: () => '',
          );
    final endId = containsEnd
        ? slur.endId
        : sliceNoteIds.lastWhere(
            (id) => (globalIndex[id] ?? 1 << 30) <= end,
            orElse: () => '',
          );
    if (startId.isEmpty || endId.isEmpty || startId == endId) continue;
    out.add(Slur(startId, endId, placement: slur.placement));
  }
  return out;
}
