# crisp_notation — roadmap

crisp_notation's north star: **match, then surpass, the capabilities of mature
interactive notation renderers and professional engraving software** — while
keeping its own edge and its boundary.

- **Edge (defend it):** first-class interactivity (every element
  hit-testable, selectable, draggable, highlightable), a pure-Dart
  deterministic layout engine testable without a renderer, a pedagogy-shaped
  music-theory core, and a repaint-only highlight pipeline.
- **Boundary (permanent):** crisp_notation renders and supplies a timing map; it
  never synthesizes audio. Apps bring their own synth.

This file holds **only open work**. Everything that has shipped — release
rounds, the Workshop contracts C1–C12, cross-staff gridding, phases 1–7 and
the codec work — is in [HISTORY.md](HISTORY.md). When an item lands, move it
there in the same commit. **Every item ships the full pipeline** (see *How
each feature ships* at the end).

---

## Status (2026-12-22)

**Published:** crisp_notation_core 0.15.0 · crisp_notation 0.15.0 ·
crisp_notation_cli 0.15.0 (tag-triggered, core first). `main` carries an
unreleased round (core `CHANGELOG.md`, *Unreleased*). **0.16.0 is cut once
the macOS PNG goldens are checked or regenerated on the Mac** (124/125 can
only be judged there), then tagged core → flutter → cli. Main consumer:
CometBeat, which path-depends on this repo.

**Oracles:** LilyPond reader vs LilyPond's MIDI 432 of 433 Mutopia files;
MusicXML vs Verovio 1706 of 1745 (five set aside as Verovio misreads).

The open items below were each checked against the code on 2026-12-22; the
old "What's left" list was mostly already done (cross-staff chords, vector
PDF, title block, house styles, inner-voice tuplet brackets, braille clefs
and dynamics, MEI `<harm>`, drawn tempo marks, measure-repeat round trip).

---

## Open lanes

Tags: `[cheap]` additive, low blast radius · `[mid]` a layout or codec pass
· `[deep]` touches equality, layout and every codec · `[owner]` needs a
maintainer decision · `[blocked]` on something outside this repo.

### A. Engraving & score structure

- **A1 Polymeter with non-aligned barlines** (5.7 tail) — staves whose bars
  differ in total duration, so barlines do not line up. Needs its own
  barline engine beside the shared `measureWidths`. `[deep]` **Deferred**
  (owner, 2026-12-22).
- **A2 Empty-bar removal / cutaway staves** (2.3 tail) — hide an empty
  stretch of one staff mid-system. `[mid]`
- **A3 Cue-size ossia staves** (2.3 tail) — draw `withOssia` staves at cue
  size. `[mid]`
- **A4 Page spacers and text frames** (2.5 tail) — extra vertical space
  between given systems and free text blocks between systems (the title
  block exists; arbitrary frames do not). `[mid]`
- **A5 Measure numbers in MuseScore** — `<noOffset>`/`<irregular>` into
  `Measure.number`. `[cheap]`
- **A6 Multi-voice accidental-aware columns** (§2.9 refinement) — notehead
  alignment across staves when multi-voice staves carry accidentals. `[mid]`

### B. Interchange

- **B1 MusicXML layout data** — read `<defaults>` `<page-layout>` /
  `<system-layout>` / `<staff-layout>` / `<scaling>` into `PageMetrics` and
  layout settings; write them back. `[mid]`
- **B3 Beam shape in MEI** — feathered beams (`<beam form="acc|rit">`) and
  forced slants (`@slope`) need the MEI writer to emit `<beam>` groups at
  all and the reader to keep them; MusicXML has fans only, no slant.
  `[mid]`
- **B4 Repeat tail** — an opt-in `playbackTimeline` flag to take repeats
  again after a D.C./D.S. ("con ripetizione"; default stays off); a volta that is also an inner repeat start;
  LilyPond and MEI export of `Measure.repeatTimes`. `[mid]`
- **B5 ABC tail** — the default `O`
  (coda) and `S` (segno) shorthands; written-out `!roll!`; a mid-tune `U:`
  applying to every voice; grow the fidelity corpus (Amazing Grace,
  multi-staff). `[cheap]` each
- **B6 Braille tail** — in-accord (multi-voice) measures, multi-staff
  (grand staff / parts) output, line and page format rules. `[mid]`
- **B7 Worded dynamics tail** — `DynamicMarking.text` in MuseScore
  (`other-dynamics`), LilyPond (`\markup` dynamics) and ABC; a golden and
  gallery scene for it. `[cheap]`
- **B8 LilyPond oracle last file** — the one of 433 still disagreeing; most
  of the residue historically was oracle artefacts. `[cheap]`
- **B9 GABC writer** — chant out (the reader exists). `[mid]`
- **B10 `.ptb` (PowerTab) import** — `[blocked]` on a freely-licensed corpus.

### C. Model & theory

- **C2 Scale-quality metrics** (e.g. brightness ordering of modes). `[cheap]`
- **C3 Extended ornaments & techniques** — `schleifer`, snap pizzicato,
  flutter-tongue, … in `Ornament`/`Articulation`; glyphs already in
  `smufl_codepoints.dart`; draw + MusicXML/MEI round trip. `[cheap]`
- **C4 Fine microtones as a cents offset** — an optional fine cents value
  and accidental-glyph override on `Pitch` (Sagittal/HEJI as glyphs, no
  tuning theory), pitch-bend MIDI from it, MusicXML decimal `<alter>`.
  `[mid]` (A full `TuningSystem` was declined, 2026-12-22.)
- **C5 Native square notation** and **C6 Jianpu** — alternative layout
  engines. `[deep]` **Deferred** (owner, 2026-12-22); GABC keeps
  transcribing chant to modern notation.
- **C7 Analysis text I/O** (4.8) — parked, no standard to target.

### D. OMR

- No web/WASM path (`[blocked]` on CrispEmbed exposing OMR in its WASM
  build); no confidence signals, batch mode or PDF input; page segmentation
  is projection-only (no staff-line detection or deskew).

### Decided against (2026-12-22)

- Bundling a second SMuFL font: fonts stay a drop-in asset
  (`assets/smufl/FONTS.md`), keeping the package small.
- A full `TuningSystem` model (see C4 for the narrower cents offset).

### Known bugs

Confirmed defects with a located cause. Anything unverified belongs in a
lane above, not here.

None open.

---

## Owner conventions

**Two planning docs: `PLAN.md` (open work) and `HISTORY.md` (what shipped).**
No competitor comparisons or marketing name-drops in committed docs — format
and tool names (MusicXML, MEI, MuseScore, LilyPond, abcjs, alphaTab, music21)
are technical identifiers and are fine. The one exception, at the owner's
request (2026-10-16), is [docs/COMPARISON.md](docs/COMPARISON.md).

## Permanently out of scope

crisp_notation is an interactive **rendering + theory substrate**, not an editor or
a DAW. Explicitly not pursued:

- **Audio synthesis / playback / mixing of any kind** (the timing map and MIDI
  export are the contract-safe substitutes).
- **Note-input / editing mechanics** (caret, insert, force-duration, input
  popovers) — consumers build editing on top of the model.
- **Application backends** — collaboration servers, learning-management
  integration, grade sync, content libraries, cloud publishing, version
  history.
- **Audio/video export**, VST/expression-map playback, and general
  plugin/extension frameworks.

---

## How each feature ships (the standard pipeline)

Mirror the v0.3–v0.7 pattern. A note-attached mark, a score-level span, and a
measure-level mark each thread through a fixed set of touch points:

1. **Model** — `crisp_notation_core/lib/src/model/{element,measure,score}.dart`:
   a field on `NoteElement`/`Measure`, or a new span class + a `Score.<list>`;
   update the constructor, `==`, `hashCode`, `toString`.
2. **Plumbing** — carry the field through `Score.transposedBy`, the
   `multi_system.dart` per-line rebuild (filter spans by contained ids), and
   the MusicXML reader's chord-merge rebuild.
3. **Glyphs** — names + helper in `smufl/glyph_names.dart`; codepoints in
   `crisp_notation/lib/src/rendering/smufl_glyphs.dart`. Verify the glyph exists in
   the bundled font metadata first (`bBoxOf` throws on a missing name).
4. **Layout** — a `_layoutXxx()` pass in `layout_engine.dart`, or draw inside
   `_layoutNote` when stem/notehead geometry is needed. Use `_addGlyph` /
   `_addLine` (they update the ink bounds and any element hit region).
5. **DSL** (optional) — `Score.simple`. The trailing-marker characters are
   nearly exhausted, so most recent marks are **model-only** (no DSL
   shorthand), which is an accepted convention.
6. **Interchange** — MusicXML reader + writer, round-trip tested. Spans mirror
   the slur/wedge number-pairing pattern; note-attached marks live in
   `<notations>`.
7. **Tests** — a `*_test.dart` in `crisp_notation_core/test/` (value semantics,
   layout assertions on emitted primitives, MusicXML round-trip, transpose).
8. **Golden + gallery** — a numbered scene in `crisp_notation/test/golden_test.dart`
   (regenerate with `flutter test --update-goldens --plain-name '<name>'`) and
   an entry in `crisp_notation/example/lib/gallery.dart`. **Always view the
   generated PNG** — several real bugs have been caught only by looking.
9. **Docs** — `docs/CONTRACT.md` (model bullet + capabilities paragraph), both
   `CHANGELOG.md` files, and move the item from PLAN.md to HISTORY.md.
10. **Commit** per feature, then the gates: `dart analyze` + `dart test` in
    `crisp_notation_core`, `flutter analyze` + `flutter test` in `crisp_notation`,
    `dart format`.

**Gotcha:** `smufl_glyphs.dart` stores codepoints as literal escape text
(`'\uE0xx'`) that renders invisibly in editors — after editing those lines,
verify the bytes (e.g. a quick script that prints each name → codepoint)
rather than trusting the on-screen display.
