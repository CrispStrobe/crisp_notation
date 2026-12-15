# crisp_notation_core

Create, convert, analyze, and lay out music scores in pure Dart. The
package works with strings, bytes, and score values. It provides exact
musical timing and geometry for drawing notation and tablature.

![Notation rendered from a crisp_notation_core layout](https://raw.githubusercontent.com/CrispStrobe/crisp_notation/main/packages/crisp_notation_core/doc/hero.png)

## Create a score and write MusicXML

Run `dart pub add crisp_notation_core` in your project.

```dart
import 'package:crisp_notation_core/crisp_notation_core.dart';

void main() {
  final score = Score.simple(
    timeSignature: TimeSignature.fourFour,
    notes: 'c4:q d4 e4 f4 | c4+e4+g4:h r:h',
  );
  print(scoreToMusicXml(score));
}
```

Use a `MultiPartScore` and the matching reader and writer when converting
an ensemble. For engraving, load the music font's SMuFL metadata and lay
out the score as a staff, wrapped systems, or pages before exporting SVG
or PDF. For timing, use `playbackTimeline` to obtain repeat-aware events
with stable score element IDs.

- [Dart workflows](https://github.com/CrispStrobe/crisp_notation/blob/main/docs/DART.md) cover format selection, full-score conversion, engraving, playback, and theory analysis.
- [Public API reference](https://github.com/CrispStrobe/crisp_notation/blob/main/docs/CONTRACT.md) describes pitch, time, and layout coordinates.
- [WebAssembly workflow](https://github.com/CrispStrobe/crisp_notation/blob/main/docs/WORKFLOWS.md#run-the-core-in-a-browser) builds a WasmGC module for Node and the browser.

Use [crisp_notation](https://pub.dev/packages/crisp_notation) for Flutter
widgets and [crisp_notation_cli](https://pub.dev/packages/crisp_notation_cli)
for command-line file operations.

Code is [MIT-licensed](LICENSE).
