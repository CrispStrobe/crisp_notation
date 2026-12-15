# Optical music recognition

Use OMR to turn a photo or scan into editable notation. The native
recognizer returns tokens and the Dart core parses them into either a
single staff or a grand staff. Review pitches, rhythms, and part boundaries
in the result before using it for playback or printing.

## Set up the recognizer

The CLI and reusable OMR API load a native CrispEmbed shared library.
Build the `crispembed-shared` target from a
[CrispEmbed checkout](https://github.com/CrispStrobe/CrispEmbed/blob/main/CMakeLists.txt)
with its dependencies available.

```sh
cmake -S /path/to/CrispEmbed -B /path/to/crispembed-build \
  -DCRISPEMBED_BUILD_SHARED=ON -DCMAKE_BUILD_TYPE=Release
cmake --build /path/to/crispembed-build --config Release --target crispembed-shared
```

Pass the resulting `.dylib`, `.so`, or `.dll` with `--lib` or set
`CRISPEMBED_LIB`. Use a native Dart or Flutter desktop process with the
same architecture as the library. Web applications can parse tokens with
the core package and obtain those tokens from a native process.

| Model name | Use | Output model |
| --- | --- | --- |
| `smt-grandstaff` (or `smt`) | Printed keyboard score with paired staves | `GrandStaff`, or one `Score` with `--single` |
| `tromr` | Printed single staff with one or more voices | `Score` |
| `flova` | Handwritten or whiteboard staff | `Score` |

A registered name downloads a model on first use and reuses the cached
file thereafter. The default cache is `$XDG_CACHE_HOME/crisp_notation/omr`
or `~/.cache/crisp_notation/omr`. For offline use, pass a local GGUF path.
The CLI accepts the model through `--model` or
`CRISP_NOTATION_OMR_MODEL`.

## Recognize a staff or a full page

```sh
crisp_notation omr staff.png staff.musicxml --model tromr \
  --lib /path/to/libcrispembed
crisp_notation omr page.jpg page.mxl --model smt-grandstaff \
  --lib /path/to/libcrispembed --page
crisp_notation omr handwritten.png handwritten.krn --model flova \
  --lib /path/to/libcrispembed
```

Use `--page` to split a page into staff systems and concatenate the
recognized systems. Use `--threads N` to set the native worker count.
Export an editable `.musicxml`, `.mxl`, or `.krn`, or preview as SVG
or PNG. PNG uses the [Flutter CLI setup](CLI.md#png). An editable file lets
you review the recognition before committing to the page layout.

## Call recognition from Dart

Add `crisp_notation_cli` for the native engine and
`crisp_notation_core` for score exports. Resolve the model, load the engine,
recognize an image, and dispatch on the returned token dialect. Dispose the
engine after use. Recognition calls block while the native model runs, so
run it in a worker isolate to keep a Flutter interface responsive.

```dart
import 'package:crisp_notation_cli/omr.dart';
import 'package:crisp_notation_core/crisp_notation_core.dart'
    show grandStaffToMusicXml, scoreToMusicXml;

Future<String> scanToMusicXml(
  String imagePath,
  String model,
  String libraryPath,
) async {
  final modelPath = await resolveOmrModel(model);
  final engine = CrispEmbedOmrEngine.load(modelPath, libraryPath: libraryPath);
  try {
    final tokens = engine.recognizeSync(decodeOmrImage(imagePath));
    return switch (omrDialectOf(tokens)) {
      OmrDialect.bekern => grandStaffToMusicXml(bekernToGrandStaff(tokens)),
      OmrDialect.semantic => scoreToMusicXml(scoreFromSemantic(tokens)),
      OmrDialect.lilyNotes => scoreToMusicXml(scoreFromLilyNotes(tokens)),
    };
  } finally {
    engine.dispose();
  }
}
```

For full pages in an app, use `decodeImageFile` and
`segmentStaffSystems`, then send each crop through `omrImageOf` and the
engine. Retain the returned models in top-to-bottom order for review or
assembly. See the [native loader](../packages/crisp_notation_cli/lib/src/crispembed_omr.dart)
and [CLI pipeline](../packages/crisp_notation_cli/bin/crisp_notation.dart)
for library resolution and output handling.
