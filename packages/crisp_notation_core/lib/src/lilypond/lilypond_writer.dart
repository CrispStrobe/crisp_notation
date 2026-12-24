/// LilyPond export: [Score] → a `.ly` source string for the LilyPond engraver.
///
/// Generates LilyPond source in Dart. Pitch names use LilyPond's default
/// Dutch note language.
library;

import '../internal/volta.dart';
import '../layout/multi_part.dart';
import '../model/element.dart';
import '../model/measure.dart';
import '../model/score.dart';
import '../model/slur_levels.dart';
import '../smufl/glyph_names.dart';
import '../smufl/smufl_codepoints.dart';
import '../theory/clef.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';
import '../theory/key_signature.dart';
import '../theory/pitch.dart';
import '../theory/tempo.dart';
import '../theory/time_signature.dart';
import 'lilypond_chordmode.dart';

/// The LilyPond version tag emitted at the top of the file.
const _lilyVersion = '2.24.0';

/// LilyPond's name for a dynamic, and whether it has to be DEFINED first.
///
/// ⚠️ The writer used to emit `\${level.name}` for everything, which produces
/// `\sffz`, `\fz` and `\rf` — none of which LilyPond defines, so the file
/// did not compile. And the reader collapsed five distinct marks onto three
/// (`sfz`→sf, `fp`→f, `rfz`→sf), so what did round-trip came back weaker than
/// it went in.
///
/// LilyPond's built-in set is p/f family + `fp sf sff sp spp sfz rfz`. The two
/// the model has and it does not are emitted as `make-dynamic-script`
/// definitions in the preamble, so the music itself still reads `\fz`.
const _lilyDynamicNames = {
  DynamicLevel.sf: 'sf',
  DynamicLevel.sfz: 'sfz',
  DynamicLevel.fp: 'fp',
  DynamicLevel.rf: 'rfz',
  DynamicLevel.sffz: 'sffz',
  DynamicLevel.fz: 'fz',
};

/// The names above that LilyPond does NOT define.
const _lilyDynamicDefs = {'sffz', 'fz'};

String _lilyDynamic(DynamicLevel level) =>
    _lilyDynamicNames[level] ?? level.name;

/// `sffz = #(make-dynamic-script "sffz")` for each non-standard mark used.
String _dynamicDefinitions(Iterable<DynamicLevel> levels) {
  final needed = {
    for (final l in levels)
      if (_lilyDynamicDefs.contains(_lilyDynamic(l))) _lilyDynamic(l)
  }.toList()
    ..sort();
  return [for (final n in needed) '$n = #(make-dynamic-script "$n")\n'].join();
}

const _clefNames = {
  Clef.treble: 'treble',
  Clef.bass: 'bass',
  Clef.alto: 'alto',
  Clef.tenor: 'tenor',
  Clef.treble8va: '"treble^8"',
  Clef.treble8vb: '"treble_8"',
  Clef.bass8vb: '"bass_8"',
  Clef.frenchViolin: 'french',
  Clef.soprano: 'soprano',
  Clef.mezzoSoprano: 'mezzosoprano',
  Clef.baritone: 'varbaritone', // F-clef baritone (crisp_notation's baritone)
  Clef.subbass: 'subbass',
  Clef.percussion: 'percussion',
};

/// Major-key tonic (Dutch note name) for a signature of `fifths`.
const _keyTonics = {
  0: 'c', 1: 'g', 2: 'd', 3: 'a', 4: 'e', 5: 'b', 6: 'fis', 7: 'cis', //
  -1: 'f', -2: 'bes', -3: 'ees', -4: 'aes', -5: 'des', -6: 'ges', -7: 'ces',
};

const _durValues = {
  // Values longer than a whole note are WORDS in LilyPond, not numbers, and
  // the shortest ones continue the numeric series. A base with no entry here
  // emitted no duration at all, so the note silently vanished on read-back.
  DurationBase.maxima: r'\maxima',
  DurationBase.long: r'\longa',
  DurationBase.breve: r'\breve',
  DurationBase.whole: '1',
  DurationBase.half: '2',
  DurationBase.quarter: '4',
  DurationBase.eighth: '8',
  DurationBase.sixteenth: '16',
  DurationBase.thirtySecond: '32',
  DurationBase.sixtyFourth: '64',
  DurationBase.oneHundredTwentyEighth: '128',
  DurationBase.twoHundredFiftySixth: '256',
  DurationBase.fiveHundredTwelfth: '512',
  DurationBase.oneThousandTwentyFourth: '1024',
};

/// Serializes [score] as a LilyPond `.ly` document.
String scoreToLilyPond(Score score) {
  final meta = score.metadata;
  final out = StringBuffer()..writeln('\\version "$_lilyVersion"');
  out.write(_dynamicDefinitions(
      score.dynamics.where((d) => d.text == null).map((d) => d.level)));
  final header = [
    for (final (field, value) in [
      ('title', meta.title),
      ('composer', meta.composer),
      ('poet', meta.lyricist),
      ('copyright', meta.copyright),
    ])
      if (value != null) '  $field = ${_lyString(value)}',
  ];
  if (header.isNotEmpty) {
    out.writeln('\\header {\n${header.join('\n')}\n}');
  }
  out.writeln('\\score {');
  final chords = _chordNamesBlock(score);
  final figures = _figuredBassBlock(score);
  final grouped = score.lyrics.isNotEmpty || chords != null || figures != null;
  if (grouped) out.writeln('  <<');
  if (chords != null) out.writeln(chords);
  if (figures != null) out.writeln(figures);
  out.writeln(_staffBlock(score));
  if (score.lyrics.isNotEmpty) out.writeln(_lyricsBlocks(score));
  if (grouped) out.writeln('  >>');
  out.writeln('  \\layout { }');
  out.writeln('}');
  return out.toString();
}

/// A `\new ChordNames \chordmode { … }` track for [score], or null when it
/// carries no harmony.
///
/// Each chord starts at its own time — its note's onset plus its
/// [ChordSymbol.offset] — and lasts until the next chord, or for its
/// [ChordSymbol.duration] with a skip after it; a skip fills any time before
/// the first. The reader anchors chords by walking both streams' elapsed
/// time, so the onsets come back exact. A length no plain LilyPond duration
/// spells is a whole note scaled (`c1*5/8`).
///
/// A chord's length matters beyond the page: LilyPond's MIDI plays a chord
/// track, each chord for as long as it is written. A first version mirrored
/// the melody's rhythm instead (each note its chord or a skip), which held
/// every chord only for the note under it.
String? _chordNamesBlock(Score score) {
  if (score.chordSymbols.isEmpty) return null;
  final onsetOf = <String, Fraction>{};
  var measureStart = Fraction.zero;
  for (final measure in score.measures) {
    var measureEnd = measureStart;
    for (var v = 0; v < 4; v++) {
      var t = measureStart;
      final voice = measure.voiceAt(v);
      for (var i = 0; i < voice.length; i++) {
        if (voice[i].id case final id?) onsetOf[id] = t;
        t += measure.effectiveDurationAt(i, voice: v);
      }
      if (t > measureEnd) measureEnd = t;
    }
    measureStart = measureEnd;
  }
  final end = measureStart;
  final chords = [
    for (final c in score.chordSymbols)
      if (onsetOf[c.elementId] case final at?) (at: at + c.offset, chord: c),
  ]..sort((a, b) => a.at.compareTo(b.at));
  if (chords.isEmpty) return null;
  final body = StringBuffer();
  var cursor = Fraction.zero;
  for (var k = 0; k < chords.length; k++) {
    final (:at, :chord) = chords[k];
    // Two symbols at one time cannot both sound in one track: the first
    // gives way to the second.
    if (at < cursor) continue;
    final next = k + 1 < chords.length ? chords[k + 1].at : end;
    if (next <= at && k + 1 < chords.length) continue;
    if (at > cursor) body.write('s${_lyLength(at - cursor)} ');
    var length = next > at ? next - at : (chord.duration ?? Fraction.zero);
    if (chord.duration case final d? when d < length) length = d;
    if (length <= Fraction.zero) continue;
    body.write('${_lyChord(chord, _lyLength(length))} ');
    cursor = at + length;
  }
  return '  \\new ChordNames \\chordmode {\n'
      '    ${body.toString().trimRight()}\n  }';
}

/// A whole-note [length] as a LilyPond duration: a plain one (`4.`) where
/// there is one, else a whole note scaled (`1*5/8`).
String _lyLength(Fraction length) =>
    _durationOf(length) ??
    '1*${length.numerator}${length.denominator == 1 ? '' : '/${length.denominator}'}';

/// A `\new FiguredBass \figuremode { … }` track, or null when the score has
/// none.
///
/// Mirrors the melody's rhythm exactly, like the chord track: each element
/// becomes either its figures or a skip of the same length, so the onsets are
/// right by construction rather than by arithmetic.
String? _figuredBassBlock(Score score) {
  if (score.figuredBass.isEmpty) return null;
  final byId = {for (final f in score.figuredBass) f.noteId: f.figures};
  final body = StringBuffer();
  var any = false;
  for (final measure in score.measures) {
    for (final e in measure.elements) {
      if (e is! NoteElement && e is! RestElement) continue;
      final figs = e.id == null ? null : byId[e.id!];
      if (figs != null) any = true;
      body.write(figs == null
          ? 's${_dur(e.duration)} '
          : '<${figs.map(_lyFigure).join(' ')}>${_dur(e.duration)} ');
    }
  }
  if (!any) return null;
  return '  \\new FiguredBass \\figuremode {\n'
      '    ${body.toString().trimRight()}\n  }';
}

/// A figure in `\figuremode` spelling: the accidental after its number as
/// `+` (sharp, or the model's `+`), `-` (flat) or `!` (natural), `_` for an
/// accidental with no number, and `\\` for a slashed (raised) figure. The
/// model's `#`/`b`/`n` are not figure-mode syntax — `#` even starts Scheme.
String _lyFigure(String figure) {
  final digits = RegExp(r'\d+').firstMatch(figure)?.group(0) ?? '';
  final accidental = figure.contains(RegExp('[#♯+]'))
      ? '+'
      : figure.contains(RegExp('[b♭]'))
          ? '-'
          : figure.contains(RegExp('[n♮]'))
              ? '!'
              : '';
  final slash = figure.contains(r'\') ? r'\\' : '';
  if (digits.isEmpty) return accidental.isEmpty ? figure : '_$accidental';
  return '$digits$accidental$slash';
}

/// A chord in LilyPond's `\chordmode` spelling: `c4`, `a4:m7`, `g4/b`.
///
/// ⚠️ The DURATION belongs on the root, before the `:` — `a4:m7`, never
/// `a:m74`. Appending it after the quality glues it onto the modifier, which
/// then matches nothing and degrades to a bare major triad while the chord
/// also keeps the previous chord's length, so every later onset shifts.
///
/// ⚠️ The root's octave marks are its [ChordSymbol.voicingOctave], which is
/// what the reader takes them for: a chord track written low (`f,2/c`) is
/// conventional, and LilyPond plays it there. With no voicing octave the root
/// goes out bare, which LilyPond voices from middle C up, as the model does —
/// not in the octave the root pitch happens to hold, which sounded an octave
/// or two away from the model's chord.
String _lyChord(ChordSymbol c, String duration) {
  // No chord is a rest, which LilyPond's chord names print as "N.C.".
  if (c.quality == ChordSymbolKind.none) return 'r$duration';
  final mod = lilyChordMods(c);
  // The bass's octave is LilyPond's own (just below the root), so it goes
  // out bare.
  final bass = c.bass == null
      ? ''
      : '/${c.addedBass ? '+' : ''}'
          '${_pitch(Pitch(c.bass!.step, alter: c.bass!.alter, octave: 3))}';
  // A bare chord-mode root sounds from middle C up — the model's default
  // voicing; a stated voicing octave takes octave marks (`c,`).
  final root = Pitch(c.root.step,
      alter: c.root.alter, octave: (c.voicingOctave ?? 4) - 1);
  return '${_pitch(root)}$duration${mod.isEmpty ? '' : ':$mod'}$bass';
}

/// The voice index (0-3) each element id belongs to.
Map<String, int> _voiceOfElement(Score score) {
  final out = <String, int>{};
  for (final m in score.measures) {
    final voices = [m.elements, m.voice2, m.voice3, m.voice4];
    for (var vi = 0; vi < voices.length; vi++) {
      for (final e in voices[vi]) {
        if (e.id != null) out[e.id!] = vi;
      }
    }
  }
  return out;
}

/// Which voices carry lyrics.
///
/// ⚠️ `\addlyrics` attaches to the staff's FIRST voice, so lyrics sitting on
/// an inner voice had nowhere to go and were silently dropped — 109 of 160 in
/// one corpus vocal score, which is the ordinary case of two parts sharing a
/// staff. Naming the voices and using `\lyricsto` is the fix, and it is only
/// done when an inner voice actually has lyrics, so every other score's output
/// is unchanged.
Set<int> _lyricVoices(Score score) {
  final of = _voiceOfElement(score);
  return {for (final l in score.lyrics) of[l.elementId] ?? 0};
}

/// The LilyPond context name this writer gives voice [index].
String _voiceName(int index) => 'v$index';

String _lyricsBlocks(Score score) {
  final of = _voiceOfElement(score);
  final voices = _lyricVoices(score);
  // Only reach for named contexts when an inner voice needs one — a plain
  // one-voice song keeps its `\addlyrics` and its output byte for byte.
  final named = voices.any((v) => v > 0);
  final buf = StringBuffer();
  for (final voice in voices.toList()..sort()) {
    final byVerse = <int, Map<String, Lyric>>{};
    for (final l in score.lyrics) {
      if ((of[l.elementId] ?? 0) != voice) continue;
      (byVerse[l.verse] ??= {})[l.elementId] = l;
    }
    for (final verse in byVerse.keys.toList()..sort()) {
      final byId = byVerse[verse]!;
      final tokens = <String>[];
      for (final m in score.measures) {
        final elements = switch (voice) {
          0 => m.elements,
          1 => m.voice2,
          2 => m.voice3,
          _ => m.voice4,
        };
        for (final e in elements) {
          if (e is! NoteElement) continue;
          final l = e.id == null ? null : byId[e.id];
          if (l == null) {
            tokens.add('_');
          } else {
            String syllable = _lyString(l.text);
            if (l.hyphenToNext) {
              syllable += ' --';
            } else if (l.extender) {
              syllable += ' __';
            }
            tokens.add(syllable);
          }
        }
      }
      while (tokens.isNotEmpty && tokens.last == '_') {
        tokens.removeLast();
      }
      if (tokens.isEmpty) continue;
      if (named) {
        buf.writeln('  \\new Lyrics \\lyricsto "${_voiceName(voice)}" '
            '{ ${tokens.join(' ')} }');
      } else {
        buf.writeln('  \\addlyrics { ${tokens.join(' ')} }');
      }
    }
  }
  return buf.toString().trimRight();
}

/// A `\new Staff\with { instrumentName } { … }` block for one [score] — the
/// clef/key/meter/tempo prologue then the measures (with mid-score changes,
/// pickups, tuplets and a second voice). Shared by [scoreToLilyPond] (one
/// staff) and [multiPartToLilyPond] (one per part).
String _staffBlock(Score score, {String? nameOverride}) {
  // Voices are NAMED only when lyrics need to address one — `\lyricsto` has no
  // other way to reach an inner voice. Naming them unconditionally would churn
  // every multi-voice score's output for no gain.
  final nameVoices = _lyricVoices(score).any((v) => v > 0);
  // `\=N(` for any slur that overlaps another — LilyPond's numbered slurs.
  // Plain `(`/`)` cannot express two open at once. See [slurLevels].
  final levels = slurLevels(score);
  final slurStarts = <String, String>{};
  final slurEnds = <String, String>{};
  for (var i = 0; i < score.slurs.length; i++) {
    final s = score.slurs[i];
    final id = levels[i] == 0 ? '' : '\\=${levels[i]}';
    slurStarts[s.startId] = '${slurStarts[s.startId] ?? ''}$id(';
    slurEnds[s.endId] = '${slurEnds[s.endId] ?? ''}$id)';
  }
  // Dynamics and hairpins were emitted by NO other path — the model has carried
  // both since long before this writer, and every other codec round-trips them.
  final dynamics = {for (final d in score.dynamics) d.elementId: d};
  // Text marks (ABC's quoted `"Eb"` chord symbols land here). LilyPond writes
  // them on the note as `^"text"` above or `_"text"` below. 4,150 of the 10,000
  // held-control ABC files carry at least one and we dropped every one.
  // Every mark per note — one note may carry several.
  final annotations = <String, List<(String, bool)>>{};
  for (final a in score.annotations) {
    (annotations[a.elementId] ??= [])
        .add((a.text, a.placement == AnnotationPlacement.below));
  }
  final hairpinOpen = <String, HairpinType>{};
  final hairpinClose = <String>{};
  // ⚠️ A note may open a degenerate hairpin AND a real one — the corpus has
  // `292-292:crescendo` sitting on the same note as `292-293:diminuendo`. One
  // slot per id kept only the last, which BOTH lost a span and gave the
  // survivor the wrong direction. Degenerate spans are held per-note as a
  // LIST, separately from the at-most-one running hairpin.
  final hairpinDegenerate = <String, List<HairpinType>>{};
  for (final h in score.hairpins) {
    if (h.startId == h.endId) {
      (hairpinDegenerate[h.startId] ??= []).add(h.type);
    } else {
      hairpinOpen[h.startId] = h.type;
      hairpinClose.add(h.endId);
    }
  }
  final glissStarts = {for (final g in score.glissandos) g.startId};
  final pedalOn = {for (final p in score.pedals) p.startId};
  final pedalOff = {for (final p in score.pedals) p.endId};
  // `down` in the model means the notes are WRITTEN LOWER — an 8va bracket
  // ABOVE them — which is LilyPond's `#1`.
  final ottavaOpen = {
    for (final o in score.ottavas) o.startId: o.down ? 1 : -1
  };
  final ottavaClose = {for (final o in score.ottavas) o.endId};
  final trillOpen = {for (final t in score.trillExtensions) t.startId};
  final trillClose = {for (final t in score.trillExtensions) t.endId};
  final lvIds = {for (final l in score.laissezVibrer) l.noteId};
  final cueIds = score.cueNoteIds.toSet();
  final marks = _Marks(
    dynamics: dynamics,
    hairpinOpen: hairpinOpen,
    hairpinClose: hairpinClose,
    hairpinDegenerate: hairpinDegenerate,
    annotations: annotations,
    glissStarts: glissStarts,
    pedalOn: pedalOn,
    pedalOff: pedalOff,
    ottavaOpen: ottavaOpen,
    ottavaClose: ottavaClose,
    trillOpen: trillOpen,
    trillClose: trillClose,
    lvIds: lvIds,
    cueIds: cueIds,
  );
  final name = nameOverride ?? score.metadata.instrument;
  final staffWith =
      name == null ? '' : ' \\with { instrumentName = ${_lyString(name)} }';

  final body = StringBuffer();
  body.write('    ${_clef(score.clef)} ${_key(score.keySignature)} ');
  if (score.transposition case final t?) {
    // `\transposition <the pitch a written c' sounds as>` — LilyPond's own
    // spelling, which the reader maps back.
    var sounding = const Pitch(Step.c, octave: 4)
        .transposeBy(t.interval, descending: t.down);
    sounding = Pitch(sounding.step,
        alter: sounding.alter,
        octave: sounding.octave + (t.down ? -t.octaves : t.octaves));
    body.write('\\transposition ${_pitch(sounding)} ');
  }
  // A first bar's own meter is the opening one.
  final opening = score.measures.firstOrNull?.timeChange ?? score.timeSignature;
  if (opening != null) {
    body.write('${_time(opening)} ');
  }
  final openingTempo =
      score.measures.firstOrNull?.tempoChange == null ? score.tempo : null;
  if (openingTempo case final tempo?) {
    body.write('${_tempoMusic(tempo)} ');
  }

  // A section played more than twice is written `\repeat volta N { … }`,
  // the one spelling that carries the count: start bar → (end bar, count).
  // Only a plain one — an explicit start, no endings in or after it, no repeat
  // starting straight after — so the barline spelling covers the rest.
  final counted = _countedRepeats(score.measures);
  final countedEnds = {for (final (end, _) in counted.values) end};
  // A repeat opening the very first bar has no preceding barline to ride on.
  if (score.measures.isNotEmpty &&
      score.measures.first.startRepeat &&
      !counted.containsKey(0)) {
    body.write('\\bar ".|:" ');
  }
  var openVolta = false;
  // The bar length currently in force, so `Timing.measureLength` is emitted
  // only when it CHANGES.
  var runningLength = opening == null
      ? Fraction(4, 4)
      : Fraction(opening.beats, opening.beatUnit);
  for (var m = 0; m < score.measures.length; m++) {
    final measure = score.measures[m];
    if (counted[m] case (_, final times)) {
      body.write('\\repeat volta $times { ');
    }
    if (measure.timeChange != null) {
      runningLength =
          Fraction(measure.timeChange!.beats, measure.timeChange!.beatUnit);
    }
    // A volta bracket, as `\set Score.repeatCommands`. That is LilyPond's
    // explicit spelling and the only one that does not require restructuring
    // the music into `\repeat volta { … } \alternative { … }` — which a flat
    // measure list cannot always be folded back into. `#f` closes the bracket.
    //
    // The label names every pass ("1., 2.") or is the ending's own text, and
    // the reader takes the passes back from it. LilyPond draws a closing hook
    // only at a repeat sign or the final barline; an end that differs from
    // that is stated with an `edge-height` override on the bracket.
    final opens = voltaStartsAt(score.measures, m);
    if (openVolta && measure.volta == null) {
      body.write("\\set Score.repeatCommands = #'((volta #f)) ");
    }
    if (opens) {
      var last = m;
      while (!voltaEndsAt(score.measures, last)) {
        last++;
      }
      final open = score.measures[last].voltaOpenEnd;
      if (open == voltaHookedByBarline(score.measures, last)) {
        body.write('\\once \\override Score.VoltaBracket.edge-height = '
            "#'(2 . ${open ? 0 : 2}) ");
      }
      final label = (measure.voltaText ??
              measure.voltaPasses.map((n) => '$n.').join(', '))
          .replaceAll(r'\', r'\\')
          .replaceAll('"', r'\"');
      body.write("\\set Score.repeatCommands = #'("
          '${openVolta ? '(volta #f) ' : ''}(volta "$label")) ');
    }
    openVolta = measure.volta != null;
    if (m > 0) {
      if (measure.clefChange != null) {
        body.write('${_clef(measure.clefChange!)} ');
      }
      if (measure.keyChange != null) body.write('${_key(measure.keyChange!)} ');

      if (measure.timeChange != null) {
        body.write('${_time(measure.timeChange!)} ');
      }
    }
    // A navigation mark is a `\mark`. The TARGETS (segno, coda) are glyphs and
    // belong at the head of their bar; the instructions (D.C., D.S., Fine …)
    // are text and belong at its end. Both land in the same measure on the way
    // back, so the round trip is exact either way — but writing them in the
    // wrong place engraves a D.C. a bar early.
    final nav = measure.navigation;
    if (nav == NavigationMark.segno || nav == NavigationMark.coda) {
      final glyph = nav == NavigationMark.segno ? 'segno' : 'coda';
      body.write('\\mark \\markup { \\musicglyph #"scripts.$glyph" } ');
    }
    // ⚠️ AN OVER-FULL BAR. LilyPond derives barlines from durations plus the
    // meter, so it cannot hold a bar that exceeds its meter — and real early
    // music is full of them (3/2 written under 3/4). Left implicit, the reader
    // re-bars the piece and every bar after shifts: one 135-bar motet came
    // back with 152. `\set Timing.measureLength` is how LilyPond itself states
    // an irregular measure. Emitted only when the length CHANGES, so an
    // ordinary score's output is unchanged.
    var content = Fraction.zero;
    for (var vi = 0; vi < 4; vi++) {
      var t = Fraction.zero;
      for (var i = 0; i < measure.voiceAt(vi).length; i++) {
        t += measure.effectiveDurationAt(i, voice: vi);
      }
      if (t > content) content = t;
    }
    if (!measure.pickup) {
      // ⚠️ The bar's content is the LONGEST voice, not voice 1. Voice 1 need
      // not fill the bar when another voice does, and inferring the length
      // from it alone shortened every such measure — that cost 14 round trips
      // on MusicXML sources while the early-music ones gained.
      // Sounding lengths, tuplets counted: a bar of triplets (or of notes in
      // a `\scaleDurations`) is no longer than its meter.
      // ⚠️ Only an OVER-full bar needs this. An under-full one already
      // round-trips: our writer emits an explicit `|` after every measure and
      // the reader closes on it. Announcing a shorter length for those as well
      // is what regressed MusicXML.
      final want = content > runningLength ? content : runningLength;
      if (want != runningLength) {
        body.write('\\set Timing.measureLength = '
            '#(ly:make-moment ${want.numerator}/${want.denominator}) ');
        runningLength = want;
      }
    }
    if (measure.pickup) {
      final dur = _durationOf(measure.totalDuration);
      if (dur != null) body.write('\\partial $dur ');
    }
    if (measure.tempoChange case final tempo?) {
      body.write('${_tempoMusic(tempo)} ');
    }
    // Voices 2–4 (any non-empty) become parallel `<< {v1} \\ {v2} \\ … >>`
    // voices, each carrying its own tuplets (voiceAt index: voice2→1 … voice4→3).
    //
    // A `\\` branch is POSITIONAL, so an empty voice cannot simply be skipped:
    // dropping it moves every later voice up a slot, and a staff whose voice 2
    // is empty has its voice 3 read back as voice 2. Empty slots are written out
    // as `{ }` up to the last voice that HAS content — trailing ones would
    // invent voices the score does not have.
    final all = [
      (1, measure.voice2),
      (2, measure.voice3),
      (3, measure.voice4),
    ];
    var lastUsed = -1;
    for (var i = 0; i < all.length; i++) {
      if (all[i].$2.isNotEmpty) lastUsed = i;
    }
    final extra = <(int, List<MusicElement>)>[
      for (var i = 0; i <= lastUsed; i++) all[i],
    ];
    String music;
    if (extra.isEmpty) {
      music = _elements(measure.elements, slurStarts, slurEnds,
          measure.tupletsForVoice(0), marks,
          inlineClefs: measure.inlineClefs);
    } else {
      // Voice 1 gets ITS OWN spans, not every span in the measure. Passing
      // `measure.tuplets` here applied voice-2/3/4 spans to voice-1's element
      // indices: the wrong notes were wrapped in `\tuplet`, and because such a
      // span's endIndex is usually out of range for voice 1 the closing brace
      // was never emitted at all, producing malformed nesting that no longer
      // round-tripped.
      String wrap(int index, String body) => nameVoices
          ? '\\new Voice = "${_voiceName(index)}" { $body }'
          : '{ $body }';
      final voices = <String>[
        wrap(
            0,
            _elements(measure.elements, slurStarts, slurEnds,
                measure.tupletsForVoice(0), marks,
                inlineClefs: measure.inlineClefs)),
        for (final (vi, v) in extra)
          wrap(
              vi,
              _elements(
                  v, slurStarts, slurEnds, measure.tupletsForVoice(vi), marks)),
      ];
      music = '<< ${voices.join(' \\\\ ')} >>';
    }
    if (measure.inlineTempos.isNotEmpty) {
      if (music.isEmpty) {
        content = measure.actualDuration ?? runningLength;
        music = 's1*${content.numerator}/${content.denominator}';
      }
      // Schedule tempo events relative to the whole bar so a held note can
      // span a change without being split, even in a short or tupleted voice.
      final events = {
        for (final change in measure.inlineTempos) change.onset: change.tempo,
      };
      final onsets = events.keys.toList()..sort((a, b) => b.compareTo(a));
      for (final onset in onsets) {
        if (onset == Fraction.zero) {
          body.write('${_tempoMusic(events[onset]!)} ');
        } else if (onset > Fraction.zero && onset <= content) {
          music = '\\after 1*${onset.numerator}/${onset.denominator} '
              '{ ${_tempoMusic(events[onset]!)} } { $music }';
        }
      }
    }
    body.write('$music ');
    // A barcheck after EVERY measure, not just after a voice split. The reader
    // closes a bar either when it fills or on an explicit `|`, so without one
    // any measure that is not exactly full merges into the next: Brahms'
    // Schicksalslied is full of short bars and lost 61 of them on a round trip
    // through our own writer. It is also what LilyPond wants — it validates the
    // mark against its own bar counting.
    // The barline STYLE precedes the barcheck: `\bar "||" |`. LilyPond applies
    // a `\bar` to the bar line that follows it.
    //
    // Repeats ride the SAME `\bar`, and they win the slot over the style — the
    // writer emitted no repeat structure at all before this, so every
    // `startRepeat`/`endRepeat` was lost on export while the reader happily
    // read `\repeat volta`. A repeat that ENDS here and one that STARTS the
    // next bar combine into a single `:|.|:`.
    final endsRepeat = measure.endRepeat && !countedEnds.contains(m);
    final startsNext = m + 1 < score.measures.length &&
        score.measures[m + 1].startRepeat &&
        !counted.containsKey(m + 1);
    final bar = endsRepeat && startsNext
        ? ':|.|:'
        : endsRepeat
            ? ':|.'
            : startsNext
                ? '.|:'
                : _lyBarline[measure.barline];
    if (nav != null &&
        nav != NavigationMark.segno &&
        nav != NavigationMark.coda) {
      final label = SmuflGlyph.navigationLabel(nav);
      if (label != null) body.write('\\mark "$label" ');
    }
    if (bar != null) body.write('\\bar "$bar" ');
    // The section closes before its last barcheck, so the reader ends the
    // repeat on this bar rather than the next.
    if (countedEnds.contains(m)) body.write('} ');
    body.write('| ');
  }

  return '  \\new Staff$staffWith {\n${body.toString().trimRight()}\n  }';
}

/// A [multiPart] score → a LilyPond document whose `\score` holds a
/// `\new StaffGroup << … >>` with one `\new Staff` per part — so a full/
/// orchestral score typesets every instrument (unlike [scoreToLilyPond], which
/// writes one staff). Each part keeps its own clef/key/instrument name; header
/// metadata comes from the first part. [partNames] override the instrument
/// labels.
String multiPartToLilyPond(MultiPartScore multiPart,
    {List<String>? partNames}) {
  final starts = _pieceStarts(multiPart);
  if (starts.isNotEmpty) return _piecesToLilyPond(multiPart, starts, partNames);
  final parts = multiPart.parts;
  if (parts.isEmpty) {
    return scoreToLilyPond(Score(clef: Clef.treble, measures: const []));
  }
  if (parts.length == 1 && partNames == null) {
    return scoreToLilyPond(parts.first);
  }

  final meta = parts.first.metadata;
  final out = StringBuffer()..writeln('\\version "$_lilyVersion"');
  final header = [
    for (final (field, value) in [
      ('title', meta.title),
      ('composer', meta.composer),
      ('poet', meta.lyricist),
      ('copyright', meta.copyright),
    ])
      if (value != null) '  $field = ${_lyString(value)}',
  ];
  if (header.isNotEmpty) {
    out.writeln('\\header {\n${header.join('\n')}\n}');
  }
  out
    ..writeln('\\score {')
    ..writeln('  \\new StaffGroup <<');
  for (var p = 0; p < parts.length; p++) {
    final name = (partNames != null && p < partNames.length)
        ? partNames[p]
        : parts[p].metadata.instrument;

    final staffStr = _staffBlock(parts[p], nameOverride: name);
    if (parts[p].lyrics.isEmpty) {
      out.writeln(staffStr.split('\n').map((l) => '  $l').join('\n'));
    } else {
      out.writeln('  <<');
      out.writeln(staffStr.split('\n').map((l) => '    $l').join('\n'));
      out.writeln(
          _lyricsBlocks(parts[p]).split('\n').map((l) => '  $l').join('\n'));
      out.writeln('  >>');
    }
  }
  out
    ..writeln('  >>')
    ..writeln('  \\layout { }')
    ..writeln('}');
  return out.toString();
}

/// The bars at which [doc] can be written as a new piece, a `\markup` of
/// its text frame before it: frames after the first bar where nothing
/// crosses — no tie, no span (slur, hairpin, ottava, trill, glissando,
/// portamento, pedal, beam) and no repeat. A frame elsewhere is dropped.
List<int> _pieceStarts(MultiPartScore doc) {
  if (doc.textFrames.isEmpty) return const [];
  final count = doc.measureCount;
  final starts = <int>[];
  for (final bar in doc.textFrames.keys.toList()..sort()) {
    if (bar <= 0 || bar >= count) continue;
    if (doc.parts.every((part) => _splits(part, bar))) starts.add(bar);
  }
  return starts;
}

/// Whether nothing in [score] crosses from bar `bar - 1` into [bar].
bool _splits(Score score, int bar) {
  if (bar >= score.measures.length) return false;
  final barOf = <String, int>{};
  for (final (m, measure) in score.measures.indexed) {
    for (final e in measure.voices.expand((v) => v)) {
      if (e.id != null) barOf[e.id!] = m;
    }
  }
  final before = score.measures[bar - 1];
  for (final voice in before.voices) {
    if (voice.lastOrNull case final NoteElement last
        when last.tieToNext || last.tiedPitches.isNotEmpty) {
      return false;
    }
  }
  final spans = <(String, String)>[
    for (final x in score.slurs) (x.startId, x.endId),
    for (final x in score.hairpins) (x.startId, x.endId),
    for (final x in score.ottavas) (x.startId, x.endId),
    for (final x in score.trillExtensions) (x.startId, x.endId),
    for (final x in score.glissandos) (x.startId, x.endId),
    for (final x in score.portamentos) (x.startId, x.endId),
    for (final x in score.pedals) (x.startId, x.endId),
    for (final x in score.beamSpans) (x.startId, x.endId),
    for (final x in score.crossMeasureBeams) (x.startId, x.endId),
  ];
  for (final (a, b) in spans) {
    final from = barOf[a], to = barOf[b];
    if (from != null && to != null && from < bar && to >= bar) return false;
  }
  // A repeat open across the split, or one that goes back past it.
  var open = false;
  for (final (m, measure) in score.measures.indexed) {
    if (m == bar && open) return false;
    if (measure.startRepeat) open = true;
    if (measure.endRepeat) {
      if (m >= bar && !open) return false;
      open = false;
    }
    // Nor may a piece open on an ending.
    if (m == bar && measure.voltaPasses.isNotEmpty) return false;
  }
  return true;
}

/// [doc] as one `\score` per stretch between [starts], each after a
/// top-level `\markup` for the frame that opens it (one per line).
String _piecesToLilyPond(
    MultiPartScore doc, List<int> starts, List<String>? partNames) {
  final bounds = [0, ...starts, doc.measureCount];
  final out = StringBuffer();
  for (var k = 0; k + 1 < bounds.length; k++) {
    final piece = MultiPartScore(
      [for (final p in doc.parts) _barsOf(p, bounds[k], bounds[k + 1])],
      brackets: doc.brackets,
      barlineGroups: doc.barlineGroups,
      partialParts: doc.partialParts,
      cutawayParts: doc.cutawayParts,
      cueParts: doc.cueParts,
      crossStaffChords: doc.crossStaffChords,
    );
    var text = multiPartToLilyPond(piece, partNames: partNames);
    if (k > 0) {
      // The version and the header belong to the file, written once.
      text = text.replaceFirst(RegExp(r'^\\version[^\n]*\n'), '').replaceFirst(
          RegExp(r'^\\header \{\n[\s\S]*?\n\}\n', multiLine: true), '');
      for (final line in doc.textFrames[bounds[k]]!.text.split('\n')) {
        if (line.trim().isEmpty) continue;
        out.writeln('\\markup { ${_lyString(line.trim())} }');
      }
    }
    out.write(text);
  }
  return out.toString();
}

/// Bars [start]..[end] of [score] as a score of their own, opening in the
/// key, meter, clef and tempo in force at [start].
Score _barsOf(Score score, int start, int end) {
  var key = score.keySignature;
  var meter = score.timeSignature;
  var clef = score.clef;
  var tempo = score.tempo;
  for (final m in score.measures.take(start)) {
    key = m.keyChange ?? key;
    meter = m.timeChange ?? meter;
    clef = m.clefChange ?? clef;
    tempo = m.tempoChange ?? tempo;
    for (final c in m.inlineClefs) {
      clef = c.clef;
    }
  }
  return score.copyWith(
    measures: score.measures.sublist(start, end),
    keySignature: key,
    timeSignature: meter,
    clef: clef,
    tempo: tempo,
  );
}

/// [mark] as written after its note: `\p`, or for a worded dynamic a
/// `make-dynamic-script` whose dynamic letters are in the dynamics font and
/// other words in italic — `-#(make-dynamic-script (markup #:normal-text
/// #:italic "poco" #:dynamic "f"))`.
String _lilyDynamicMark(DynamicMarking mark) {
  final text = mark.text;
  if (text == null) {
    return '${mark.above ? '^' : ''}\\${_lilyDynamic(mark.level)}';
  }
  final dir = mark.above ? '^' : '-';
  final words = text.split(' ').where((w) => w.isNotEmpty).toList();
  bool letters(String w) => RegExp(r'^[pmfrszn]+$').hasMatch(w);
  if (words.every(letters)) {
    return '$dir#(make-dynamic-script ${_lyString(words.join(' '))})';
  }
  final parts = [
    for (final w in words)
      letters(w)
          ? '#:dynamic ${_lyString(w)}'
          : '#:normal-text #:italic ${_lyString(w)}',
  ];
  return '$dir#(make-dynamic-script (markup ${parts.join(' ')}))';
}

/// A LilyPond double-quoted string literal (backslashes and quotes escaped).
String _lyString(String text) =>
    '"${text.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

String _clef(Clef clef) => '\\clef ${_clefNames[clef]}';

String _tempoMusic(Tempo tempo) {
  final beat = '${_durValues[tempo.beatUnit]}${'.' * tempo.dots}';
  // Use integer beat counts accepted by LilyPond 2.24 and later.
  final bpm = tempo.bpm.round();
  final command = '\\tempo $beat = ${bpm < 1 ? 1 : bpm}';
  return tempo.printed ? command : '\\once \\omit Score.MetronomeMark $command';
}

String _key(KeySignature key) => '\\key ${_keyTonics[key.fifths]} \\major';

String _time(TimeSignature time) {
  // 4/4 and 2/2 render as C / cut-C by LilyPond default; force numerals
  // otherwise so a numeric 4/4 doesn't come out as the C symbol.
  //
  // ⚠️ Both directions must be EXPLICIT, because `\numericTimeSignature` is
  // sticky: a numeric section followed by a common-time one would keep drawing
  // numerals if the second said nothing.
  final numeric = time.symbol == TimeSymbol.numeric
      ? '\\numericTimeSignature '
      : '\\defaultTimeSignature ';
  final beats = time.components?.reduce((a, b) => a + b) ?? time.beats;
  return '$numeric\\time $beats/${time.beatUnit}';
}

/// The id-keyed marks a note may carry beyond its own fields.
class _Marks {
  /// ⚠️ NAMED, deliberately. Half of these are `Set<String>` and they come in
  /// same-typed PAIRS — `pedalOn`/`pedalOff`, `trillOpen`/`trillClose`,
  /// `ottavaOpen`/`ottavaClose`. Positionally, transposing a pair compiles
  /// cleanly and silently swaps the two ends of every span.
  const _Marks({
    required this.dynamics,
    required this.hairpinOpen,
    required this.hairpinClose,
    required this.hairpinDegenerate,
    required this.annotations,
    required this.glissStarts,
    required this.pedalOn,
    required this.pedalOff,
    required this.ottavaOpen,
    required this.ottavaClose,
    required this.trillOpen,
    required this.trillClose,
    required this.lvIds,
    required this.cueIds,
  });
  final Map<String, DynamicMarking> dynamics;
  final Map<String, HairpinType> hairpinOpen;
  final Set<String> hairpinClose;

  /// Hairpins that both START and END on a note — see the ordering note above.
  final Map<String, List<HairpinType>> hairpinDegenerate;
  final Map<String, List<(String, bool)>> annotations;

  /// Notes a glissando starts FROM. LilyPond marks only the departure note —
  /// `c4\glissando d4` — because the line always runs to the next one.
  final Set<String> glissStarts;

  /// Pedal down / up, written `c4\sustainOn` and `c4\sustainOff`.
  final Set<String> pedalOn;
  final Set<String> pedalOff;

  /// `\ottava #N` by the note the span starts on, and the notes it ends on.
  ///
  /// ⚠️ Unlike every other mark here, the OPENING one is a PREFIX: `\ottava #1`
  /// applies from the note that FOLLOWS it, so appending it after the start
  /// note would shift the whole bracket one note late. The closing `\ottava #0`
  /// is an ordinary suffix.
  final Map<String, int> ottavaOpen;
  final Set<String> ottavaClose;

  /// Extended trills: `c4\startTrillSpan … d4\stopTrillSpan`.
  final Set<String> trillOpen;
  final Set<String> trillClose;

  /// Let-ring: `c4\laissezVibrer`.
  final Set<String> lvIds;

  /// Notes drawn SMALL — `\tweak font-size #-3`.
  ///
  /// The model defines a cue note as one whose head, stem, flag and dots are
  /// at a reduced SCALE, so `font-size` is the exact encoding rather than an
  /// approximation. LilyPond's `\cueDuring` is a different thing — it quotes
  /// another voice, which a flat measure list cannot produce — and reaching
  /// for that was why this looked unwritable.
  final Set<String> cueIds;

  /// What goes BEFORE the note rather than after it.
  String prefixFor(String? id) => id != null && ottavaOpen.containsKey(id)
      ? '\\ottava #${ottavaOpen[id]} '
      : '';

  /// LilyPond writes these AFTER the note: `c4\p`, `c4\<`, `c4\!`.
  String forId(String? id) {
    if (id == null) return '';
    final buf = StringBuffer();
    if (dynamics[id] case final mark?) {
      buf.write(_lilyDynamicMark(mark));
    }
    // ⚠️ CLOSE BEFORE OPEN. `\!` terminates the hairpin currently running, so
    // on a note that ends one and starts the next — ordinary in a phrase
    // shaped `<` then `>` — emitting `\>\!` opened a new hairpin and killed it
    // on the spot, while the one that should have ended there was left
    // dangling and lost. `\!\>` says what is meant.
    //
    // ⚠️ The exception is a span that starts AND ends on the SAME note. Close
    // before open is the rule for two DIFFERENT spans meeting; for one span on
    // one note it is exactly backwards — `\!\>` closed nothing and then left
    // a hairpin open forever, so the span was dropped. It has to be `\>\!`.
    // The running hairpin closes FIRST, then each degenerate span opens and
    // closes on the spot, then the next running one opens. LilyPond allows one
    // hairpin at a time, and that order keeps every span unambiguous.
    if (hairpinClose.contains(id)) buf.write(r'\!');
    for (final type in hairpinDegenerate[id] ?? const <HairpinType>[]) {
      buf.write(type == HairpinType.crescendo ? r'\<' : r'\>');
      buf.write(r'\!');
    }
    if (hairpinOpen[id] case final type?) {
      buf.write(type == HairpinType.crescendo ? r'\<' : r'\>');
    }
    if (glissStarts.contains(id)) buf.write(r'\glissando');
    if (pedalOn.contains(id)) buf.write(r'\sustainOn');
    if (pedalOff.contains(id)) buf.write(r'\sustainOff');
    if (ottavaClose.contains(id)) buf.write(r' \ottava #0');
    if (trillOpen.contains(id)) buf.write(r'\startTrillSpan');
    if (trillClose.contains(id)) buf.write(r'\stopTrillSpan');
    if (lvIds.contains(id)) buf.write(r'\laissezVibrer');
    for (final (text, below) in annotations[id] ?? const <(String, bool)>[]) {
      // A `"` inside the mark would close the string early, the same trap as
      // the ABC annotation delimiter.
      final safe = text.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
      buf.write('${below ? '_' : '^'}"$safe"');
    }
    return buf.toString();
  }
}

String _elements(List<MusicElement> elements, Map<String, String> slurStarts,
    Map<String, String> slurEnds, List<TupletSpan> tuplets, _Marks marks,
    {List<InlineClefChange> inlineClefs = const []}) {
  final parts = <String>[];
  // A MID-BAR clef is a `\clef` between notes at its own onset; emitting it at
  // the barline re-clefs every note before it.
  // // ⚠️ REACHED-OR-PASSED, not an exact match. An inline clef's onset is a
  // position in the BAR, and it need not coincide with a boundary in THIS
  // voice — a piano score whose left hand crosses staves puts clefs at 3/8
  // and 1/8 while voice 1 holds longer notes. Requiring equality dropped 22
  // of 37 clef changes in one corpus file, identically in every format.
  final pendingClefs = [...inlineClefs]
    ..sort((a, b) => a.onset.compareTo(b.onset));
  var at = Fraction.zero;
  for (var i = 0; i < elements.length; i++) {
    while (pendingClefs.isNotEmpty && !(at < pendingClefs.first.onset)) {
      parts.add(_clef(pendingClefs.removeAt(0).clef));
    }
    // At the time it sounds: a triplet eighth is a twelfth.
    var length = elements[i].duration.toFraction();
    for (final t in tuplets) {
      if (t.contains(i)) length = length * Fraction(t.normal, t.actual);
    }
    at = at + length;
    // Outermost first, so a nested group opens inside its enclosing one. A
    // hidden span prints no bracket: it is a `\scaleDurations`.
    for (final t in TupletSpan.outermostFirst(tuplets)) {
      if (t.startIndex != i) continue;
      parts.add(t.hidden
          ? '\\scaleDurations ${t.normal}/${t.actual} {'
          : '\\tuplet ${t.actual}/${t.normal} {');
    }
    parts.add(_element(elements[i], slurStarts, slurEnds, marks));
    for (final t in tuplets) {
      if (t.endIndex == i) parts.add('}');
    }
  }
  // ⚠️ A clef at the bar's END onset sits PAST the last element, so the loop
  // never reaches it — that is where kern puts a `*clef` announced at the end
  // of a measure, and it was 22 of 37 in one file.
  for (final ic in pendingClefs) {
    parts.add(_clef(ic.clef));
  }
  return parts.join(' ');
}

String _element(MusicElement element, Map<String, String> slurStarts,
    Map<String, String> slurEnds, _Marks marks) {
  // LilyPond slurs are `(`/`)` appended after the note: `c4( d e f)`.
  final id = element.id;
  // ⚠️ CLOSE BEFORE OPEN, exactly as for hairpins. A note that ends one slur
  // and starts the next is `e)(` — writing `()` opens a slur and closes it on
  // the spot while the one that should have ended there dangles and is lost.
  final slur = (slurEnds[id] ?? '') + (slurStarts[id] ?? '');
  final extra = marks.forId(id);
  final pre = marks.prefixFor(id);
  if (element is RestElement) {
    final kind = element.hidden ? 's' : 'r';
    return '$pre' '$kind${_dur(element.duration)}$slur$extra';
  }
  final note = element as NoteElement;
  // ⚠️ A note that STARTS a trill extension must not also emit `\trill`:
  // `\startTrillSpan` already draws the "tr" and the wavy line, so both would
  // print the sign twice. An extended trill is the span alone — the same
  // convention the MusicXML and MEI readers apply.
  final ornament =
      id != null && marks.trillOpen.contains(id) ? null : note.ornament;
  final noteMarks = '${_artic(note.articulations)}${_ornament(ornament)}'
      // The thumb is LilyPond's `\thumb`, after the digits: written as a
      // digit, `--1`, it read back as a tenuto.
      '${[
    for (final f in note.fingerings)
      if (f != kFingeringThumb) '-$f',
    for (final f in note.fingerings)
      if (f == kFingeringThumb) r'\thumb',
  ].join()}'
      // `\arpeggio` follows the chord; the arrow direction is a context
      // property set just before it.
      '${note.arpeggio == null ? '' : '\\arpeggio'}';
  // A tremolo is a duration SUFFIX in LilyPond (`c4:32`), not a script: the
  // number is the subdivision it is beamed at, which is 2^(2+slashes).
  // Flutter-tonguing: its strokes (three by default), marked "flz.".
  final strokes = note.tremolo ?? (note.flutterTongue ? 3 : null);
  final trem = strokes == null
      ? ''
      : ':${4 << strokes}${note.flutterTongue ? '^"flz."' : ''}';
  // The notehead style is a `\tweak` PREFIX on the note.
  final headTweak = _lyHead[note.notehead] == null
      ? ''
      : "\\tweak NoteHead.style #'${_lyHead[note.notehead]} ";
  final cueTweak =
      marks.cueIds.contains(note.id) ? '\\tweak font-size #-3 ' : '';
  final arpDir = note.arpeggio == null
      ? ''
      : (note.arpeggio == Arpeggio.down
          ? '\\arpeggioArrowDown '
          : '\\arpeggioArrowUp ');
  // Grace notes prefix the principal, as `\acciaccatura`/`\appoggiatura`.
  final grace = note.graceNotes.isEmpty ? '' : _grace(note);
  // A tie from a grace that is not the last one reaches the principal only
  // while ties wait for their pitch: `tieWaitForNote` is set around it.
  final waits = [
    for (var g = 0; g < note.graceNotes.length - 1; g++)
      if (note.graceTiesInto(g)) g,
  ].isNotEmpty;
  final waitOn = waits ? '\\set tieWaitForNote = ##t ' : '';
  final waitOff = waits ? ' \\set tieWaitForNote = ##f' : '';
  // `!` forces the accidental to print. It belongs between the octave marks
  // and the duration.
  final forced = note.showAccidental == true ? '!' : '';
  if (note.pitches.length == 1) {
    final pitch = note.pitches.single;
    final tie = note.tiesPitchToNext(pitch) ? '~' : '';
    return '$pre$waitOn$arpDir$cueTweak$headTweak$grace'
        '${_notePitch(pitch, forced)}'
        '${_dur(note.duration)}$trem$noteMarks$tie$slur$extra$waitOff';
  }
  final tie = note.tieToNext ? '~' : '';
  final inner = note.pitches.map((p) {
    final pitchTie = !note.tieToNext && note.tiedPitches.contains(p) ? '~' : '';
    return '${_notePitch(p, forced)}$pitchTie';
  }).join(' ');
  return '$pre$waitOn$arpDir$cueTweak$headTweak$grace<$inner>'
      '${_dur(note.duration)}$trem$noteMarks$tie$slur$extra$waitOff';
}

/// The LilyPond grace-note prefix for [note], written as small eighths.
String _grace(NoteElement note) {
  // `~` on a grace tied into the principal (NoteElement.graceTiesToMain).
  final notes = [
    for (var g = 0; g < note.graceNotes.length; g++)
      '${_notePitch(note.graceNotes[g], '')}8'
          '${note.graceTiesInto(g) ? '~' : ''}',
  ].join(' ');
  final cmd = note.graceStyle == GraceStyle.appoggiatura
      ? '\\appoggiatura'
      : '\\acciaccatura';
  // ⚠️ A multi-note grace used to fall back to a plain `\grace { … }`, on the
  // stated grounds that LilyPond has no multi-note slashed grace. It does:
  // both commands take a MUSIC EXPRESSION, so `\acciaccatura { g16 f }` is
  // exactly the documented spelling — and the fallback silently turned every
  // multi-note appoggiatura into an acciaccatura, since `\grace` carries no
  // style of its own.
  if (note.graceNotes.length == 1) return '$cmd $notes ';
  return '$cmd { $notes } ';
}

/// LilyPond ornament script appended to a note.
String _ornament(Ornament? ornament) => switch (ornament) {
      Ornament.trill => '\\trill',
      Ornament.shortTrill => '\\prall',
      Ornament.mordent => '\\mordent',
      Ornament.turn => '\\turn',
      Ornament.invertedTurn => '\\reverseturn',
      Ornament.haydn => '\\haydnturn',
      // LilyPond has no schleifer or vertical turn script; they are dropped
      // rather than written as a different ornament.
      Ornament.schleifer || Ornament.verticalTurn => '',
      // LilyPond has no built-in trill-with-accidental; fall back to a trill.
      Ornament.trillSharp ||
      Ornament.trillFlat ||
      Ornament.trillNatural =>
        '\\trill',
      null => '',
    };

/// LilyPond articulation scripts appended to a note.
String _artic(Set<Articulation> a) {
  final b = StringBuffer();
  if (a.contains(Articulation.staccato)) b.write('-.');
  if (a.contains(Articulation.tenuto)) b.write('--');
  if (a.contains(Articulation.accent)) b.write('->');
  if (a.contains(Articulation.marcato)) b.write('-^');
  if (a.contains(Articulation.fermata)) b.write('\\fermata');
  if (a.contains(Articulation.upBow)) b.write('\\upbow');
  if (a.contains(Articulation.downBow)) b.write('\\downbow');
  if (a.contains(Articulation.staccatissimo)) b.write('\\staccatissimo');
  if (a.contains(Articulation.softAccent)) b.write('\\espressivo');
  if (a.contains(Articulation.snapPizzicato)) b.write('\\snappizzicato');
  if (a.contains(Articulation.stopped)) b.write('\\stopped');
  if (a.contains(Articulation.open)) b.write('\\open');
  if (a.contains(Articulation.harmonic)) b.write('\\flageolet');
  // LilyPond has no built-in script for spiccato, stress, unstress or double/
  // triple tonguing; those are dropped.
  // `\breathe` is a standalone music event, not a note script — it follows the
  // note rather than attaching to it, which is exactly where a breath belongs.
  if (a.contains(Articulation.breath)) b.write(' \\breathe');
  return b.toString();
}

String _dur(NoteDuration duration) =>
    '${_durValues[duration.base]}${'.' * duration.dots}';

String _pitch(Pitch pitch) {
  const accid = {1: 'is', 2: 'isis', -1: 'es', -2: 'eses', 0: ''};
  final marks =
      pitch.octave >= 3 ? "'" * (pitch.octave - 3) : ',' * (3 - pitch.octave);
  // A quarter tone has its own suffix (`cih`, `ceh`, `cisih`, `ceseh`).
  final suffix = switch (pitch.microtone) {
    MicrotonalAccidental.halfSharp => 'ih',
    MicrotonalAccidental.halfFlat => 'eh',
    MicrotonalAccidental.sesquiSharp => 'isih',
    MicrotonalAccidental.sesquiFlat => 'eseh',
    null => accid[pitch.alter],
  };
  return '${pitch.step.name}$suffix$marks';
}

/// [pitch] as a note's pitch, with [forced] (`!` or nothing) after it. A
/// fine offset ([Pitch.cents]) is a Scheme pitch, `$(ly:make-pitch 0 0
/// 7/100)`, its alteration in whole tones. A pitch with one, or with a sign
/// of its own ([Pitch.accidentalGlyph]), has its accidental drawn as that
/// SMuFL sign (the standard or quarter-tone one for a bare offset), which
/// needs a SMuFL font named Bravura where the file is engraved.
String _notePitch(Pitch pitch, String forced) {
  final glyph = pitch.accidentalGlyph ??
      pitch.microtone?.defaultGlyph ??
      SmuflGlyph.accidentalFor(pitch.alter);
  final code = smuflCodepoints[glyph]?.runes.first;
  if ((pitch.cents == 0 && pitch.accidentalGlyph == null) || code == null) {
    return '${_pitch(pitch)}$forced';
  }
  final hex = code.toRadixString(16).toUpperCase();
  final sign = '\\tweak Accidental.stencil #ly:text-interface::print '
      '\\tweak Accidental.text \\markup '
      '\\override #\'(font-name . "Bravura") \\char ##x$hex ';
  if (pitch.cents == 0) return '$sign${_pitch(pitch)}!';
  final cents = pitch.alter * 100 + pitch.centsOffset;
  final whole = cents.gcd(200);
  final alteration =
      whole == 200 ? '${cents ~/ 200}' : '${cents ~/ whole}/${200 ~/ whole}';
  return '$sign\$(ly:make-pitch ${pitch.octave - 4} ${pitch.step.index} '
      '$alteration)!';
}

/// A whole-note fraction as a single LilyPond duration, or null if it is not
/// one plain base(+dots) value (e.g. a 5/4 pickup).
String? _durationOf(Fraction fraction) {
  for (final base in DurationBase.values) {
    final (bn, bd) = base.wholeValue;
    for (var dots = 0; dots <= 2; dots++) {
      final mulN = (1 << (dots + 1)) - 1;
      final mulD = 1 << dots;
      if (bn * mulN * fraction.denominator == fraction.numerator * bd * mulD) {
        return '${_durValues[base]}${'.' * dots}';
      }
    }
  }
  return null;
}

/// The model's barline styles in LilyPond's `\bar` vocabulary. `normal` writes
/// nothing, so an ordinary bar stays byte-identical.
const Map<BarlineStyle, String?> _lyBarline = {
  BarlineStyle.normal: null,
  BarlineStyle.doubleBar: '||',
  BarlineStyle.finalBar: '|.',
  BarlineStyle.heavy: '.',
  BarlineStyle.dashed: '!',
  BarlineStyle.dotted: ';',
  BarlineStyle.tick: "'",
  BarlineStyle.short: ',',
  BarlineStyle.reverseFinal: '.|',
  BarlineStyle.none: '',
};

/// The model's notehead shapes as LilyPond `NoteHead.style` values.
const Map<NoteheadShape, String?> _lyHead = {
  NoteheadShape.normal: null,
  NoteheadShape.x: 'cross',
  NoteheadShape.diamond: 'diamond',
  NoteheadShape.triangleUp: 'triangle',
  NoteheadShape.slash: 'slash',
  NoteheadShape.circleX: 'xcircle',
};

/// The sections of [measures] played more than twice that `\repeat volta`
/// can hold: start bar → (end bar, play count).
Map<int, (int, int)> _countedRepeats(List<Measure> measures) {
  final out = <int, (int, int)>{};
  for (var end = 0; end < measures.length; end++) {
    final times = measures[end].repeatTimes;
    if (!measures[end].endRepeat || times == null) continue;
    var start = end;
    while (start >= 0 && !measures[start].startRepeat) {
      if (start < end && measures[start].endRepeat) break;
      start--;
    }
    if (start < 0 || !measures[start].startRepeat) continue;
    final plain = [
      for (var k = start; k <= end; k++) measures[k],
    ].every((m) => m.volta == null);
    final after = end + 1 < measures.length ? measures[end + 1] : null;
    if (plain && after?.volta == null && !(after?.startRepeat ?? false)) {
      out[start] = (end, times);
    }
  }
  return out;
}
