# Flutter workflows

Run `flutter pub add crisp_notation` in your app. Initialize the Flutter
binding and await `Bravura.load()` before displaying a score. The
[README](../README.md#put-a-score-in-a-flutter-app) has a complete app entry
point. The package re-exports the score and layout types from the Dart core.

## Choose a view

| Screen | Input and view |
| --- | --- |
| One phrase, exercise, or editable staff | `Score` in `StaffView` or `InteractiveStaff` |
| A long single-staff score, wrapped to available width | `Score` in `MultiSystemView` |
| A keyboard score | `GrandStaff` in `GrandStaffView` or `InteractiveGrandStaffView` |
| An aligned group of staves | `StaffSystem` in `StaffSystemView` |
| A page of a single-staff score | `Score` and `PageMetrics` in `ScorePageView` |
| One page of an ensemble or multi-staff score | `MultiPartScore` and `PageMetrics` in `MultiPartView` or `InteractiveMultiPartView` |
| Tablature alone or with notation above it | `Score` and `Tuning` in `TabStaffView` or `NotationTabView` |
| Instrument diagrams driven by MIDI pitches | `PianoKeyboardView` or `FretboardView` |

For a loaded ensemble, call `multiPartScoreFromMusicXml` and pass the
document to your view. Use `pageMetricsFor(PaperSize.a4, const Spatium(1.75))`
for paper dimensions in staff spaces. Set `pageIndex` for the page to
display and keep page navigation in app state. The render objects for
`ScorePageView` and `MultiPartView` expose `pageCount` after layout.
`staffSpace` controls the pixel scale at which the page is painted.

```dart
import 'package:crisp_notation/crisp_notation.dart';
import 'package:flutter/widgets.dart' hide PageMetrics;

Widget firstScorePage(String musicXml) {
  return InteractiveMultiPartView(
    document: multiPartScoreFromMusicXml(musicXml),
    metrics: pageMetricsFor(PaperSize.a4, const Spatium(1.75)),
    pageIndex: 0,
    dragPreviewOpacity: 0.6,
  );
}
```

Wrap a long or physically scaled view in an appropriately sized scroll
viewport. Use `staffSpace` when you need a predictable scale for controls
alongside the music.

## Enter, select, and move notes

For editing, own the score in your app and rebuild with new model values.
A tap on a note reports its element ID. A tap or placement drop on empty
staff supplies a `StaffTarget` with a measure and staff position.
Use `target.pitchFor(clef)` with the clef in force at that location.
A drag on an existing note reports its ID and target through the drag
callbacks. Preserve the ID when replacing the note. For example, use
`note.copyWith(pitches: newPitches)` and replace the measure's element
list. In a multipart view, use the part index in the callback along with
the measure index.

This small editor places quarter notes in one measure and highlights a
tapped note. Load the default music font before building it.

```dart
import 'package:crisp_notation/crisp_notation.dart';
import 'package:flutter/widgets.dart';

class EditableMeasure extends StatefulWidget {
  const EditableMeasure({super.key});

  @override
  State<EditableMeasure> createState() => _EditableMeasureState();
}

class _EditableMeasureState extends State<EditableMeasure> {
  Score score = Score.simple(notes: 'c4:q');
  Set<String> selected = {};
  int nextId = 0;

  @override
  Widget build(BuildContext context) {
    return InteractiveStaff(
      score: score,
      staffSpace: 12,
      highlightedIds: selected,
      onElementTap: (id) => setState(() => selected = {id}),
      onStaffTap: (target) {
        final bar = score.measures.single;
        final pitch = target.pitchFor(score.clef);
        setState(() {
          score = score.copyWith(measures: [
            bar.copyWith(elements: [
              ...bar.elements,
              NoteElement.note(pitch, NoteDuration.quarter, id: 'added${nextId++}'),
            ]),
          ]);
        });
      },
    );
  }
}
```

On views that expose them, use `onHover`, `EditorCaret`, and the ghost
target for an insertion preview. Give `dragPreviewOpacity` a value to let
the view paint the moving note during a drag. Attach an
`ElementRegionController` to a wrapped, grand-staff, or multipart view
to look up regions after layout. Use a rectangle in the view's local
coordinate space with `elementIdsIn` for marquee selection.

## Follow playback, grade a drill, and scroll to notes

Use the [Dart timing workflow](DART.md#schedule-playback-and-follow-a-performance)
to compute event positions. On each playback tick, find the active element
IDs and feed them to `highlightedIds`. To light the piano or fretboard,
pass `pitchesForElements(score, ids)` to `highlightedPitches`. A
`FretboardView` takes its open MIDI pitches low to high. A notation
`Tuning` stores its strings from the top tab line to the bottom.

For a drill, give the controller the expected element IDs and the MIDI
pitches captured by your app:

```dart
import 'package:crisp_notation/crisp_notation.dart';

DrillResult grade(
  ScoreEditorController editor,
  Score score,
  Set<String> expected,
  Set<int> played,
) {
  return editor.showDrill(score: score, expectedIds: expected, played: played);
}
```

Listen to the controller and pass `editor.errorOverlay` to a view such
as `MultiSystemView`. In the same way, feed
`highlightedIds` and `loopRange` back into the view. For scroll-to-note,
call `attachViewport` with your `ScrollController` and a
`rectOfElement` resolver that returns a rectangle in the scroll child's
content coordinates, then call `scrollToNote(id)` after layout.
Detach the viewport when it goes away and dispose controllers you own.

For teaching overlays, enable the note-name, octave, beat, or measure
labels on the chosen widget. For accessible note navigation in your app,
`semanticLabels(score)` returns element IDs and spoken descriptions.

## Display tabs, change pitch, and choose a font

Pass a `Tuning` to `TabStaffView` or `NotationTabView`. Set `capo` and
`showTuning` when the screen should show the capo and open strings.
Keep `TabVoicing` for notes that must stay on the strings specified by
the source file. Both views display the staff's voices with separate
rhythms and shared columns for notes that start together. Ties connect the
matching fret digits in the same voice.

To change written pitch in an app, use `TranspositionController` and
rebuild with its `score`. Call `showConcertPitch()` to show sounding
pitch from the base score, or `reset()` to restore the base notation.
For multipart editing at concert pitch, use
[linked parts](DART.md#create-and-edit-a-score).

For a custom SMuFL font, register its family under `fonts` in the
app's `pubspec.yaml` and include the matching metadata JSON under
`assets`. Build a `MusicFont` using the family and `metadataAsset`, then
await `MusicFonts.load(font)` and pass that font to
`CrispNotationTheme.standard.copyWith(musicFont: font)`. Also list the
font bytes as an asset and set `fontAsset` if you want SVG export to
embed the font. See the [complete font setup](../packages/crisp_notation/assets/smufl/FONTS.md).

## Export and run on web

Use `await exportScoreToPng(score)` for PNG bytes or
`await exportScoreToSvg(score)` for an SVG string in a Flutter app.
Use `exportGrandStaffToPng` or `exportGrandStaffToSvg` for a `GrandStaff`.
Pass the view's theme to use its font and styling. For an existing layout,
use `renderLayoutToPng`,
`renderGrandStaffLayoutToPng`, or the staff-system PNG renderers.
For an entire paged score, use the
[core PDF workflow](DART.md#lay-out-notation-and-export-it).

Use Flutter's web target for a browser app that needs widgets. The
[example build commands](DEVELOPMENT.md#run-or-build-the-example)
include web targets. Use the
[standalone core WASM demo](WORKFLOWS.md#run-the-core-in-a-browser)
when your host handles the interface separately.
