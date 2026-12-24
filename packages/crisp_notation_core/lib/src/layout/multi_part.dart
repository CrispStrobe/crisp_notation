/// Multi-part document model: a whole piece as N parts that line-break together
/// into multi-staff systems and paginate, with barlines spanning chosen groups
/// of parts.
///
/// This is a thin *document* layer over the layout primitives: a
/// [MultiPartScore] promotes to a [StaffSystem] and delegates line-breaking to
/// [layoutStaffSystemSystems] (so barlines align across parts and non-final
/// systems justify) and pagination to [layoutMultiPartPages]. The per-group
/// [BarlineGroup] "custom-span barline" lives on [StaffSystem]; this layer adds
/// the document semantics (a shared measure count, the importer bridge, the
/// concert-pitch toggle) and page assembly.
library;

import 'dart:math' show max, min;

import '../internal/util.dart';
import '../model/score.dart';
import 'grand_staff.dart' show CrossStaffChord;
import 'layout_settings.dart';
import 'multi_system.dart';
import 'page_layout.dart';
import 'staff_system.dart';
import 'title_block.dart';

/// A whole piece as N [parts] (each a [Score] with the same measure count and
/// meter). Line-breaks into multi-staff systems and paginates as one document,
/// drawing [brackets] at the left edge and barlines per [barlineGroups].
///
/// Element ids should be unique across parts so interaction stays unambiguous.
class MultiPartScore {
  /// The parts, top to bottom.
  final List<Score> parts;

  /// Bracket/brace groups drawn at the left edge (may be empty or nested).
  final List<StaffBracket> brackets;

  /// Contiguous part-index runs whose barlines connect through the group. An
  /// empty list means the barlines connect through the whole system (one
  /// implicit group over every part) — see [effectiveBarlineGroups].
  final List<BarlineGroup> barlineGroups;

  /// Indices of PARTIAL parts — an ossia, or a divisi staff from
  /// [withDivisi]: drawn only over the bars where they have notes, and only
  /// on systems where they have any (see [StaffSystem.partialStaves]).
  final Set<int> partialParts;

  /// Indices of CUTAWAY parts: drawn only over the bars where they have
  /// notes, and only on systems where they have any (see
  /// [StaffSystem.cutawayStaves]).
  final Set<int> cutawayParts;

  /// Indices of parts drawn at cue size: an ossia from [withOssia] (see
  /// [StaffSystem.cueStaves]).
  final Set<int> cueParts;

  /// Preferred source system breaks, by zero-based measure index.
  final Set<int> systemBreaks;

  /// Required page breaks, by zero-based measure index.
  final Set<int> pageBreaks;

  /// Extra room, in staff spaces, above the system that opens at each bar
  /// (a page spacer). The bar always opens a system.
  final Map<int, double> spacers;

  /// Free text set above the system that opens at each bar (bar 0: under
  /// the title block). The bar always opens a system.
  final Map<int, TextFrame> textFrames;

  /// Chords across two adjacent staves (a piano part) on one stem, by
  /// element id (see [StaffSystem.crossStaffChords]).
  final List<CrossStaffChord> crossStaffChords;

  /// Creates a multi-part score from [parts] (at least one).
  const MultiPartScore(
    this.parts, {
    this.brackets = const [],
    this.barlineGroups = const [],
    this.partialParts = const {},
    this.cutawayParts = const {},
    this.cueParts = const {},
    this.systemBreaks = const {},
    this.pageBreaks = const {},
    this.spacers = const {},
    this.textFrames = const {},
    this.crossStaffChords = const [],
  }) : assert(parts.length > 0, 'a document needs at least one part');

  /// Promotes a single-system [StaffSystem] into a paginating document,
  /// preserving its barline semantics: a system with connected barlines becomes
  /// one group over all parts (empty [barlineGroups]), and a disconnected one
  /// gives each part its own barline. Its brackets carry over unchanged. This
  /// bridges the `staffSystemFromAbc` / `staffSystemFromMusicXml` importers to
  /// the multi-part layout so imported scores line-break and paginate.
  factory MultiPartScore.fromStaffSystem(StaffSystem system) => MultiPartScore(
        system.staves,
        brackets: system.brackets,
        barlineGroups: system.barlineGroups.isNotEmpty
            ? system.barlineGroups
            : system.connectBarlines
                ? const []
                : [
                    for (var i = 0; i < system.staves.length; i++)
                      BarlineGroup(i, i)
                  ],
        partialParts: system.partialStaves,
        cutawayParts: system.cutawayStaves,
        cueParts: system.cueStaves,
        systemBreaks: system.systemBreaks,
        pageBreaks: system.pageBreaks,
        crossStaffChords: system.crossStaffChords,
      );

  /// The measure count shared by every part (taken from the first part).
  int get measureCount => parts.first.measures.length;

  /// The barline groups to draw: [barlineGroups] as given, or — when that is
  /// empty — a single group spanning every part (fully connected barlines).
  List<BarlineGroup> get effectiveBarlineGroups => barlineGroups.isNotEmpty
      ? barlineGroups
      : [BarlineGroup(0, parts.length - 1)];

  /// This document promoted to the layout primitive: an N-staff [StaffSystem]
  /// carrying the same parts, brackets and barline groups. Line-breaking and
  /// pagination run on top of this.
  StaffSystem toStaffSystem() => StaffSystem(
        parts,
        brackets: brackets,
        barlineGroups: barlineGroups,
        partialStaves: partialParts,
        cutawayStaves: cutawayParts,
        cueStaves: cueParts,
        systemBreaks: systemBreaks,
        pageBreaks: pageBreaks,
        crossStaffChords: crossStaffChords,
      );

  /// This document with every transposing part shown at concert (sounding)
  /// pitch — the concert-pitch toggle. Non-transposing parts are unchanged.
  MultiPartScore atConcertPitch() => MultiPartScore(
        [for (final part in parts) part.atConcertPitch()],
        brackets: brackets,
        barlineGroups: barlineGroups,
        partialParts: partialParts,
        cutawayParts: cutawayParts,
        cueParts: cueParts,
        systemBreaks: systemBreaks,
        pageBreaks: pageBreaks,
        spacers: spacers,
        textFrames: textFrames,
        crossStaffChords: crossStaffChords,
      );

  @override
  bool operator ==(Object other) =>
      other is MultiPartScore &&
      listEquals(other.parts, parts) &&
      listEquals(other.brackets, brackets) &&
      listEquals(other.barlineGroups, barlineGroups) &&
      other.partialParts.length == partialParts.length &&
      other.partialParts.containsAll(partialParts) &&
      setEquals(other.cutawayParts, cutawayParts) &&
      other.cueParts.length == cueParts.length &&
      other.cueParts.containsAll(cueParts) &&
      other.systemBreaks.length == systemBreaks.length &&
      other.systemBreaks.containsAll(systemBreaks) &&
      other.pageBreaks.length == pageBreaks.length &&
      other.pageBreaks.containsAll(pageBreaks) &&
      mapEquals(other.spacers, spacers) &&
      mapEquals(other.textFrames, textFrames) &&
      listEquals(other.crossStaffChords, crossStaffChords);

  @override
  int get hashCode => Object.hash(
      Object.hashAll(parts),
      Object.hashAll(brackets),
      Object.hashAll(barlineGroups),
      Object.hashAll(partialParts.toList()..sort()),
      Object.hashAllUnordered(cutawayParts),
      Object.hashAllUnordered(cueParts),
      Object.hashAllUnordered(systemBreaks),
      Object.hashAllUnordered(pageBreaks),
      Object.hashAllUnordered(
          [for (final e in spacers.entries) Object.hash(e.key, e.value)]),
      Object.hashAllUnordered(
          [for (final e in textFrames.entries) Object.hash(e.key, e.value)]),
      Object.hashAll(crossStaffChords));

  @override
  String toString() => 'MultiPartScore(${parts.length} parts)';
}

/// One multi-part system placed on a page: the [system] (a line broken by
/// [layoutStaffSystemSystems]) and its [top] offset within the page's content
/// box (staff spaces from the content-box top; add [PageMetrics.marginTop] for
/// the page-relative position).
class PositionedMultiPartSystem {
  /// The laid-out system (line).
  final StaffSystemSystem system;

  /// Distance from the content-box top to this system's top, in staff spaces.
  final double top;

  /// Creates a positioned system.
  const PositionedMultiPartSystem({required this.system, required this.top});
}

/// The multi-part systems assigned to one page, with their vertical positions.
class MultiPartPageLayout {
  /// The systems on this page, top to bottom.
  final List<PositionedMultiPartSystem> systems;

  /// Whether this page's systems were spread to fill the content height.
  final bool justified;

  /// The text frames on this page ([MultiPartScore.textFrames]).
  final List<PositionedTextFrame> frames;

  /// Creates a page layout.
  const MultiPartPageLayout(
      {required this.systems, required this.justified, this.frames = const []});
}

/// A multi-part document broken into systems and paginated.
class MultiPartPagedLayout {
  /// The pages in order.
  final List<MultiPartPageLayout> pages;

  /// The page box used.
  final PageMetrics metrics;

  /// The width every non-final system was justified to (== content width).
  final double systemWidth;

  /// Creates a paged layout.
  const MultiPartPagedLayout({
    required this.pages,
    required this.metrics,
    required this.systemWidth,
  });
}

/// Lays [document] out into pages of [metrics]: line-broken to the content
/// width (via [layoutStaffSystemSystems]), then packed top-to-bottom into pages
/// no taller than the content height, with adjacent systems [systemGap]
/// staff-spaces apart.
///
/// With [justifyVertically] (the default), every page except the last spreads
/// its systems to fill the content height; the last page and any single-system
/// page keep the natural [systemGap]. Set [justify] to false to skip
/// horizontal justification of the systems themselves. [hideEmptyStaves] is
/// forwarded to [layoutStaffSystemSystems].
///
/// A system taller than the content height still gets its own page rather than
/// failing.
///
/// [firstPageTop] staff spaces at the top of the first page stay free for
/// the title block (see `titleBlockHeight`).
///
/// The document's [MultiPartScore.spacers] and [MultiPartScore.textFrames]
/// open a system at their bar and take their room above it.
MultiPartPagedLayout layoutMultiPartPages(
  MultiPartScore document,
  LayoutSettings settings, {
  required PageMetrics metrics,
  double staffGap = 4.0,
  double systemGap = 8,
  double minSystemGap = 2,
  bool justifyVertically = true,
  bool justify = true,
  bool justifyLast = false,
  bool hideEmptyStaves = false,
  bool showNoteNames = false,
  bool showNoteOctaves = false,
  NoteNameStyle noteNameStyle = NoteNameStyle.letter,
  double firstPageTop = 0,
  double firstSystemIndent = 0,
  bool respectSystemBreaks = false,
}) {
  final wrapped = layoutStaffSystemSystems(
    document.toStaffSystem(),
    settings,
    maxWidth: metrics.contentWidth,
    systemBreaks: {
      if (respectSystemBreaks) ...document.systemBreaks,
      ...document.pageBreaks,
      ...document.spacers.keys,
      ...document.textFrames.keys,
    },
    staffGap: staffGap,
    justify: justify,
    justifyLast: justifyLast,
    hideEmptyStaves: hideEmptyStaves,
    showNoteNames: showNoteNames,
    showNoteOctaves: showNoteOctaves,
    noteNameStyle: noteNameStyle,
    firstSystemIndent: firstSystemIndent,
  );
  final contentHeight = metrics.contentHeight;
  // The first page gives [firstPageTop] to the title block.
  double room(int page) => contentHeight - (page == 0 ? firstPageTop : 0);
  // A page takes as many systems as fit [minSystemGap] apart; justification
  // then spreads them. Packed at the full [systemGap], a Lied set three
  // systems a page with a fourth's worth of white between them.
  final packGap = min(systemGap, minSystemGap);
  final above = FramesAbove(document.spacers, document.textFrames);
  double heightOf(StaffSystemSystem s) =>
      above.height(s.firstMeasure) + s.layout.height;

  // Greedy vertical packing, then no widowed last system (as `layoutPages`).
  final ranges = <List<StaffSystemSystem>>[];
  var i = 0;
  while (i < wrapped.systems.length) {
    final onPage = <StaffSystemSystem>[];
    var used = 0.0;
    while (i < wrapped.systems.length) {
      final systemHeight = heightOf(wrapped.systems[i]);
      final needed =
          onPage.isEmpty ? systemHeight : used + packGap + systemHeight;
      if (onPage.isNotEmpty &&
          (needed > room(ranges.length) ||
              document.pageBreaks.contains(wrapped.systems[i].firstMeasure))) {
        break;
      }
      onPage.add(wrapped.systems[i]);
      used = needed;
      i++;
    }
    ranges.add(onPage);
  }
  if (ranges.length >= 2) {
    final last = ranges.last;
    final previous = ranges[ranges.length - 2];
    if (last.length == 1 &&
        previous.length >= 3 &&
        !document.pageBreaks.contains(last.first.firstMeasure) &&
        heightOf(previous.last) + packGap + heightOf(last.first) <=
            room(ranges.length - 1)) {
      last.insert(0, previous.removeLast());
    }
  }
  final pages = <MultiPartPageLayout>[
    for (var p = 0; p < ranges.length; p++)
      _positionPage(
          ranges[p],
          room(p),
          p == 0 ? firstPageTop : 0,
          systemGap,
          packGap,
          justifyVertically && p < ranges.length - 1 && ranges[p].length >= 2,
          above,
          metrics.contentWidth),
  ];

  return MultiPartPagedLayout(
    pages: pages,
    metrics: metrics,
    systemWidth: metrics.contentWidth,
  );
}

MultiPartPageLayout _positionPage(
  List<StaffSystemSystem> onPage,
  double contentHeight,
  double top,
  double systemGap,
  double minGap,
  bool justify,
  FramesAbove above,
  double width,
) {
  final inked = onPage.fold<double>(
      0, (h, s) => h + above.height(s.firstMeasure) + s.layout.height);
  final naturalHeight = inked + systemGap * (onPage.length - 1);
  final extra = justify ? (contentHeight - naturalHeight) : 0.0;
  // Justified, the gaps share all the room left (at least [minGap], which is
  // what the page was packed with); otherwise [systemGap], tightened towards
  // [minGap] only if the page would overflow.
  final fit = onPage.length > 1
      ? (contentHeight - inked) / (onPage.length - 1)
      : systemGap;
  final gap = onPage.length < 2
      ? systemGap
      : justify
          ? max(fit, minGap)
          : min(systemGap, max(fit, minGap));

  final positioned = <PositionedMultiPartSystem>[];
  final frames = <PositionedTextFrame>[];
  var y = top;
  for (final system in onPage) {
    y = above.place(system.firstMeasure, y, width, frames);
    positioned.add(PositionedMultiPartSystem(system: system, top: y));
    y += system.layout.height + gap;
  }
  return MultiPartPageLayout(
      systems: positioned, justified: justify && extra > 0, frames: frames);
}
