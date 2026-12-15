# Use a different music font

crisp_notation bundles Bravura. To use another SMuFL face in your Flutter
app, get the font and its matching SMuFL metadata JSON. Keep the font's
license with the assets you distribute. The bundled
[Bravura license](../fonts/OFL.txt) is available in this package.

1. Copy your font file and metadata into the app. Register the font family
   under `fonts` and the metadata under `assets` in the app's
   `pubspec.yaml`. Also list the font file in `assets` if you want to
   embed it in SVG exports.

   ```yaml
   flutter:
     assets:
       - assets/music/petaluma_metadata.json
       - assets/music/Petaluma.otf
     fonts:
       - family: Petaluma
         fonts:
           - asset: assets/music/Petaluma.otf
   ```

2. Use the same family and asset paths in a `MusicFont`. Leave `package`
   unset for assets owned by the app. Load the metadata after initializing
   the Flutter binding and before presenting the first score.

   ```dart
   import 'package:crisp_notation/crisp_notation.dart';

   Future<CrispNotationTheme> loadPetalumaTheme() async {
     const font = MusicFont(
       family: 'Petaluma',
       metadataAsset: 'assets/music/petaluma_metadata.json',
       fontAsset: 'assets/music/Petaluma.otf',
     );
     await MusicFonts.load(font);
     return CrispNotationTheme.standard.copyWith(musicFont: font);
   }
   ```

3. Pass the resulting theme to your score widget and to
   `exportScoreToSvg` or `exportScoreToPng` for a matching export.
   For vector export in pure Dart, supply the matching metadata and font
   bytes using the [Dart layout guide](../../../../docs/DART.md#lay-out-notation-and-export-it).

When working on the Flutter package itself, the predefined
`MusicFont.petaluma`, `MusicFont.leland`, and `MusicFont.leipzig`
descriptors point to package assets under `assets/smufl`. Those fonts
are optional. Register the corresponding files in the package pubspec
before using those descriptors.
