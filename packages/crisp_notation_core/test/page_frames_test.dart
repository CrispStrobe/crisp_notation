import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Page spacers (extra room above a system) and text frames (free text
/// between systems), in both paginators and the PDF.
void main() {
  final settings = LayoutSettings(
      metadata: SmuflMetadata.fromJson(jsonDecode(
          File('../crisp_notation/assets/smufl/bravura_metadata.json')
              .readAsStringSync()) as Map<String, Object?>));

  Score bars(int count) => Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: List.filled(count, 'c5:q d5 e5 f5').join(' | '),
      );
  const metrics = PageMetrics(width: 120, height: 160);
  const verse = TextFrame('Verse 2\nThe second time softer', size: 1.2);

  test('a frame lays its lines out from its anchor', () {
    final (:lines, :height) = verse.linesBetween(left: 0, right: 100);
    expect(lines.map((l) => l.text), ['Verse 2', 'The second time softer']);
    expect(
        lines.every((l) => l.x == 0 && l.anchor == TitleAnchor.start), isTrue);
    expect(lines[1].y - lines[0].y, closeTo(1.5, 1e-9));
    expect(height, verse.height);
    expect(height, greaterThan(lines.last.y));
    final centred = const TextFrame('Fine', anchor: TitleAnchor.middle)
        .linesBetween(left: 10, right: 30);
    expect(centred.lines.single.x, 20);
    expect(const TextFrame('').height, 0);
  });

  group('one score', () {
    final plain = layoutPages(bars(16), settings, metrics: metrics);
    final framed = layoutPages(bars(16), settings,
        metrics: metrics, spacers: {6: 5}, textFrames: {6: verse});
    final systems = framed.pages.single.systems;
    final at6 = systems.indexWhere((s) => s.system.firstMeasure == 6);

    test('the bar opens a system', () {
      expect(at6, greaterThan(0));
    });

    test('the spacer and the frame stand above that system', () {
      // A last page keeps the full system gap (8) before them.
      final frame = framed.pages.single.frames.single;
      final prev = systems[at6 - 1];
      expect(frame.frame, verse);
      expect(frame.top,
          closeTo(prev.top + prev.system.layout.height + 8 + 5, 1e-6));
      expect(systems[at6].top, closeTo(frame.top + verse.height, 1e-6));
      expect(plain.pages.single.frames, isEmpty);
    });

    test('a frame at bar 0 opens the page', () {
      final first = layoutPages(bars(4), settings,
          metrics: metrics, textFrames: {0: verse});
      expect(first.pages.single.frames.single.top, 0);
      expect(first.pages.single.systems.first.top, verse.height);
    });

    test('a frame that no longer fits moves its system to the next page', () {
      const short = PageMetrics(width: 120, height: 40);
      final pages = layoutPages(bars(12), settings, metrics: short).pages;
      final bar = pages[0].systems.last.system.firstMeasure;
      final moved =
          layoutPages(bars(12), settings, metrics: short, spacers: {bar: 30})
              .pages;
      expect(moved[0].systems.map((s) => s.system.firstMeasure),
          isNot(contains(bar)));
      expect(moved[1].systems.first.system.firstMeasure, bar);
    });
  });

  group('a multi-part document', () {
    final doc = MultiPartScore([bars(16), bars(16)],
        spacers: const {8: 3}, textFrames: const {8: verse});

    test('carries them through its paginator', () {
      final page =
          layoutMultiPartPages(doc, settings, metrics: metrics).pages.single;
      final at8 = page.systems.indexWhere((s) => s.system.firstMeasure == 8);
      expect(at8, greaterThan(0));
      expect(page.frames.single.top + verse.height,
          closeTo(page.systems[at8].top, 1e-6));
    });

    test('keeps them as values and through its builders', () {
      expect(
          doc,
          MultiPartScore([bars(16), bars(16)],
              spacers: const {8: 3}, textFrames: const {8: verse}));
      expect(doc, isNot(MultiPartScore([bars(16), bars(16)])));
      expect(doc.atConcertPitch().textFrames, doc.textFrames);
      final ossia = doc.withOssia(0, 1, [bars(1).measures.first]);
      expect(ossia.spacers, doc.spacers);
      expect(ossia.textFrames, doc.textFrames);
    });

    test('draws its text in the PDF', () {
      final font = File('../crisp_notation/assets/fonts/Bravura.otf');
      final pdf = multiPartPagesToPdf(
          layoutMultiPartPages(doc, settings, metrics: metrics),
          musicFont: font.readAsBytesSync());
      final text = latin1.decode(pdf);
      final pages = [
        for (final m
            in RegExp(r'/Length (\d+) /Filter /FlateDecode >>\nstream\n')
                .allMatches(text))
          latin1.decode(
              zlib.decode(pdf.sublist(m.end, m.end + int.parse(m[1]!))),
              allowInvalid: true),
      ];
      expect(pages.any((p) => p.contains('(The second time softer)')), isTrue);
    });
  });
}
