# Workflows

## Display and edit in Flutter

Add `crisp_notation` to your app and load `Bravura.load()` after initializing
Flutter. The [README example](../README.md#put-a-score-in-a-flutter-app) shows a
complete entry point. Construct a `Score` with `Score.simple` for short
exercises, or use a reader such as `scoreFromMusicXml` for existing music.

| Document | Widget |
| --- | --- |
| A phrase or exercise on one staff | `StaffView` or `InteractiveStaff` |
| One staff wrapped across several systems | `MultiSystemView` |
| A keyboard score with two aligned staves | `InteractiveGrandStaffView` |
| A paginated ensemble or multi-staff score | `MultiPartView` or `InteractiveMultiPartView` |
| Guitar or bass with string positions | `TabStaffView` or `NotationTabView` |

For note editing, keep your document and selection in app state. Pass
`highlightedIds` for the selection or playback cursor. An `onElementTap`
callback gives you an element ID. During a drag, the end callback gives you
the ID and a `StaffTarget` with the quantized position and measure. In a
multi-part editor, callbacks also identify the document part. Apply the edit
to your model and rebuild the view with the new score. Reuse element IDs when
an edit should preserve an element's selection or other overlays.

Use `ScoreEditorController` to drive highlights, marks, loop ranges, and
scroll-to-note behavior. The app supplies the scroll controller. For marquee
selection, an `ElementRegionController` exposes hit geometry from the current
layout. For teaching apps, the widgets can show note names, beat counts, or
shape-note heads. The package also provides `evaluateDrill`, a piano keyboard,
and a fretboard.

Use `playbackTimeline(score)` for the unfolded order of notes and rests,
including repeats and navigation. Timing entries carry element IDs you can
highlight in the view. Your app schedules and synthesizes the audio. Inside
Flutter, use `exportScoreToPng` or `exportScoreToSvg` to export a single score;
paginated export uses the core layout and vector writers.

## Lay out and analyze music in Dart

Run `dart pub add crisp_notation_core` in a Dart project. The core accepts
score text or bytes and returns model values, layouts, and export data. Your
code supplies the file, network, or browser I/O.

This function keeps the parts of a MusicXML score together, wraps their staves
at a shared width, and writes the layout as SVG. Supply SMuFL metadata for
the font you will use to display the glyphs.

```dart
import 'dart:convert';

import 'package:crisp_notation_core/crisp_notation_core.dart';

String engraveMusicXml(String xml, String smuflJson) {
  final metadata = SmuflMetadata.fromJson(
    jsonDecode(smuflJson) as Map<String, Object?>,
  );
  final document = multiPartScoreFromMusicXml(xml);
  final systems = layoutStaffSystemSystems(
    document.toStaffSystem(),
    LayoutSettings(metadata: metadata),
    maxWidth: 120,
    justifyLast: true,
  );
  return staffSystemSystemsToSvg(systems, staffSpace: 12);
}
```

For paper, use `layoutPages` for one staff or `layoutMultiPartPages` for
a document, then pass the result to the corresponding PDF writer with the
music font bytes. Use `pageMetricsFor` and `Spatium` to start from physical
paper and staff sizes. `justifyLast: true` opts into stretching the last
system toward the right margin when justification is enabled.

Use the same model for pitch, interval and chord analysis, key finding,
Roman numerals, voice-leading checks, and exact rational durations. The
[public API contract](CONTRACT.md) documents the units and guarantees.

## Inspect, convert, and export files

`dart pub global activate crisp_notation_cli` installs the
`crisp_notation` command. Run `crisp_notation --help` for flags.
Use `info` to check what the reader found and `timeline` to inspect the element
IDs, onsets, and durations in playback order. The seconds column uses the
quarter-note tempo supplied with `--bpm`. `convert` infers the codecs from
file extensions. Use `--from` or `--to` if a filename has an ambiguous extension.

| Format | Read | Write |
| --- | --- | --- |
| MusicXML, including compressed `.mxl` | Yes | Yes |
| MEI, Humdrum `**kern`, ABC, LilyPond | Yes | Yes |
| MIDI | Yes | Yes |
| MuseScore `.mscx` and `.mscz` | Yes | Yes |
| Guitar Pro `.gp` and raw GPIF | Yes | Yes |
| Guitar Pro `.gpx` and binary `.gp3` through `.gp5` | Yes | Export to `.gp` or GPIF |
| GABC chant and plain-text tablature | Yes | |
| MusicRender or muspy JSON | Core API | |
| Braille music `.brl` | | Yes |

The CLI's `convert`, `info`, and `timeline` work on one `Score`, such as the
selected Guitar Pro track (zero-based). For full-score conversion with part identity,
call a multi-part reader and writer in the core. For example,
`multiPartScoreFromMusicXml` and `multiPartToMscx` convert an ensemble.
MIDI represents sounding events, so it cannot preserve engraving details
such as written enharmonics, slur shapes, or page breaks.

```sh
crisp_notation info guitar.gp --track 1
crisp_notation convert guitar.gp guitar.musicxml --track 1
crisp_notation render guitar.gp guitar.svg --tab --tuning dropD
crisp_notation render choir.mxl choir.svg --width 120
```

The render path lays out all staves of MusicXML, MEI, kern, ABC, and LilyPond
inputs with multiple staves. Use `--single` to select the single-score path
for SVG or PDF. The layout and font options depend on the target.

| Target | Setup and options |
| --- | --- |
| SVG | Pure Dart. Bravura metrics are built in. Pass `--metadata` pointing to SMuFL JSON beside its music font to embed the font. `--text-font` supplies font metrics and an embedded text font for lyrics and markings. |
| PDF | Pure Dart. Pass `--font` for the music font, or place it beside the metadata. Choose `--paper a4` or `--paper letter`, `--landscape`, and `--staff-pt`. `--justify-last` stretches the final notation system toward the margin. For lyrics outside Latin-1, supply `--text-font` with the necessary glyphs. |
| PNG | The CLI runs a Flutter rasterization harness. Install Flutter and point `CRISP_NOTATION_PACKAGE` to the Flutter package in a repository checkout. |

To render PNG from an installed CLI, run these commands from a checkout.

```sh
flutter pub get
export CRISP_NOTATION_PACKAGE="$PWD/packages/crisp_notation"
crisp_notation render score.musicxml score.png
```

### Transcribe a scan

`crisp_notation omr` converts an image into score data. It requires the native
`libcrispembed` library from [CrispEmbed](https://github.com/CrispStrobe/CrispEmbed)
and a model file or a named model that the CLI can download. Sheet Music
Transformer handles grand staff, Polyphonic-TrOMR handles a single polyphonic
staff, and Flova handles handwritten or whiteboard notation.

```sh
crisp_notation omr scan.png scan.musicxml --model smt-grandstaff --lib /path/to/libcrispembed --page
```

`--page` splits a scan into staff systems before recognition. Inspect and
correct the resulting score before engraving or playback. The recognizer can
also write `.mxl`, kern, SVG, or PNG.

## Run the core in a browser

The core has no Flutter, filesystem, or FFI runtime dependency and can
compile to WebAssembly using Dart's WasmGC compiler. JavaScript supplies
input to the browser demo. Use a host that supports WasmGC.

```sh
flutter pub get
cd packages/crisp_notation_core/example/wasm
bash build.sh
node run_node.mjs
```

The [Wasm example](../packages/crisp_notation_core/example/wasm/README.md)
also shows how to serve the browser demo. Flutter widget rendering and the
native OMR engine use their own platform runtimes.

## Develop the workspace

Use the Flutter SDK pinned in [CI](../.github/workflows/ci.yml). Resolve the
workspace from the repository root with `flutter pub get`; its members
include a Flutter example even when you're working on the pure-Dart core.

Run `flutter run` from [packages/crisp_notation/example](../packages/crisp_notation/example)
to open the gallery or try the interactive place-a-note demo. With the
Android SDK configured, `flutter build apk --debug` in that directory builds
the example APK.

```sh
dart format --output=none --set-exit-if-changed packages/*/lib packages/*/test
flutter analyze
(cd packages/crisp_notation_core && dart test)
(cd packages/crisp_notation_cli && dart test)
(cd packages/crisp_notation && CI=true flutter test)
```

The portable SVG goldens run on CI. To regenerate PNG baselines, use
`flutter test --update-goldens test/golden_test.dart` on macOS with `CI`
unset. See [Contributing](../CONTRIBUTING.md) and [validation](HARDENING.md) for
regression checks.
