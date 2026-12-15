# crisp_notation

crisp_notation reads music scores, lays them out, and gives Dart and Flutter
apps the geometry and timing to display, edit, and follow them. Use it to put
interactive notation or tablature in an app, convert score files, or export
engraved pages. It powers score and tab workflows in
[CometBeat](https://github.com/CrispStrobe/cometbeat).

![A score rendered with crisp_notation](packages/crisp_notation/doc/hero.png)

| Use | Package |
| --- | --- |
| Read, write, analyze, or lay out a score in pure Dart | [crisp_notation_core](https://pub.dev/packages/crisp_notation_core) |
| Display and interact with a score in Flutter | [crisp_notation](https://pub.dev/packages/crisp_notation) |
| Inspect, convert, render, or transcribe files from the command line | [crisp_notation_cli](https://pub.dev/packages/crisp_notation_cli) |

## Put a score in a Flutter app

Run `flutter pub add crisp_notation` in your app. The package re-exports the
core API and includes the Bravura music font. Load its metrics once, then give
a score to a widget.

```dart
import 'package:crisp_notation/crisp_notation.dart';
import 'package:flutter/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Bravura.load();

  final score = Score.simple(
    timeSignature: TimeSignature.fourFour,
    notes: 'c4:q d4 e4 f4 | c4+e4+g4:h r:h',
  );

  runApp(Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: const Color(0xFFFFFFFF),
      child: Center(child: StaffView(score: score, staffSpace: 10)),
    ),
  ));
}
```

Use `InteractiveStaff` to receive element IDs and staff positions on a single
staff, `MultiSystemView` for wrapped systems, or `InteractiveMultiPartView`
for paginated parts. Your app handles edits through the model and supplies
audio playback. The library provides repeat-aware timing, hit regions, and
repaint-only highlights for selection and playback cursors. See the
[Flutter guide](docs/FLUTTER.md).

## Work with score files

Install the CLI through Dart or download a native archive or executable from
[GitHub Releases](https://github.com/CrispStrobe/crisp_notation/releases).

```sh
dart pub global activate crisp_notation_cli
crisp_notation info quartet.mxl
crisp_notation convert tune.abc tune.musicxml
crisp_notation timeline tune.musicxml --bpm 96
crisp_notation render quartet.mxl quartet.svg
crisp_notation render quartet.mxl quartet.pdf --landscape --justify-last --font /path/to/Bravura.otf
```

The core reads and writes MusicXML, MEI, Humdrum `**kern`, MIDI, MuseScore,
GPIF, ABC, and LilyPond. It also reads legacy Guitar Pro files and GABC,
and exports braille music. Conversion preserves the musical data the two
formats share. The CLI keeps parts when both codecs support multipart scores. Use the core
readers and writers for programmatic conversion. The
[CLI guide](docs/CLI.md) covers the format matrix, font setup, and PNG
rendering. To convert images of sheet music into editable notation, see the
[recognition guide](docs/OMR.md).

## How it fits together

Readers and app code build the same score model. The pure-Dart core uses exact
musical durations, aligns simultaneous notes across staves, and computes
glyph positions, hit regions, line breaks, and pages. Flutter paints that
geometry and maps gestures back to the score. SVG and PDF use the same
layout engine. The core also runs on the Dart VM and compiles to WasmGC
without Flutter.

- [Workflow index](docs/WORKFLOWS.md), with guides for [Flutter](docs/FLUTTER.md),
  [pure Dart](docs/DART.md), the [CLI](docs/CLI.md), [OMR](docs/OMR.md), and
  [WebAssembly](docs/WORKFLOWS.md#run-the-core-in-a-browser).
- [Architecture](docs/DESIGN.md) and [public API contract](docs/CONTRACT.md)
  for the score model, layout, and interaction guarantees.
- [Validation](docs/HARDENING.md), [notation tool comparison](docs/COMPARISON.md),
  and [performance](docs/PERF.md) for how we measure results and which cases
  remain open.
- [Development and releases](docs/DEVELOPMENT.md) for example builds, tests,
  and publishing. [Contributing](CONTRIBUTING.md) covers change requirements.

Code is [MIT-licensed](LICENSE). The bundled Bravura music font is licensed
under the [SIL Open Font License 1.1](packages/crisp_notation/assets/fonts/OFL.txt).
