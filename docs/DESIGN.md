# How crisp_notation works

The score model is shared by the importers, timing engine, engravers, and
Flutter widgets. A score loaded from MusicXML or entered in a Flutter editor
goes through the same layout code when it is displayed or exported.

```mermaid
flowchart LR
    Input["Score files, app edits, OMR tokens"] --> Model["Score / MultiPartScore"]
    Model --> Layout["Staff, system, page or tablature layout"]
    Model --> Timing["Playback timeline"]
    Model --> Codecs["Score file writers"]
    Layout --> Flutter["Flutter paint and hit testing"]
    Layout --> Vector["SVG and PDF"]
    Flutter --> Edits["Element ID and staff target"]
    Edits --> Model
```

## Score and format boundaries

The Dart core stores pitches, exact rational durations, voices, and spans in
`Score` and `Measure`. A `MultiPartScore` keeps the staves of an ensemble
or keyboard score together with brackets, barline groups, and partial
staves. A pitch is spelled for notation and can also yield a MIDI number.
Tuplets scale effective time independently of the symbols used to draw
the notes. Spans refer to element IDs so a renderer can associate an
annotation or hit region with the score.

Readers decode formats into the public model. Writers express the parts
of that model the target format can represent. Compressed MusicXML and
other score containers are handled in Dart, so the codecs also run under
WebAssembly. The CLI supplies filesystem I/O. For OMR it decodes images
and invokes CrispEmbed through FFI, then the core parses the recognition
tokens into ordinary score data.

## From measures to pages

1. The layout engine reads the selected font's SMuFL glyph bounds and
   anchors. It positions notes, rests, and signs in staff spaces. Per-column
   ink bounds guide accidental placement and keep nearby marks clear.
2. A staff system uses shared onset columns so notes that sound together
   line up across staves. The wrapper evaluates candidate line breaks over
   the piece, includes space needed by text and symbols, and stretches
   eligible systems toward the right margin. In the wrapped and paged
   score APIs, `justifyLast` opts into stretching the final system.
3. Pagination packs the systems into a content box with page margins.
   The exporter or widget scales staff spaces to physical or display
   units. The resulting `ScoreLayout` contains drawing primitives and
   element regions for the consumer.

Flutter uses custom render objects to paint layouts and convert pointer
positions back to element IDs or quantized staff positions. Highlight and
per-element color changes reuse the existing layout. An app applies an
edit to the score and supplies the updated document. SVG and PDF consume
the same layout geometry, and the Flutter layer supplies PNG rasterization.

Playback timing is another consumer of the model. `playbackTimeline`
unfolds repeats and navigation and identifies the score elements being
played. The app supplies audio playback and can use those IDs for highlights.

## Find the corresponding code

| Concern | Source |
| --- | --- |
| Pitches, durations, chords, and analysis | [Core theory](../packages/crisp_notation_core/lib/src/theory) |
| Voices, measures, and element IDs | [Core model](../packages/crisp_notation_core/lib/src/model) |
| System spacing, tablature, and pagination | [Core layout](../packages/crisp_notation_core/lib/src/layout) |
| Codec, export, and timing entry points | [Core public exports](../packages/crisp_notation_core/lib/crisp_notation_core.dart) |
| Flutter painting and editing | [Rendering](../packages/crisp_notation/lib/src/rendering) and [interaction](../packages/crisp_notation/lib/src/interaction) |
| File commands and native OMR integration | [CLI entry point](../packages/crisp_notation_cli/bin/crisp_notation.dart) and [OMR library](../packages/crisp_notation_cli/lib/omr.dart) |

Use the [public API contract](CONTRACT.md) for model and layout conventions,
or start with a concrete task in the [workflow index](WORKFLOWS.md).
