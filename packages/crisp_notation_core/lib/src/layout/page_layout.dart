/// Pagination: group broken systems into pages with margins and optional
/// vertical justification (page-fill).
library;

import 'dart:math' show max, min;

import '../model/score.dart';
import 'layout_settings.dart';
import 'multi_system.dart';
import 'title_block.dart';

/// The page box and its margins, all in staff-space units (the caller converts
/// from physical sizes via the spatium). The content box — where systems are
/// laid out — is the page minus its margins.
class PageMetrics {
  /// Full page width in staff spaces.
  final double width;

  /// Full page height in staff spaces.
  final double height;

  /// Top margin in staff spaces.
  final double marginTop;

  /// Bottom margin in staff spaces.
  final double marginBottom;

  /// Left margin in staff spaces.
  final double marginLeft;

  /// Right margin in staff spaces.
  final double marginRight;

  /// Creates page metrics; all values are in staff spaces.
  const PageMetrics({
    required this.width,
    required this.height,
    this.marginTop = 8,
    this.marginBottom = 8,
    this.marginLeft = 8,
    this.marginRight = 8,
  })  : assert(width > 0 && height > 0, 'page must be positive'),
        assert(marginLeft + marginRight < width, 'horizontal margins too wide'),
        assert(marginTop + marginBottom < height, 'vertical margins too tall');

  /// Usable width for systems (page width minus left/right margins).
  double get contentWidth => width - marginLeft - marginRight;

  /// Usable height for systems (page height minus top/bottom margins).
  double get contentHeight => height - marginTop - marginBottom;
}

/// One system placed on a page: the [system] and its [top] offset within the
/// page's content box (staff spaces from the content-box top; add
/// [PageMetrics.marginTop] for the page-relative position).
class PositionedSystem {
  /// The laid-out system (line).
  final SystemLayout system;

  /// Distance from the content-box top to this system's top, in staff spaces.
  final double top;

  /// Creates a positioned system.
  const PositionedSystem({required this.system, required this.top});
}

/// The systems assigned to one page, with their vertical positions.
class PageLayout {
  /// The systems on this page, top to bottom.
  final List<PositionedSystem> systems;

  /// Whether this page's systems were spread to fill the content height.
  final bool justified;

  /// The text frames on this page (`layoutPages(textFrames:)`).
  final List<PositionedTextFrame> frames;

  /// Creates a page layout.
  const PageLayout(
      {required this.systems, required this.justified, this.frames = const []});
}

/// A score broken into systems and paginated.
class PagedLayout {
  /// The pages in order.
  final List<PageLayout> pages;

  /// The page box used.
  final PageMetrics metrics;

  /// The width every non-final system was justified to (== content width).
  final double systemWidth;

  /// Creates a paged layout.
  const PagedLayout({
    required this.pages,
    required this.metrics,
    required this.systemWidth,
  });
}

/// Lays [score] out into pages of [metrics]: line-broken to the content width
/// (via [layoutSystems]), then packed top-to-bottom into pages no taller than
/// the content height, with adjacent systems [systemGap] staff-spaces apart.
///
/// With [justifyVertically] (the default), every page except the last spreads
/// its systems to fill the content height (extra space shared equally between
/// the inter-system gaps); the last page and any single-system page keep the
/// natural [systemGap]. Set [justify] to false to skip horizontal
/// justification of the systems themselves.
///
/// A system taller than the content height still gets its own page rather than
/// failing.
///
/// [firstPageTop] staff spaces at the top of the first page stay free for
/// the title block (see `titleBlockHeight`).
///
/// [spacers] (extra room, in staff spaces) and [textFrames] (free text)
/// stand above the system that opens at their bar; the bar always opens
/// one.
///
/// [extraFingerings] draws fingering marks the score does not itself carry (see
/// [LayoutEngine.layout]) — so a printed part can show fingerings computed at
/// export time without them being baked into the [Score].
PagedLayout layoutPages(
  Score score,
  LayoutSettings settings, {
  required PageMetrics metrics,
  double systemGap = 8,
  double minSystemGap = 2,
  bool justifyVertically = true,
  bool justify = true,
  bool justifyLast = false,
  Set<int> systemBreaks = const {},
  Set<int> pageBreaks = const {},
  Map<String, List<int>> extraFingerings = const {},
  double firstPageTop = 0,
  Map<int, double> spacers = const {},
  Map<int, TextFrame> textFrames = const {},
}) {
  // A forced page break implies a forced system break at the same measure,
  // as a spacer or a text frame does.
  final multi = layoutSystems(score, settings,
      maxWidth: metrics.contentWidth,
      justify: justify,
      justifyLast: justifyLast,
      systemBreaks: {
        ...systemBreaks,
        ...pageBreaks,
        ...spacers.keys,
        ...textFrames.keys,
      },
      extraFingerings: extraFingerings);
  final contentHeight = metrics.contentHeight;
  // The first page gives [firstPageTop] to the title block.
  double room(int page) => contentHeight - (page == 0 ? firstPageTop : 0);
  // A page takes as many systems as fit [minSystemGap] apart; justification
  // then spreads them. Packed at the full [systemGap], a Lied set three
  // systems a page with a fourth's worth of white between them.
  final packGap = min(systemGap, minSystemGap);
  final above = FramesAbove(spacers, textFrames);
  double heightOf(SystemLayout s) =>
      above.height(s.firstMeasure) + s.layout.height;

  // Greedy vertical packing first: fill each page, keeping at least one
  // system, starting a fresh page at an explicit page break.
  final ranges = <List<SystemLayout>>[];
  var i = 0;
  while (i < multi.systems.length) {
    final onPage = <SystemLayout>[];
    var used = 0.0;
    while (i < multi.systems.length) {
      if (onPage.isNotEmpty &&
          pageBreaks.contains(multi.systems[i].firstMeasure)) {
        break;
      }
      final systemHeight = heightOf(multi.systems[i]);
      final needed =
          onPage.isEmpty ? systemHeight : used + packGap + systemHeight;
      if (onPage.isNotEmpty && needed > room(ranges.length)) break;
      onPage.add(multi.systems[i]);
      used = needed;
      i++;
    }
    ranges.add(onPage);
  }
  // No widowed last system: a last page of one system takes the previous
  // page's last one, when that page keeps two or more and no explicit break
  // stands between them.
  if (ranges.length >= 2) {
    final last = ranges.last;
    final previous = ranges[ranges.length - 2];
    final moved = previous.isEmpty ? null : previous.last;
    if (last.length == 1 &&
        previous.length >= 3 &&
        !pageBreaks.contains(last.first.firstMeasure) &&
        heightOf(moved!) + packGap + heightOf(last.first) <=
            room(ranges.length - 1)) {
      previous.removeLast();
      last.insert(0, moved);
    }
  }
  final pages = <PageLayout>[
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

  return PagedLayout(
    pages: pages,
    metrics: metrics,
    systemWidth: metrics.contentWidth,
  );
}

PageLayout _positionPage(
  List<SystemLayout> onPage,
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

  final positioned = <PositionedSystem>[];
  final frames = <PositionedTextFrame>[];
  var y = top;
  for (final system in onPage) {
    y = above.place(system.firstMeasure, y, width, frames);
    positioned.add(PositionedSystem(system: system, top: y));
    y += system.layout.height + gap;
  }
  return PageLayout(
      systems: positioned, justified: justify && extra > 0, frames: frames);
}
