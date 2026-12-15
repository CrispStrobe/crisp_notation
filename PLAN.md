# crisp_notation — roadmap & living tracker

crisp_notation's north star: **match, then surpass, the capabilities of mature
interactive notation renderers and professional engraving software** — while
keeping its own edge and its boundary.

- **Edge (defend it):** first-class interactivity (every element
  hit-testable, selectable, draggable, highlightable), a pure-Dart
  deterministic layout engine testable without a renderer, a pedagogy-shaped
  music-theory core, and a repaint-only highlight pipeline.
- **Boundary (permanent):** crisp_notation renders and supplies a timing map; it
  never synthesizes audio. Apps bring their own synth.

This is the single planning document: what has shipped, and the prioritized
sequence of everything still to build. **Every item ships the full
pipeline** — model + layout + unit tests in `crisp_notation_core`; painting +
goldens + interaction tests in `crisp_notation`; a gallery entry where visual;
CONTRACT/CHANGELOG updates; all gates green (`dart format`, analyze with zero
issues, all tests) — and lands as its own commit. See *How each feature
ships* at the end for the mechanics.

---

## Status (2026-12-15, 0.15.0)

> **Published:** crisp_notation_core 0.15.0 · crisp_notation 0.15.0 ·
> crisp_notation_cli 0.15.0 (same tag-triggered flow, core first).
>
> **0.15.0 round:** optional final-system justification for wrapped and paged
> scores, landscape PDF export in the CLI, and refreshed macOS PNG goldens.
>
> **0.14.0 round:** MusicXML's full chord-kind vocabulary and `<degree>`
> alterations across every chord-symbol format and in playback (breaking
> for an exhaustive `switch` over `ChordSymbolKind`); nested tuplets and
> grace ties in MEI, MuseScore, ABC and Humdrum; one LilyPond piece of
> several read at a time (oracle 432 of 433); PDF/SVG font subsetting.
>
> **0.13.0 round:** the LilyPond reader agrees with LilyPond's MIDI on 431 of
> 433 files — chord symbols keep a chord track's onset, length and octave
> (and a slash chord inverts as LilyPond plays it), a Dynamics line between
> two voices no longer swallows the lower one, grace notes tie into their
> principal, tuplets nest and `\scaleDurations` is read. MuseScore staves in
> a local time signature are stretched to the bar (Verovio 1706 of 1745,
> five files it misreads set aside).
>
> **0.12.0 round:** the LilyPond reader agrees with LilyPond's own MIDI on
> 419 of 433 Mutopia files (314 of 374), the oracle itself rebuilt with a
> checked convert-ly; opt-in chord-symbol playback; measure-repeat bars
> sound; playback plays on past a navigation mark with no target.
>
> **0.11.0 round:** spacing measured against LilyPond 2.24 — 25 corpus songs
> take 286 systems on 97 pages here, 294 on 95 there (373 systems before):
> column ink is only what stands in the column, staves don't hold each
> other apart, lines squeeze, bars always close together. No voice
> collisions left in the corpus (237). LilyPond reader vs LilyPond's MIDI:
> 314 of 374 (152). MusicXML vs Verovio: 1709 of 1745 (1689). Endings in
> LilyPond, ABC, MEI and Humdrum; dynamics and hairpins above a vocal line;
> the maxima.
>
> **0.10.0 round:** MusicXML beams as written (vocal flags, 3+3+2 groups);
> staves spaced by their ink column by column and pages packed tighter
> (Mutopia voice-and-piano songs: 203 pages → 139); voltas complete
> (multi-pass labels and text, open last endings, across system breaks,
> MuseScore 3 spanners); fixes from rendering real songs beside engraved
> editions (dynamics under other voices, two voices' lyrics, lyric hyphens
> at breaks, stacked instrument names); LilyPond `q`, `\skip`, `\incipit`
> and score-level `\transposition` (LilyPond oracle 123 → 152 of 374;
> Verovio onsets 1689 of 1745).
>
> **0.9.0 round:** cross-staff chords on one stem, in grand staves and
> multi-part scores, read from and written to MusicXML (a piano writes as
> one multi-staff part; no multi-part round trip of the corpus changes its
> timing); white mensural notation with ligatures and coloured notes;
> optical spacing at the edges of beams.
>
> **0.8.0 round — closing the gaps of docs/COMPARISON.md:** vector PDF in
> pure Dart (font embedded) and in the CLI; scored slurs; optical spacing;
> square-notation chant from GABC; house style sheets; screen-reader nodes
> in every view; multi-bar rests for printed parts; styled MEI/MuseScore
> text; and an automated comparison with Verovio (onsets and per-bar
> symbols) that found whole-bar rests read as sixteen quarters in 9/8 and
> tied-over notes repeating their accidental.
>
> **0.7.2 round:** real songs rendered beside LilyPond and Verovio; every
> difference fixed or logged — MusicXML `<forward>` timing (hidden rests),
> staff alignment, cross-staff chords, voice collisions, printed tempi, SVG
> braces. Capabilities and remaining gaps: [docs/COMPARISON.md](docs/COMPARISON.md).
>
> **0.7.1 round:** GitHub issue #19 (a doubled closing barline), then
> engraving rules as a check: a layout lint, a barline grid over every style ×
> position × layout entry point, and barlines compared four ways over the
> corpus (now with the LilyPond MusicXML test suite and the W3C examples).
> It found and fixed staff lines past the closing barline (~90% of MusicXML
> files), a barline in front of start repeats, zero-width empty bars, doubled
> accidentals and chords, theoretical-key crashes, seconds colliding with
> the time signature, tab barlines, ragged justified lines and lost note
> names. Every lint rule gates at 0. See `CONTRIBUTING.md`.
>
> **0.7.0 round:** GitHub issues #8–#14 from one real score (Dvořák 9): the
> SMuFL codepoint table generated from the spec (staccatissimo and
> quarter-tone crashes), text on multi-rests and multi-rest bar counts,
> metronome marks drawn, part tempo inheritance, `Slur.placement` and the
> mixed-stem rule, a shared dynamics line, chord tremolos and stacked
> duplicate slurs. Each has unit tests and live corpus checks.
>
> **0.6.0 round:**
>
> **0.6.0 round:** linked parts (`withLinkedPart`), ossia/divisi staves
> (`withOssia`/`withDivisi`, partial staves), physical sizes (`Spatium`,
> `PaperSize`, `pageMetricsFor`, SVG in mm), slanted multi-level cross-staff
> beams, opt-in per-level beam subdivision, and `dragPreviewOpacity` on
> `InteractiveMultiPartView`. The LilyPond reader was rebuilt against a
> LilyPond oracle (every Mutopia file compiled to MIDI by LilyPond 2.24):
> agreement 13 → 123 of 374, ratcheted in the live corpus test. The CLI reads
> `.ly`. The "malformed MusicXML exporter" turned out to be stale crisp
> conversions in CometBeat's backup; the writer now tags its output.
> **Open:** regenerate the Mac PNG goldens (#5, and golden 94 for the slanted
> cross-staff beam).

## Status (2026-10-05)

> **Published (then):** crisp_notation_core 0.5.0 · crisp_notation 0.5.0 ·
> crisp_notation_cli 0.5.0, all through the tag-triggered OIDC workflows
> (`crisp_notation_core-v0.5.0`, …). Publish core first; the other two depend
> on it. GitHub Release `v0.5.0` carries the CLI binaries, APK and wasm. Main
> consumer: **CometBeat**, which path-depends on this repo.
>
> **0.5.0 round:** GitHub issues #1 (lone end repeat), #2 (ties/slurs in
> chords and two voices), #4 (split MusicXML `<direction-type>`) and PR #3
> (beams to the outer stem edges) are closed, plus fixes the real-score corpus
> found: text over a rest crashed layout (14% of Mutopia), a key change in
> table-less clefs crashed, several text marks per note were lost, and ottava
> brackets used the whole score's extremes. Tie/slur-heavy layout is about 25×
> faster (indexed skyline + voice spans; benchmark gate 1c).
>
> **New gates:** portable SVG goldens (CI, any host) beside the Mac-only PNGs.
> A downstream CometBeat workflow (~2,700 tests) runs on every push. Live CLI
> regression tests. An opt-in real-corpus sweep (`test/live_corpus_test.dart`,
> 3,311 MusicXML/LilyPond/kern/MuseScore files) runs nightly on the dev box.
> **Open:** regenerate the PNG goldens on the Mac (#5).

## Status (2026-07-16)

> **Published (then):** crisp_notation 0.4.3 · crisp_notation_core 0.4.4 ·
> crisp_notation_cli 0.4.3. The library lives in one clone; the versions of the
> three packages diverge, so release tags are package-scoped
> (`crisp_notation_core-v0.4.4`).
>
> **Note names + system-start measure numbers landed on `main`:**
> `NoteNameStyle` (letter / German / solfège) with `showNoteNames` /
> `noteNameStyle` on `MultiSystemView`, `InteractiveGrandStaffView` and
> `InteractiveMultiPartView` (core 0.4.4 owns the enum and the layout pass), and
> `showMeasureNumbers` numbering the first measure of each system on those same
> three views. Both opt-in.
>
> **N-line staves landed on `main` (crisp_notation_core 0.4.2):**
> `LayoutEngine.layout(..., staffLineCount:)` renders staves with any number of
> lines (1 for a neutral percussion/rhythm line, 3/6/…) instead of assuming 5;
> every vertical reference derives from the count and the 5-line default is
> byte-for-byte unchanged (`test/n_line_staff_test.dart`).
>
> **Doable-tails lane landed on `main`:** 2.7 measure-repeat signs, 7.5 braille
> mid-score key/time changes, 2.5 explicit system/page breaks. 2.6 part
> extraction is already available (`MultiPartScore.parts[i]` + `atConcertPitch`);
> *linked parts* landed later (`MultiPartScore.withLinkedPart`, 2026-10-06).
>
> **Notation-breadth lane landed on `main`:** 5.7 polymeter (per-staff meters,
> golden 127) and ABC `s:` symbol lines (chord symbols / dynamics / decorations).
> The **1.4 beam-subdivision** item was reviewed and needs no work — its
> remainder (finer 32nd beamlet breaks at the half-beat) is intentionally
> deferred, as it contradicts the tested "continuous within a beat" rule and is a
> maintainer call; confirmed a no-op for the only consumer (KlangUniversum
> bottoms out at the 16th). Golden **128** (`128_learning_rhythms`) locks in that consumer's
> real rhythmic vocabulary (16ths / dotted / 6/8) as a canary.
> this line.
>
> **Test-coverage hardening landed:** filled unit-test gaps in the pure OMR /
> braille modules — semantic parser (5 rarer clefs, bad-duration error,
> circle-of-fifths keys), `omrDialectOf` dialect edges + `OmrImage` size assert,
> and braille edge cases (double accidentals, octave clamping, 16th/32nd value
> aliases). Test-only.
>
> **Test-coverage hardening round 2 landed:** figured-bass seventh-chord
> inversions (6/5, 4/3, 2) + flat/natural figure accidentals, and the missing
> voice-leading **hidden-octaves** rule. Test-only. (roman-numeral / key-finding
> checked — already well covered.)
>
> **Workshop C11 + C12 (mus G6 multi-instrument) landed on `main`, exported.**
> **C11** `multiPartToMusicXml(MultiPartScore, {partNames})` — public N-part
> MusicXML writer (brackets → `<part-group>` group-symbol; barline groups →
> group-barline; per-part `<transpose>`), round-trips through
> `multiPartScoreFromMusicXml`. **C12** `InteractiveMultiPartView` — part-aware
> interaction over `MultiPartView` (added `RenderMultiPartView.targetAt` +
> ghost / highlightedIds / elementColors / suppressElementIds); staff-tap / hover
> / drag report `(partIndex, StaffTarget)`. **C12b/C12c landed** (`afc283a`):
> `EditorCaret` + `ElementRegionController` on `InteractiveMultiPartView`.
> `dragPreviewOpacity` ✓ (2026-10-06, real-glyph translation as C10b).
>
> 🚧 **Oracle interchange parity sweeps and lacuna triage** — driven by
> `packages/crisp_notation_core/tool/oracle_diff.dart` and
> `packages/crisp_notation_core/tool/roundtrip_sweep.dart`, logged in
> `docs/HARDENING.md`, with targeted codec/model fixes as each bug is isolated.
> The sweep corpus is a local artifact and is not part of this repo.
>
> **Complete:** Phase **1** (engraving; 1.1/1.2 done, 1.3/1.4 have only optional
> tails), Phase **3** (interactivity — cursor visualizers, editor moat, drills,
> accessibility, live transpose), Phase **4** (theory/analysis; only 4.8's
> analysis text-I/O format deferred — no standard to target), Phase **6** (guitar
> tab, all tiers + notation-paired staff), the full Workshop editor contract set
> **C1–C10**, and cross-staff onset gridding **§2.9**.
>
> **C6 multi-part document — reconciled & landed.** The fork is resolved: the
> `MultiPartScore` + `BarlineGroup` model and
> paginated `MultiPartView` are now on `main`, layered *over* the layout
> primitive `layoutStaffSystemSystems` (B's duplicate line-break engine was not
> ported). `StaffSystem` gained per-group barline spans — which also **delivers
> the Phase-5 custom-span barlines (5.6)**. Goldens 124/125.
>
> **Open:** Phase **2** tails — 2.1 ✓ (N-line staves, core 0.4.2), 2.4 ✓
> (`Measure.actualDuration`), 2.5 ✓ (explicit system/page breaks), 2.6 ✓ (part
> extraction via `MultiPartScore.parts[i]`), 2.7 ✓ (every-N + per-system
> numbering, measure-repeat signs); still open: 2.2 cross-staff-beam tail
> (slanted / multi-bar, cross-staff chords), 2.3 ossia/divisi ✓, 2.5's spatium/mm
> unit + spacers + title frames. 2.6 *linked parts* ✓ (`withLinkedPart`).
> Phase **5**: 5.6 ✓ cross-staff span barlines (via C6's per-group barlines);
> **5.7 ✓ polymeter** (golden 127) — only the non-aligned-barline engine remains.
> Phase **7** tails — 7.3 ✓ (`!invertedturn!`, ABC `s:` symbol lines), 7.5 ✓
> (braille signatures + chords + mid-score key/time changes); still open: braille
> in-accord/dynamics/clefs, `.ptb` import (blocked on a test corpus).





### Workshop editor contracts (C1–C10)

External consumer ([KlangUniversum](https://github.com/CrispStrobe/klang-universum)
"Composition Workshop") needs these interactive-
editor APIs on `main`. All **additive / backward-compatible**
(new optional params / new widgets; no signature breaks). Convention:
`StaffTarget`, element `id` strings, `CrispNotationTheme`, `staffSpace`, staff-space
y-down coords. Priority: **C1+C2 → C3 → C5 → C4**.

- [x] **C1 — Staff-tap on the multi-line view.** `MultiSystemView.onStaffTap`
  (`StaffTarget` with `systemIndex`/`staffIndex`, backward-compatible defaults);
  `resolveStaffTarget` picks the nearest system band, quantizes to the nearest
  line/space and resolves the global measure. `multi_system_view_test.dart`.
- [x] **C2 — Hover preview + persistent caret.** `MultiSystemView.onHover`
  (`MouseTrackerAnnotation`; null on exit), a painted `EditorCaret` (before an
  element or at a measure/position), and a `ghostTarget`/`ghostDuration`
  translucent preview notehead with ledger lines. Repaint-only.
  `multi_system_view_test.dart`.
- [x] **C3 — Drag an existing element.** `onElementDragStart/Update/End`
  (elementId + live `StaffTarget`) on `InteractiveStaff` and `MultiSystemView`
  (the latter via a new `PanGestureRecognizer`); a drag on empty staff still
  drives the placement ghost / `onStaffTap`. `interactive_staff_test.dart`,
  `multi_system_view_test.dart`.
- [x] **C4 — Range hit-testing / region geometry.** `elementRegions`
  (`(id, Rect bounds, measureIndex)` in local pixels) + `elementIdsIn(Rect)` on
  `RenderStaffView`, `RenderMultiSystemView` and `RenderInteractiveGrandStaffView`
  — for marquee / shift-click ranges. `multi_system_view_test.dart`,
  `interactive_grand_staff_view_test.dart`.
- [x] **C5 — Interactive multi-line grand staff** *(the big one)*. New
  `InteractiveGrandStaffView` wraps a two-clef `GrandStaff` into systems
  (`layoutGrandStaffSystems`, packing by the wider staff so barlines align, time
  signature on the first system only) with `onElementTap` + `onStaffTap`
  (`StaffTarget` carries `systemIndex`/`staffIndex`). Golden 95;
  `grand_staff_systems_test.dart`, `interactive_grand_staff_view_test.dart`.
  ✓ *Follow-ups done:* hover/caret/ghost/drag (C2/C3 hooks) and **per-system
  justification** (`justify` flag; shared two-staff note-spacing stretch,
  binary-searched — barlines stay aligned) now on `InteractiveGrandStaffView`.
  *Left (deeper):* full cross-staff onset-column gridding.
- [x] **C6 — multi-part document model.** First-class multi-part document
  (shared barlines across parts) + multi-part page layout. **The fork is
  reconciled**: the public A primitive
  `layoutStaffSystemSystems(StaffSystem document, …, maxWidth:)` →
  `StaffSystemSystems` stays the layout engine (packs measures by the widest
  part, aligns barlines, first-system-only time sig, shared-stretch justify —
  the multi-part counterpart of `layoutGrandStaffSystems`), and the private B
  design's **document + widget** now sit *on top* of it:
  - `MultiPartScore` + `BarlineGroup` (`multi_part.dart`) — the document type,
    with `fromStaffSystem` (importer bridge), `atConcertPitch`, `toStaffSystem`,
    and `layoutMultiPartPages` pagination that reuses A + the existing page
    packer (no duplicate `layoutMultiPartSystem` / `system_break.dart` engine —
    B's parallel wrapper was *not* ported).
  - **Per-group barlines** landed on the primitive: `StaffSystem.barlineGroups`
    (with `connectBarlines` kept as the fully-connected/disconnected shim),
    `StaffSystemLayout.barlineSpans`/`barlineXs`, and hide-empty now clips both
    brackets and groups. This delivers the Phase-5 "custom-span barlines across
    staves" item as a side effect.
  - **Richer hide-empty** in `layoutStaffSystemSystems`: the first system shows
    every part, and an all-silent system keeps them all.
  - `MultiPartView` (`multi_part_view.dart`) — the paginated page widget drawing
    each system's staves + per-group barline connectors + brackets, with
    `hideEmptyStaves`. Goldens **124** (bracket + two barline groups) and **125**
    (silent middle staff dropped mid-piece).
  - Tests: `multi_part_test.dart` (core) + `multi_part_view_test.dart` (widget).
  **Follow-up increments (3) interchange + (4) editor — both done:**
  - (3) **interchange** — `multiPartScoreFromMusicXml` / `…FromAbc` /
    `…FromKern` bridge the importers straight into a paginating `MultiPartScore`,
    and MusicXML `<part-group>` `<group-barline>yes</group-barline>` (or
    `Mensurstrich`) imports as a `BarlineGroup` — sectioned custom-span barlines
    survive the round-trip. Covered in `musicxml_test.dart`.
  - (4) **editor integration** — `MultiPartView` now hit-tests across parts:
    `onElementTap`, `elementIdAt`, `elementRegions` (global measure index),
    `elementIdsIn` (marquee), `rectOfElement`, all scoped to the current page.
    Covered in `multi_part_view_test.dart`.
  C6 is now **complete** end-to-end (model → layout → pagination → view →
  interchange → editor).
- [x] **Complete the multi-part importers** *(from the real-input hardening pass,
  `docs/HARDENING.md`)* — done.
  - **MEI** — **done.** `staffSystemFromMei` reads every `<staffDef>` into an
    aligned staff (staffGrp `@symbol` → brackets) and `multiPartScoreFromMei`
    bridges to a paginating document. `mei_test.dart`.
  - **CLI `render`** — **done.** A multi-part input (MusicXML/MXL/MEI/kern/ABC)
    with >1 part now renders every part, **line-broken into stacked systems** via
    `layoutStaffSystemSystems` → `staffSystemSystemsToSvg` (N staves + per-group
    systemic barlines), instead of collapsing to the first `Score`. `--single`
    forces the one-part path; `--width` / `--hide-empty` tune the wrap. Verified:
    Mozart quartet → 4 staves, ActorPrelude → 23 / 5379 glyphs, Bach chorale kern
    → 4 (SATB), Clementi → 2. `staff_system_systems_test.dart`. Multi-part **PNG**
    matches: `render_png.dart` line-breaks via `layoutStaffSystemSystems` →
    `renderStaffSystemSystemsToPng` (all parts stacked, per-group barlines,
    honouring `--width` / `--hide-empty`). `png_export_test.dart` /
    `cli_test.dart`.
  - **Percussion** — **done.** `<clef><sign>percussion</sign>` →
    `Clef.percussion`, `<unpitched>` notes import on their display line, the
    layout renders the neutral percussion clef with no key signature, and
    MuseScore `PERC`/`PERC2` clefs map both ways (`musicxml_test.dart`
    percussion group). The MuseScore **`<Drumset>`** is now read: each `<Part>`'s
    `<Instrument>` `<Drum pitch>` entries map a hit to its staff line
    (`position = 8 − line`) and notehead group (`cross`→x, `diamond`,
    `triangle`, `slash`, `circled`→circle-x), so drum staves lay out on their
    proper lines with the right heads (`musescore_test.dart`).
  - Verified working after G6/G7: the 23-staff orchestral **ActorPrelude** and
    the Mozart string quartet (4 staves) import fully via
    `staffSystemFromMusicXml`.
  - [x] **Multi-voice export to kern / ABC (hardening G12) — done.** The kern
    writer now splits the spine (`*^` … `*v *v`) and time-merges the voices; the
    reader tracks the split into voice2. The ABC writer emits inner voices as `&`
    overlays; the reader parses `&` into voice2/3/4. Round-trip **kern 89% →
    100%, ABC 90% → 97%** (ABC's residual is G11 broken-rhythm durations, not
    voices). `abc_test.dart` / `kern_test.dart`. Remaining edges: voices 3-4 in
    kern, multi-staff intra-voice (rare); the model's 4-voice/staff cap is a
    separate low-value extension.
  - **MEI reader hardening (G14/G15/G16) — done.** The music21 oracle found and
    we fixed: beamed notes were dropped (`<beam>` now unwrapped recursively),
    only the first `<section>` was read (now all sections/endings), and grace
    notes were read as full notes (now folded into the principal note). MEI
    oracle 0/14 → 16/20 exact; Brandenburg 758→9140 notes. `mei_test.dart`.
  - **G13 was a mis-diagnosis (no action).** ActorPrelude's oracle divergence is
    *not* tremolo expansion (crisp_notation keeps the 14 tremolos as marks); it's the
    deliberate G6 snapping of irregular un-typed `<duration>`s to the nearest
    notatable value. By design — see `docs/HARDENING.md` §G13.
- [x] **C7 — region controller.** The private render objects' `elementRegions`
  / `elementIdsIn(Rect)` (from C4) are now reachable from app code via a public
  `ElementRegionController` (alias `MultiSystemViewController`), attached with
  `MultiSystemView(controller:)` / `InteractiveGrandStaffView(controller:)` —
  unblocks marquee-select and drag-to-reorder. Re-binds on swap; detaches on
  unmount. `element_region_controller_test.dart`.
- [x] **C8 — one-call export.** `exportScoreToPng` / `exportScoreToSvg` (+
  `exportGrandStaff*` overloads) take a `Score`/`GrandStaff` (+ theme +
  staffSpace) → PNG bytes / SVG string with the engraving font embedded, owning
  the layout pass + SMuFL metadata + font data-URI (no re-deriving
  `LayoutSettings`, no viewport capture). `MusicFont.fontAsset` added for the
  SVG embed. `score_export_test.dart`.
- [x] **C9 — pickup bar-numbering hint.** `Score.barNumberAt(index)` returns the
  bar number with any pickup uncounted (1-based over non-pickup measures; null
  for a pickup). The measure-number overlay and the MEI writer now both route
  through it (one source of truth). `pickup_test.dart`.
- [x] **C10 — live-drag preview.** For app-owned drag-to-move without ghost
  artifacts: **C10a** `suppressElementIds` on the views cleanly hides the
  element(s) being dragged from the layout (no stale ink under the drag);
  **C10b** a view-owned live drag preview via `dragPreviewOpacity` renders the
  moving element at reduced opacity where the pointer is. (Landed from the
  `c10-live-drag` worktree.)

### 2.9 Cross-staff onset-column gridding (professional multi-staff spacing)

Notes that sound at the same time on different staves must line up vertically —
the rule every serious engraver enforces. Today crisp_notation spaces each staff
independently (only barlines align via shared `measureWidths`), so
rhythmically-independent hands drift out of vertical alignment.

**Model — a shared column table.** For a set of staves sharing measures, gather
every distinct onset (per measure) across all staves; each becomes a *column*
with one shared x. Column gaps are spaced by the optical rule
(`_idealAdvance(Δonset)` — the same time-based spacing the multi-voice path uses)
floored by the widest ink at that column across staves + `minNoteGap`. Each
staff then places its notes at their onset's column x (not by self-advancing).
Barlines align for free (identical columns → identical measure widths); it
composes with justification (scale the columns / reuse `spacingStretch`).

**Increments (each: additive, opt-in via a new `forcedColumns` engine arg, its
own goldens):**
1. [x] **Grid model + grand staff (single voice).** `alignedColumns(staves)` in
   core + `LayoutEngine.layout(..., forcedColumns:)` for the single-voice path;
   wired into `layoutGrandStaff`/`Systems`/`GrandStaffView`/
   `InteractiveGrandStaffView` (`gridAlign` flag, default true; 2+-voice staff
   falls back to barline-only). Goldens 35 & 95 re-rendered aligned; golden 96
   showcases it. `grand_staff_test.dart` asserts onset alignment.
2. [x] **N-staff systems** — `layoutStaffSystem`/`StaffSystemView` grid-align all
   staves via the same `alignedColumns` (`gridAlign` flag). Goldens 75/76
   re-rendered aligned; `staff_system_test.dart` asserts N-staff onset alignment.
3. [x] **Multi-voice** staves participate in the grid. `alignedColumns` gathers
   all voices' onsets; `_layoutMultiVoiceMeasure` honours `forcedColumns`; the
   grand-staff/N-staff layouts drop the single-voice guard. `grand_staff_test.dart`
   asserts a two-voice hand aligns across staves. Additive (no golden changed).
4. [x] **Justification on columns** — achieved: `alignedColumns` takes
   `spacingStretch`, so the wrapped grand staff's justification search scales the
   shared columns and grid + justify compose (non-final system fills width *and*
   onsets stay aligned — `grand_staff_systems_test.dart`). *(A one-shot
   column-scaling optimization to avoid re-searching layouts is a possible future
   refinement.)*
- [x] **Accidental-aware columns** — the shared column is the notehead x;
  `alignedColumns` splits ink into left (accidental) / right (stem/dots) and the
  single-voice engine path anchors heads with `noteXOverride`, so heads align
  even when only some staves have an accidental at that beat. Goldens 75/76/95/96
  re-rendered; `grand_staff_test.dart` asserts it. **§2.9 complete.** (Multi-voice
  staves stay notehead-aligned for diatonic music and degrade gracefully with
  accidentals — a further refinement if ever needed.)
- **Shipped: v0.1 → v0.9.0** — the full common-notation set plus the
  piano/technical layer. All green.
- **In progress (partial):**
  - **Phase 1.4 (advanced beaming):** feathered beams (`FeatheredBeam`,
    golden 50), forced beam slant (`BeamSlant`, golden 51) and **beams over
    rests** (golden 64) done. Left: beam subdivision, cross-measure.
  - **Phase 6 (guitar tablature)** — *pulled forward on request.* Done:
    `Tuning` + `fretFor`; `TabLayoutEngine` + `TabStaffView` (N-line staff,
    TAB clef, fret numbers, broken lines, barlines); rhythm (stems/flags/
    per-beat beams); techniques so far — slides (reuse `glissandos`),
    hammer-on/pull-off (reuse `slurs`), string bends (`Bend`), vibrato
    (`Vibrato`), palm mute / let ring (`PalmMute`/`LetRing`), dead / ghost
    notes, natural + **artificial + pinch** harmonics (`TabNoteMark` /
    `TabNoteStyle`), tapping (`Tap`), tremolo bar (`TremoloBar`), chord
    diagrams (`ChordDiagram`/`PlacedChordDiagram`). Goldens 52–63. Contract
    "tablature out" clause lifted.
  - **Phase 7.3/7.4 (interchange):** MusicXML (+ compressed `.mxl`), MEI,
    Humdrum `**kern`, MIDI, MuseScore (`.mscx`/`.mscz`), GPIF and the full
    .gp3–.gp binary line (.gp3/.gp4/.gp5) + .gpx (v6) + .gp (v7/8) all import
    (MusicXML/.mxl/MEI/kern/MuseScore/GPIF/LilyPond import and export), with the common
    techniques; nested repeats now expand
    in `playbackTimeline`. The container codecs (ZIP + BCFS) and DEFLATE are
    pure Dart, so the whole surface is web-safe / WASM-compilable.
- **Test counts:** 1445 core + 301 widget/golden + ~75 CLI; 135 golden PNGs.
  Core and widget/golden green. CI runs format+analyze, the core suite and the
  widget/golden suite (goldens on macOS — the baselines are host-rasterised).
  (Since 0.5.0 the CLI suite also gates CI: ~85 live tests, about a minute.)

### ▶ What's left

Roughly by leverage:

1. **2.2 cross-staff tail** — cross-staff chords (one stem, heads on both
   staves) and the MusicXML `<staff>` round-trip. (Slanted / multi-level /
   cross-barline beams ✓ 0.6.0.)
2. **2.3 tail** — cue-size ossia staves, empty-bar removal. (Ossia/divisi ✓.)
3. **2.5's remainder** — spacers, title/text frames. (Physical mm unit ✓.)
4. **Linked parts tail** — a written-vs-concert view toggle in the renderer.
   (Bidirectional sync ✓ `withLinkedPart`.)
5. **1.3's optional `.otf` vendoring** (the engine work is done; this is a ~1MB
   second font asset — get owner OK).
6. **Braille tail** — in-accord, dynamics, clefs.
7. **LilyPond reader tail** — the remaining oracle disagreements
   (`ly-oracle/` beside the corpus); most are oracle artefacts (MIDI-only
   scores that transpose, ChordNames tracks), the rest are listed by the
   oracle run.

8. **The gaps a side-by-side with LilyPond and Verovio shows** — ordered in
   [docs/COMPARISON.md](docs/COMPARISON.md): horizontal spacing density,
   optimised line/page breaking, slur candidate scoring and beam quanting,
   cross-staff chords on one stem, source text styles (italic/bold), the
   title block (subtitle, lyricist, copyright), shared rests and lyric verse
   numbers, vector PDF, house styles, early notations, and an automated
   comparison against a reference engraver (onsets and per-bar symbol
   counts) in the live corpus.

Blocked: `.ptb` (PowerTab) import, on a freely-licensed test corpus.

### ▶ Known bugs

Confirmed defects with a located cause, kept here so they are not re-discovered.
Each says how it was verified; anything unverified belongs in the prose above,
not in this list.

None open. (Fixed 2026-10-16: secondary beams in an anacrusis were grouped
from the wrong beat — a pickup is now beamed from where it falls in the
meter, with its stated length or else what it holds.)

Owner conventions: **one planning doc (`PLAN.md`); no competitor comparisons
or marketing name-drops in committed docs** — format and tool names (MusicXML,
MEI, MuseScore, LilyPond, abcjs, alphaTab, music21) are technical identifiers
and are fine. The one exception, at the owner's request (2026-10-16), is
[docs/COMPARISON.md](docs/COMPARISON.md): a dated, factual capability
comparison with established notation tools and the gaps it shows. Each feature
ships the full pipeline (see *How each feature ships* at the end).

---

## Shipped — v0.1 → v0.7

### v0.1–v0.2 — foundations
Theory core (pitch, duration, key/time signatures, interval, scale, triad,
harmonic function); deterministic layout engine; `StaffView`;
`InteractiveStaff` (hit-testing, selection, drag-to-staff, ghost notes);
clefs treble, bass, alto, tenor.

### v0.3 — notation depth
Ties; slurs; tuplets; articulations (staccato, tenuto, accent, marcato,
fermata); dynamics (pp–ff) + hairpins; grace notes; 32nd/64th + breve
durations; mid-score clef/key/time changes; repeat barlines; voltas.

### v0.4 — structure
Two voices per staff; grand staff (2); line breaking + justification; lyrics
(one verse); chord symbols / text annotations (also rehearsal + tempo text).

### v0.5 — interchange & time
MusicXML import + export (round-trip tested); playback-cursor API
(`playbackTimeline` — no audio); `Score.transposedBy(interval)`.

### v0.6 — engraving polish
Accidental stacking for dense chords; ornaments (trill, short trill, mordent,
turn); multi-measure rests; octave clefs (8va/8vb) + ottava brackets.

### v0.7 — long-tail parity
- **0.7.1 Navigation marks** — segno, coda, To Coda, D.C., D.S., D.C./D.S. al
  Fine, D.C./D.S. al Coda, Fine (shared-baseline above the staff; MusicXML
  round-trip). *Playback jump execution now implemented in `playbackTimeline`
  (see Phase 7.4).*
- **0.7.2 Piano / technical layer** — fingerings, arpeggio, glissando,
  tremolo, sustain pedal.

### v0.8 — optical music recognition (OMR)
- **Staff image → score.** The [CrispEmbed](https://github.com/CrispStrobe/CrispEmbed)
  Sheet Music Transformer recognizes a staff-notation image into `bekern`
  tokens; `bekernToKern` reconstructs Humdrum, and a multi-spine kern reader
  (`grandStaffFromKern`/`staffSystemFromKern`, `**ekern`-aware) maps it to a
  `GrandStaff`/`Score`/`StaffSystem` — all pure Dart, in `crisp_notation_core`
  (`src/omr/`). Tuplet reciprocals read as real `TupletSpan`s (see the Humdrum
  tuplet round-trip below), so recognized triplets keep their sounding rhythm.
  The recognition engine is reached over `dart:ffi`
  (`CrispEmbedOmrEngine`) behind the `OmrEngine` abstraction, exposed as the
  `crisp_notation omr` CLI command (image → MusicXML/`.mxl`/`.krn`). Verified
  end-to-end: FFI bekern is byte-identical to the reference engine on the
  GrandStaff samples, and each round-trips through MusicXML.
- **Second engine — Polyphonic-TrOMR.** CrispEmbed's TrOMR engine emits PrIMuS-
  style *semantic* notation (`clef-G2 note-C4_quarter …`, chords via `|`) for a
  single polyphonic staff; `scoreFromSemantic` (`src/omr/semantic.dart`, pure
  Dart) parses it to a `Score`. The `crisp_notation omr` command **auto-detects the
  dialect** (`omrDialectOf`) and routes SMT→`GrandStaff`, TrOMR→`Score` through
  the same FFI engine and output formats. Verified end-to-end on the TrOMR
  sample (image → `Score` → MusicXML).
- **Scan → rendered notation.** `grandStaffToSvg` (`svg/svg_export.dart`) renders
  a two-staff `GrandStaffLayout` — the per-staff emitter is shared with
  `scoreToSvg`, so `scoreToSvg` is byte-for-byte unchanged. `crisp_notation omr` now
  writes `.svg` directly (a grand staff for SMT, a single staff for TrOMR;
  falling back to the upper staff if a recognized grand staff's staves disagree
  on measure count). Verified live: both engines render a scan to SVG.
  `.png` output works too — the CLI delegates to the Flutter raster harness, and
  `renderGrandStaffLayoutToPng` (`rendering/png_export.dart`, the raster twin of
  `grandStaffToSvg`) rasterizes both staves. Verified live: a scan → a two-staff
  PNG.
- **Third engine — Flova/omr_transformer (handwritten OMR).** CrispEmbed's
  Apache-2.0 handwritten-music model (the only permissive one; Donut encoder +
  mBART decoder) turns a handwritten/whiteboard staff image into a monophonic
  LilyPond "simple notes" string (`c'2 a''8 r4 …`). Same `crispembed_ocr_model_*`
  FFI dispatcher, so `CrispEmbedOmrEngine` drives it unchanged; `scoreFromLilyNotes`
  (`src/omr/lilynotes.dart`, pure Dart) parses it to an unmetered single-staff
  `Score`, and `omrDialectOf` gained a third branch. Verified live end-to-end: a
  whiteboard photo → `Score` → MusicXML/kern/PNG (all three CrispEmbed OMR
  engines — SMT, TrOMR, Flova — now route through `crisp_notation omr`, auto-detected).
- **Model auto-download.** `crisp_notation omr --model <name>` (`smt-grandstaff` /
  `tromr` / `flova`) fetches the GGUF from Hugging Face to
  `$XDG_CACHE_HOME/crisp_notation/omr` and reuses it — no manual model wrangling
  (`resolveOmrModel` in `crispembed_omr.dart`). A path still works as before.
  Verified live: `--model smt-grandstaff` downloaded and recognized end to end.
- **Full-page / multi-system.** `crisp_notation omr --page` splits a full-page scan
  into staff systems by horizontal-projection band detection
  (`segmentStaffSystems`, pure Dart) and recognizes each, concatenating them
  into one score (per-system measures appended; grand staffs keep equal
  upper/lower counts). Verified live: a stacked two-system page → 2 systems →
  one 10+10-measure grand staff. *Heuristic (clean bands); element ids may
  repeat across systems.*
- **Reusable OMR library.** The whole pipeline (engine + image decode /
  segmentation / model download + the pure-Dart parsers) is exposed as
  `package:crisp_notation_cli/omr.dart`, so any Dart program — the CLI **and Flutter
  desktop** (macOS/Windows/Linux, where `dart:ffi` works) — can drive OMR, then
  render/export with `crisp_notation_core`.
- **Remaining OMR gaps:** **no web/WASM path** — Dart/Flutter web has no
  `dart:ffi`, and CrispEmbed's WASM build does not expose the OMR engines (an
  upstream change would be required); a Flutter *widget* is not provided (the
  library + existing views suffice). Still needs `libcrispembed` at runtime (via
  `--lib`, no bundled binary; the dylib is rebuilt by hand when a new engine
  lands). No confidence signals, batch mode or PDF input; page segmentation is
  projection-only (no staff-line detection / deskew).

---

## Distance to industry-standard level

*For the current, measured picture — capabilities beside LilyPond, MuseScore
Studio, Frescobaldi, Denemo and ABC/abcm2ps, and the ordered gaps of
crisp_notation and CometBeat — see [docs/COMPARISON.md](docs/COMPARISON.md)
(2026-10-16). The assessment below is the earlier roadmap framing.*

crisp_notation's category is a **rendering + model library**, not a WYSIWYG editor,
so parity is measured against serious interactive renderers and against
professional *engraving* quality — not against note-entry apps. Note-entry /
editing and audio synthesis are deliberately **out of category** (the latter a
permanent contract boundary; apps bring their own synth and get a timing map).

Already at or near that bar: core common-notation engraving (noteheads, stems,
flags, accidentals, ties, tuplets, grace notes, articulations, ornaments,
dynamics + hairpins, tremolo, and beaming incl. feathered / forced-slant /
over-rests), repeat & navigation semantics (repeats, voltas, D.C./D.S./coda,
nested repeats), a broad interchange surface (MusicXML, MIDI, the full
`.gp3`–`.gp` line, plus MuseScore `.mscx`/`.mscz`), and the category-unusual
extras — a renderer-free deterministic layout engine, hit-testing, a
highlight/timing pipeline, SVG/PNG export, a CLI, and a **WasmGC-compilable**
core (`dart compile wasm`; see `packages/crisp_notation_core/example/wasm/`).

The remaining distance falls in three buckets:

- **Table-stakes gaps** (credibility for real, published scores) — in priority
  order: **(1.2) full-system skyline collision avoidance**, including
  collision-aware slur/tie shaping — the single biggest visual lever and the
  most invasive; **(2.5) a page-layout engine** (pages, margins, vertical
  justification, frames, breaks — today only *system* line-breaking exists);
  **(2.1) N-staff / ensemble systems** with brackets/braces (today capped at a
  grand staff); **(2.6) transposing instruments + concert-pitch + parts
  extraction**; **(2.4) pickup/anacrusis + irregular measures**; and the
  Phase-5 breadth staples (voices 3–4, lyric verses/melisma/hyphenation,
  figured bass, extra clefs, more noteheads, microtonal, additive meters).
  Deeper MusicXML fidelity for arbitrary published files also lives here.
- **Differentiators** (where crisp_notation aims to *exceed*, not match — peers do
  none of these): the **Phase 3** interactivity moat (cursor-synced piano /
  fretboard visualizers, overlays, looping, played-vs-expected, accessibility)
  and the **Phase 4** theory/analysis moat (Roman numerals, voice-leading,
  key finding, chord ID, set theory). High value, but they read as polish
  until the engraving/structure foundation itself looks professional.
- **Out of category / boundary** — WYSIWYG editing (this is a library) and
  audio synthesis (permanent boundary).

Net: content *breadth* and *interchange* are already strong for the category;
the gap to "professional" concentrates in **engraving collision quality (1.2)**
and **score structure / page layout (Phase 2)**, with Phase 5 breadth close
behind. The phase ordering below reflects exactly this.

## Planned — beyond parity

Prioritized top-to-bottom; we implement them **one phase at a time**, and each
phase is several full-pipeline slices. (Ordering reflects value-to-identity ÷
effort plus technical dependencies. Tablature — previously slated as the
immediate next milestone — is sequenced at Phase 6 because it depends on the
N-line-staff generalization delivered in Phase 2 and because the Phase 1–2
foundations lift its quality too. It can be pulled forward on request.)

### Phase 1 — Engraving quality  *(the biggest visual lever)*
Raises the quality of everything already rendered. Slice order:
**1.4 → 1.2 → 1.3.**
- [x] **1.1 Optical horizontal spacing** — **already present**: `_advance`
      spaces by duration on a log2 scale (`spacingBase + spacingPerLog2 ·
      (4 + log2(duration))`), with a `minNoteGap` ink floor and a
      justification `spacingStretch`. Possible later refinement: optical
      corrections (e.g. accidental-to-note, tighter grace spacing) — but the
      core springs-and-rods model exists.
- [x] **1.2 Skyline collision avoidance** — the real engraving-quality gap.
      Give every glyph a skyline outline; place accidentals, articulations,
      dynamics, lyrics, slurs and above/below-staff marks to avoid overlap
      across the whole system. Today, above/below marks clear the global ink
      minima but do not skyline against each other per-column. The most
      invasive item in this phase (touches many placement passes).
      **Done:** horizontal **text** de-overlap (golden 67); and a per-column
      **skyline** — every glyph's ink feeds `_inkRects`, queried by
      `_skylineTop`/`_skylineBottom`, so above/below marks clear only the ink in
      their own horizontal span (not the whole system's extremes). Applied to
      text annotations (golden 86), figured bass, lyrics, navigation marks and
      chord diagrams; **slurs** now arch above the full local skyline (interior
      articulations/accidentals/other marks), not just the spanned noteheads.
      The pass order (notes → ties → slurs → … → annotations/lyrics) means each
      later mark clears the earlier ink. Dense accidental + articulation runs
      render without collision (accidentals reserve horizontal space before the
      note; chord accidentals stack in zig-zag columns — golden 87).
      **Cross-voice accidentals** in a shared two-voice column are laid out
      jointly — both voices' accidentals share one zig-zag block and the
      noteheads align, so they never overlap (golden 88). The accidental-to-note
      gap is a single tuned constant (no visible defect; optical per-context
      micro-spacing deferred as true polish). Educational overlays keep one line
      (they span the full width, so per-column == global there). This closes
      1.2's engraving-quality scope.
- [~] **1.3 Pluggable SMuFL fonts** — **Done:** the engine is already
      font-agnostic (metrics — line/stem thicknesses — flow from whatever
      `SmuflMetadata` it is handed; a heavier-stemmed font renders heavier
      stems, proven by `font_metrics_test`). A `MusicFont` descriptor (family +
      package + metadata asset) plus a `MusicFonts` per-font metadata loader
      make the font swappable via `CrispNotationTheme.musicFont` (default Bravura);
      the painter draws glyphs in the theme's font and **every view** (staff,
      multi-system, system, page, grand-staff, tab, PNG export) loads the
      theme font's metadata and relayouts on a font change. An end-to-end
      widget test proves a swapped font drives the layout metrics (heavier staff
      lines). SMuFL fixes every glyph's codepoint, so a new face is a pure asset
      drop: ready-made `MusicFont.petaluma`/`leland`/`leipzig` descriptors plus a
      three-step drop-in guide (`assets/smufl/FONTS.md`) with each font's
      verified license and source. **Left (optional packaging):** vendor a real
      `.otf` (each ~1 MB). Licensing is settled — every mainstream SMuFL face is
      SIL OFL 1.1 (bundles cleanly in this MIT repo, as Bravura does); the one
      public-domain option is Gonville/Gootville. The engine work is complete.
- [~] **1.4 Advanced beaming** — feathered/fanned beams (accel./rall.), beam
      subdivision at metric points, custom slope / independent beam-end
      heights, beams over rests, cross-measure beaming. (Cross-staff beaming
      lands with Phase 2.) **Done:** feathered beams (`FeatheredBeam`; golden
      50), forced beam slant / force-horizontal (`BeamSlant`; golden 51),
      beams over rests (a rest inside a beat no longer breaks the beam; golden
      64), secondary-beam subdivision at the quarter-note metric point (a
      group longer than a quarter — e.g. a half-note beat in cut time — keeps
      one continuous primary beam but breaks the secondary beams at the beat's
      sub-pulse; staff + tab), and **cross-measure beaming** —
      `CrossMeasureBeam(startId, endId)` beams a run of notes across a barline
      (excluded from per-measure beaming, deferred stems, drawn in a post-pass
      once both measures' x-positions are fixed; single-system only, since a
      beam cannot cross a line break). Finer per-level subdivision (32nds at
      the half-beat) ✓ as an opt-in, `LayoutSettings.subdivideBeamsPerLevel`
      (the default keeps the tested "continuous within a beat" rule).

### Phase 2 — Score structure (multi-staff)
- [~] **2.1 N-staff systems** — **Done:** `StaffSystem` (N `Score` staves +
      `StaffBracket` brace/bracket groups) + `layoutStaffSystem` align barlines
      across the system (column-wise-max widths); `StaffSystemView` stacks them
      with connected barlines and left brackets/braces, cross-staff hit-testing
      (golden 75, a four-staff SATB system). ABC multi-voice (`V:`) imports as a
      system via `staffSystemFromAbc` (golden 76); MusicXML multi-part /
      multi-staff imports via `staffSystemFromMusicXml`, with `<part-group>`
      brackets and per-part braces (golden 77). Nested brackets render with
      per-depth leftward offsets so an outer bracket clears an inner brace
      (golden 78). **Left:** the hard-coded 5-line-staff generalization (tab
      already has its own N-line engine).
- [~] **2.2 Cross-staff notes / stems / beams** — a beam spanning both staves
      of a keyboard system. **Done:** `CrossStaffBeam(noteIds)` on `GrandStaff`;
      the engine defers the joined notes' stems (`deferredStems` →
      `ScoreLayout.crossStaffStubs`) and `layoutGrandStaff` draws the connecting
      beam between the staves using `staffGap` (upper notes stem down, lower up).
      Golden 94; `cross_staff_test.dart`. Slanted, multi-level (16th+) and
      cross-barline cross-staff beams ✓ (`cross_staff_beam_shape_test.dart`).
      Cross-staff chords on one stem ✓ (`CrossStaffChord`, read from
      MusicXML, 2026-10-17), in multi-part systems too, and the MusicXML
      `<staff>` round-trip ✓ (a piano writes as one two-staff part).
- [~] **2.3 Hide-empty / ossia / divisi / cutaway staves** — dynamic staff
      count: drop empty staves per system, add temporary alternative (ossia)
      staves, split a part into subsections, remove empty bars. **Done:**
      **hide empty staves** — `layoutStaffSystem(..., hideEmptyStaves:)` /
      `StaffSystemView.hideEmptyStaves` drop staves that are all rests in the
      system (keeping ≥1), remapping the brackets to the survivors (a bracket
      over only-hidden staves is dropped); the layout carries the reduced system
      in `StaffSystemLayout.source` so the view's brackets/barline-connectors
      follow it (golden 121). **Left:** ossia staves, divisi split, empty-bar
      removal, and per-system hiding once the multi-system wrap chooses staves
      per system.
- [x] **2.4 Pickup / anacrusis + actual-vs-nominal measure duration +
      irregular measures** — foundational; a large fraction of real pieces
      need a partial first bar or a metric length differing from the notated
      one. **Done:** `Measure.pickup` (anacrusis) with auto-detection of a
      short opening bar under a known meter (DSL + ABC), MusicXML
      `implicit="yes"` read/write with anacrusis-aware renumbering, and a
      `showMeasureNumbers` overlay that skips the pickup so the first full bar
      reads `1` (golden 80). Layout already tolerates irregular measures
      (content-proportional, no meter enforcement); and an **explicit
      actual-vs-nominal length** — `Measure.actualDuration` (a `Fraction?`)
      overrides the meter's capacity for a mid-piece irregular bar (an inserted
      5/4 in 4/4, a cadenza) without a full meter change; `capacityGiven(meter)`
      resolves the effective capacity, and pickup auto-detection leaves an
      explicitly-sized bar alone. **2.4 complete.**
- [~] **2.5 Page-layout engine** — **Done:** `layoutPages` paginates the broken
      systems into `PageMetrics` pages (size + margins in staff spaces), packing
      systems by content height and vertically justifying every page but the
      last (page-fill); `ScorePageView` renders a single page at its exact
      aspect ratio with margins and an optional frame (golden 81); and
      **explicit system / page breaks** — `layoutSystems(..., systemBreaks:)`
      forces a line break before given measure indices, and
      `layoutPages(..., systemBreaks:, pageBreaks:)` forces a new page (a page
      break implies a system break). Physical scaling ✓ (2026-10-06):
      `Spatium` (mm per staff space, rastral sizes), `PaperSize`,
      `pageMetricsFor`, SVG `physicalSize:`. **Left:** spacers, and
      title/text frames.
- [~] **2.6 Linked parts + transposing instruments + concert-pitch toggle** —
      **Done:** `Transposition` (interval + direction + octaves, with named
      B♭/A/E♭/F/tenor constants), `Score.transposition`, `Score.atConcertPitch()`
      (moves written pitch **and** key to sounding, clears the tag) and
      `StaffSystem.atConcertPitch()`; MusicXML `<transpose>` read/write
      (diatonic/chromatic/octave-change). Part **extraction** is available now —
      `MultiPartScore.parts[i]` is a standalone `Score`; concert pitch via
      `MultiPartScore.atConcertPitch()`. **Linked parts ✓** (2026-10-06):
      `linkedPart(i, concertPitch:)` / `withLinkedPart(i, edited)` — bars,
      meter, key (per-instrument written key), tempo, repeats, voltas,
      navigation and barlines follow a part edit into every part
      (`test/linked_parts_test.dart`). **Left:** a written-vs-concert view
      toggle in the renderer.
- [~] **2.7 Measure-numbering system** — **Done:** a `showMeasureNumbers`
      overlay numbering every measure (anacrusis-aware; delivered with 2.4); and
      **every-N interval numbering** — `LayoutEngine.layout(...,
      measureNumberInterval:)` / `StaffView.measureNumberInterval` label only bar
      1 and every Nth counted bar (the common "every 5 bars" convention); and
      **measure-repeat (simile) signs** — `Measure.measureRepeat` (1/2/4) draws
      the SMuFL repeat-bar glyph (`repeat1Bar`/`repeat2Bars`/`repeat4Bars`)
      centred in an otherwise-empty bar (golden 126). **Left:** per-system-only
      numbering (needs the wrapping layer), per-measure overrides, section reset,
      and MusicXML round-trip for measure-repeat (`<measure-repeat>`).

### Phase 3 — Interactivity  *(the moat — where crisp_notation wins)*
Rides the existing cursor + selection; no audio needed.
- [x] **3.1 Cursor-synced instrument visualizers** — `PianoKeyboardView` (keys
      light up; per-pitch/hand colors; golden 119) and `FretboardView` (guitar /
      bass, `tuning` low→high; lights every fret position sounding a pitch, open
      strings ringed, inlays; golden 120), driven from the cursor via core's
      `pitchesForElements(score, ids)` → sounding MIDI. App drives, crisp_notation
      renders. `piano_keyboard_view_test.dart`, `fretboard_view_test.dart`,
      `playback_test.dart`.
- [x] **3.2 Note-name & rhythm-count overlays** — the note-name overlay
      (`showNoteNames`; pitch letter + accidental under each note, chords
      stacked; golden 73) and the rhythm-count overlay (`showBeatNumbers`; beat
      number + `+` above each note — `1 + 2 + 3 + 4 +`; golden 74). Both are
      layout options (rendering in both back-ends) exposed on `StaffView`, and
      coexist for a full teaching view.
- [x] **3.3 Drag-to-loop + section looping** — `loopRange` (`(startId, endId)`)
      painted as a translucent selection/loop band across systems on
      `MultiSystemView` (goldens 109) and spanning both staves on
      `InteractiveGrandStaffView` (golden 111). The app owns drag-to-select;
      crisp_notation renders the resolved band.
- [x] **3.4 Error / annotation overlay** — `EditorMark` (color + optional
      message) per note id via `errorOverlay`; the note draws in the mark color
      with a wedge above its staff, so assessment / ear-training apps supply
      their own analysis and ask crisp_notation to show it (both views).
- [x] **3.5 Warped-time cursor + external sync points** — `TempoMap`
      (piecewise-constant `TempoSpan`s; `secondsAt`/`timeAt`/`constant`) extends
      the fixed-clock `secondsFor` to variable tempo; `SyncPoints` maps
      app-supplied `(musical time, seconds)` anchors (linear interp +
      extrapolation) to follow a live / slowed performance; `Tempo.quarterBpm`
      normalizes any beat unit. Pure core. `tempo_map_test.dart`.
- [x] **3.6 Live transposition / concert-pitch UI** — `TranspositionController`
      (`ChangeNotifier`): `transposeBy(interval)` (composes), `octaveUp`/`Down`,
      `showConcertPitch()`, `reset()`; the app renders `controller.score`.
      `transposition_controller_test.dart`.
- [x] **3.7 Played-vs-expected MIDI-input highlighting** — `evaluateDrill(score,
      expectedIds, played)` → `DrillResult` (per-element green/red `EditorMark`s
      for `errorOverlay`, plus `extraPitches`/`missingPitches`/`isPerfect`);
      `ScoreEditorController.showDrill(...)` applies it in one call. Highlight
      half only — MIDI input is the app's. `drill_test.dart`.
- [x] **3.8 Rich imperative control API** — `ScoreEditorController`
      (`ChangeNotifier`) is the imperative surface: `setLoop`/`clearLoop`,
      `mark`/`unmark`/`setMarks`/`clearMarks`, `highlight`/`clearHighlight`
      (bound into the views via `AnimatedBuilder`), `scrollToNote(id)` /
      `offsetToReveal(id)` driving an app-owned `ScrollController` via
      `rectOfElement`, `showDrill(...)` (3.7), **set-visualizer**
      `soundingPitches(score)` (drives the 3.1 keyboard/fretboard from the
      cursor) and **toggle-part** visibility (`togglePart`/`isPartVisible`/… —
      app renders the visible subset). `score_editor_controller_test.dart`.
- [x] **3.9 Accessible & sonified navigable score** — core `semanticLabel` /
      `semanticLabels` (spoken pitch + duration) drive per-note `Semantics` nodes
      on `StaffView`, so a screen reader can focus and hear each element; labels
      refresh on score change. `accessibility_test.dart`,
      `staff_view_semantics_test.dart`. (The app owns any audio "sonification".)

### Phase 4 — Music theory & analysis  *(the moat — extends the theory core)*
No peer renderer does any of this; all build on the existing pitch / interval
/ scale / triad / harmonic-function core.
- [x] **4.1 Roman-numeral analysis (bidirectional)** — `romanNumeralOf(pitches,
      key)` reads a chord as a `RomanNumeral` (scale degree with chromatic
      prefix, quality case + °/ø/+ marks, figured-bass inversion figures 6…4/2,
      major-seventh `M`, and secondary dominants/leading-tone chords like
      `V7/V`, `vii°7/V` with the target rendered in its own case). Minor keys
      accept the raised 6/7 as diatonic (V, vii°). `pitchClassesOf(numeral, key)`
      realizes the numeral back to its pitch classes (the reverse direction).
      `RomanNumeral.symbol` renders it. Highest pedagogy payoff.
- [x] **4.2 Part-writing / voice-leading checker** — `checkVoiceLeading(chords)`
      (each chord a list of pitches top-to-bottom) flags parallel and hidden
      (direct) perfect fifths/octaves, voice crossing (within a chord), voice
      overlap (between chords) and upper-voice spacing (> an octave, bass–tenor
      exempt), returning typed `VoiceLeadingIssue`s (rule + chord + voice pair).
      Pure theory (`theory/voice_leading.dart`).
- [x] **4.3 Key finding** — Krumhansl-Schmuckler: `findKey(pcWeights)` /
      `keyOf(pitches, {durations})` correlate a pitch-class weight profile
      against the 24 rotated major/minor key profiles and return the best `Key`;
      `localKeys(pitches, window)` slides that over the line to track modulation.
      Pure theory (`theory/key_finding.dart`).
- [~] **4.4 Chord identification from a pitch set** — **Done:**
      `identifyChord` / `chordSymbolFor` — root, quality (triads, sevenths,
      sixths, sus) and inversion (as a slash chord) from a pitch set, spelled
      from the input, bass disambiguating (C6 vs Am7); **extended chords**
      (add9 / m(add9) / 6-9 / 9 / maj9 / m9 / 11 / m11 / 13 / maj13 / m13) via
      standard-voicing templates; and **augmented sixths** (Italian / French /
      German) recognized by the *spelled* augmented-sixth interval, so a German
      6th is not misread as its enharmonic dominant 7th (`It+6`/`Fr+6`/`Ger+6`).
      **Also done:** `chordReadings(pcs, {bassPc})` enumerates every tonal
      reading of a pitch-class set (C6 vs Am7; dim7 four ways; aug three).
      `chord_readings_test.dart`.
- [x] **4.5 Post-tonal set theory** — `normalForm`, Forte `primeForm`,
      `intervalClassVector` and `zRelated` for a pitch-class set, plus
      `transposeSet`/`invertSet`/`pitchClassSet` helpers
      (`theory/set_theory.dart`). **Also done:** `forteNumber(pcs)`
      (`3-11`, `4-27`, `7-35`, Z-classes) — trichords–
      pentachords catalogued, 7–10 via complement, verified complete over all
      2¹² subsets; hexachords null for now. `forte_number_test.dart`.
- [x] **4.6 Figured-bass realization** — `figuredChordPitchClasses(bass, figure,
      key)` parses a figure (`6`, `6/4`, `7`, `#`, …; single-digit stacked
      numbers, per-degree accidentals, lone accidental → the third) into the
      chord's pitch classes; `realizeFiguredBass(pairs, key)` completes it to
      four-part SATB, picking each chord's voicing to minimise `Σ|motion| +
      100·(voice-leading errors)` — using the 4.2 `checkVoiceLeading` engine as
      the grader, so common tones hold and parallels are avoided.
      `theory/figured_bass.dart`.
- [x] **4.7 Metrical-accent hierarchy** (`beatStrength`) — a `TimeSignature`
      extension mapping each metric position to an accent strength (downbeat
      1.0, halving down the meter's hierarchy): 4/4 → beat 3 = ½, beats 2/4 = ¼;
      3/4 → both weak beats ½; 6/8 accents the second dotted beat; additive
      meters accent each group start; off-grid (triplet) positions score 0.
      Exact-`Fraction` grid resolved to the 64th. **Wired into beaming:**
      secondary (16th+) beams break at the meter's pulse — the base unit in
      compound/additive meters (6/8 sixteenths break at each eighth), the quarter
      in simple/cut (unchanged, no golden churn). Golden 122.
- [x] **4.8 Extras** — neo-Riemannian `parallel`/`relative`/`leittonwechsel`
      (P/L/R) on major/minor `Triad`s (`neo_riemannian.dart`); twelve-tone row
      forms + the 12×12 matrix (`twelve_tone.dart`); and `matchingScales(pcs)`
      scale derivation, ranked (`scale_matching.dart`). *Left:* the analysis
      text I/O format (deferred — no established interchange format to target).

### Phase 5 — Notation breadth
- [x] **5.1 Noteheads** — the shape set (x, diamond, triangle-up,
      slash, circled-x — `NoteheadShape`, duration-aware variants, MusicXML
      `<notehead>` round-trip, golden 66); per-element **coloring** end to end
      (`StaffView.elementColors` render param + SVG `elementColors`; golden 72);
      **shape-note noteheads** (`LayoutSettings.noteheadScheme`, exposed as
      `StaffView.noteheadScheme`) — `sacredHarp` four-shape (fa = triangle,
      sol = round, la = square, mi = diamond; golden 105) and `aikin` seven-shape
      (do = triangle-up, re = moon, mi = diamond, fa = triangle, sol = round,
      la = square, ti = rounded-triangle; golden 106), each picked per pitch by
      its movable-do scale degree in the current key; and **pitch-name /
      solfège noteheads** (`pitchName` draws the letter C–G, `solfege` the
      movable-do syllable, in place of the head; goldens 109/110); and
      **cue / small notes** (`Score.cueNoteIds` — head, stem, flag and dots
      drawn at 0.72×; golden 112. Beamed cue stems/beams scale in a follow-up).
- [x] **5.2 Extra clefs** — neutral / unpitched **percussion** clef
      (`Clef.percussion` → `unpitchedPercussionClef1`, no key signature; ABC
      `clef=perc`; golden 83), and the **French violin / soprano / mezzo-soprano
      / baritone / sub-bass** C- and F-clef positions (golden 84) — each with a
      correct bottom-line reference and on-staff key signatures (derived by the
      standard fifth-stacking rule for clefs without a hand-tuned table). All
      round-trip through MusicXML `<clef>` (sign + line).
- [x] **5.3 Figured-bass notation** — stacked figures with digit +
      `#`/`b`/`n`/`+` alterations, drawn from the SMuFL figured-bass glyphs
      (golden 70); **slashed (raised) figures** — a trailing `\` (e.g. `6\`)
      draws the dedicated SMuFL raised-digit glyph (2/4/5/6/7/9) or a plain
      digit + `figbassCombiningRaising`; and **horizontal continuation lines** —
      a `'_'` figure row draws an extension line reaching the next figured-bass
      column (golden 99). Slash round-trips through MusicXML
      `<suffix>slash</suffix>`, continuation through an extend-only `<figure>`.
      (Realization is 4.6.)
- [x] **5.4 Lyrics** — hyphenation + melisma extenders (v0.4);
      multiple **verses** stacked on their own baselines (`Lyric.verse`,
      MusicXML `<lyric number>` round-trip, golden 68); **elision** (synalepha)
      — `Lyric.elidesToNext` draws an undertie (‿) under two syllables sung on
      one note; round-trips through MusicXML `<elision>` (grouped per
      note/verse); golden 101; and **lyric-driven horizontal spacing** — a
      syllable wider than its note's natural advance widens the note spacing so
      the next note clears it (golden 68 re-rendered; narrow syllables unchanged).
- [x] **5.5 Voices 3 & 4** per staff. **Increment 1 (representability):**
      `Measure.voice3`/`voice4` + a `voices` getter (four voices per staff),
      round-tripping through MusicXML/MEI/MuseScore and covered by playback +
      transposition (`voices_three_four_test.dart`). **Increment 2 (layout):**
      `_layoutTwoVoiceMeasure` generalized to N voices
      (`_layoutMultiVoiceMeasure`) — odd voices stem up / even down, shared onset
      columns, per-voice staggered rests, cross-voice collision shift, joint
      accidental columns; the `Score.simple` DSL takes up to four `;`-voices;
      goldens `90_three_voices` + `91_four_voices`.
- [~] **5.6 More barlines & lines** — **Done:** closing-barline styles
      (double / final / heavy / dashed / dotted / none — `BarlineStyle`, MusicXML
      `<bar-style>` round-trip, golden 65); breath marks + caesura
      (`BreathMark`, MusicXML `<breath-mark>`/`<caesura>`, golden 71);
      **laissez-vibrer (l.v.) ties** (`LaissezVibrer` keyed by note id — a short
      trailing tie curve per notehead, auto-placed opposite the stem or forced
      via `down`; MusicXML `<tied type="let-ring">` round-trip with
      over/under orientation; golden 100).
      **tick / short / reverse-final** barline styles (`BarlineStyle.tick`
      crosses only the top line, `.short` spans the middle staff lines,
      `.reverseFinal` is thick+thin; MusicXML `<bar-style>`
      `tick`/`short`/`heavy-light` round-trip; golden 102).
      **Palm-mute / let-ring / vibrato on the notation staff** — the existing
      `PalmMute`/`LetRing` spans draw a "P.M."/"let ring" label + dashed bracket
      above the staff, and `Vibrato` a wavy line, on the notation engine too (not
      just tab); golden 103.
      **Extended trills** — `TrillExtension(startId, endId)` draws a `tr` + a
      wavy line (tiled `wiggleTrill` segments) running to the end of the trilled
      note's duration; round-trips through MusicXML `<wavy-line>` (golden 108).
      **Portamento** — `Portamento(startId, endId)` draws a smooth curved slide
      line between two notes (distinct from a glissando's straight line);
      render-only; golden 113.
      **Baroque ornaments** — `Ornament.invertedTurn` and trill-with-accidental
      (`trillSharp`/`trillFlat`/`trillNatural`, a small standard accidental drawn
      above the `tr`); round-trip through MusicXML `<inverted-turn>` /
      `<accidental-mark>` (lossy fallbacks in ABC/kern/MEI/LilyPond); golden 114.
      **System dividers** — `ScorePageView.showSystemDividers` draws a `//`
      (`systemDivider` glyph) in the left margin above each system after the
      first, on a multi-system page (golden 116).
      **Custom-span barlines across staves** — delivered with the C6 reconcile:
      `StaffSystem.barlineGroups` / `BarlineGroup` draw a systemic barline that
      connects within a group and breaks between groups (e.g. strings connected,
      winds connected, barline broken between the sections). Rendered by
      `StaffSystemView` and `MultiPartView` (goldens 124/125).
- [~] **5.7 Time-signature breadth** — **Done:** common/cut symbols
      (`TimeSymbol`, `TimeSignature.commonTime`/`cutTime` → the C / ¢ glyphs;
      golden 82) and **additive/composite meters** (`TimeSignature.additive`
      `[3,2]` → 3+2/8 drawn with the `timeSigPlus` glyph; golden 85). Both
      round-trip through MusicXML `<time>` and ABC `M:`. **Senza misura /
      open meter** is `timeSignature: null` — no signature drawn, no metric
      subdivision (round-trip locked in by `non_standard_key_test.dart`).
      **Additive-aware & compound beam grouping** — `TimeSignature.beamGroups()`
      returns the metric beam-group lengths (additive `components`; compound
      8th/16th meters group in threes; else one per beat), and the beam engine
      groups notes by them. 6/8, 9/8, 12/8 now beam in threes and 3+2/8 by its
      components (golden 104; golden 85 re-rendered). Simple meters unchanged.
      **Interchangeable / alternating meters** — `TimeSignature.alternate` draws
      a companion signature beside the primary at the start (e.g. 3/4 + 2/4);
      display-only (capacity/beaming use the primary), round-trips through
      MusicXML `<interchangeable>`; golden 115.
      **Local per-staff meters (polymeter)** — **done** on the C6 multi-staff
      engine: each staff of a `StaffSystem`/`MultiPartScore` carries, draws and
      beams its own `timeSignature`, with barlines aligned when the bars share a
      total duration (e.g. 3/4 over 6/8). A per-staff meter change at a system
      start is restated rather than dropped (`layoutStaffSystemSystems` /
      `layoutGrandStaffSystems` now key `drawTime` off *any* staff's change, not
      part 0). `polymeter_test.dart`; golden 127. *(Deeper case — staves whose
      bars differ in total duration, so barlines do **not** align — is a separate
      non-aligned-barline engine, still open.)*
- [x] **5.8 Custom / atonal key signatures + cancelling-naturals policy.**
      `KeySignature.custom([KeyAccidental(step, alter), …])` — modal/atonal
      signatures the circle of fifths can't express (mixed B♭ + F♯, or a
      non-traditional order). `alterFor`/`alteredSteps` drive the drawn
      signature (each accidental at its step) and note-accidental suppression;
      mid-score key changes emit cancellation naturals for custom keys too.
      Round-trips through MusicXML `<key-step>`/`<key-alter>`; left as written
      under transposition. Golden 92; `non_standard_key_test.dart`.
- [x] **5.9 Jazz articulations** — scoop, doit, fall (falloff), plop, lift,
      flip, smear, bend (`JazzMark`/`JazzArticulation`, brass glyphs before/after
      the notehead). scoop/doit/fall/plop round-trip through MusicXML
      `<articulations>` (golden 69); lift/flip/smear/bend are render-only (not
      standard MusicXML articulations) and draw brass glyphs U+E5D1/E5E1/E5E2/E5E3
      (golden 98). `JazzArticulation.rises` picks above/below placement.
- [x] **5.10 Microtonal accidentals + remappable alteration glyphs** —
      `Pitch.microtone` (optional `MicrotonalAccidental`: half/three-quarter
      sharp/flat, ±50/±150 cents) draws the Stein-Zimmermann quarter-tone glyphs
      and always shows (never implied by the key). `Pitch.centsOffset` exposes
      the tuning for pitch-bend playback; the integer `alter`/MIDI number are
      unchanged (additive). Glyphs are remappable for non-Western systems via
      `LayoutSettings.microtonalGlyphs`. **Contract change:** the "microtonal
      out" clause is hereby lifted (quarter-tone notation is now in scope; finer
      just-intonation ratios and full non-Western theory remain out).

### Phase 6 — Guitar tablature (full techniques)
A parallel notation mode. Depends on Phase 2.1 (N-line staff generalization —
the engine's `y = (8 − staffPosition)/2` and pitch-based staff positioning
assume exactly 5 lines; tab needs an N-line staff where each line is a
*string* and the mark is a *fret number*). Needs a new `Tuning` model and a
pitch → (string, fret) assignment. Also requires lifting the current
"tablature out" clause in the contract.

- [x] **6.1 Design + contract amendment** — `Tuning` (open-string pitches +
      `fretFor` lowest-fret assignment; guitar/dropD/bass presets), N-line
      staff, TAB clef; contract "tablature out" clause lifted. (Pulled forward
      on request, 2026-07-11.)
- [x] **6.2 Core tab staff** — N-line string staff, TAB clef, fret numbers
      with broken lines, barlines, `TabStaffView` (golden 52); rhythm
      stems/beams below the staff; per-note string override
      (`Score.tabVoicings` — `TabVoicing(noteId, strings)`); capo + tuning
      labels (golden 60).
- [x] **6.3 Tab paired with a notation staff** — a notation staff over a tab
      staff of the same `Score`, barlines aligned. `TabLayoutEngine.layout` gains
      `leadingWidth` + absolute `barlineXs` (the two engines use different
      inter-measure gaps, so the tab barlines are pinned to the notation's
      canonical x); `layoutNotationTab` (`NotationTabLayout`) lays each staff out
      once for natural widths then re-lays with the shared maxima; the Flutter
      `NotationTabView` stacks them and draws barline connectors across the gap
      (golden 118). Onset-column alignment within a measure is a possible later
      refinement — barline alignment is the standard for tab+notation.
- [x] **6.4 Techniques** — the full set below. **Done:** rhythm stems/flags/
      beams below the staff; slides (reuse `glissandos`) and hammer-on/pull-off
      arcs (reuse `slurs`) — goldens 53, 54; string bends (`Bend`) — golden 55;
      vibrato (`Vibrato`, normal + wide) — golden 56; palm mute / let ring
      (`PalmMute`/`LetRing`, dashed brackets) — golden 57; dead / ghost notes
      (`TabNoteMark` — "x" / parenthesized fret) — golden 58; natural harmonics
      (`TabNoteStyle.harmonic` — angle-bracketed fret) — golden 59; chord /
      fretboard diagrams (`ChordDiagram` + `layoutChordDiagram` — grid, dots,
      x·o, barre, base-fret label; `PlacedChordDiagram` places them above the
      notation or tab staff over a note — golden 62); tapping (`Tap` — "T") and
      tremolo-bar (`TremoloBar` — whammy V) — golden 61; artificial + pinch
      harmonics (`TabNoteStyle.artificialHarmonic`/`.pinchHarmonic` — bracketed
      fret + "A.H."/"P.H." label) — golden 63; right-hand p-i-m-a fingering
      (`TabFingering`/`RightHandFinger` — letter below the fret), slap/pop
      (`SlapPop` — "S"/"P"), tremolo picking (`TremoloPicking` — stacked
      slashes) — golden 96; tab ornaments (trill/mordent/turn, reusing
      `NoteElement.ornament`) and articulations (staccato/accent/marcato/tenuto/
      fermata, reusing `NoteElement.articulations`) drawn above the fret, plus
      rasgueado (`Rasgueado` — downward strum arrow) — golden 97; grace notes
      (`NoteElement.graceNotes` — small fret digits before the principal on the
      same string, a legato arc to it, and an acciaccatura slash;
      `GraceStyle.appoggiatura` omits the slash) — golden 107; **multi-point
      bend curves** (`Bend.curve` + `BendPoint` grid — bend-release / prebend /
      bend-release-bend drawn as a pitch-vs-time polyline with an arrow + label
      at each rise target), **whammy dip/dive/return curves** (`TremoloBar.curve`
      — a *separate* point-grid system, down-arrow + label at each dive trough),
      **slide in/out** (`TabSlide` + `SlideInOut` — a short diagonal into/out of
      the fret, in-from-below/above and out-up/down), and **brush / arpeggio /
      pick-stroke** (`NoteElement.arpeggio` rendered on tab as a wavy vertical
      arrow through the strings; `PickStroke` — ⊓ down / ∨ up above the fret) —
      golden 115; and the **Tier-3 completeness tail** — tapped / semi /
      feedback harmonics (`TabNoteStyle` + `harmonicLabel`; GP `HType`
      Tap/Semi/Feedback round-trip), named rasgueado strum patterns
      (`Rasgueado.pattern`), golpe (`Golpe` — a "×" body-tap), wah open/close
      (`Wah` — "o"/"+"), fade-in/out swells (`Fade` span — a growing/shrinking
      wedge), and instrument-specific chord-diagram presets (`ChordPresets` for
      ukulele/banjo/mandolin) — golden 117. **6.4 fully complete (all tiers).**
- [x] **6.5 Tunings & other fretted instruments** — preset `Tuning`s for
      DADGAD, open-G, 7- and 8-string guitar, 5-string bass, 5-string banjo
      (reentrant high-G drone), ukulele (reentrant high-G) and mandolin, on top
      of the existing standard/drop-D guitar and 4-string bass. The N-line tab
      engine already engraves any string count, so these render directly
      (verified: ukulele → 4 lines, 7-string → 7, low B1 open).

**Exhaustive technique checklist** (adopt the well-established point-grid /
enum encodings so files round-trip cleanly), tiered by importance:

- *Tier 1 (almost every tab):* hammer-on / pull-off / legato; slide (shift &
  legato); bend + bend-release + prebend (½ / full / 1½); vibrato; palm mute;
  dead/muted note; let ring; chord name + fret diagram.
- *Tier 2 (a "full techniques" release):* slide in/out (below/above,
  out-up/down); multi-point bend curves (quarter-tone point grids);
  natural + artificial + pinch harmonics; tapping (two-hand + left-hand);
  whammy/tremolo-bar with dip/dive/return curves (a system *separate* from
  string bends); wide vibrato; tremolo picking; ghost/accent/staccato; grace
  notes with transition type; trill; slash/rhythm mode; multiple voices;
  left-hand & picking-hand (p-i-m-a) fingering; slap / pop (bass).
- *Tier 3 (completeness):* tapped/semi/feedback harmonics; bend-release-bend &
  prebend-release curves; brush up/down, arpeggio up/down, pick-stroke;
  rasgueado (named strum patterns); golpe; wah open/close; fade-in/out;
  banjo/ukulele/mandolin presets & diagrams; beaming controls.

### Phase 7 — Interchange & export
- [x] **7.1 MIDI file export** — `scoreToMidi` emits a format-0 Standard MIDI
      File off the playback timeline (repeats/jumps unfolded; tempo +
      time-signature meta; voice→channel). Contract-safe (no audio).
- [x] **7.2 Raster + vector export** — SVG (`scoreToSvg`, pure-Dart emitter
      over `ScoreLayout`; notation and tab; optional embedded font) and PNG
      (`renderLayoutToPng` in the `crisp_notation` package, via `dart:ui`). Both
      serve notation and tablature.
- [~] **7.3 Wider import** — additional interchange formats beyond MusicXML.
      **Done:** MIDI import (`scoreFromMidi`); plain-text/ASCII tab import
      (`asciiTabToScore`); `.gp` import **and** export (`scoreFromGpif` /
      `scoreToGpif` GPIF subset + the `.gp` ZIP container in `crisp_notation_cli`).
      That import also reads the common playing techniques (HO/PO, slides, bends,
      vibrato, palm mute, let ring, dead, natural/artificial/pinch harmonic)
      into the tab marks. All formats round-trip transparently through the
      shared `Score` model for the data they share. The full `.gp3`–`.gp` binary
      line imports via `gp_binary_reader.dart` — `.gp3`, `.gp4`,
      `.gp5`, a from-scratch byte-exact reader — plus `.gpx` (v6, BCFZ/BCFS)
      and `.gp` (v7/8, GPIF-in-ZIP), all wired into the CLI and
      regression-tested against real vendored alphaTab fixtures
      (`crisp_notation_cli/test/gp_fixtures_test.dart`; `.gp3`/`.gp4`/`.gp5` agree note-for-note
      on the shared techniques). **ABC notation import + export**
      (`scoreFromAbc` / `scoreToAbc`) — the folk/traditional plain-text format:
      `M`/`L`/`K` header (meter, unit length, key + church modes, clef), notes
      with accidentals (key + in-measure state), octave marks and fractional /
      broken-rhythm (`>`/`<`) lengths, rests, chords, ties, tuplets (`(3`),
      slurs, grace notes, staccato, `"C"` chord symbols → annotations, bar
      lines (repeats, double/final), `w:` lyrics, and multi-voice (first voice);
      round-trips through the score model, wired into the CLI (`.abc`),
      validated against the abcjs example tune-book. The decoration set is now
      comprehensive (articulations, ornaments incl. `!invertedturn!`, navigation,
      dynamics + shorthand) and multi-voice tunes import as a `StaffSystem`
      (golden 76). **`s:` symbol lines** now import too: whitespace-separated
      tokens align to the notes of the preceding music line (like `w:` — `*`
      skips, `|` syncs), where `"…"` → a chord-symbol/text `Annotation`,
      `!p!`…`!fff!` → a `DynamicMarking`, and `!trill!`/`.`/`~`/`H`… decorations
      merge onto their note. `abc_symbol_line_test.dart`. **Left:** other niche
      fields (`U:` redefinable symbols, `m:` macros, `W:` unaligned words);
      `.ptb` (PowerTab, no freely-licensed test corpus).
- [x] **7.4 Repeat unfolding** — `playbackTimeline` linearizes repeats /
      voltas / D.C. / D.S. / To Coda / al Fine / al Coda into performance
      order, executing the navigation jumps. Repeat barlines expand with a
      stack, so **nested** `|: … |: … :| … :|` unfolds correctly (inner
      completes before the outer jumps back); voltas select by the enclosing
      repeat's pass. After a D.C./D.S. return the score plays straight through.
      **Closes the playback jump execution deferred in 0.7.1.** *Left:* a
      repeat-count model field (every `:|` currently repeats once); volta
      brackets that are also inner-repeat starts (ambiguous); repeat
      re-expansion after a D.C./D.S. return.
- [~] **7.5 Braille music export** — rare in this space; a real accessibility
      differentiator. **Done (core stream):** `scoreToBraille(Score)` in a new
      `braille/` module emits Unicode braille-music cells for the single-staff
      melodic stream — note signs (name + value, the eighth signs = literary
      d–j; whole/half/quarter add dots 3/6), rests, accidentals (shown only when
      not implied by the key), octave marks by the standard interval rule
      (always first; never a 2nd/3rd; a 4th/5th only across an octave; a 6th+
      always), dotted-note augmentation cells, and measures separated by a blank
      cell. Wired into the CLI (`--to brl` / `.brl`); `braille_writer_test.dart`
      checks the cells against dot numbers. Also done: **chords** — the top note
      is the reference, lower tones become downward interval signs (2nd…octave,
      compound with an octave mark); and a **signature header** — the standard
      key signature (repeated ♯/♭ signs, or number-sign form beyond three) then
      the time signature (number sign + upper-cell numerator + lower-cell
      denominator). Also done: **mid-score key/time changes** — a `keyChange` /
      `timeChange` on a measure reprints its new signature before the bar (the
      running key drives accidental suppression from that point). **Left:**
      in-accord voices, clef signs, dynamics/slurs/fingering, line/format rules.
- [x] **7.6 CLI tool** (`crisp_notation_cli`) — a pure-Dart command line for
      `info` / `timeline` / `convert` (MusicXML ↔ MIDI) / `render` (SVG or,
      by delegating to the Flutter SDK, PNG; notation or `--tab`), with live
      process tests. *Left (nice-to-have):* reading the DSL / more input
      formats.

---

## ABC notation — coverage toward abcjs parity

Goal: **fully parse and render every ABC 2.1 construct that abcjs supports.**
Both codecs (`abc_reader.dart` / `abc_writer.dart`) funnel through the one
`Score` model, so anything the model can hold renders in both back-ends. Items
are executed **one after another, each with tests**. Status: `[x]` done,
`[~]` partial, `[ ]` to do, `⛔` gated on another roadmap item.

**Pitch, rhythm, grouping** *(largely done)*
- [x] Notes `A–G`/`a–g`, accidentals `^ ^^ _ __ =`, octaves `,`/`'`
- [x] Note lengths: multipliers, `/`, `/n`, `n/m` fractions
- [x] Rests `z`/`x`; chords `[CEG]`; ties `-`; slurs `( )`; grace `{…}`
- [x] Tuplets `(p` / `(p:q` / `(p:q:r`; broken rhythm `>`/`<`/`>>`
- [x] Acciaccatura grace `{/…}` (slashed)
- [ ] Spacer `y`; truly-invisible `x` (imports as a visible rest)
- [ ] Microtones (`^/`, `_3/2`…) — now representable (`Pitch.microtone`, Phase
      5.10 done); wiring the ABC reader to parse `^/`/`_/` into quarter-tone
      accidentals is the remaining step

**Bar lines & repeats**
- [x] `|` `||` `[|` `|]` `|:` `:|` → barline styles + repeats
- [x] **Variant endings / voltas** `|1 |2`, `[1 [2`, `:|2` → `Measure.volta`
- [ ] Dotted bar `.|`, invisible bar, `[|]`

**Decorations & articulations**
- [x] `.` staccato
- [x] `!…!` decorations → articulations (fermata, accent, tenuto, marcato) and
      ornaments (trill, mordent, uppermordent, turn); dynamics `!p!`…`!ff!`
- [x] Shorthand `~ H T M P` → ornaments / fermata
- [x] Navigation `!segno!` `!coda!` `!D.C.!` `!D.S.!` `!fine!` (+ al fine/coda)
      → `Measure.navigation` (drives the `playbackTimeline` jumps)
- [x] Bowing `u`/`v` — round-trips (`Articulation.upBow`/`downBow`, writer emits
  `u`/`v`, reader `_applyShorthand`). *Left:* emphasis `L` (no model equivalent).

**Text, symbols, inline fields**
- [x] `"C"` chord symbols → annotations; `w:` lyrics with `- _ * |`
- [x] Positioned annotations `"^…"` `"_…"` `"<…"` `">…"` `"@…"` (marker stripped)
- [x] **Inline fields** `[K:…]` (key/clef) `[M:…]` (meter) `[L:…]` (unit)
      mid-tune → `Measure.keyChange`/`timeChange`/`clefChange`
- [x] Header `X T M L K V w`; other metadata fields ignored (harmless)
- [x] `Q:` tempo (header + mid-tune → metronome annotation `♩ = n`), `P:` part
      labels (→ annotations), line continuation `\`
- [x] Dotted bar `.|` → `BarlineStyle.dotted` (round-trips; a lone `.` is still
      staccato)
- [x] `u`/`v` up/down-bow → `Articulation.upBow`/`downBow` (drawn above the
      staff; round-trips through ABC and MusicXML `<technical>`)
- [ ] `U:` redefinable symbols, `m:` macros, `W:` unaligned words
      *(`s:` symbol lines — chord symbols / dynamics / decorations — landed)*
- [x] `%` comments; `%%` stylesheet directives ignored (rendering-hint only)

**Structure**
- [x] Multi-measure rest `Z`/`Zn` → `Measure.multiRest`
- [x] Multi-voice `V:` — `scoreFromAbc` takes the first voice
- [x] Multi-voice → **multiple staves / system** — `staffSystemFromAbc` imports
      each `V:` voice as its own staff (own clef + lyrics, unique ids), aligned
      as a `StaffSystem` (golden 76); field-line and inline `[V:n]` styles
- [~] Parts `P:` — mid-tune labels import as annotations; full `P:AABB`
      section-ordering / playback expansion is not modeled

**Fidelity harness**
- [x] The abcjs example tunes (Money Lost, Pretty Little Liza, Mary) import
      with their bars/chords/endings/lyrics as committed regression tests
      (`abc_test.dart` → "fidelity: the abcjs example tune-book"). *Left:*
      grow the corpus; Amazing Grace needs multi-staff.

---

## Interchange parity & Score-model lacunae

Every interchange codec funnels through the one `Score`, so "parity" has **two
layers**: (1) does a codec carry a feature the model *already* represents, and
(2) can the model represent it at all. This section tracks both, and is the
map for the ongoing enrichment of the newer codecs toward MusicXML (the
reference).

### Layer 1 — codec coverage (feature is in the model; is it round-tripped?)

MusicXML is the most complete reader/writer. MEI, MuseScore, Humdrum `**kern`
and LilyPond started as a base subset (clef/key/meter + changes,
notes/chords/rests, durations+dots, ties, two voices, pickup) and are being
enriched toward it, one feature-group per commit.

- **Done:** base subset for all four; **articulations** (staccato/tenuto/
  accent/marcato/fermata + up/down-bow) and **ornaments** (trill/short-trill/
  mordent/turn) now round-trip in MEI/MuseScore/kern and emit in LilyPond
  (`interchange_articulations_test.dart`, `interchange_ornaments_test.dart`).
  MEI ornaments use `<trill>`/`<mordent>`/`<turn>` control events by `xml:id` —
  the note-anchoring mechanism slurs/dynamics will reuse.
- **Enrichment backlog** (each already in the model, MusicXML-only today —
  ordered by leverage): **grace notes**, **slurs**,
  **dynamics + hairpins**, **lyrics** (**tuplets** now also round-trip through
  Humdrum `**kern`), then the
  MusicXML-only long tail — **fingerings, arpeggio, single-note tremolo,
  notehead shape, ottavas, glissandos, pedals, jazz marks, figured bass, breath
  marks, transposition**, and the measure-structure set (**repeats, voltas,
  multi-measure rests, navigation, barline styles**). Slurs/dynamics/ornaments
  need note-anchoring; for MEI/MuseScore that means emitting stable element
  ids (`xml:id`) and control events — a shared step that unlocks that whole row.
- **Carried by NO codec yet** (model *has* these; no reader/writer touches
  them): `featheredBeams`, `beamSlants`, `chordDiagrams`, all eight tab-only
  spans (`bends`/`vibratos`/`palmMutes`/`letRings`/`tabNoteMarks`/`tabVoicings`/
  `taps`/`tremoloBars`). The tab family is expected (these formats aren't tab);
  feathered/slant beams and chord diagrams could be added to MusicXML/MEI.
- **Not preserved by design:** element `id` strings (every reader regenerates
  `e0, e1, …`; span anchoring survives only because writer+reader agree on
  order). MIDI additionally loses spelling (re-spelled sharp), tuplets and all
  structure (unfolded via `playbackTimeline`).
- **MusicXML page & system layout** — read `<page-layout>` (margins/size), `<system-layout>` (distances), and `<appearance>` metrics into the layout engine's initial state; write them back from the computed `PageMetrics`.
- **MusicXML playback data** — parse `<midi-program>`, `<midi-channel>`, `<volume>`, and `<pan>` inside `<score-part>` to initialize `ScoreMetadata.instrument` defaults, and export them.
- **Timewise MusicXML parsing** — support the alternative `score-timewise` (measure-first) root XML topology by pivoting the parse tree into the existing partwise chord-merge logic.

### Layer 2 — Score-model lacunae (feature is NOT representable at all)

Features real formats carry that the `Score` model currently **cannot hold**.
Marked `[cheap]` (an additive field/enum, low blast radius) or `[deep]`
(touches equality, layout and every codec). Until implemented these are lost on
*every* hop, so a codec "dropping" them is a model gap, not a codec gap.

- **Work / score metadata** — title, composer, lyricist, copyright. **✓ Done:**
  `ScoreMetadata` on `Score`, carried through the MusicXML/MEI/MuseScore/kern/
  LilyPond headers (`interchange_metadata_test.dart`).
- **Structured tempo / metronome marks** — `♩ = 120` as data. **✓ Done:** a
  `Tempo` (bpm + beat unit + dots) on `Score`, through MusicXML/MEI/MuseScore/
  kern/LilyPond (`interchange_tempo_test.dart`). **✓ mid-score tempo changes**
  now carried (`Measure.tempoChange` + `tempoMapOf`, MusicXML round-trip).
  *Left:* drawing the mark in the layout engine.
- **Instrument / part identity** — **✓ name done** (`ScoreMetadata.instrument`,
  via the same headers); MIDI program/channel + abbreviation still deferred.
  `[cheap]`
- **Extended dynamics vocabulary** — **✓ Done:** `DynamicLevel` gains
  `ppp/pppp/fff/ffff` + `sf/sfz/sffz/fz/fp/rf`, each SMuFL-glyph-mapped and
  MusicXML/ABC-round-tripped (`dynamics_vocabulary_test.dart`). *Left:*
  arbitrary text dynamics (`poco f`, etc.).
- **Structured chord symbols** — **✓ Done:** `ChordSymbol` (root pitch +
  `ChordSymbolKind` + slash bass) on `Score`, rendered on the annotation row,
  **transposable roots**, MusicXML `<harmony>` round-trip; text annotations
  moved to `<words>` (`chord_symbol_test.dart`). *Left:* MEI `<harm>` and ABC
  structured-chord round-trip (they still carry chords as text today).
- **Voices 3–4 per staff** — **✓ Done (both increments):** `Measure.voice3`/
  `voice4` + a `voices` getter, round-tripping through MusicXML/MEI/MuseScore,
  covered by playback + transposition (`voices_three_four_test.dart`); and the
  layout engine engraves two to four voices (`_layoutMultiVoiceMeasure`, goldens
  90–91). See 5.5.
- **Appoggiatura (grace style)** — **✓ Done:** `NoteElement.graceStyle`
  (acciaccatura/appoggiatura), gated in the grace-note renderer and
  MusicXML-round-tripped (`grace_style_test.dart`). *Left:* per-grace durations,
  and grace-note support in MuseScore (MEI/kern/LilyPond now write grace —
  MEI/kern round-trip, LilyPond `\acciaccatura`/`\appoggiatura` export).
- **Microtones** — ✅ quarter tones done (`Pitch.microtone`, Phase 5.10);
  integer `Pitch.alter` stays −2..2. Finer just-intonation ratios still `[deep]`.
- **Non-standard meters** — **✓ senza misura / open** is `timeSignature: null`
  (no signature, no subdivision; round-trip tested). *Left:* interchangeable/
  alternating meters. **Non-standard key signatures** — **✓ Done:**
  `KeySignature.custom` (modal/atonal, any accidental order) drives layout +
  note suppression + MusicXML round-trip (5.8, golden 92).
- **Cross-staff notes & beaming** — **✓ cross-staff beams done** (`CrossStaffBeam`
  on `GrandStaff`, 2.2, golden 94). *Left:* cross-staff chords (one stem, heads
  on both staves), **cue/ossia notes, explicit beam grouping.** `[deep]`
- **Tuplet/​slur constraints** — tuplets cannot cross barlines or nest;
  documented model constraints, not bugs.
- [x] **Voice-aware tuplets — done.** `TupletSpan.voice` (0-3) + voice-aware
  `Measure.effectiveDurationAt(index, {voice})` / `tupletsForVoice` / `voiceAt`;
  playback + beam-grouping + validation apply per-voice tuplets; the MEI reader
  tags `<tuplet>`/​`<tupletSpan>` with the holding voice and resolves spans by
  note ownership. Hummel/Liszt/Borodin/Brahms/Weber → 100% on the oracle;
  MEI oracle 54/69.

**Remaining long-tail, sorted by importance (lacunae agent working through):**
1. 🚧 **Inner-voice tuplet bracket glyphs** *(layout_engine.dart)* — voice 2-4
   tuplet durations already apply; drawing their `3`-bracket completes the
   feature (visible in quartet rendering).
2. [x] **Grace notes in the MEI/kern/LilyPond writers — done.** MEI + kern
   round-trip (`<note grace>` / `q`,`qq`); LilyPond exports
   `\acciaccatura`/`\appoggiatura`. Tests in mei/kern/lilypond_test.
3. [x] **Mid-score tempo changes — done.** `Tempo` moved to `theory/tempo.dart`
   (breaks the score↔measure cycle); `Measure.tempoChange` + `tempoMapOf(score)`
   builds a `TempoMap` from the initial tempo + per-measure changes; MusicXML
   round-trips mid-score `<metronome>` marks. `tempo_map_test.dart`.
4. [x] **ABC bowing** — already round-trips (`u`/`v`); dotted `.|` / double `||`
   / final `|]` barlines round-trip too. *Left:* `[|]` invisible bar, `y` spacer
   (niche).
5. **Deliberately deferred (low value / deep, not churned):**
   - **MEI `<harm>` / ABC structured chords** — ABC/MEI carry chords as *text*
     today, which already round-trips the chord string; structured import needs
     a full chord-symbol string parser (`Cmaj7`→root+kind+bass) for little gain.
   - **Arbitrary text dynamics** (`poco f`) — niche.
   - `[deep]`/low: fine-ratio microtones, the 4-voice/staff cap (synthetic test
     only), Schumann's nested-tuplet residual (pitch-perfect, small duration
     edge), drawing the tempo mark in the layout engine.
- **Microtonality & Sagittal accidentals** — expand `Pitch.alter` (currently an integer) to hold fine-grained values (`quarterToneSharp`, `komaFlat`, `sagittal11MediumDiesisDown`), map them in `smufl_glyphs.dart`, draw them in the layout engine, and support the MusicXML `<accidental>` round-trip. `[deep]`
- **Gregorian chant (square notation)** — _partly landed:_ a **GABC reader**
  (`scoreFromGabc`, Gregorio plain-text) now imports chant by transcribing it to
  standard staff pitches (do/fa-clefs, accidentals, mora dots, division bars,
  lyric syllables) — enough to convert/render chant sources through the normal
  pipeline. Still future is _native square notation_: introduce `Neume` on
  `Score` containing `NeumeComponent` elements (punctum, virga, podatus) with a
  `NeumeNotationStyle`, plus rendering logic for 4-line staves, `doClef`/`faClef`
  and structural marks (`episema`, `mora`, `custos`), and a GABC **writer**. `[deep]`
- **Mensural notation** — introduce `MensuralNote` and `MensuralRest` elements with `MensuralHeadShape` (oblique/diamond) and `PlicaDirection`. Requires `Ligature` spans over notes, `Mensur` time signatures, and MEI `<mensur>`/`<ligature>` round-tripping. `[deep]`
- **Acoustics & Tuning systems** — add `TuningSystem` (e.g. `EqualTemperament`, `JustIntonation`) to `Score`, allowing `Pitch` to compute exact frequencies integrating cents offsets and base `TuningFork` temperature adjustments. Applies to `playbackTimeline` for precise pitch-bend MIDI export. `[deep]`
- **Extended ornaments & techniques** — expand `Ornament` and `Articulation` enums with the long tail (e.g. `schleifer`, `plop`, `snapPizzicato`, `tongueram`, `flutter`), map their SMuFL glyphs, draw them attached to notes, and round-trip to MusicXML/MEI. `[cheap]`
- **Post-tonal theory extensions** — _largely landed:_ `theory/set_theory.dart`
  and `twelve_tone.dart` ship pitch-class-set arithmetic (normal/prime/Forte,
  interval-class vector, `invertSet`, `transposeSet`) and row operations
  (`retrograde`, `invertRow`, `twelveToneMatrix`), and `neo_riemannian.dart` adds
  P/L/R. Residual: hexachord Forte catalogue and scale-quality metrics (e.g.
  Dorian Brightness Quotient). `[cheap]`
- **Jianpu (numbered notation)** — alternative `LayoutEngine` pass replacing standard staff lines and noteheads with Jianpu numeric primitives, handling its specific barlines and repeat start/end marks. `[deep]`
Convention: prefer implementing a `[cheap]` lacuna when a codec would otherwise
have to drop it; batch the `[deep]` ones into their Phase (2/5) rather than
bolting fields on ad hoc.

---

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
   `CHANGELOG.md` files, and check the item off here.
10. **Commit** per feature, then the gates: `dart analyze` + `dart test` in
    `crisp_notation_core`, `flutter analyze` + `flutter test` in `crisp_notation`,
    `dart format`.

**Gotcha:** `smufl_glyphs.dart` stores codepoints as literal escape text
(`'\uE0xx'`) that renders invisibly in editors — after editing those lines,
verify the bytes (e.g. a quick script that prints each name → codepoint)
rather than trusting the on-screen display.
