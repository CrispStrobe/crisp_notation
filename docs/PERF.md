# Layout performance

Layout runs when a score or its layout settings change. Flutter can repaint
highlights and element colors using the current layout. The core benchmark
measures layout on its own, which makes it possible to spot regressions
without depending on a Flutter window or font rasterizer.

## Run the AOT benchmark

Resolve the workspace with `flutter pub get` before compiling. Run the
benchmark from the core package so it can load the bundled SMuFL metadata
from the sibling Flutter package.

```sh
cd packages/crisp_notation_core
dart compile exe benchmark/layout_benchmark.dart -o /tmp/crisp-layout-benchmark
/tmp/crisp-layout-benchmark
```

Use the AOT executable for release-build comparisons. Dart JIT warmup can
dominate short timings. In the July 2026 Apple silicon measurement, font
metadata parsing took about 480 ms under JIT and 11 ms under AOT. The
benchmark measures parsing separately because the app usually caches the
parsed font metadata.

## What CI checks

The [benchmark source](../packages/crisp_notation_core/benchmark/layout_benchmark.dart)
measures plain scores, scores with a dynamic on every note, and two-voice
scores with ties and slurs. For each of those workloads, the scaling check
compares **time per bar at 3,200 bars with time per bar at 800 bars**. It
allows a ratio up to 2.5. A roughly linear workload stays near 1.0, while
quadratic work tends toward 4.0 at those sizes.

The plain 800-bar score also has a coarse absolute ceiling of 1,500 ms.
These thresholds are regression gates for the measured workloads. The
July 2026 Apple silicon baseline for that score was roughly 93 ms under
AOT. Re-run the benchmark on your target machine for current timings.

Measure a representative score and the app's paint cost alongside this
benchmark if you're tuning an editor. The benchmark excludes browser and
Flutter paint time, file decoding, and audio scheduling.
