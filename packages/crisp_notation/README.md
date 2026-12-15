# crisp_notation

Display and edit music notation and tablature in Flutter. The package
bundles the Bravura music font and re-exports the pure-Dart
[score and layout API](https://pub.dev/packages/crisp_notation_core).

![A score rendered with crisp_notation](https://raw.githubusercontent.com/CrispStrobe/crisp_notation/main/packages/crisp_notation/doc/hero.png)

## Display a score

Run `flutter pub add crisp_notation` in your app, then use this entry point.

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

Use `InteractiveStaff` to receive note IDs and staff positions,
`MultiSystemView` to wrap a long score, and `InteractiveMultiPartView`
to display and edit pages of an ensemble. Your app handles edits through the
score model and supplies audio. The views provide hit testing, drag
previews, and playback highlights.

- [Flutter workflows](https://github.com/CrispStrobe/crisp_notation/blob/main/docs/FLUTTER.md) cover widget selection, editing, scroll-to-note, drill feedback, tablature, custom fonts, and SVG or PNG export.
- [Dart workflows](https://github.com/CrispStrobe/crisp_notation/blob/main/docs/DART.md) cover score import, playback timing, and paged PDF output.
- [Example app](https://github.com/CrispStrobe/crisp_notation/tree/main/packages/crisp_notation/example) shows a score gallery and an interactive note-entry screen.

Code is [MIT-licensed](LICENSE). Bravura is licensed under the
[SIL Open Font License 1.1](assets/fonts/OFL.txt).
