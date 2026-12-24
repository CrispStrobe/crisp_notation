import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Phase 2.5: pagination — grouping broken systems into pages with margins
/// and vertical justification.
void main() {
  late final LayoutSettings settings;
  setUpAll(() {
    final meta = SmuflMetadata.fromJson(jsonDecode(
        File('../crisp_notation/assets/smufl/bravura_metadata.json')
            .readAsStringSync()) as Map<String, Object?>);
    settings = LayoutSettings(metadata: meta);
  });

  // A score with `count` identical bars — long enough to break into systems.
  Score longScore(int count) => Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: List.filled(count, 'c5:q d5 e5 f5').join(' | '),
      );

  test('a requested phrase break holds even on wide paper', () {
    final doc =
        MultiPartScore([longScore(4)], systemBreaks: {2}, pageBreaks: {3});
    final pages = layoutMultiPartPages(doc, settings,
        metrics: const PageMetrics(width: 180, height: 180),
        respectSystemBreaks: true,
        systemGap: 3);
    expect(
        pages.pages
            .map((p) => p.systems.map((s) => s.system.firstMeasure).toList())
            .toList(),
        [
          [0, 2],
          [3]
        ]);
  });

  test('each sustained syllable has a visible line in a four-verse setting',
      () {
    final song = longScore(1).copyWith(lyrics: [
      for (final (i, word) in ['a', 'two', 'three', 'lengthy'].indexed)
        Lyric('e0', word, verse: i + 1, extender: true),
      for (var i = 1; i <= 4; i++) Lyric('e2', 'end', verse: i),
    ]);
    final layout = const LayoutEngine().layout(song, settings);
    final lines = layout.primitives.whereType<LinePrimitive>().where((l) =>
        l.elementId == 'e0' &&
        l.from.y == l.to.y &&
        l.from.y > 4 &&
        l.to.x - l.from.x > 0.4);
    expect(lines.map((l) => l.from.y).toSet(), hasLength(4));
  });
  test('PageMetrics content box excludes the margins', () {
    const m = PageMetrics(
        width: 100, height: 140, marginLeft: 8, marginRight: 8, marginTop: 10);
    expect(m.contentWidth, 100 - 16);
    expect(m.contentHeight, 140 - 10 - 8);
  });

  test('a short score is a single page', () {
    final paged = layoutPages(longScore(4), settings,
        metrics: const PageMetrics(width: 120, height: 160));
    expect(paged.pages, hasLength(1));
    expect(paged.pages.single.systems, isNotEmpty);
    expect(paged.pages.single.systems.first.top, 0);
  });

  test('systems break across pages when the content height is small', () {
    const metrics = PageMetrics(
        width: 80,
        height: 40,
        marginTop: 4,
        marginBottom: 4,
        marginLeft: 4,
        marginRight: 4);
    final paged =
        layoutPages(longScore(24), settings, metrics: metrics, systemGap: 6);
    // More than one page, and every system fits within the content height.
    expect(paged.pages.length, greaterThan(1));
    for (final page in paged.pages) {
      for (final placed in page.systems) {
        expect(placed.top + placed.system.layout.height,
            lessThanOrEqualTo(metrics.contentHeight + 0.001));
      }
    }
    // Every original system is placed exactly once.
    final placedCount =
        paged.pages.fold<int>(0, (n, p) => n + p.systems.length);
    final broken =
        layoutSystems(longScore(24), settings, maxWidth: metrics.contentWidth);
    expect(placedCount, broken.systems.length);
  });

  test('a justified page fills the content height', () {
    const metrics = PageMetrics(
        width: 80,
        height: 44,
        marginTop: 4,
        marginBottom: 4,
        marginLeft: 4,
        marginRight: 4);
    final paged =
        layoutPages(longScore(40), settings, metrics: metrics, systemGap: 4);
    // The first (non-last) page should be justified and reach the bottom.
    final firstPage = paged.pages.first;
    expect(paged.pages.length, greaterThan(1));
    expect(firstPage.justified, isTrue);
    expect(firstPage.systems.first.top, 0);
    final last = firstPage.systems.last;
    expect(last.top + last.system.layout.height,
        closeTo(metrics.contentHeight, 0.01));
  });

  test('the last page keeps natural spacing (not justified)', () {
    const metrics = PageMetrics(
        width: 80,
        height: 44,
        marginTop: 4,
        marginBottom: 4,
        marginLeft: 4,
        marginRight: 4);
    final paged =
        layoutPages(longScore(40), settings, metrics: metrics, systemGap: 5);
    final lastPage = paged.pages.last;
    expect(lastPage.justified, isFalse);
    if (lastPage.systems.length >= 2) {
      final gap = lastPage.systems[1].top -
          (lastPage.systems[0].top + lastPage.systems[0].system.layout.height);
      expect(gap, closeTo(5, 0.01)); // the natural systemGap
    }
  });

  test('justifyVertically: false leaves pages top-aligned at natural gap', () {
    const metrics = PageMetrics(
        width: 80,
        height: 44,
        marginTop: 4,
        marginBottom: 4,
        marginLeft: 4,
        marginRight: 4);
    final paged = layoutPages(longScore(40), settings,
        metrics: metrics, systemGap: 5, justifyVertically: false);
    expect(paged.pages.every((p) => !p.justified), isTrue);
  });

  test('a page never leaves fewer systems than it can hold empty', () {
    // Sanity: at least one system per page, always.
    const metrics = PageMetrics(
        width: 60,
        height: 20,
        marginTop: 2,
        marginBottom: 2,
        marginLeft: 2,
        marginRight: 2);
    final paged = layoutPages(longScore(6), settings, metrics: metrics);
    expect(paged.pages.every((p) => p.systems.isNotEmpty), isTrue);
  });

  test('an explicit pageBreak starts a fresh page (2.5)', () {
    // A tall page that would hold everything on one page…
    const metrics = PageMetrics(width: 400, height: 400);
    final one = layoutPages(longScore(6), settings, metrics: metrics);
    expect(one.pages, hasLength(1));
    // …a forced page break at measure 3 splits it into two pages, with the
    // second page starting at that measure.
    final broken =
        layoutPages(longScore(6), settings, metrics: metrics, pageBreaks: {3});
    expect(broken.pages, hasLength(2));
    expect(broken.pages[1].systems.first.system.firstMeasure, 3);
  });
}
