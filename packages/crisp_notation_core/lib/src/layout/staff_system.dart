/// N-staff systems: several notation staves stacked as one system with
/// aligned barlines and optional bracket/brace grouping. Generalizes the
/// two-staff [GrandStaff].
library;

import 'dart:math' as math;

import '../model/element.dart';
import '../model/measure.dart';
import '../model/score.dart';
import '../theory/fraction.dart';
import 'grand_staff.dart'
    show
        CrossStaffChord,
        alignedColumns,
        alignedPrefixes,
        crossStaffChordStems,
        withStems;
import 'layout_engine.dart';
import 'layout_settings.dart';
import 'score_layout.dart';

/// The left-edge sign joining a contiguous run of staves.
enum StaffBracketKind {
  /// A curly brace `{` — a single instrument on multiple staves (piano, organ).
  brace,

  /// A square bracket `[` — a section of instruments (strings, winds).
  bracket,
}

/// Groups staves [first]..[last] (inclusive, 0-based) with a [kind] sign drawn
/// at the system's left edge.
class StaffBracket {
  /// First staff index in the group.
  final int first;

  /// Last staff index in the group (inclusive).
  final int last;

  /// The sign to draw.
  final StaffBracketKind kind;

  /// Creates a staff group [first]..[last] joined by [kind].
  const StaffBracket(this.first, this.last,
      {this.kind = StaffBracketKind.bracket})
      : assert(last >= first, 'last must be >= first');

  @override
  bool operator ==(Object other) =>
      other is StaffBracket &&
      other.first == first &&
      other.last == last &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(first, last, kind);

  @override
  String toString() => 'StaffBracket($first..$last, ${kind.name})';
}

/// A contiguous run of staves [first]..[last] (inclusive, 0-based) whose
/// barlines are drawn through the inter-staff gaps within the group — the
/// "custom-span barline". Staves outside every group get their own per-staff
/// barlines (no connection to their neighbours).
///
/// A single group spanning every staff reproduces
/// `StaffSystem.connectBarlines: true` (one continuous systemic barline); a
/// system with two groups (e.g. strings connected, winds connected, but the
/// barline broken between the sections) is what all-or-nothing
/// [StaffSystem.connectBarlines] could not express.
class BarlineGroup {
  /// First staff index in the group (0-based).
  final int first;

  /// Last staff index in the group (inclusive).
  final int last;

  /// Creates a barline group over staves [first]..[last].
  const BarlineGroup(this.first, this.last)
      : assert(last >= first, 'last must be >= first'),
        assert(first >= 0, 'first must be >= 0');

  /// Whether staff [index] falls inside this group.
  bool contains(int index) => index >= first && index <= last;

  @override
  bool operator ==(Object other) =>
      other is BarlineGroup && other.first == first && other.last == last;

  @override
  int get hashCode => Object.hash(first, last);

  @override
  String toString() => 'BarlineGroup($first..$last)';
}

/// Several [Score] staves rendered as one aligned system. Element ids should be
/// unique across staves so interaction stays unambiguous.
class StaffSystem {
  /// The staves, top to bottom.
  final List<Score> staves;

  /// Bracket/brace groups drawn at the left edge (may be empty or nested).
  final List<StaffBracket> brackets;

  /// Whether barlines are drawn continuously through the whole system. Ignored
  /// when [barlineGroups] is non-empty (the groups take precedence); it stays
  /// the simple switch for the fully-connected / fully-disconnected cases.
  final bool connectBarlines;

  /// Contiguous staff-index runs whose barlines connect through the group. An
  /// empty list defers to [connectBarlines] (one implicit group over every
  /// staff, or per-staff) — see [effectiveBarlineGroups].
  final List<BarlineGroup> barlineGroups;

  /// Measure indices that must begin a new system, preserving source line
  /// breaks such as MusicXML `<print new-system="yes">`.
  final Set<int> systemBreaks;

  /// Source measures that begin a new page.
  final Set<int> pageBreaks;

  /// Indices of PARTIAL staves: an ossia above a staff, or a divisi staff
  /// below one. A partial staff is drawn only over the bars where it has
  /// notes — its staff lines, barlines and ink are clipped to them — and only
  /// on systems where it has any; it joins note alignment but not the
  /// systemic barlines.
  final Set<int> partialStaves;

  /// Indices of CUTAWAY staves: full parts drawn, like a partial staff,
  /// only over the bars where they have notes, and only on systems where
  /// they have any. Unlike a partial staff they keep their brackets.
  final Set<int> cutawayStaves;

  /// The staves drawn only where they have notes: [partialStaves] and
  /// [cutawayStaves].
  Set<int> get clippedStaves => {...partialStaves, ...cutawayStaves};

  /// Indices of staves drawn at cue size, [cueStaffScale] of a staff space:
  /// an ossia. Their notes still stand in the columns of the staves around
  /// them; their bottom line sits where a full staff's would.
  final Set<int> cueStaves;

  /// Chords written across two adjacent staves (a piano part) on one stem,
  /// by element id; drawn where both halves sit on neighbouring staves.
  final List<CrossStaffChord> crossStaffChords;

  /// Creates a system from [staves] (at least one).
  const StaffSystem(
    this.staves, {
    this.brackets = const [],
    this.connectBarlines = true,
    this.barlineGroups = const [],
    this.systemBreaks = const {},
    this.pageBreaks = const {},
    this.partialStaves = const {},
    this.cutawayStaves = const {},
    this.cueStaves = const {},
    this.crossStaffChords = const [],
  }) : assert(staves.length > 0, 'a system needs at least one staff');

  /// The barline groups to draw: [barlineGroups] as given, or — when that is
  /// empty — a single group spanning every staff (when [connectBarlines]) or
  /// one group per staff (when not). The custom-span barline breaks in the gap
  /// between adjacent groups.
  List<BarlineGroup> get effectiveBarlineGroups {
    if (barlineGroups.isNotEmpty) return barlineGroups;
    if (connectBarlines) return [BarlineGroup(0, staves.length - 1)];
    return [for (var i = 0; i < staves.length; i++) BarlineGroup(i, i)];
  }

  /// This system with every transposing staff shown at concert (sounding)
  /// pitch — the "concert-pitch toggle". Non-transposing staves are unchanged.
  StaffSystem atConcertPitch() => StaffSystem(
        [for (final staff in staves) staff.atConcertPitch()],
        brackets: brackets,
        connectBarlines: connectBarlines,
        barlineGroups: barlineGroups,
        systemBreaks: systemBreaks,
        pageBreaks: pageBreaks,
        partialStaves: partialStaves,
        cutawayStaves: cutawayStaves,
        cueStaves: cueStaves,
        crossStaffChords: crossStaffChords,
      );

  @override
  bool operator ==(Object other) =>
      other is StaffSystem &&
      _listEquals(other.staves, staves) &&
      _listEquals(other.brackets, brackets) &&
      other.connectBarlines == connectBarlines &&
      _listEquals(other.barlineGroups, barlineGroups) &&
      _setEquals(other.systemBreaks, systemBreaks) &&
      _setEquals(other.pageBreaks, pageBreaks) &&
      _setEquals(other.partialStaves, partialStaves) &&
      _setEquals(other.cutawayStaves, cutawayStaves) &&
      _setEquals(other.cueStaves, cueStaves) &&
      _listEquals(other.crossStaffChords, crossStaffChords);

  @override
  int get hashCode => Object.hash(
      Object.hashAll(staves),
      Object.hashAll(brackets),
      connectBarlines,
      Object.hashAll(barlineGroups),
      Object.hashAllUnordered(systemBreaks),
      Object.hashAllUnordered(pageBreaks),
      Object.hashAll(partialStaves),
      Object.hashAllUnordered(cutawayStaves),
      Object.hashAllUnordered(cueStaves),
      Object.hashAll(crossStaffChords));

  @override
  String toString() => 'StaffSystem(${staves.length} staves)';
}

/// The bottom-line-to-top-line gap [upper] and [lower] need so that their ink
/// keeps [_inkClearance] apart at every x (and half a column either side).
/// Without both profiles, or with cross-staff stems still to be drawn into
/// the gap, their whole extents decide, as before.
double _inkGap(ScoreLayout upper, ScoreLayout lower) {
  const boxClearance = 0.8;
  final byExtents = upper.top + upper.height - lower.top - 4 + boxClearance;
  final a = upper.inkProfile, b = lower.inkProfile;
  if (a == null ||
      b == null ||
      a.columnWidth != b.columnWidth ||
      upper.crossStaffStubs.isNotEmpty ||
      lower.crossStaffStubs.isNotEmpty) {
    return byExtents;
  }
  var need = double.negativeInfinity;
  for (var c = 0; c < a.bottoms.length; c++) {
    final bottom = a.bottoms[c];
    if (bottom == null) continue;
    for (var d = c - 1; d <= c + 1; d++) {
      if (d < 0 || d >= b.tops.length) continue;
      final top = b.tops[d];
      if (top == null) continue;
      need = math.max(need, bottom - top - 4 + _inkClearance);
    }
  }
  return math.min(need, byExtents);
}

/// The least distance kept between one staff's ink and the next one's.
const _inkClearance = 1.2;

/// The size of a cue-size staff's staff space ([StaffSystem.cueStaves]),
/// relative to a full staff's.
const cueStaffScale = 0.75;

/// [layout] shrunk by [k] about its left end and bottom staff line (y = 4):
/// every coordinate, glyph, line and text, its hit regions and its ink.
ScoreLayout _shrunk(ScoreLayout layout, double k) {
  final dy = 4 * (1 - k);
  math.Point<double> at(math.Point<double> p) =>
      math.Point(p.x * k, p.y * k + dy);
  final ink = layout.inkProfile;
  return ScoreLayout(
    width: layout.width * k,
    height: layout.height * k,
    top: layout.top * k + dy,
    primitives: [
      for (final p in layout.primitives)
        switch (p) {
          GlyphPrimitive() => GlyphPrimitive(p.smuflName, at(p.position),
              scale: p.scale * k, elementId: p.elementId),
          LinePrimitive() => LinePrimitive(at(p.from), at(p.to),
              thickness: p.thickness * k,
              round: p.round,
              elementId: p.elementId),
          TextPrimitive() => TextPrimitive(p.text, at(p.position),
              size: p.size * k,
              italic: p.italic,
              bold: p.bold,
              elementId: p.elementId),
          BeamPrimitive() => BeamPrimitive(at(p.start), at(p.end),
              thickness: p.thickness * k, elementId: p.elementId),
          CurvePrimitive() => CurvePrimitive(
              at(p.start), at(p.control1), at(p.control2), at(p.end),
              thickness: p.thickness * k),
        },
    ],
    regions: [
      for (final r in layout.regions)
        ElementRegion(
            r.elementId,
            math.Rectangle(r.bounds.left * k, r.bounds.top * k + dy,
                r.bounds.width * k, r.bounds.height * k)),
    ],
    measureRegions: [
      for (final m in layout.measureRegions)
        MeasureRegion(m.index, startX: m.startX * k, endX: m.endX * k),
    ],
    crossStaffStubs: {
      for (final MapEntry(:key, :value) in layout.crossStaffStubs.entries)
        key: CrossStaffStub(
            stemX: value.stemX * k,
            attachY: value.attachY * k + dy,
            beamCount: value.beamCount),
    },
    inkProfile: ink == null ? null : _shrunkInk(ink, k, dy),
  );
}

/// [ink] shrunk by [k] (and moved down by [dy]), resampled to its own
/// column width so it still stacks against an unshrunk staff's.
InkProfile _shrunkInk(InkProfile ink, double k, double dy) {
  final w = ink.columnWidth;
  final n = ink.tops.length;
  final tops = List<double?>.filled(n, null);
  final bottoms = List<double?>.filled(n, null);
  for (var c = 0; c < n; c++) {
    final top = ink.tops[c], bottom = ink.bottoms[c];
    if (top == null || bottom == null) continue;
    final first = (c * k).floor().clamp(0, n - 1);
    final last = ((c + 1) * k).floor().clamp(0, n - 1);
    for (var d = first; d <= last; d++) {
      final t = top * k + dy, b = bottom * k + dy;
      if (tops[d] == null || t < tops[d]!) tops[d] = t;
      if (bottoms[d] == null || b > bottoms[d]!) bottoms[d] = b;
    }
  }
  return InkProfile(w, tops, bottoms);
}

/// The laid-out system: one [ScoreLayout] per staff (all sharing leading width,
/// per-measure widths and total width, so barlines align), stacked with
/// [gapBelow] staff spaces between the bottom line of one staff and the top
/// line of the next.
class StaffSystemLayout {
  /// The per-staff layouts, top to bottom.
  final List<ScoreLayout> staves;

  /// The widest line-to-line distance between adjacent staves, in staff
  /// spaces — every gap when [staffGaps] is null.
  final double staffGap;

  /// The distance below each staff but the last, when the gaps differ: a
  /// voice's lyrics push it away from the piano without spreading the piano's
  /// two staves as well.
  final List<double>? staffGaps;

  /// The source system (for its brackets).
  final StaffSystem source;

  /// Creates a system layout.
  const StaffSystemLayout({
    required this.staves,
    required this.staffGap,
    this.staffGaps,
    required this.source,
  });

  /// The gap between staff [i] and staff `i + 1`.
  double gapBelow(int i) {
    final gaps = staffGaps;
    return gaps != null && i < gaps.length ? gaps[i] : staffGap;
  }

  /// Shared total width in staff spaces.
  double get width => staves.first.width;

  /// The system's opening line at x = 0, which joins its full staves (a
  /// partial or cutaway staff, which opens with bars of its own, stands
  /// apart), or null when fewer than two staves are full.
  ({double top, double bottom})? get openingLine {
    final clipped = source.clippedStaves;
    final full = [
      for (var i = 0; i < staves.length; i++)
        if (!clipped.contains(i)) i,
    ];
    if (full.length < 2) return null;
    return (top: staffTop(full.first), bottom: staffTop(full.last) + 4);
  }

  /// The size of staff [i]'s staff space, in the system's: [cueStaffScale]
  /// for a cue-size staff, else 1.
  double staffScale(int i) =>
      source.cueStaves.contains(i) ? cueStaffScale : 1.0;

  /// The y, in staff [i]'s own coordinates, of staff position [position]
  /// (0 = bottom line, 8 = top line). A cue-size staff keeps its bottom
  /// line at y = 4, so its top line is lower than a full staff's y = 0.
  double staffPositionY(int i, num position) =>
      4 - staffScale(i) * position / 2;

  /// The staff position at y in staff [i]'s own coordinates, the inverse of
  /// [staffPositionY].
  double staffPositionAt(int i, double y) => 2 * (4 - y) / staffScale(i);

  /// The system-space y of staff [i]'s top line (y = 0 in its own coords).
  double staffTop(int i) {
    var y = 0.0;
    for (var k = 0; k < i; k++) {
      y += 4 + gapBelow(k);
    }
    return y;
  }

  /// The topmost inked y (may be negative — ink above the first staff).
  double get top {
    var t = double.infinity;
    for (var i = 0; i < staves.length; i++) {
      final s = staffTop(i) + staves[i].top;
      if (s < t) t = s;
    }
    return t;
  }

  /// Total inked height in staff spaces.
  double get height {
    var bottom = double.negativeInfinity;
    for (var i = 0; i < staves.length; i++) {
      final b = staffTop(i) + staves[i].top + staves[i].height;
      if (b > bottom) bottom = b;
    }
    return bottom - top;
  }

  /// The vertical extents of the systemic barlines, one [BarlineSpan] per
  /// effective barline group of the (already staff-reduced) [source]. A barline
  /// drawn at any x in [barlineXs] runs continuously over each span and breaks
  /// in the gap between spans, so grouped staves connect and the barline breaks
  /// between groups. A single-staff group spans just its own staff (its top
  /// line to y = 4) — no cross-staff connector, matching a disconnected staff.
  ///
  /// A partial staff (ossia, divisi) never carries a systemic barline: groups
  /// are split around it, and it draws its own barlines over its own bars.
  List<BarlineSpan> get barlineSpans {
    final out = <BarlineSpan>[];
    final clipped = source.clippedStaves;
    for (final group in source.effectiveBarlineGroups) {
      if (group.first >= staves.length) continue;
      final last = math.min(group.last, staves.length - 1);
      int? runStart;
      for (var i = group.first; i <= last + 1; i++) {
        final solid = i <= last && !clipped.contains(i);
        if (solid) {
          runStart ??= i;
        } else if (runStart != null) {
          out.add(BarlineSpan(
            group: BarlineGroup(runStart, i - 1),
            top: staffTop(runStart),
            bottom: staffTop(i - 1) + 4,
          ));
          runStart = null;
        }
      }
    }
    return out;
  }

  /// The shared x positions (staff spaces, ascending) at which systemic
  /// barlines are drawn: the left system line at x = 0 plus every full-staff
  /// vertical barline. Because the staves share their measure widths these are
  /// identical across staves, so they are read once from the first full staff.
  List<double> get barlineXs {
    final xs = <double>{0.0};
    var full = 0;
    final clipped = source.clippedStaves;
    while (full < staves.length - 1 && clipped.contains(full)) {
      full++;
    }
    for (final line in staves[full].primitives.whereType<LinePrimitive>()) {
      final vertical = line.from.x == line.to.x;
      final fullStaff = (line.from.y == 0 && line.to.y == 4) ||
          (line.from.y == 4 && line.to.y == 0);
      if (vertical && fullStaff) xs.add(line.from.x);
    }
    return xs.toList()..sort();
  }

  @override
  String toString() =>
      'StaffSystemLayout(${staves.length} staves, ${width}x$height)';
}

/// The vertical extent of one [BarlineGroup]'s connected barlines within a
/// system, in system-space y (staff spaces from the system's origin): from the
/// top line of the group's first staff to the bottom line (y = 4) of its last.
/// The gap between one span's [bottom] and the next span's [top] is exactly
/// where the systemic barline breaks between groups.
class BarlineSpan {
  /// The group this span connects (in the layout's own staff indices).
  final BarlineGroup group;

  /// System y of the top staff line of the group's first staff.
  final double top;

  /// System y of the bottom staff line (y = 4) of the group's last staff.
  final double bottom;

  /// Creates a barline span.
  const BarlineSpan({
    required this.group,
    required this.top,
    required this.bottom,
  });

  @override
  String toString() => 'BarlineSpan($group, $top..$bottom)';
}

/// Lays out a [system]: each staff is laid out once to find its natural leading
/// and per-measure widths, then all staves are laid out again with the
/// column-wise maxima so barlines align across the system.
///
/// With [hideEmptyStaves], staves whose measures hold only rests in this system
/// are dropped (the common "hide empty staves" engraving option); at least one
/// staff is always kept, and the [StaffSystemLayout.source]'s brackets are
/// remapped to the surviving staves.
///
/// Throws [ArgumentError] if the staves disagree on measure count.
StaffSystemLayout layoutStaffSystem(
  StaffSystem system,
  LayoutSettings settings, {
  double staffGap = 4.0,
  bool gridAlign = true,
  bool hideEmptyStaves = false,
  bool drawTimeSignature = true,
  bool finalBarline = true,
  double spacingStretch = 1.0,
  double? targetWidth,
  bool showNoteNames = false,
  bool showNoteOctaves = false,
  NoteNameStyle noteNameStyle = NoteNameStyle.letter,
  bool? numberVerses,
}) {
  if (hideEmptyStaves) {
    system = _withEmptyStavesHidden(system);
  }
  // A partial staff with nothing to show on this system is not drawn at all.
  if (system.clippedStaves.isNotEmpty) {
    system = _withEmptyStavesHidden(system, only: system.clippedStaves);
  }
  const engine = LayoutEngine();
  // The natural pass carries the same [spacingStretch] as the final pass, so
  // the shared per-measure widths grow with the stretch and the staves stay
  // aligned (used when wrapping into justified systems).
  final natural = [
    for (final s in system.staves)
      engine.layout(s, settings,
          drawTimeSignature: drawTimeSignature, spacingStretch: spacingStretch),
  ];

  final measureCount = natural.first.measureRegions.length;
  for (final layout in natural) {
    if (layout.measureRegions.length != measureCount) {
      throw ArgumentError('system staves must have the same measure count');
    }
  }

  double leadingOf(ScoreLayout l) =>
      l.measureRegions.isEmpty ? l.width : l.measureRegions.first.startX;
  var leading = 0.0;
  for (final l in natural) {
    leading = _max(leading, leadingOf(l));
  }

  // §2.9: align simultaneous notes across every staff of the system (all
  // voices).
  final columns = gridAlign
      ? alignedColumns(system.staves, settings, spacingStretch: spacingStretch)
      : null;

  final measureWidths = columns != null
      ? null
      : <double>[
          for (var i = 0; i < measureCount; i++)
            natural
                .map((l) =>
                    l.measureRegions[i].endX - l.measureRegions[i].startX)
                .reduce(_max),
        ];

  // Metronome marks go over the system's top (full) staff only.
  var tempoStaff = 0;
  while (tempoStaff < system.staves.length - 1 &&
      system.clippedStaves.contains(tempoStaff)) {
    tempoStaff++;
  }
  final prefixes = alignedPrefixes(natural);
  // Cross-staff chords whose halves sit on neighbouring staves: the half at
  // the stem's tip keeps its stem, turned the chord's way; the other's is
  // deferred, and a line joins them through the gap.
  final n = system.staves.length;
  final defer = [for (var i = 0; i < n; i++) <String, bool>{}];
  final force = [for (var i = 0; i < n; i++) <String, bool>{}];
  final joins = <(int, CrossStaffChord)>[];
  if (system.crossStaffChords.isNotEmpty) {
    final ids = [
      for (final staff in system.staves)
        {
          for (final m in staff.measures)
            for (final e in m.voices.expand((v) => v))
              if (e.id != null) e.id!,
        },
    ];
    for (final chord in system.crossStaffChords) {
      for (var i = 0; i + 1 < n; i++) {
        if (!ids[i].contains(chord.upperId) ||
            !ids[i + 1].contains(chord.lowerId)) {
          continue;
        }
        if (chord.stemsDown) {
          defer[i][chord.upperId] = true;
          force[i + 1][chord.lowerId] = true;
        } else {
          defer[i + 1][chord.lowerId] = false;
          force[i][chord.upperId] = false;
        }
        joins.add((i, chord));
        break;
      }
    }
  }
  // A cue-size staff is laid out with every given x enlarged by 1/k, then
  // shrunk by k as a whole: its glyphs, stems and lines keep their own
  // proportions, and its columns land on everyone else's. A column is a
  // head's left edge, so the smaller heads move right by half what they
  // lose, to stand centred over the full-size ones.
  final headWidth = settings.metadata.bBoxOf('noteheadBlack').width;
  ScoreLayout layoutOne(int i, List<Map<Fraction, double>>? columns) {
    final k = system.cueStaves.contains(i) ? cueStaffScale : 1.0;
    final nudge = headWidth * (1 - k) / 2;
    final layout = engine.layout(
        withStems(system.staves[i], force[i]), settings,
        deferredStems: defer[i],
        drawTempoMarks: settings.drawTempoMarks && i == tempoStaff,
        leadingWidth: leading / k,
        measureWidths: measureWidths == null
            ? null
            : [for (final w in measureWidths) w / k],
        forcedColumns: columns == null
            ? null
            : [
                for (final c in columns)
                  {
                    // The last column closes the bar: no head stands there.
                    for (final e in c.entries)
                      e.key: k == 1.0
                          ? e.value
                          : (e.value +
                                  (e.key == c.keys.reduce(_later)
                                      ? 0
                                      : nudge)) /
                              k,
                  },
              ],
        measurePrefixes: [for (final p in prefixes) p / k],
        numberVerses: numberVerses,
        drawTimeSignature: drawTimeSignature,
        finalBarline: finalBarline,
        targetWidth: targetWidth == null ? null : targetWidth / k,
        spacingStretch: spacingStretch,
        showNoteNames: showNoteNames,
        showNoteOctaves: showNoteOctaves,
        noteNameStyle: noteNameStyle);
    return k == 1.0 ? layout : _shrunk(layout, k);
  }

  List<ScoreLayout> layoutAll(List<Map<Fraction, double>>? columns) => [
        for (var i = 0; i < system.staves.length; i++) layoutOne(i, columns),
      ];
  var staves = layoutAll(columns);
  // The columns are an estimate of each staff's ink; where a staff still
  // needs more than they give (its own spacing pushes its bar past the
  // shared closing column), the bar's closing column moves out to it and the
  // staves are laid out again, so every staff closes the bar together.
  for (var pass = 0; columns != null && pass < 2; pass++) {
    var moved = false;
    final count = staves.map((l) => l.measureRegions.length).reduce(math.min);
    for (var m = 0; m < count && m < columns.length; m++) {
      final widths = [
        for (final l in staves)
          l.measureRegions[m].endX - l.measureRegions[m].startX,
      ];
      final short = widths.reduce(math.max) - widths.reduce(math.min);
      if (short <= 1e-6 || columns[m].isEmpty) continue;
      final closing = columns[m].keys.reduce((a, b) => a > b ? a : b);
      columns[m][closing] = columns[m][closing]! + short;
      moved = true;
    }
    if (!moved) break;
    staves = layoutAll(columns);
  }

  // Each pair of staves gets the room its own ink needs, and only where it
  // needs it: a low stem in one bar and a high bass note three bars later do
  // not hold the staves apart. One gap for all from the extremes anywhere
  // spread a piano's staves as far apart as a voice and its lyrics, and a
  // Lied lost a system a page.
  final gaps = <double>[
    for (var i = 0; i < staves.length - 1; i++)
      math.max(staffGap, _inkGap(staves[i], staves[i + 1])),
  ];
  final resolvedStaffGap = gaps.fold(staffGap, math.max);

  for (final (i, chord) in joins) {
    final l = staves[i];
    staves[i] = ScoreLayout(
      width: l.width,
      height: l.height,
      top: l.top,
      primitives: [
        ...l.primitives,
        ...crossStaffChordStems([chord], l, staves[i + 1], settings, gaps[i]),
      ],
      regions: l.regions,
      measureRegions: l.measureRegions,
      crossStaffStubs: l.crossStaffStubs,
      inkProfile: l.inkProfile,
    );
  }

  for (final i in system.clippedStaves) {
    if (i < staves.length) {
      staves[i] = _clippedToActiveBars(staves[i], system.staves[i],
          lineTop: system.cueStaves.contains(i) ? 4 * (1 - cueStaffScale) : 0);
    }
  }

  return StaffSystemLayout(
    staves: staves,
    staffGap: resolvedStaffGap,
    staffGaps: gaps,
    source: system,
  );
}

/// [layout] (of [staff]) drawn only over the bars where [staff] has notes:
/// staff lines are cut to those runs of bars, and every other primitive and
/// hit region outside them is dropped. Each run keeps the barlines that bound
/// it; the bars' x positions are unchanged, so the notes stay aligned with
/// the staves around it.
///
/// [lineTop] is the staff's top line, y = 0 unless it is cue-size.
ScoreLayout _clippedToActiveBars(ScoreLayout layout, Score staff,
    {double lineTop = 0}) {
  final regions = layout.measureRegions;
  final active = <int>[
    for (var i = 0; i < regions.length && i < staff.measures.length; i++)
      if (_measureHasNotes(staff.measures[i])) i,
  ];
  // The staff's own barline xs, to close each run with its barlines.
  final bars = <double>[
    for (final l in layout.primitives.whereType<LinePrimitive>())
      if (l.from.x == l.to.x &&
          math.min(l.from.y, l.to.y) <= lineTop + 1e-6 &&
          math.max(l.from.y, l.to.y) >= 4 - 1e-6)
        l.from.x,
  ]..sort();
  final runs = <(double, double)>[];
  for (var k = 0; k < active.length; k++) {
    final first = active[k];
    var last = first;
    while (k + 1 < active.length && active[k + 1] == last + 1) {
      last = active[++k];
    }
    final left = first == 0
        ? 0.0
        : bars.lastWhere((x) => x <= regions[first].startX + 1e-6,
            orElse: () => regions[first].startX);
    // A double, final or repeat barline is two lines: the run ends at the
    // last of them.
    final closing = [
      for (final x in bars)
        if (x >= regions[last].endX - 1e-6 && x <= regions[last].endX + 1) x,
    ];
    final right = closing.isEmpty ? regions[last].endX : closing.last;
    runs.add((left, right));
  }
  // A run that starts mid-system opens like a staff: the clef and key
  // signature, set just before it, in place of the barline it would begin
  // with. They are the staff's own leading glyphs, moved (not the meter).
  final firstStart = regions.isEmpty ? 0.0 : regions.first.startX;
  final leading = [
    for (final g in layout.primitives.whereType<GlyphPrimitive>())
      if (g.elementId == null && g.position.x < firstStart) g,
  ];
  final meterX = [
    for (final g in leading)
      if (g.smuflName.startsWith('timeSig')) g.position.x,
  ];
  final prefix = [
    for (final g in leading)
      if (!g.smuflName.startsWith('timeSig')) g,
  ];
  final prefixEnd =
      meterX.isEmpty ? firstStart - 0.5 : meterX.reduce(math.min) - 0.3;
  final prefixStart = prefix.isEmpty
      ? prefixEnd
      : prefix.map((g) => g.position.x).reduce(math.min) - 0.5;
  final openings = <double>{
    for (var k = 0; k < runs.length; k++)
      if (runs[k].$1 > 0 && prefix.isNotEmpty) runs[k].$1,
  };
  for (var k = 0; k < runs.length; k++) {
    if (openings.contains(runs[k].$1)) {
      runs[k] = (runs[k].$1 - (prefixEnd - prefixStart), runs[k].$2);
    }
  }

  const eps = 0.5;
  bool inside(double lo, double hi) =>
      runs.any((r) => lo >= r.$1 - eps && hi <= r.$2 + eps);
  bool isOpeningBarline(LinePrimitive l) =>
      l.from.x == l.to.x && openings.any((x) => (l.from.x - x).abs() < 1e-6);
  bool isStaffLine(LinePrimitive l) =>
      l.elementId == null &&
      l.from.y == l.to.y &&
      (l.to.x - l.from.x).abs() > layout.width * 0.5;

  final primitives = <LayoutPrimitive>[];
  for (final p in layout.primitives) {
    switch (p) {
      case LinePrimitive() when isStaffLine(p):
        for (final (lo, hi) in runs) {
          primitives.add(LinePrimitive(
            math.Point(lo, p.from.y),
            math.Point(hi, p.to.y),
            thickness: p.thickness,
            round: p.round,
          ));
        }
      case LinePrimitive() when isOpeningBarline(p):
        break;
      case LinePrimitive(:final from, :final to):
        if (inside(math.min(from.x, to.x), math.max(from.x, to.x))) {
          primitives.add(p);
        }
      case GlyphPrimitive(:final position) || TextPrimitive(:final position):
        if (inside(position.x, position.x)) primitives.add(p);
      case BeamPrimitive(:final start, :final end) ||
            CurvePrimitive(:final start, :final end):
        if (inside(math.min(start.x, end.x), math.max(start.x, end.x))) {
          primitives.add(p);
        }
    }
  }
  for (final x in openings) {
    for (final g in prefix) {
      primitives.add(GlyphPrimitive(
        g.smuflName,
        math.Point(g.position.x - prefixEnd + x, g.position.y),
        scale: g.scale,
      ));
    }
  }
  return ScoreLayout(
    width: layout.width,
    height: layout.height,
    top: layout.top,
    primitives: primitives,
    regions: [
      for (final r in layout.regions)
        if (inside(r.bounds.left, r.bounds.left + r.bounds.width)) r,
    ],
    measureRegions: layout.measureRegions,
    crossStaffStubs: layout.crossStaffStubs,
    // The whole staff's ink: a superset of the clipped bars', so stacking by
    // it stays clear.
    inkProfile: layout.inkProfile,
  );
}

bool _measureHasNotes(Measure m) => [m.elements, m.voice2, m.voice3, m.voice4]
    .any((v) => v.any((e) => e is NoteElement));

/// [system] reduced to the staves that carry at least one note, with brackets
/// remapped to the surviving staves. Keeps the first staff if every staff is
/// empty (a system can never be empty).
StaffSystem _withEmptyStavesHidden(StaffSystem system, {Set<int>? only}) {
  final visible = <int>[
    for (var i = 0; i < system.staves.length; i++)
      if ((only != null && !only.contains(i)) ||
          _staffHasNotes(system.staves[i]))
        i,
  ];
  if (visible.isEmpty) visible.add(0);
  if (visible.length == system.staves.length) return system; // nothing hidden

  final brackets = <StaffBracket>[];
  for (final b in system.brackets) {
    final positions = <int>[
      for (var p = 0; p < visible.length; p++)
        if (visible[p] >= b.first && visible[p] <= b.last) p,
    ];
    if (positions.isNotEmpty) {
      brackets.add(StaffBracket(positions.first, positions.last, kind: b.kind));
    }
  }
  // Explicit barline groups clip to the surviving staves the same way; an empty
  // list defers to [connectBarlines], so it needs no remap (the effective
  // groups just recompute over the reduced staff count).
  final barlineGroups = <BarlineGroup>[];
  for (final g in system.barlineGroups) {
    final positions = <int>[
      for (var p = 0; p < visible.length; p++)
        if (visible[p] >= g.first && visible[p] <= g.last) p,
    ];
    if (positions.isNotEmpty) {
      barlineGroups.add(BarlineGroup(positions.first, positions.last));
    }
  }
  return StaffSystem(
    [for (final i in visible) system.staves[i]],
    brackets: brackets,
    connectBarlines: system.connectBarlines,
    barlineGroups: barlineGroups,
    systemBreaks: system.systemBreaks,
    pageBreaks: system.pageBreaks,
    partialStaves: {
      for (var p = 0; p < visible.length; p++)
        if (system.partialStaves.contains(visible[p])) p,
    },
    cutawayStaves: {
      for (var p = 0; p < visible.length; p++)
        if (system.cutawayStaves.contains(visible[p])) p,
    },
    cueStaves: {
      for (var p = 0; p < visible.length; p++)
        if (system.cueStaves.contains(visible[p])) p,
    },
    crossStaffChords: system.crossStaffChords,
  );
}

bool _staffHasNotes(Score staff) => staff.measures.any(_measureHasNotes);

double _max(double a, double b) => a > b ? a : b;

Fraction _later(Fraction a, Fraction b) => a > b ? a : b;

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _setEquals<T>(Set<T> a, Set<T> b) =>
    a.length == b.length && a.containsAll(b);
