# Workflows

Choose the guide for the result you need. The examples use the public Dart
APIs and the commands provided by `crisp_notation`.

| I want to | Start here |
| --- | --- |
| Display a score, add a note editor, or build a play-along or teaching view | [Flutter workflows](FLUTTER.md) |
| Write or edit a score in Dart, preserve all parts, or analyze music | [Dart workflows](DART.md) |
| Inspect or convert a file, engrave pages, or render tablature or chant | [Command-line workflows](CLI.md) |
| Turn a scan into editable music or use recognition in a native app | [Optical music recognition](OMR.md) |
| Use the core in a browser or run its Wasm smoke test | [WebAssembly](#run-the-core-in-a-browser) |
| Build the example, run checks, or publish a version | [Development and releases](DEVELOPMENT.md) |

## Display and edit in Flutter

Install `crisp_notation` in your app and start with the
[complete Flutter example](../README.md#put-a-score-in-a-flutter-app). The
[Flutter guide](FLUTTER.md) covers widget selection, note editing, page
navigation, playback highlights, exercise feedback, and export.

## Lay out and analyze music in Dart

Install `crisp_notation_core` for programmatic score creation, import,
conversion, analysis, and rendering. The [Dart guide](DART.md) shows how to
retain an ensemble's parts, edit a part in concert pitch, lay out pages, and
calculate play-along timing.

## Inspect, convert, and export files

Install the CLI with `dart pub global activate crisp_notation_cli`. The
[command-line guide](CLI.md) covers the format and command matrix, fonts,
tablature, square and mensural engraving, and raster output. For reading
notes from an image, see [recognition](OMR.md).

## Run the core in a browser

From a repository checkout, use the Flutter SDK to resolve the workspace
and its Dart compiler to build the Wasm examples. Node and the browser
need WasmGC support.

```sh
flutter pub get
cd packages/crisp_notation_core/example/wasm
bash build.sh
node run_node.mjs
python3 -m http.server 8000
```

Open `http://localhost:8000/` to use the browser demo. It turns a short
`Score.simple` note string into MusicXML, MuseScore XML, or ABC and shows
a score summary. The Node runner checks the codecs and timing from the
compiled Wasm module. The [example guide](../packages/crisp_notation_core/example/wasm/README.md)
lists the JavaScript entry points and build outputs. To paint interactive
notation in a browser, build [the Flutter example](DEVELOPMENT.md#run-or-build-the-example)
for web.

## Develop the workspace

Use the Flutter SDK pinned in [CI](../.github/workflows/ci.yml) and run
`flutter pub get` at the repository root. Read
[development and releases](DEVELOPMENT.md) for the example builds, tests,
goldens, downstream checks, and publication workflow.
