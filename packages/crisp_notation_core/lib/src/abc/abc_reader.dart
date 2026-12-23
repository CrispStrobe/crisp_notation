/// ABC notation import.
///
/// ABC is a plain-text music format widespread for folk and traditional tunes.
/// This reads a broad slice of ABC 2.1 into a crisp_notation [Score] (pure Dart,
/// web-safe): the `M`/`L`/`K` header, then a tune body of pitched notes
/// (accidentals from the key + in-measure state, quarter-tone microtones
/// `^/`/`_3/2`, octave marks, `L`-relative and fractional lengths), rests
/// (`x` invisible), `y` spacers, chords, broken rhythm (`>`/`<`), ties,
/// tuplets, slurs, grace notes (incl. `{/…}`), decorations (`!…!` and shorthand
/// `. ~ H L T M P u v` → articulations / ornaments / dynamics / bowing),
/// navigation (`!segno!`/`!D.C.!`/`!D.S.!`/`!fine!`…), quoted `"C"`/positioned `"^…"`
/// annotations, bar lines (repeats, double/final, variant endings `|1`/`[2`),
/// multi-measure rests (`Z`), inline fields (`[K:…]`/`[M:…]`/`[L:…]`), `w:`
/// lyrics and `s:` symbol lines (chord symbols / dynamics / decorations aligned
/// to the notes), `Q:` tempo and `P:` part labels (as annotations), `U:`
/// redefinable symbols and `m:` macros (expanded while reading), and line
/// continuation (`\`).
///
/// Multi-voice tunes (`V:`) import each voice as its own staff via
/// [staffSystemFromAbc] (one aligned system); [scoreFromAbc] takes the first
/// voice. `Q:`/`P:` and unmodeled decorations are skipped so real tunes still
/// import. PLAN.md tracks the full ABC coverage toward abcjs parity.
library;

import '../internal/staff_tempos.dart';
import '../internal/tuplets.dart';
import '../internal/util.dart';
import '../internal/volta.dart';
import '../layout/multi_part.dart';
import '../layout/staff_system.dart';
import '../model/element.dart';
import '../model/measure.dart';
import '../model/score.dart';
import '../theory/chord_name.dart';
import '../theory/clef.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';
import '../theory/key_signature.dart';
import '../theory/pitch.dart';
import '../theory/tempo.dart';
import '../theory/time_signature.dart';
import 'abc_tempo.dart';

/// [line] with any `%` comment removed.
///
/// `%` starts a comment only OUTSIDE a quoted string. Splitting on the first one
/// truncates an annotation containing a percent sign — and takes its closing
/// quote with it, so the string never closes and the rest of the tune is
/// swallowed.
String _stripComment(String line) {
  var inString = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == r'\' && i + 1 < line.length) {
      i++;
      continue;
    }
    if (c == '"') {
      inString = !inString;
      continue;
    }
    if (c == '%' && !inString) return line.substring(0, i);
  }
  return line;
}

/// Parses an ABC tune [abc] into a [Score] (the first tune, first voice if
/// several). For multi-voice tunes rendered as a system, see
/// [staffSystemFromAbc].
///
/// Throws [FormatException] if no tune body / `K:` field is found.
/// [tune] selects which tune of a TUNEBOOK to read (0 = the first). 30% of a
/// real ABC corpus holds more than one, so a caller that wants them all —
/// an ingest splitting a book into rows, say — walks `0 ..< abcTuneCount()`.
Score scoreFromAbc(String abc, {int tune = 0}) {
  final t = _collectTune(abc, tune: tune);
  // A declared but empty voice can precede the staff with pitched music.
  final scores = t.buildScores();
  for (final score in scores) {
    final hasNotes = score.measures
        .any((m) => m.elements.whereType<NoteElement>().isNotEmpty);
    if (hasNotes) return score;
  }
  return scores.first;
}

/// Parses an ABC tune [abc] into a [StaffSystem] — one notation staff per `V:`
/// voice, top to bottom in declaration order, aligned as a system. A
/// single-voice tune yields a one-staff system. Each voice keeps its own clef
/// (from `V:… clef=…` or the `K:` header) and lyrics; element ids are prefixed
/// per voice so they stay unique across staves.
///
/// Voices with fewer bars than the longest (an imperfect encoding) are padded
/// with trailing full-measure rests so the system still aligns and renders
/// rather than failing.
///
/// Throws [FormatException] if no tune body / `K:` field is found.
StaffSystem staffSystemFromAbc(String abc) {
  final tune = _collectTune(abc);
  final scores = tune.buildScores();
  var maxBars = 0;
  for (final score in scores) {
    if (score.measures.length > maxBars) maxBars = score.measures.length;
  }
  return StaffSystem([
    for (var i = 0; i < scores.length; i++) _padToBars(scores[i], maxBars, i),
  ]);
}

/// Imports an ABC tune straight into a paginating [MultiPartScore] — its voices
/// line-break together into aligned systems and paginate (feed it to
/// `layoutMultiPartPages` / `MultiPartView`).
MultiPartScore multiPartScoreFromAbc(String abc) =>
    MultiPartScore.fromStaffSystem(staffSystemFromAbc(abc));

/// [score] extended to [bars] measures with trailing full-measure (whole) rests
/// (ids prefixed for voice [voiceIndex]), or unchanged if already long enough.
Score _padToBars(Score score, int bars, int voiceIndex) {
  if (score.measures.length >= bars) return score;
  final measures = [
    ...score.measures,
    for (var p = score.measures.length; p < bars; p++)
      Measure([RestElement(NoteDuration.whole, id: 'v${voiceIndex}pad$p')]),
  ];
  return score.copyWith(measures: measures);
}

/// Accumulates a tune's shared header (`M`/`L`/`K`) and its per-voice bodies,
/// clefs, and lyric lines, so both [scoreFromAbc] and [staffSystemFromAbc] can
/// build [Score]s from the same parse.
class _Tune {
  final TimeSignature? meter;
  final Fraction unit;
  final KeySignature key;
  final Clef headerClef;

  /// Header `Q:` tempo, rendered above the first note of the top voice.
  final String? tempo;

  /// The same `Q:` as a structured metronome mark for layout and playback.
  final Tempo? tempoMark;

  /// Voice ids in declaration order (at least one — an implicit voice when the
  /// tune has no `V:` field at all).
  final List<String> order;
  final Map<String, Clef> clefs;
  final Map<String, String> voiceNames;
  final Map<String, KeySignature> voiceKeys;
  final Map<String, TimeSignature?> voiceMeters;
  final Map<String, StringBuffer> bodies;

  /// Each voice's `w:` lines with their verse and body source range.
  final Map<String, List<(int, int, int, String)>> lyrics;

  /// Per-voice `s:` symbol lines (decorations / chord symbols aligned to notes).
  final Map<String, List<String>> symbols;

  /// `T:` title and `C:` composer. ABC allows several `T:` lines (title then
  /// subtitles); the FIRST is the title, which is what a library listing wants.
  final String? title;
  final String? composer;

  /// `W:` verse text — words printed after the tune, not aligned to notes.
  final List<String> words;

  /// Header `U:` definitions: a symbol character → the decoration it stands
  /// for (`''` for `!nil!`). Body `U:` lines travel in the body as `[U:…]`.
  final Map<String, String> userSymbols;

  /// The header `P:` play order, expanded (`P:(AB)2C` → A B A B C).
  final List<String> sectionOrder;

  _Tune(
    this.meter,
    this.unit,
    this.key,
    this.headerClef,
    this.tempo,
    this.tempoMark,
    this.order,
    this.clefs,
    this.voiceNames,
    this.voiceKeys,
    this.voiceMeters,
    this.bodies,
    this.lyrics,
    this.symbols, {
    this.title,
    this.composer,
    this.words = const [],
    this.userSymbols = const {},
    this.sectionOrder = const [],
  });

  List<Score> buildScores() =>
      shareStaffTempoChanges([for (final id in order) buildScore(id)]);

  /// Builds the [Score] for one voice [id].
  Score buildScore(String id) {
    final clef = clefs[id] ?? headerClef;
    // Prefix ids per voice so a multi-voice system keeps them unique.
    final prefix = order.length > 1 ? 'v${order.indexOf(id)}e' : 'e';
    final voiceKey = voiceKeys[id] ?? key;
    final voiceMeter = voiceMeters.containsKey(id) ? voiceMeters[id] : meter;
    final parser = _AbcBody(bodies[id]!.toString(), unit, voiceKey,
        idPrefix: prefix, userSymbols: userSymbols)
      ..parse();
    final measures = parser.measures.isEmpty
        ? [
            Measure([RestElement(NoteDuration.whole, id: '${prefix}0')]),
          ]
        : withDetectedPickup(
            // ABC states no open end: as engraved, an ending is hooked only
            // where it stops at a repeat sign or the final bar line.
            withVoltaOpenEnds(parser.measures,
                (last) => !voltaHookedByBarline(parser.measures, last)),
            voiceMeter);
    final voiceLyrics = _alignLyrics(
        lyrics[id] ?? const [], parser.noteOrder, parser.noteOffsets);

    // The header tempo sits above the first note of the top staff.
    var annotations = parser.annotations;
    if (tempo != null &&
        id == order.first &&
        measures.first.tempoChange == null) {
      final firstNote = parser.noteOrder.firstWhere(
        (s) => s != '|',
        orElse: () => '',
      );
      if (firstNote.isNotEmpty) {
        annotations = [Annotation(firstNote, tempo!), ...annotations];
      }
    }

    // `s:` symbol lines: decorations / chord symbols aligned to the notes.
    var finalMeasures = measures;
    var finalDynamics = parser.dynamics;
    var extraChords = const <ChordSymbol>[];
    final sLines = symbols[id] ?? const [];
    if (sLines.isNotEmpty) {
      final applied = _applySymbols(sLines, parser.noteOrder, measures);
      finalMeasures = applied.measures;
      annotations = [...annotations, ...applied.annotations];
      extraChords = applied.chordSymbols;
      finalDynamics = [...parser.dynamics, ...applied.dynamics];
    }

    return Score(
      clef: clef,
      keySignature: voiceKey,
      timeSignature: voiceMeter,
      tempo: id == order.first ? tempoMark : null,
      measures: finalMeasures,
      annotations: annotations,
      chordSymbols: [...parser.chordSymbols, ...extraChords],
      slurs: parser.slurs,
      dynamics: finalDynamics,
      hairpins: parser.hairpins,
      trillExtensions: parser.trillExtensions,
      ottavas: parser.ottavas,
      pedals: parser.pedals,
      glissandos: parser.glissandos,
      lyrics: voiceLyrics,
      sectionOrder: sectionOrder,
      // `T:`/`C:` carried through, so an imported tune is not nameless in a
      // library listing. Only the FIRST voice takes them: they are tune-level,
      // and repeating them per staff would duplicate the title on every part.
      metadata: order.indexOf(id) <= 0
          ? ScoreMetadata(
              title: title,
              composer: composer,
              words: words,
              instrument: voiceNames[id])
          : ScoreMetadata(instrument: voiceNames[id]),
    );
  }
}

/// How many tunes [abc] holds — the number of `X:` headers, and at least 1 so
/// a file without one (not legal ABC, but real corpora contain it) still reads.
int abcTuneCount(String abc) {
  var n = 0;
  for (final raw in abc.split('\n')) {
    final line = raw.trim();
    if (line.length >= 2 && line[0] == 'X' && line[1] == ':') n++;
  }
  return n < 1 ? 1 : n;
}

_Tune _collectTune(String abc, {int tune = 0}) {
  TimeSignature? meter;
  Fraction? unitLen;
  var key = const KeySignature(0);
  var headerClef = Clef.treble;
  String? tempo;
  Tempo? tempoMark;
  String? title;
  String? composer;
  var sawKey = false;
  // `W:` verse text (uppercase) — words printed after the tune, unaligned.
  final unalignedWords = <String>[];
  var sectionOrder = const <String>[];

  final order = <String>[];
  final clefs = <String, Clef>{};
  final voiceNames = <String, String>{};
  final voiceKeys = <String, KeySignature>{};
  final voiceMeters = <String, TimeSignature?>{};
  final bodies = <String, StringBuffer>{};
  final lyrics = <String, List<(int, int, int, String)>>{};
  final symbols = <String, List<String>>{};
  // `U:` symbol definitions from the header, and `m:` macros in force.
  final userSymbols = <String, String>{};
  final macros = <_AbcMacro>[];
  final leadingTempo = StringBuffer();
  // Mid-tune `U:` lines so far: they hold for every voice from there on, so
  // a voice that starts later takes them too.
  final bodyUserSymbols = <String>[];
  String? current; // the voice body lines are currently attributed to

  void ensure(String id) {
    if (bodies.containsKey(id)) return;
    order.add(id);
    bodies[id] = StringBuffer();
    for (final value in bodyUserSymbols) {
      bodies[id]!.write('[U:$value]');
    }
    lyrics[id] = [];
    symbols[id] = <String>[];
    if (leadingTempo.isNotEmpty) {
      bodies[id]!.write(leadingTempo);
      leadingTempo.clear();
    }
  }

  // Resolve the voice to attribute body content / lyrics to.
  String active() {
    if (current != null) return current!;
    if (order.isNotEmpty) return current = order.first;
    ensure('');
    return current = '';
  }

  // Declares/updates a voice from a `V:` value ("1 clef=bass name=…").
  void declareVoice(String value, {bool switchTo = false}) {
    final (id, clef, name) = _parseVoiceHeader(value);
    ensure(id);
    if (clef != null) clefs[id] = clef;
    if (name != null) voiceNames[id] = name;
    if (switchTo) current = id;
  }

  // ⚠️ An ABC file is a TUNEBOOK: `X:` opens a tune and the next `X:` opens
  // the following one. Nothing stopped at the second, so every later tune's
  // HEADER lines were read as this tune's body — and a header carrying a LaTeX
  // umlaut (`K\"onigs`, everywhere in the German corpora) then opened a quoted
  // string that ran on until the next `"` several tunes away, swallowing the
  // music in between into one annotation.
  //
  // `scoreFromAbc` is documented as reading a tune, so it reads the FIRST one.
  var xSeen = -1;
  String? lyricVoice; // the voice of the `w:` line just read, if any
  var lyricVerse = 0;
  var lyricStart = 0;
  final lyricEnds = <String, int>{};
  for (final raw in abc.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('%')) continue;
    final isField =
        line.length >= 2 && line[1] == ':' && _isFieldLetter(line[0]);
    // `w:` lines straight after one another under the same music are its
    // successive verses (ABC 2.1, as abcjs and abcm2ps read them); anything
    // else between them starts again at verse 1.
    if (!(isField && line[0] == 'w')) lyricVoice = null;
    if (isField && line[0] == 'X') {
      xSeen++;
      if (xSeen > tune) break; // the tune after the wanted one starts here
    }
    // Everything before the wanted tune's `X:` belongs to an earlier one.
    if (xSeen >= 0 && xSeen < tune) continue;

    if (!sawKey && isField) {
      // A `%` comment is legal at the end of ANY line, header fields included:
      // `T:Dusty Miller % title` is a title of "Dusty Miller". Without this the
      // comment became part of the title, the composer and every other field.
      final value = _stripComment(line.substring(2)).trim();
      switch (line[0]) {
        case 'M':
          meter = _parseMeter(value);
        case 'L':
          unitLen = _parseUnitLength(value);
        case 'V':
          declareVoice(value); // header declaration; body switches later
        case 'T':
          // Several `T:` lines are legal — the first is the title, the rest
          // are subtitles. Without this the whole ABC corpus imported untitled.
          title ??= value.isEmpty ? null : value;
        case 'C':
          composer ??= value.isEmpty ? null : value;
        case 'W':
          // ABC 2.1 allows `W:` in the header too (the field table marks it
          // header and body); only body `W:` lines were kept.
          unalignedWords.add(value);
        case 'U':
          if (_parseUserSymbol(value) case (final symbol, final decoration)?) {
            userSymbols[symbol] = decoration;
          }
        case 'm':
          if (_AbcMacro.parse(value) case final macro?) macros.add(macro);
        case 'P':
          sectionOrder = _abcPartOrder(value);
        case 'Q':
          final parsed = parseAbcTempo(value);
          tempoMark = parsed.tempo;
          tempo = switch (parsed.tempo) {
            final mark? => abcTempoDisplay(mark, label: parsed.label),
            null => parsed.label,
          };
        case 'K':
          final parsed = _parseKey(value);
          key = parsed.$1;
          headerClef = parsed.$2 ?? headerClef;
          sawKey = true; // the K field ends the header; the body follows
      }
      continue;
    }
    if (!sawKey) continue;

    if (isField) {
      final value = _stripComment(line.substring(2)).trim();
      if (line[0] == 'w') {
        final voice = active();
        if (lyricVoice == voice) {
          lyricVerse++;
        } else {
          lyricVerse = 1;
          lyricStart = lyricEnds[voice] ?? 0;
          lyricEnds[voice] = bodies[voice]!.length;
        }
        lyricVoice = voice;
        lyrics[voice]!.add((lyricVerse, lyricStart, lyricEnds[voice]!, value));
      } else if (line[0] == 'W') {
        // ⚠️ `W:` is NOT `w:`. Lowercase aligns syllables to notes; UPPERCASE
        // is the words as a block, printed after the tune and deliberately
        // unaligned — a four-verse song has four `W:` lines and no way to say
        // which note each word falls on. Aligning them anyway would invent
        // information the file does not contain, so they are kept as the
        // score's verse text.
        unalignedWords.add(value);
      } else if (line[0] == 's') {
        symbols[active()]!.add(value);
      } else if (line[0] == 'V') {
        declareVoice(value, switchTo: true);
      } else if (line[0] == 'K' || line[0] == 'M') {
        final id = active();
        final body = bodies[id]!;
        if (body.isEmpty) {
          if (line[0] == 'K') {
            final (localKey, localClef) = _parseKey(value);
            voiceKeys[id] = localKey;
            if (localClef != null) clefs[id] = localClef;
          } else {
            final localMeter = _parseMeter(value);
            if (localMeter != null || value.toLowerCase() == 'none') {
              voiceMeters[id] = localMeter;
            }
          }
        } else {
          body.write('[${line[0]}:$value]');
        }
      } else if (line[0] == 'U') {
        // A mid-tune redefinition takes effect from here on, in every voice,
        // so it travels in the bodies as an inline field rather than a
        // tune-wide setting.
        active();
        for (final body in bodies.values) {
          body.write('[U:$value]');
        }
        bodyUserSymbols.add(value);
      } else if (line[0] == 'm') {
        if (_AbcMacro.parse(value) case final macro?) macros.add(macro);
      } else if (line[0] == 'P' && value.isNotEmpty) {
        // A part label ("P:A") opens a section, and is drawn as an above-note
        // annotation on the next note.
        bodies[active()]!.write('[P:$value]"^$value" ');
      } else if (line[0] == 'Q') {
        if (order.isEmpty) {
          leadingTempo.write('[Q:$value]');
        } else {
          bodies[active()]!.write('[Q:$value]');
        }
      }
      continue; // mid-tune field line
    }

    // A body line. An inline `[V:x]` prefix switches the active voice.
    var noComment = _stripComment(line);
    final voiceMatch = RegExp(r'^\[V:\s*([^\]]+)\]').firstMatch(noComment);
    if (voiceMatch != null) {
      declareVoice(voiceMatch[1]!, switchTo: true);
      noComment = noComment.substring(voiceMatch.end);
    }
    // A trailing `\` continues the line; newlines are already token separators,
    // so dropping it is enough to join the lines.
    noComment = noComment.replaceFirst(RegExp(r'\\\s*$'), '');
    for (final macro in macros) {
      noComment = macro.expand(noComment);
    }
    final buffer = bodies[active()]!;
    buffer.write(noComment);
    buffer.write('\n');
  }

  if (!sawKey) throw const FormatException('no ABC tune (missing K: field)');
  if (order.isEmpty) ensure(''); // a tune with a K: but no body content

  // Default note length: 1/8, or 1/16 when the meter is "short" (< 3/4).
  final unit = unitLen ??
      ((meter != null && meter.beats / meter.beatUnit < 0.75)
          ? Fraction(1, 16)
          : Fraction(1, 8));

  return _Tune(
    meter,
    unit,
    key,
    headerClef,
    tempo,
    tempoMark,
    order,
    clefs,
    voiceNames,
    voiceKeys,
    voiceMeters,
    bodies,
    lyrics,
    symbols,
    title: title,
    composer: composer,
    words: unalignedWords,
    userSymbols: userSymbols,
    sectionOrder: sectionOrder,
  );
}

/// The play order a header `P:` field spells out (ABC 2.1 §3.1.11): part
/// letters, a count after a letter or a parenthesised group to repeat it, and
/// dots or spaces as mere separators — `P:(AB)2C` → A, B, A, B, C.
List<String> _abcPartOrder(String value) {
  var pos = 0;
  int count() {
    final start = pos;
    while (pos < value.length &&
        value.codeUnitAt(pos) >= 0x30 &&
        value.codeUnitAt(pos) <= 0x39) {
      pos++;
    }
    return start == pos ? 1 : int.parse(value.substring(start, pos));
  }

  List<String> sequence() {
    final out = <String>[];
    while (pos < value.length && value[pos] != ')') {
      final char = value[pos];
      if (char == '(') {
        pos++;
        final group = sequence();
        if (pos < value.length) pos++; // ')'
        final times = count();
        for (var k = 0; k < times; k++) {
          out.addAll(group);
        }
      } else if (RegExp('[A-Za-z]').hasMatch(char)) {
        pos++;
        final times = count();
        for (var k = 0; k < times; k++) {
          out.add(char);
        }
      } else {
        pos++; // `.`, spaces and anything else separate parts
      }
    }
    return out;
  }

  final order = <String>[];
  while (pos < value.length) {
    order.addAll(sequence());
    if (pos < value.length) pos++; // a stray ')'
  }
  return order;
}

/// Parses a `U:` value (`T = !trill!`, `W=+accent+`, `~ = !nil!`) into the
/// redefinable symbol and the decoration name it stands for — `''` for
/// `!nil!`/`!none!`, which switch the symbol off. ABC 2.1 §4.16 allows only
/// `~`, `H`–`W` and `h`–`w`, so a note letter can never be redefined; anything
/// else is null.
(String, String)? _parseUserSymbol(String value) {
  final m =
      RegExp(r'^\s*([~H-Wh-w])\s*=\s*([!+])([^!+]*)\2\s*$').firstMatch(value);
  if (m == null) return null;
  final name = m[3]!.trim();
  return (m[1]!, name == 'nil' || name == 'none' ? '' : name);
}

/// An `m:` macro (ABC 2.1 §4.17), expanded into the body text before it is
/// parsed.
///
/// A STATIC macro (`m: ~G3 = G{A}G{F}G`) replaces its name literally. A
/// TRANSPOSING macro has one letter `h`–`z` in its name standing for any note
/// (`m: ~n2 = n{o}n{m}n`): in the expansion that letter is the matched note
/// (accidental kept), and every other `h`–`z` letter the note as many
/// diatonic steps away (`o` one above, `m` one below).
class _AbcMacro {
  final String name;
  final String expansion;
  final RegExp? _pattern;
  final int? _variable;

  _AbcMacro._(this.name, this.expansion, this._pattern, this._variable);

  static _AbcMacro? parse(String value) {
    final eq = value.indexOf('=');
    if (eq <= 0) return null;
    final name = value.substring(0, eq).trim();
    final expansion = value.substring(eq + 1).trim();
    if (name.isEmpty) return null;
    final variable = RegExp('[h-z]').firstMatch(name);
    if (variable == null) return _AbcMacro._(name, expansion, null, null);
    final pattern = RegExp('${RegExp.escape(name.substring(0, variable.start))}'
        r"([_=^]*)([A-Ga-g])([,']*)"
        '${RegExp.escape(name.substring(variable.end))}');
    return _AbcMacro._(
        name, expansion, pattern, name.codeUnitAt(variable.start));
  }

  String expand(String line) {
    final pattern = _pattern;
    if (pattern == null) return line.replaceAll(name, expansion);
    return line.replaceAllMapped(pattern, (m) {
      final letter = m[2]!;
      final isLower = letter.toLowerCase() == letter;
      var octave = isLower ? 5 : 4;
      for (final mark in m[3]!.split('')) {
        octave += mark == "'" ? 1 : -1;
      }
      final index = octave * 7 + _steps.indexOf(letter.toUpperCase());
      final out = StringBuffer();
      String? closer; // inside "…" or !…!, letters are text, not notes
      for (final ch in expansion.split('')) {
        if (closer != null) {
          out.write(ch);
          if (ch == closer) closer = null;
        } else if (ch == '"' || ch == '!') {
          out.write(ch);
          closer = ch;
        } else if (RegExp('[h-z]').hasMatch(ch)) {
          final shift = ch.codeUnitAt(0) - _variable!;
          if (shift == 0) out.write(m[1]);
          out.write(_spell(index + shift));
        } else {
          out.write(ch);
        }
      }
      return out.toString();
    });
  }

  static const _steps = 'CDEFGAB';

  /// The ABC letter (with octave marks) for diatonic [index] (C0 == 0).
  static String _spell(int index) {
    final octave = index ~/ 7;
    final letter = _steps[index % 7];
    if (octave >= 5) return letter.toLowerCase() + "'" * (octave - 5);
    return letter + ',' * (4 - octave);
  }
}

/// Parses a `V:` field's id, clef, and display name.
(String, Clef?, String?) _parseVoiceHeader(String value) {
  final header = value.trim();
  final id = header.split(RegExp(r'\s')).first;
  final attributes = {
    for (final m in RegExp(r'(\w+)\s*=\s*(?:"((?:\\.|[^"\\])*)"|(\S+))')
        .allMatches(header.substring(id.length)))
      m[1]!.toLowerCase(): m[2] ?? m[3]!,
  };
  final clef = switch (attributes['clef']?.toLowerCase()) {
    final String name when name.startsWith('bass') => Clef.bass,
    final String name when name.startsWith('alto') => Clef.alto,
    final String name when name.startsWith('tenor') => Clef.tenor,
    final String name when name.startsWith('treble') => Clef.treble,
    final String name when name.startsWith('perc') => Clef.percussion,
    _ => null,
  };
  final name = (attributes['name'] ?? attributes['nm'])
      ?.replaceAllMapped(RegExp(r'\\([\\"%])'), (m) => m[1]!);
  return (id, clef, name);
}

bool _isFieldLetter(String c) {
  final u = c.toUpperCase().codeUnitAt(0);
  return u >= 0x41 && u <= 0x5A;
}

TimeSignature? _parseMeter(String value) {
  final v = value.trim();
  if (v == 'C') return TimeSignature.commonTime;
  if (v == 'C|') return TimeSignature.cutTime;
  // Additive meter: "3+2/8" or "(3+2)/8".
  final add = RegExp(
    r'^\(?\s*(\d+(?:\s*\+\s*\d+)+)\s*\)?\s*/\s*(\d+)',
  ).firstMatch(v);
  if (add != null) {
    final groups = add[1]!.split('+').map((g) => int.parse(g.trim())).toList();
    return TimeSignature.additive(groups, int.parse(add[2]!));
  }
  final m = RegExp(r'^(\d+)\s*/\s*(\d+)').firstMatch(v);
  if (m == null) return null;
  return TimeSignature.tryParse(int.parse(m[1]!), int.parse(m[2]!));
}

Fraction? _parseUnitLength(String value) {
  final m = RegExp(r'^(\d+)\s*/\s*(\d+)').firstMatch(value.trim());
  if (m == null) return null;
  // GUARD:abc_unitlen_zero >>>
  // A malformed `L:` with a zero denominator (e.g. `L:1/0`) would throw an
  // ArgumentError out of Fraction; treat it like any other unparseable value
  // and fall back to the default unit length (lenient, contract-clean).
  final den = int.parse(m[2]!);
  if (den == 0) return null;
  // GUARD:abc_unitlen_zero <<<
  return Fraction(int.parse(m[1]!), den);
}

/// Parses a `K:` value (tonic + mode, e.g. `G`, `Em`, `Ador`, `Bb mix`) plus an
/// optional `clef=`/mode-named clef.
(KeySignature, Clef?) _parseKey(String value) {
  final v = value.trim();
  Clef? clef;
  final low = v.toLowerCase();
  if (low.contains('bass')) clef = Clef.bass;
  if (low.contains('alto')) clef = Clef.alto;
  if (low.contains('tenor')) clef = Clef.tenor;
  if (low.contains('perc')) clef = Clef.percussion;
  // Also recognize an explicit treble (e.g. a mid-tune change *back* to treble
  // after a bass section); without this the change would be silently dropped.
  if (low.contains('treble')) clef = Clef.treble;

  // "none" and the bagpipe keys (Hp/HP) carry no standard signature.
  if (low.startsWith('none') || low.startsWith('hp')) {
    return (const KeySignature(0), clef);
  }
  final m = RegExp(r'^([A-Ga-g])([#b]?)\s*([A-Za-z]*)').firstMatch(v);
  if (m == null) return (const KeySignature(0), clef);
  final tonic = '${m[1]!.toUpperCase()}${m[2]}';
  final base = _tonicFifths[tonic] ?? 0;
  var fifths = base + _modeAdjust(m[3]!.toLowerCase());
  if (fifths > 7) fifths -= 12;
  if (fifths < -7) fifths += 12;
  return (KeySignature(fifths), clef);
}

const _tonicFifths = {
  'C': 0, 'G': 1, 'D': 2, 'A': 3, 'E': 4, 'B': 5, 'F#': 6, 'C#': 7, //
  'F': -1, 'Bb': -2, 'Eb': -3, 'Ab': -4, 'Db': -5, 'Gb': -6, 'Cb': -7,
  'G#': -4, 'D#': -3, 'A#': -2,
};

int _modeAdjust(String mode) {
  if (mode.isEmpty) return 0;
  final m = mode.length >= 3 ? mode.substring(0, 3) : mode;
  return switch (m) {
    'maj' || 'ion' => 0,
    'min' || 'aeo' || 'm' => -3,
    'dor' => -2,
    'phr' => -4,
    'lyd' => 1,
    'mix' => -1,
    'loc' => -5,
    _ => mode == 'm' ? -3 : 0,
  };
}

/// A variant ending being read: the passes it is taken on and its printed
/// label when that says more than the numbers.
class _AbcEnding {
  final List<int> passes;
  final String? text;
  const _AbcEnding(this.passes, this.text);
}

/// One parsed note/rest/chord, accumulated so broken rhythm and tuplets can
/// adjust durations before the immutable elements are built.
class _Rec {
  List<Pitch>? pitches; // null = rest
  Fraction dur;
  bool tie = false;
  final Set<Pitch> tiedPitches;
  final Set<Articulation> articulations;
  final List<Pitch> grace;
  final GraceStyle graceStyle;

  /// Which of [grace] tie into this note (`{g-}G`).
  final Set<int> graceTies;
  final Ornament? ornament;
  final String id;

  /// An invisible rest (`x`).
  final bool hidden;
  _Rec(
    this.pitches,
    this.dur,
    this.id, {
    this.tiedPitches = const {},
    Set<Articulation>? articulations,
    List<Pitch>? grace,
    this.graceStyle = GraceStyle.acciaccatura,
    Set<int>? graceTies,
    this.ornament,
    this.hidden = false,
  })  : articulations = articulations ?? {},
        grace = grace ?? [],
        graceTies = graceTies ?? {};
}

/// Tokenizes an ABC tune body into measures + spans.
class _AbcBody {
  final String src;
  // Mutable so inline fields ([L:…], [K:…]) can change them mid-tune.
  Fraction unit;
  KeySignature key;
  final String _idPfx;
  int _pos = 0;
  int _id = 0;

  final List<Measure> measures = [];
  final List<Annotation> annotations = [];
  final List<ChordSymbol> chordSymbols = [];
  final List<Slur> slurs = [];

  /// Element ids in performance order (for lyric alignment) — with a `|` marker
  /// string for each barline so `w:` bar breaks can be honored.
  final List<String> noteOrder = [];
  final List<int> noteOffsets = [];

  _AbcBody(this.src, this.unit, this.key,
      {String idPrefix = 'e', Map<String, String> userSymbols = const {}})
      : _idPfx = idPrefix,
        _userSymbols = {...userSymbols};

  /// `U:` redefinitions in force: symbol → decoration name (`''` = none).
  /// They take precedence over the default shorthands (`~ H L T M P u v`).
  final Map<String, String> _userSymbols;

  List<_Rec> _recs = [];
  // Overlay voices (`&`) already completed in the current measure. Voice 1 is
  // the live [_recs]; each `&` pushes the current recs here and starts a fresh
  // voice. Flushed into a Measure's voice2/3/4 at the barline.
  final List<List<_Rec>> _overlayRecs = [];
  final List<TupletSpan> _tuplets = [];
  bool _nextStartRepeat = false;
  bool _nextBarDotted = false;
  _AbcEnding? _nextVolta;

  /// The ending opened at bar [_openVoltaFrom] and not yet closed by a bar
  /// line other than a plain `|`. A `:|` closing it marks every bar between.
  _AbcEnding? _openVolta;
  int _openVoltaFrom = 0;
  KeySignature? _pendingKeyChange;
  TimeSignature? _pendingTimeChange;

  /// Voice and element boundary where each tempo field occurred. The onset
  /// is resolved once broken rhythms and tuplets have their final durations.
  final _pendingTempos = <(int, int, Tempo)>[];
  Clef? _pendingClefChange;
  NavigationMark? _pendingNavigation;
  String? _pendingSectionLabel;
  int? _pendingMultiRest;

  /// ⚠️ A LIST, not one slot: `"rit."C` and `"rit.""dolce"C` are both legal,
  /// and a single pending field silently kept only the last text.
  final List<String> _pendingTexts = [];
  ParsedChordName? _pendingChord;
  final Set<Articulation> _pendingArtic = {};
  final List<Pitch> _pendingGrace = [];
  final Set<int> _pendingGraceTies = {};
  GraceStyle _pendingGraceStyle = GraceStyle.acciaccatura;
  Ornament? _pendingOrnament;
  DynamicLevel? _pendingDynamic;
  final List<DynamicMarking> dynamics = [];

  /// Spans read from start/end decorations (`!<(!` … `!<)!`, `!trill(!`,
  /// `!8va(!`, `!ped!` … `!ped-up!`, `!-(!` … `!-)!`).
  final hairpins = <Hairpin>[];
  final trillExtensions = <TrillExtension>[];
  final ottavas = <Ottava>[];
  final pedals = <Pedal>[];
  final glissandos = <Glissando>[];

  /// Span marks waiting for the next note, and the note each open span
  /// started on, by kind.
  final _pendingSpanMarks = <String>[];
  final _openSpans = <String, String>{};

  /// Running accidentals in the bar, keyed by letter + octave, in cents.
  final Map<String, int> _measureAccidentals = {};

  // Broken rhythm: multiply the next note's duration by this, once.
  Fraction? _brokenNext;
  // Slur open note ids awaiting a ')'.
  final List<String> _openSlurs = [];
  // The tuplets in progress, innermost last: notes remaining, ratio, first
  // element. ⚠️ A STACK: `(3:2:5d(3e/f/g/a` opens a triplet inside a
  // triplet, and every note counts against EACH open tuplet's r (abcm2ps's
  // reading). One slot let the inner mark replace the outer.
  final List<({int start, int actual, int normal})> _openTuplets = [];
  final List<int> _tupletLeft = [];

  void parse() {
    while (_pos < src.length) {
      final c = src[_pos];
      if (c == ' ' || c == '\t' || c == '\n') {
        _pos++;
      } else if (c == '"') {
        _readChordSymbol();
      } else if (c == '|' || c == ':' && _atRepeatBar() || _atLeftBar()) {
        _readBarline();
      } else if (c == '(' && _atTuplet()) {
        _readTuplet();
      } else if (c == '(') {
        _pos++;
        _openSlurs.add('$_idPfx$_id'); // slur starts on the next note
      } else if (c == ')') {
        _pos++;
        _closeSlur();
      } else if (c == '&') {
        // Voice overlay: finalize the current voice and start the next one in
        // this same bar. Tuplet/broken state is per-voice; measure accidentals
        // persist across the staff's overlaid voices.
        _pos++;
        _overlayRecs.add(_recs);
        _recs = [];
        _openTuplets.clear();
        _tupletLeft.clear();
        _brokenNext = null;
        // The writer states each overlay voice's accidentals from scratch, so
        // reset the measure accidental state here — otherwise voice 1's
        // accidentals would wrongly carry into voice 2.
        _measureAccidentals.clear();
      } else if (c == '-') {
        _pos++;
        if (_recs.isNotEmpty) _recs.last.tie = true;
      } else if (c == '{') {
        _readGrace();
      } else if (c == '!') {
        _pos++;
        _readDecoration();
      } else if (c == '.' && _pos + 1 < src.length && src[_pos + 1] == '|') {
        _pos++; // ".|" — the following barline is drawn dotted
        _nextBarDotted = true;
      } else if (c == '.') {
        _pos++;
        _pendingArtic.add(Articulation.staccato);
      } else if (c == '>' || c == '<') {
        _readBroken();
      } else if (c == '[' && _peekIsDigit()) {
        _pos++; // '[' of a variant ending "[1", "[2"
        _readVoltaNumber();
      } else if (c == '[' && _peekIsInlineField()) {
        _readInlineField();
      } else if (c == '[') {
        _readChord();
      } else if (c == 'Z') {
        _pos++; // multi-measure rest "Z" / "Zn"
        _pendingMultiRest = _readInt(1);
      } else if (c == 'z' || c == 'x') {
        _readRest();
      } else if (c == 'y') {
        // Spacer: extra horizontal room on the page and nothing in time.
        // abcm2ps takes a width after it (`y20`); that is a rendering hint
        // too, and leaving the digits behind would read them as stray tokens.
        _pos++;
        _readLength();
      } else if (_userSymbols[c] case final decoration?) {
        _pos++;
        _applyDecoration(decoration);
      } else if ('~HLMOPSTuv'.contains(c)) {
        _pos++;
        _applyShorthand(c);
      } else if (_isNoteStart(c)) {
        _readNote();
      } else {
        _pos++; // unknown token
      }
    }
    _closeMeasure(BarlineStyle.normal, endRepeat: false);
  }

  /// A run of colons ending in a bar: `:|`, or `::|` for three passes.
  bool _atRepeatBar() {
    var i = _pos;
    while (i < src.length && src[i] == ':') {
      i++;
    }
    return i < src.length && src[i] == '|';
  }

  bool _atLeftBar() => src[_pos] == '[' && _peekIsBar(); // "[|"

  bool _peekIsBar() => _pos + 1 < src.length && src[_pos + 1] == '|';

  bool _peekIsDigit() => _pos + 1 < src.length && _isDigit(src[_pos + 1]);

  /// True for an inline field like `[K:D]`, `[M:3/4]`, `[L:1/8]`, `[V:2]`.
  bool _peekIsInlineField() =>
      _pos + 2 < src.length &&
      _isFieldLetter(src[_pos + 1]) &&
      src[_pos + 2] == ':';

  /// Applies a mid-tune inline field: `[K:…]` (key/clef change), `[M:…]`
  /// (meter), `[L:…]` (unit length), `[Q:…]` (tempo), `[P:…]` (the section
  /// this bar opens); others are ignored.
  void _readInlineField() {
    _pos++; // '['
    final field = src[_pos];
    _pos += 2; // letter + ':'
    final start = _pos;
    var quoted = false;
    while (_pos < src.length && src[_pos] != '\n') {
      final char = src[_pos];
      if (char == ']' && !quoted) break;
      if (char == '"') quoted = !quoted;
      if (char == r'\' && quoted && _pos + 1 < src.length) _pos++;
      _pos++;
    }
    final value = src.substring(start, _pos).trim();
    if (_pos < src.length && src[_pos] == ']') _pos++;
    switch (field) {
      case 'K':
        final parsed = _parseKey(value);
        // Only a genuine key change counts: a clef-only `[K:<same key> clef=…]`
        // re-states the running key and must not record a spurious key change.
        if (parsed.$1 != key) _pendingKeyChange = parsed.$1;
        key = parsed.$1;
        if (parsed.$2 != null) _pendingClefChange = parsed.$2;
      case 'M':
        final m = _parseMeter(value);
        if (m != null) _pendingTimeChange = m;
      case 'L':
        final l = _parseUnitLength(value);
        if (l != null) unit = l;
      case 'U':
        if (_parseUserSymbol(value) case (final symbol, final decoration)?) {
          _userSymbols[symbol] = decoration;
        }
      case 'P':
        if (value.isNotEmpty) _pendingSectionLabel = value;
      case 'Q':
        final parsed = parseAbcTempo(value);
        if (parsed.tempo case final tempo?) {
          _pendingTempos.add((_overlayRecs.length, _recs.length, tempo));
        }
        if (parsed.label case final label?) _pendingTexts.add(label);
    }
  }

  bool _atTuplet() =>
      _pos + 1 < src.length && _isDigit(src[_pos + 1]); // "(3" etc

  bool _isNoteStart(String c) {
    final u = c.codeUnitAt(0);
    return c == '^' ||
        c == '_' ||
        c == '=' ||
        (u >= 0x41 && u <= 0x47) ||
        (u >= 0x61 && u <= 0x67);
  }

  void _readChordSymbol() {
    _pos++;
    // `\"` is a literal quote inside the string, not the end of it. Without
    // this an annotation carrying a quotation mark — a hymn lyric quoting
    // speech, say — closes early, and the words after it sit bare in the tune
    // body where every a-g letter reads as a NOTE.
    final buf = StringBuffer();
    while (_pos < src.length && src[_pos] != '"') {
      if (src[_pos] == r'\' && _pos + 1 < src.length) {
        // A backslash escapes the NEXT character whatever it is. Honouring only
        // `\"` left the second backslash of a `\\` live — and our own writer
        // emits a text ending in a backslash exactly that way — so it ate the
        // closing quote and the string ran on into the tune body.
        buf.write(src[_pos + 1]);
        _pos += 2;
        continue;
      }
      buf.write(src[_pos]);
      _pos++;
    }
    var text = buf.toString();
    if (_pos < src.length) _pos++;
    // A leading position marker (`^` above, `_` below, `<`/`>` left/right,
    // `@` free) makes it a text annotation rather than a chord symbol; strip
    // it (crisp_notation annotations carry no ABC position). `@x,y` drops coords.
    // ABC's own rule: an UNPREFIXED quoted string is a chord symbol, a
    // prefixed one is free text. So the prefix decides which channel the
    // string lands in, and a prefixed "Am" stays an annotation on purpose.
    final prefixed = text.isNotEmpty && '^_<>@'.contains(text[0]);
    if (prefixed) {
      text = text.substring(1);
      if (text.startsWith(RegExp(r'-?\d'))) {
        text = text.replaceFirst(
          RegExp(r'^-?\d+(\.\d+)?,-?\d+(\.\d+)?\s*'),
          '',
        );
      }
    }
    if (text.isEmpty) return;
    // Unprefixed but not a chord name is still text — real tunes put "Fine",
    // "D.C." and editorial notes in the bare form, and demoting those to
    // annotations loses nothing while promoting them to chords invents
    // harmony that is not there.
    final chord = prefixed ? null : parseChordName(text);
    if (chord != null) {
      _pendingChord = chord;
    } else {
      _pendingTexts.add(text);
    }
  }

  void _readDecoration() {
    final start = _pos;
    while (_pos < src.length && src[_pos] != '!' && src[_pos] != '\n') {
      _pos++;
    }
    final name = src.substring(start, _pos);
    if (_pos < src.length && src[_pos] == '!') _pos++; // closing '!'
    _applyDecoration(name);
  }

  /// Maps an ABC decoration name (from `!…!`) to a pending articulation,
  /// ornament or dynamic on the next note. Unknown names are ignored.
  void _applyDecoration(String name) {
    if (_spanMarks.contains(name)) {
      _pendingSpanMarks.add(name);
      return;
    }
    final artic = switch (name) {
      'fermata' || 'invertedfermata' => Articulation.fermata,
      'accent' || '>' || 'emphasis' => Articulation.accent,
      'tenuto' => Articulation.tenuto,
      'marcato' || '^' => Articulation.marcato,
      'staccato' || '.' => Articulation.staccato,
      'upbow' || 'u' => Articulation.upBow,
      'downbow' || 'v' => Articulation.downBow,
      'staccatissimo' || 'wedge' => Articulation.staccatissimo,
      'breath' => Articulation.breath,
      'snap' => Articulation.snapPizzicato,
      'plus' || '+' => Articulation.stopped,
      'open' => Articulation.open,
      _ => null,
    };
    if (artic != null) {
      _pendingArtic.add(artic);
      return;
    }
    final ornament = switch (name) {
      'trill' || 'tr' => Ornament.trill,
      'mordent' || 'lowermordent' => Ornament.mordent,
      'uppermordent' || 'pralltriller' => Ornament.shortTrill,
      // A roll is written `~`, read as a turn; spelled out it is the same.
      'turn' || 'turnx' || 'roll' => Ornament.turn,
      'invertedturn' || 'invertedturnx' => Ornament.invertedTurn,
      _ => null,
    };
    if (ornament != null) {
      _pendingOrnament = ornament;
      return;
    }
    final nav =
        switch (name.toLowerCase().replaceAll('.', '').replaceAll(' ', '')) {
      'segno' => NavigationMark.segno,
      'coda' => NavigationMark.coda,
      'dacoda' || 'tocoda' => NavigationMark.toCoda,
      'dacapo' || 'dc' => NavigationMark.daCapo,
      'dacapoalfine' || 'dcalfine' => NavigationMark.daCapoAlFine,
      'dacapoalcoda' || 'dcalcoda' => NavigationMark.daCapoAlCoda,
      'dalsegno' || 'ds' => NavigationMark.dalSegno,
      'dalsegnoalfine' || 'dsalfine' => NavigationMark.dalSegnoAlFine,
      'dalsegnoalcoda' || 'dsalcoda' => NavigationMark.dalSegnoAlCoda,
      'fine' => NavigationMark.fine,
      _ => null,
    };
    if (nav != null) {
      _pendingNavigation = nav;
      return;
    }
    _pendingDynamic ??= DynamicLevel.values.asNameMap()[name];
  }

  static const _spanMarks = {
    'crescendo(', '<(', 'crescendo)', '<)', //
    'diminuendo(', '>(', 'diminuendo)', '>)',
    'trill(', 'trill)', '8va(', '8va)', '8vb(', '8vb)',
    'ped', 'ped-up', '-(', '-)',
  };

  /// Opens or closes a span at the note [id]. A close with nothing open is
  /// ignored, as is a span that would start and end on one note.
  void _spanMark(String mark, String id) {
    final kind = switch (mark) {
      'crescendo(' || '<(' || 'crescendo)' || '<)' => 'cresc',
      'diminuendo(' || '>(' || 'diminuendo)' || '>)' => 'dim',
      'trill(' || 'trill)' => 'trill',
      '8va(' || '8va)' => '8va',
      '8vb(' || '8vb)' => '8vb',
      'ped' || 'ped-up' => 'ped',
      _ => 'gliss',
    };
    final opens = mark.endsWith('(') || mark == 'ped';
    if (opens) {
      _openSpans[kind] = id;
      return;
    }
    final start = _openSpans.remove(kind);
    if (start == null || start == id) return;
    switch (kind) {
      case 'cresc':
        hairpins.add(Hairpin(start, id, HairpinType.crescendo));
      case 'dim':
        hairpins.add(Hairpin(start, id, HairpinType.diminuendo));
      case 'trill':
        trillExtensions.add(TrillExtension(start, id));
      case '8va' || '8vb':
        ottavas.add(Ottava(start, id, down: kind == '8vb'));
      case 'ped':
        pedals.add(Pedal(start, id));
      default:
        glissandos.add(Glissando(start, id));
    }
  }

  /// The legacy single-character decorations: `~` roll, `H` fermata, `L`
  /// emphasis (accent), `T` trill, `M` mordent, `P` upper mordent, `O` coda,
  /// `S` segno, and `u`/`v` up-/down-bow — ABC 2.1 §4.14's defaults, which
  /// `U:` can redefine.
  void _applyShorthand(String c) {
    switch (c) {
      case '~':
        _pendingOrnament = Ornament.turn; // general ornament / roll
      case 'H':
        _pendingArtic.add(Articulation.fermata);
      case 'L':
        _pendingArtic.add(Articulation.accent); // `!emphasis!` = `!accent!`
      case 'T':
        _pendingOrnament = Ornament.trill;
      case 'M':
        _pendingOrnament = Ornament.mordent;
      case 'P':
        _pendingOrnament = Ornament.shortTrill;
      case 'O':
        _pendingNavigation = NavigationMark.coda;
      case 'S':
        _pendingNavigation = NavigationMark.segno;
      case 'u':
        _pendingArtic.add(Articulation.upBow);
      case 'v':
        _pendingArtic.add(Articulation.downBow);
    }
  }

  void _readGrace() {
    _pos++; // '{'
    if (_pos < src.length && src[_pos] == '/') {
      _pos++; // acciaccatura "{/…}"
      _pendingGraceStyle = GraceStyle.acciaccatura;
    } else {
      _pendingGraceStyle = GraceStyle.appoggiatura; // plain "{…}"
    }
    // Where the last note or `[…]` chord began, for a `-` after it: `{g-}G`
    // ties the grace into the principal (abcm2ps's convention).
    var groupStart = _pendingGrace.length;
    var inChord = false;
    while (_pos < src.length && src[_pos] != '}') {
      final c = src[_pos];
      if (_isNoteStart(c)) {
        if (!inChord) groupStart = _pendingGrace.length;
        final p = _readPitch();
        _readDuration(); // grace durations are ignored
        if (p != null) _pendingGrace.add(p);
      } else {
        if (c == '[') {
          inChord = true;
          groupStart = _pendingGrace.length;
        } else if (c == ']') {
          inChord = false;
        } else if (c == '-' && !inChord) {
          for (var i = groupStart; i < _pendingGrace.length; i++) {
            _pendingGraceTies.add(i);
          }
        }
        _pos++;
      }
    }
    if (_pos < src.length) _pos++; // '}'
  }

  void _readBroken() {
    var count = 0;
    final ch = src[_pos];
    while (_pos < src.length && src[_pos] == ch) {
      count++;
      _pos++;
    }
    // a>b : a *= (2 - 2^-n); b *= 2^-n. '<' swaps the two.
    final small = Fraction(1, 1 << count);
    final big = Fraction((1 << (count + 1)) - 1, 1 << count);
    final (firstF, nextF) = ch == '>' ? (big, small) : (small, big);
    if (_recs.isNotEmpty) _recs.last.dur = _recs.last.dur * firstF;
    _brokenNext = nextF;
  }

  void _readBarline() {
    final start = _pos;
    // A leading '[' only as part of "[|"; then a run of '|'/':'; then a
    // trailing ']' as part of "|]" — so an adjacent "[chord" is not eaten.
    if (src[_pos] == '[' && _peekIsBar()) _pos++;
    while (_pos < src.length && (src[_pos] == '|' || src[_pos] == ':')) {
      _pos++;
    }
    if (_pos < src.length && src[_pos] == ']') _pos++;
    final t = src.substring(start, _pos);
    final endRepeat = t.replaceAll('[', '').startsWith(':');
    final startRepeat = t.endsWith(':');
    // `[|]` is ABC 2.1's invisible bar: a measure boundary with nothing
    // drawn. Read as thick-thin brackets it became a final bar line.
    final invisible = t == '[|]';
    // `[|` is ABC 2.1's thick-thin double bar line.
    var style = invisible
        ? BarlineStyle.none
        : t.contains(']')
            ? BarlineStyle.finalBar
            : t.startsWith('[')
                ? BarlineStyle.reverseFinal
                : (t.replaceAll(RegExp('[:\\[]'), '') == '||'
                    ? BarlineStyle.doubleBar
                    : BarlineStyle.normal);
    if (_nextBarDotted && style == BarlineStyle.normal) {
      style = BarlineStyle.dotted;
    }
    _nextBarDotted = false;
    final before = measures.length;
    _closeMeasure(style, endRepeat: endRepeat);
    // ABC 2.1: `::|` ends a section played three times; each further colon
    // adds a pass.
    final colons = RegExp(r'^\[?(:+)').firstMatch(t)?[1]!.length ?? 0;
    if (endRepeat && colons > 1 && measures.isNotEmpty) {
      measures[measures.length - 1] =
          measures.last.copyWith(repeatTimes: colons + 1);
    }
    _nextStartRepeat = startRepeat;
    if (measures.length > before) {
      noteOrder.add('|');
      noteOffsets.add(start);
    }
    _closeOpenVolta(plain: t == '|' || invisible, endRepeat: endRepeat);
    // A variant ending may follow the bar directly ("|1", ":|2", `|["Fine"`).
    // Only after a bar line is `["` an ending; a line break may come between.
    var at = _pos;
    while (at < src.length && (src[at] == ' ' || src[at] == '\n')) {
      at++;
    }
    if (at + 1 < src.length && src[at] == '[' && src[at + 1] == '"') {
      _pos = at + 1;
      _readVoltaText();
    } else {
      _readVoltaNumber();
    }
  }

  /// An ending runs on over plain `|` bar lines: a first ending closed by
  /// `:|` two bars later covers both bars, and is skipped on the last pass as
  /// a whole. Any other bar line ends it where it stands — so a last ending
  /// followed by plain bars covers just its own bar unless restated. An ending
  /// that opens a repeat of its own (`|:[2`) is not run on by that repeat's
  /// `:|`, which closes the inner repeat rather than the ending.
  void _closeOpenVolta({required bool plain, required bool endRepeat}) {
    final ending = _openVolta;
    if (ending == null) return;
    if (endRepeat && !measures[_openVoltaFrom].startRepeat) {
      for (var i = _openVoltaFrom + 1; i < measures.length; i++) {
        measures[i] = measures[i].copyWith(
          volta: ending.passes.first,
          voltaNumbers: ending.passes.length > 1 ? ending.passes : const [],
          voltaText: ending.text,
        );
      }
    }
    if (!plain || endRepeat) _openVolta = null;
  }

  /// Reads a variant-ending number list (`1`, `1,3`, `1-3`, `1,3,5-7`) and
  /// marks it on the next measure.
  void _readVoltaNumber() {
    final start = _pos;
    while (_pos < src.length &&
        (_isDigit(src[_pos]) || src[_pos] == ',' || src[_pos] == '-')) {
      _pos++;
    }
    if (_pos == start) return;
    final passes = voltaNumbersIn(src.substring(start, _pos));
    if (passes.isNotEmpty) _nextVolta = _AbcEnding(passes, null);
  }

  /// Reads a text ending, `["Fine"` (at the opening quote), and marks it on
  /// the next measure. The passes come from the numbers it names, else the
  /// pass after the endings before it — or, restating the ending of the bar
  /// just before, that ending's passes.
  void _readVoltaText() {
    final close = src.indexOf('"', _pos + 1);
    if (close < 0) return;
    final label = src.substring(_pos + 1, close);
    _pos = close + 1;
    var passes = voltaNumbersIn(label);
    if (passes.isEmpty) {
      final prev = measures.isEmpty ? null : measures.last;
      passes = prev != null && prev.voltaText == label.trim()
          ? prev.voltaPasses
          : [nextVoltaPass(measures)];
    }
    _nextVolta = _AbcEnding(passes, voltaTextOf(label, passes));
  }

  void _closeMeasure(BarlineStyle style, {required bool endRepeat}) {
    _measureAccidentals.clear();
    // A multi-measure rest ("Z" / "Zn") is its own empty measure.
    if (_pendingMultiRest != null && _recs.isEmpty) {
      final count = _pendingMultiRest!;
      _pendingMultiRest = null;
      measures.add(
        _applyTempos(count >= 2
            ? Measure(const [], multiRest: count, barline: style)
            : Measure([
                RestElement(NoteDuration.whole, id: '$_idPfx${_id++}'),
              ], barline: style)),
      );
      _nextStartRepeat = false;
      _nextVolta = null;
      return;
    }
    final empty = _recs.isEmpty && _overlayRecs.isEmpty;
    if (empty && measures.isEmpty) return;
    if (empty &&
        !endRepeat &&
        (style == BarlineStyle.normal || style == BarlineStyle.none)) {
      return;
    }
    // A bar line straight after another (`…|` then `:|2` on the next line, or
    // `| ||`, `|] [|`) restyles the bar it follows rather than closing an
    // empty one; a key, text or mark stated between them waits for the next.
    if (empty && !_nextStartRepeat && _nextVolta == null) {
      final last = measures.last;
      measures[measures.length - 1] = last.copyWith(
        endRepeat: last.endRepeat || endRepeat,
        barline: last.barline == BarlineStyle.normal ? style : last.barline,
      );
      return;
    }
    // Voice 1 is the first overlay (or the live recs if there was no `&`);
    // voices 2–4 follow. The model holds up to four voices per measure.
    final voices = [..._overlayRecs, _recs];
    // Lengths no plain note value states, re-derived as a value inside a
    // hidden span (what the writer makes of one: see `_hiddenRuns`).
    final hidden = <TupletSpan>[];
    final notated = <List<NoteDuration>>[];
    for (var v = 0; v < voices.length && v < 4; v++) {
      final (durations, spans) = _hiddenRuns(voices[v], v, [
        for (final t in _tuplets)
          if (t.voice == v) t
      ]);
      notated.add(durations);
      hidden.addAll(spans);
    }
    List<MusicElement> build(int v) {
      final recs = voices[v];
      return [
        for (var k = 0; k < recs.length; k++)
          if (recs[k].pitches == null)
            RestElement(notated[v][k], id: recs[k].id, hidden: recs[k].hidden)
          else
            NoteElement(
              pitches: recs[k].pitches!,
              duration: notated[v][k],
              articulations: recs[k].articulations,
              graceNotes: recs[k].grace,
              graceStyle: recs[k].graceStyle,
              graceTiesToMain: recs[k].graceTies,
              ornament: recs[k].ornament,
              id: recs[k].id,
            ).withTiedPitches(
              recs[k].tie ? recs[k].pitches! : recs[k].tiedPitches,
            ),
      ];
    }

    measures.add(
      _applyTempos(Measure(
        build(0),
        voice2: voices.length > 1 ? build(1) : const [],
        voice3: voices.length > 2 ? build(2) : const [],
        voice4: voices.length > 3 ? build(3) : const [],
        tuplets: [..._tuplets, ...hidden],
        clefChange: _pendingClefChange,
        keyChange: _pendingKeyChange,
        timeChange: _pendingTimeChange,
        startRepeat: _nextStartRepeat,
        endRepeat: endRepeat,
        volta: _nextVolta?.passes.first,
        voltaNumbers: _nextVolta == null || _nextVolta!.passes.length < 2
            ? const []
            : _nextVolta!.passes,
        voltaText: _nextVolta?.text,
        navigation: _pendingNavigation,
        sectionLabel: _pendingSectionLabel,
        barline: style,
      )),
    );
    if (_nextVolta != null) {
      _openVolta = _nextVolta;
      _openVoltaFrom = measures.length - 1;
    }
    _recs = [];
    _overlayRecs.clear();
    _tuplets.clear();
    _nextStartRepeat = false;
    _nextVolta = null;
    _pendingKeyChange = null;
    _pendingTimeChange = null;
    _pendingClefChange = null;
    _pendingNavigation = null;
    _pendingSectionLabel = null;
  }

  Measure _applyTempos(Measure measure) {
    if (_pendingTempos.isEmpty) return measure;
    final voiceOnsets = <List<Fraction>>[];
    for (var voice = 0; voice < 4; voice++) {
      final onsets = [Fraction.zero];
      for (var i = 0; i < measure.voiceAt(voice).length; i++) {
        onsets.add(onsets.last + measure.effectiveDurationAt(i, voice: voice));
      }
      voiceOnsets.add(onsets);
    }
    final changes = <Fraction, Tempo>{
      for (final (voice, index, tempo) in _pendingTempos)
        if (voice < voiceOnsets.length && index < voiceOnsets[voice].length)
          voiceOnsets[voice][index]: tempo,
    };
    _pendingTempos.clear();
    return withMeasureTempoChanges(measure, changes);
  }

  void _readTuplet() {
    _pos++; // '('
    final numStart = _pos;
    while (_pos < src.length && _isDigit(src[_pos])) {
      _pos++;
    }
    final p = int.parse(src.substring(numStart, _pos));
    var q = switch (p) {
      2 => 3,
      3 => 2,
      4 => 3,
      6 => 2,
      8 => 3,
      _ => 2,
    };
    var r = p;
    // Optional :q:r.
    if (_pos < src.length && src[_pos] == ':') {
      _pos++;
      q = _readInt(q);
      if (_pos < src.length && src[_pos] == ':') {
        _pos++;
        r = _readInt(r);
      }
    }
    _openTuplets.add((start: _recs.length, actual: p, normal: q));
    _tupletLeft.add(r);
  }

  int _readInt(int fallback) {
    final start = _pos;
    while (_pos < src.length && _isDigit(src[_pos])) {
      _pos++;
    }
    return _pos > start ? int.parse(src.substring(start, _pos)) : fallback;
  }

  void _readRest() {
    final hidden = src[_pos] == 'x'; // `x`: an invisible rest
    _pos++;
    final dur = _applyPending(_readDuration());
    _add(_Rec(null, dur, '$_idPfx${_id++}', hidden: hidden));
  }

  void _readChord() {
    _pos++; // '['
    final pitches = <Pitch>[];
    final tiedPitches = <Pitch>{};
    final incomingTies = _precedingTiedPitches;
    var chordLength = Fraction(1, 1);
    while (_pos < src.length && src[_pos] != ']') {
      if (_isNoteStart(src[_pos])) {
        final p = _readPitch(incomingTies: incomingTies);
        final length = _readLength();
        if (p != null) {
          if (pitches.isEmpty) chordLength = length;
          pitches.add(p);
          if (_pos < src.length && src[_pos] == '-') {
            tiedPitches.add(p);
            _pos++;
          }
        }
      } else {
        _pos++;
      }
    }
    if (_pos < src.length) _pos++;
    final dur = _applyPending(_readDuration() * chordLength);
    if (pitches.isEmpty) return;
    pitches.sort((a, b) => a.midiNumber.compareTo(b.midiNumber));
    _add(_makeRec(pitches, dur, tiedPitches: tiedPitches));
  }

  void _readNote() {
    final pitch = _readPitch(incomingTies: _precedingTiedPitches);
    if (pitch == null) return;
    final dur = _applyPending(_readDuration());
    _add(_makeRec([pitch], dur));
  }

  _Rec _makeRec(List<Pitch> pitches, Fraction dur,
      {Set<Pitch> tiedPitches = const {}}) {
    final rec = _Rec(
      pitches,
      dur,
      '$_idPfx${_id++}',
      tiedPitches: tiedPitches,
      articulations: _pendingArtic.isEmpty ? null : Set.of(_pendingArtic),
      grace: _pendingGrace.isEmpty ? null : List.of(_pendingGrace),
      graceStyle: _pendingGraceStyle,
      graceTies: Set.of(_pendingGraceTies),
      ornament: _pendingOrnament,
    );
    _pendingArtic.clear();
    _pendingGrace.clear();
    _pendingGraceTies.clear();
    _pendingOrnament = null;
    if (_pendingDynamic != null) {
      dynamics.add(DynamicMarking(rec.id, _pendingDynamic!));
      _pendingDynamic = null;
    }
    for (final mark in _pendingSpanMarks) {
      _spanMark(mark, rec.id);
    }
    _pendingSpanMarks.clear();
    for (final text in _pendingTexts) {
      annotations.add(Annotation(rec.id, text));
    }
    _pendingTexts.clear();
    if (_pendingChord != null) {
      final c = _pendingChord!;
      chordSymbols.add(ChordSymbol(rec.id, c.root, c.kind,
          bass: c.bass, degrees: c.degrees));
      _pendingChord = null;
    }
    return rec;
  }

  void _add(_Rec rec) {
    _recs.add(rec);
    // Only notes take `w:` syllables — a rest is skipped in the lyric stream
    // (ABC aligns syllables to notes, not rests). Including rests here would
    // shift every following syllable and attach some to rests. Overlay voices
    // (after a `&`) never take lyrics — only voice 1 does.
    if (rec.pitches != null && _overlayRecs.isEmpty) {
      noteOrder.add(rec.id);
      noteOffsets.add(_pos - 1);
    }
    // Tuplet span accounting: the note counts against every open tuplet,
    // and the ones it completes close, innermost first.
    for (var k = 0; k < _tupletLeft.length; k++) {
      _tupletLeft[k]--;
    }
    while (_tupletLeft.isNotEmpty && _tupletLeft.last <= 0) {
      _tupletLeft.removeLast();
      final t = _openTuplets.removeLast();
      // The span addresses the voice it was read in. `_recs` is always the
      // CURRENT voice and the finished ones are in `_overlayRecs`, so the
      // overlay depth is the voice index. Left at the default 0 it pointed at
      // voice 1, where it re-timed whichever notes happened to sit at those
      // indices.
      addClosedTuplet(
        _tuplets,
        TupletSpan(
          t.start,
          _recs.length - 1,
          actual: t.actual,
          normal: t.normal,
          voice: _overlayRecs.length.clamp(0, 3),
        ),
      );
    }
  }

  Fraction _applyPending(Fraction dur) {
    if (_brokenNext != null) {
      dur = dur * _brokenNext!;
      _brokenNext = null;
    }
    return dur;
  }

  void _closeSlur() {
    if (_openSlurs.isEmpty || _recs.isEmpty) return;
    final startId = _openSlurs.removeLast();
    final endId = _recs.last.id;
    if (startId != endId) slurs.add(Slur(startId, endId));
  }

  Iterable<Pitch> get _precedingTiedPitches {
    if (_recs.lastOrNull case final previous?) {
      return previous.tie ? previous.pitches ?? const [] : previous.tiedPitches;
    }
    final previous =
        measures.lastOrNull?.voiceAt(_overlayRecs.length).lastOrNull;
    if (previous is NoteElement) {
      return previous.tieToNext ? previous.pitches : previous.tiedPitches;
    }
    return const [];
  }

  Pitch? _readPitch({Iterable<Pitch> incomingTies = const []}) {
    var alter = 0;
    var explicit = false;
    var signs = 0;
    while (_pos < src.length && '^_='.contains(src[_pos])) {
      explicit = true;
      signs++;
      alter += switch (src[_pos]) {
        '^' => 1,
        '_' => -1,
        _ => -alter,
      };
      _pos++;
    }
    // ABC 2.1 §4.3 microtones: a single `^`/`_` followed by a fraction of a
    // semitone — `^/` (= `^1/2`) a quarter-tone sharp, `_3/2` three
    // quarter-tones flat. No note letter can follow an accidental's digits
    // otherwise, so the fraction is unambiguous.
    MicrotonalAccidental? microtone;
    if (signs == 1 && alter != 0) {
      final fraction = RegExp(r'(\d*)/(\d*)').matchAsPrefix(src, _pos);
      if (fraction != null) {
        _pos = fraction.end;
        final num = int.tryParse(fraction[1]!) ?? 1;
        final den = int.tryParse(fraction[2]!) ?? 2;
        // Only the quarter-tone steps the model holds; any other fraction
        // keeps the plain semitone sign rather than inventing a tuning.
        microtone = switch ((num * 2 == den, num * 2 == den * 3, alter > 0)) {
          (true, _, true) => MicrotonalAccidental.halfSharp,
          (true, _, false) => MicrotonalAccidental.halfFlat,
          (_, true, true) => MicrotonalAccidental.sesquiSharp,
          (_, true, false) => MicrotonalAccidental.sesquiFlat,
          _ => null,
        };
        if (microtone != null) alter = 0;
      }
    }
    if (_pos >= src.length) return null;
    final letter = src[_pos];
    final code = letter.codeUnitAt(0);
    final isLower = code >= 0x61 && code <= 0x67;
    final isUpper = code >= 0x41 && code <= 0x47;
    if (!isLower && !isUpper) return null;
    _pos++;

    var octave = isLower ? 5 : 4;
    while (_pos < src.length && (src[_pos] == ',' || src[_pos] == "'")) {
      octave += src[_pos] == "'" ? 1 : -1;
      _pos++;
    }
    final step = _stepOf(letter.toUpperCase());
    final upper = letter.toUpperCase();
    // An accidental carries within the bar to the same pitch in the SAME octave
    // (ABC 2.1 / abcm2ps / abcjs), not to every octave of the letter — so `^c`
    // does not sharpen a later `c,`.
    final accKey = '$upper$octave';
    if (explicit) {
      _measureAccidentals[accKey] = _centsOf(alter, microtone);
    } else {
      // An accidental on a tied pitch continues across the barline for that
      // pitch alone. It does not set the accidental for the rest of the bar.
      final tied = incomingTies
          .where((p) => p.step == step && p.octave == octave)
          .firstOrNull;
      final cents = tied != null
          ? _centsOf(tied.alter, tied.microtone)
          : _measureAccidentals[accKey] ?? _keyAlter(step) * 100;
      microtone = MicrotonalAccidental.values
          .where((m) => m.cents == cents)
          .firstOrNull;
      alter = microtone == null ? cents ~/ 100 : 0;
    }
    return Pitch(step, alter: alter, octave: octave, microtone: microtone);
  }

  /// The running accidental state of a pitch, in cents from its natural note
  /// (a semitone sign is 100, a quarter-tone 50), so a microtone carries
  /// through the bar like any other accidental.
  static int _centsOf(int alter, MicrotonalAccidental? microtone) =>
      alter * 100 + (microtone?.cents ?? 0);

  int _keyAlter(Step step) {
    if (!key.alteredSteps.contains(step)) return 0;
    return key.fifths >= 0 ? 1 : -1;
  }

  Fraction _readDuration() => unit * _readLength();

  Fraction _readLength() {
    var num = 1;
    var den = 1;
    final numStart = _pos;
    while (_pos < src.length && _isDigit(src[_pos])) {
      _pos++;
    }
    if (_pos > numStart) num = int.parse(src.substring(numStart, _pos));
    while (_pos < src.length && src[_pos] == '/') {
      _pos++;
      final dStart = _pos;
      while (_pos < src.length && _isDigit(src[_pos])) {
        _pos++;
      }
      den *= _pos > dStart ? int.parse(src.substring(dStart, _pos)) : 2;
    }
    // GUARD:abc_dur_zero >>>
    // An explicit zero denominator in a note length (e.g. `C/0`, `C2/0`) is
    // malformed data — reject it cleanly rather than throw ArgumentError from
    // Fraction's denominator check.
    if (den == 0) {
      throw const FormatException('ABC: zero denominator in note duration');
    }
    // GUARD:abc_dur_zero <<<
    return Fraction(num, den);
  }

  bool _isDigit(String c) => c.codeUnitAt(0) >= 0x30 && c.codeUnitAt(0) <= 0x39;
}

/// Aligns `w:` syllable lines to the note ids in [noteOrder] (which contains
/// `|` markers at barlines, matching the `|` advance in `w:`).
/// Applies `s:` symbol lines to a voice: aligns whitespace-separated tokens to
/// the notes in [noteOrder] (as `w:` aligns syllables — `*` skips a note, `|`
/// syncs to a barline), classifies each token, and returns the (possibly
/// rebuilt) [measures] plus the new annotations / dynamics. `"…"` tokens become
/// chord-symbol / text [Annotation]s, `!p!`…`!fff!` become [DynamicMarking]s,
/// and articulation / ornament decorations (`!trill!`, `.`, `~`, `H`…) merge
/// onto their aligned note.
({
  List<Measure> measures,
  List<Annotation> annotations,
  List<ChordSymbol> chordSymbols,
  List<DynamicMarking> dynamics,
}) _applySymbols(
  List<String> sLines,
  List<String> noteOrder,
  List<Measure> measures,
) {
  final tokens = <String>[];
  for (final line in sLines) {
    tokens.addAll(_splitSymbolTokens(line));
  }
  final annotations = <Annotation>[];
  final chordSymbols = <ChordSymbol>[];
  final dynamics = <DynamicMarking>[];
  final decoById = <String, ({Set<Articulation> artic, Ornament? ornament})>{};

  var ti = 0;
  for (final id in noteOrder) {
    if (ti >= tokens.length) break;
    if (id == '|') {
      while (ti < tokens.length && tokens[ti] == '|') {
        ti++;
      }
      continue;
    }
    var tok = tokens[ti];
    while (tok == '|' && ti + 1 < tokens.length) {
      ti++;
      tok = tokens[ti];
    }
    ti++;
    if (tok == '*' || tok == '|') continue; // skip this note
    final sym = _symbolOf(tok);
    if (sym == null) continue;
    if (sym.annotation != null) {
      annotations.add(Annotation(id, sym.annotation!));
    }
    if (sym.chord != null) {
      final c = sym.chord!;
      chordSymbols.add(
          ChordSymbol(id, c.root, c.kind, bass: c.bass, degrees: c.degrees));
    }
    if (sym.dynamic != null) dynamics.add(DynamicMarking(id, sym.dynamic!));
    if (sym.artic.isNotEmpty || sym.ornament != null) {
      final prev = decoById[id];
      decoById[id] = (
        artic: {...?prev?.artic, ...sym.artic},
        ornament: sym.ornament ?? prev?.ornament,
      );
    }
  }

  final outMeasures =
      decoById.isEmpty ? measures : _mergeDecorations(measures, decoById);
  return (
    measures: outMeasures,
    annotations: annotations,
    chordSymbols: chordSymbols,
    dynamics: dynamics,
  );
}

/// Splits an `s:` line into tokens on whitespace, keeping a quoted `"…"` chord
/// symbol or a `!…!` decoration (which may contain spaces) as one token.
List<String> _splitSymbolTokens(String line) {
  final tokens = <String>[];
  var i = 0;
  while (i < line.length) {
    final c = line[i];
    if (c == ' ' || c == '\t') {
      i++;
      continue;
    }
    if (c == '"' || c == '!') {
      final close = line.indexOf(c, i + 1);
      if (close < 0) {
        tokens.add(line.substring(i));
        break;
      }
      tokens.add(line.substring(i, close + 1));
      i = close + 1;
    } else {
      var j = i;
      while (j < line.length && line[j] != ' ' && line[j] != '\t') {
        j++;
      }
      tokens.add(line.substring(i, j));
      i = j;
    }
  }
  return tokens;
}

/// Classifies one `s:` token into its chord-symbol/text annotation, dynamic
/// level, and/or articulation + ornament, or null when it carries none.
({
  String? annotation,
  ParsedChordName? chord,
  DynamicLevel? dynamic,
  Set<Articulation> artic,
  Ornament? ornament,
})? _symbolOf(String tok) {
  if (tok.isEmpty) return null;
  // "…" chord symbol / text (drop a leading position marker ^_<>@).
  if (tok.startsWith('"')) {
    var text = tok.substring(
      1,
      tok.endsWith('"') ? tok.length - 1 : tok.length,
    );
    // ABC's own rule: an UNPREFIXED quoted string is a chord symbol, a
    // prefixed one is free text. So the prefix decides which channel the
    // string lands in, and a prefixed "Am" stays an annotation on purpose.
    final prefixed = text.isNotEmpty && '^_<>@'.contains(text[0]);
    if (prefixed) {
      text = text.substring(1);
    }
    text = text.trim();
    if (text.isEmpty) return null;
    // Classified the same way as the inline `"…"` form. ⚠️ This is the SECOND
    // of the two quoted-string paths in this file; classifying in only one of
    // them would make the same chord a ChordSymbol inline and an Annotation in
    // an `s:` line.
    final chord = prefixed ? null : parseChordName(text);
    return (
      annotation: chord == null ? text : null,
      chord: chord,
      dynamic: null,
      artic: const {},
      ornament: null,
    );
  }
  // !name! decoration, or a bare shorthand character (. ~ H L T M P u v > ^).
  final name = tok.startsWith('!')
      ? tok.substring(1, tok.endsWith('!') ? tok.length - 1 : tok.length)
      : tok;
  final dyn = DynamicLevel.values.asNameMap()[name];
  final artic = _symbolArtic(name);
  final orn = _symbolOrnament(name);
  if (dyn == null && artic == null && orn == null) return null;
  return (
    annotation: null,
    chord: null,
    dynamic: dyn,
    artic: artic == null ? const {} : {artic},
    ornament: orn,
  );
}

/// The articulation for an `s:` decoration name or shorthand char (mirrors the
/// inline `!…!` / shorthand mapping).
///
/// ⚠️ This is the SECOND of two articulation tables in this file — the other is
/// in `_applyDecoration` for inline `!…!` decorations. Adding a mark to only
/// one is a silent half-fix: the same decoration would read from a note and be
/// dropped from an `s:` line.
Articulation? _symbolArtic(String s) => switch (s) {
      'fermata' || 'invertedfermata' || 'H' => Articulation.fermata,
      'accent' || 'emphasis' || '>' || 'L' => Articulation.accent,
      'tenuto' => Articulation.tenuto,
      'marcato' || '^' => Articulation.marcato,
      'staccato' || '.' => Articulation.staccato,
      'upbow' || 'u' => Articulation.upBow,
      'downbow' || 'v' => Articulation.downBow,
      'staccatissimo' || 'wedge' => Articulation.staccatissimo,
      'breath' => Articulation.breath,
      'snap' => Articulation.snapPizzicato,
      'plus' || '+' => Articulation.stopped,
      'open' => Articulation.open,
      _ => null,
    };

/// The ornament for an `s:` decoration name or shorthand char.
Ornament? _symbolOrnament(String s) => switch (s) {
      'trill' || 'tr' || 'T' => Ornament.trill,
      'mordent' || 'lowermordent' || 'M' => Ornament.mordent,
      'uppermordent' || 'pralltriller' || 'P' => Ornament.shortTrill,
      'turn' || 'turnx' || '~' => Ornament.turn,
      'invertedturn' || 'invertedturnx' => Ornament.invertedTurn,
      _ => null,
    };

/// Rebuilds the notes named in [byId] with their `s:` articulations / ornament
/// merged in (other elements and measure fields are untouched).
List<Measure> _mergeDecorations(
  List<Measure> measures,
  Map<String, ({Set<Articulation> artic, Ornament? ornament})> byId,
) {
  MusicElement rebuild(MusicElement e) {
    if (e is! NoteElement || e.id == null) return e;
    final deco = byId[e.id];
    if (deco == null) return e;
    return e.copyWith(
      articulations: {...e.articulations, ...deco.artic},
      ornament: deco.ornament,
    );
  }

  return [
    for (final m in measures)
      m.copyWith(
        elements: [for (final e in m.elements) rebuild(e)],
        voice2: [for (final e in m.voice2) rebuild(e)],
      ),
  ];
}

List<Lyric> _alignLyrics(List<(int, int, int, String)> lines,
    List<String> noteOrder, List<int> offsets) {
  final byVerse = <int, List<Lyric>>{};
  var from = 0;
  var to = 0;
  for (final (verse, start, end, text) in lines) {
    while (from < offsets.length && offsets[from] < start) {
      from++;
    }
    if (to < from) to = from;
    while (to < offsets.length && offsets[to] < end) {
      to++;
    }
    (byVerse[verse] ??= [])
        .addAll(_alignVerse(text, noteOrder.getRange(from, to), verse));
  }
  final verses = byVerse.keys.toList()..sort();
  return [for (final verse in verses) ...byVerse[verse]!];
}

List<Lyric> _alignVerse(String line, Iterable<String> noteOrder, int verse) {
  final tokens = _splitSyllables(line).toList();
  final lyrics = <Lyric>[];
  var ti = 0;
  for (final id in noteOrder) {
    if (ti >= tokens.length) break;
    if (id == '|') {
      if (tokens[ti] == '|') ti++;
      continue;
    }
    if (tokens[ti] == '|') continue; // skip to the next bar
    final tok = tokens[ti++];
    if (tok == '*' || tok.isEmpty) continue; // skip this note
    // `_` holds the previous syllable over this note: a melisma, drawn
    // with an extender line after a word's last syllable.
    if (tok == '_') {
      if (lyrics.lastOrNull case final held? when !held.hyphenToNext) {
        lyrics.last = Lyric(held.elementId, held.text,
            extender: true, verse: verse, elidesToNext: held.elidesToNext);
      }
      continue;
    }
    // A trailing `-` is the syllable-break marker only when it is not itself
    // escaped — an odd number of backslashes before it means it is literal.
    var slashes = 0;
    for (var k = tok.length - 2; k >= 0 && tok[k] == r'\'; k--) {
      slashes++;
    }
    final hyphen = tok.endsWith('-') && slashes.isEven;
    final text =
        _unescapeSyllable(hyphen ? tok.substring(0, tok.length - 1) : tok);
    if (text.isEmpty) continue;
    lyrics.add(Lyric(id, text, hyphenToNext: hyphen, verse: verse));
  }
  return lyrics;
}

Iterable<String> _splitSyllables(String line) sync* {
  final buf = StringBuffer();
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    // A backslashed character is LITERAL and never a separator. Without this a
    // syllable containing `|` is cut short there, because `|` advances to the
    // next bar in a `w:` line. The escape is carried through and resolved by
    // [_unescapeSyllable], so `\~` stays a tilde rather than becoming a space.
    if (c == r'\' && i + 1 < line.length) {
      buf.write(c);
      buf.write(line[i + 1]);
      i++;
      continue;
    }
    if (c == ' ') {
      if (buf.isNotEmpty) {
        yield buf.toString();
        buf.clear();
      }
    } else if (c == '-') {
      buf.write('-');
      yield buf.toString();
      buf.clear();
    } else if (c == '_') {
      // A hold: `ing_` is `ing` and then `_`, as a space would part them.
      if (buf.isNotEmpty) {
        yield buf.toString();
        buf.clear();
      }
      yield '_';
    } else if (c == '|') {
      if (buf.isNotEmpty) {
        yield buf.toString();
        buf.clear();
      }
      yield '|';
    } else {
      buf.write(c);
    }
  }
  if (buf.isNotEmpty) yield buf.toString();
}

/// A `w:` syllable with its escapes resolved: `\x` is a literal x, and an
/// unescaped `~` is the hard space.
String _unescapeSyllable(String token) {
  final out = StringBuffer();
  for (var i = 0; i < token.length; i++) {
    if (token[i] == r'\' && i + 1 < token.length) {
      out.write(token[i + 1]);
      i++;
      continue;
    }
    out.write(token[i] == '~' ? ' ' : token[i]);
  }
  return out.toString();
}

Step _stepOf(String letter) => switch (letter) {
      'C' => Step.c,
      'D' => Step.d,
      'E' => Step.e,
      'F' => Step.f,
      'G' => Step.g,
      'A' => Step.a,
      _ => Step.b,
    };

/// The notated durations of [recs] (voice [voice], whose visible tuplets are
/// [tuplets]), and the hidden spans that time them.
///
/// A length no note value with up to two dots states — `c4/3` under
/// `L:1/8`, a sixth of a whole — is the next plain value up in a standard
/// tuplet ratio (p notes in the time of the largest power of two below p): a
/// quarter in 3:2. That is how the writer spells a HIDDEN span, which ABC
/// cannot draw (see `_hiddenScale` in the writer), and it beats rounding to
/// the nearest value, which ran the voice out of step with its bar. A run of
/// such notes in one ratio is one hidden span, cut where it would cross a
/// visible tuplet's edge. Other positive lengths use the nearest written
/// value with an exact hidden scale, such as a fragment split at a tempo.
(List<NoteDuration>, List<TupletSpan>) _hiddenRuns(
    List<_Rec> recs, int voice, List<TupletSpan> tuplets) {
  final durations = <NoteDuration>[];
  final ratios = <(int, int)?>[];
  for (final r in recs) {
    final exact = _exactDurationOf(r.dur);
    final scaled = exact == null ? _scaledDurationOf(r.dur) : null;
    final duration = exact ?? scaled?.$1 ?? _durationOf(r.dur);
    durations.add(duration);
    if (scaled != null) {
      ratios.add((scaled.$2, scaled.$3));
    } else if (exact == null && r.dur > Fraction.zero) {
      final written = duration.toFraction();
      final scale = r.dur * Fraction(written.denominator, written.numerator);
      ratios.add(scale.denominator == 1
          ? (2, 2 * scale.numerator)
          : (scale.denominator, scale.numerator));
    } else {
      ratios.add(null);
    }
  }
  final spans = <TupletSpan>[];
  var k = 0;
  while (k < recs.length) {
    final ratio = ratios[k];
    if (ratio == null) {
      k++;
      continue;
    }
    var end = k;
    while (end + 1 < recs.length && ratios[end + 1] == ratio) {
      end++;
    }
    // Cut the run where it would cross a visible span: it may hold one
    // whole, or lie inside one, but not overlap one's edge.
    for (var changed = true; changed;) {
      changed = false;
      for (final t in tuplets) {
        if (k < t.startIndex && t.startIndex <= end && end < t.endIndex) {
          end = t.startIndex - 1;
          changed = true;
        } else if (t.startIndex < k && k <= t.endIndex && t.endIndex < end) {
          end = t.endIndex;
          changed = true;
        }
      }
    }
    spans.add(TupletSpan(k, end,
        actual: ratio.$1, normal: ratio.$2, voice: voice, hidden: true));
    k = end + 1;
  }
  return (durations, spans);
}

/// The note value (with up to two dots) that is exactly [fraction], or null.
NoteDuration? _exactDurationOf(Fraction fraction) {
  for (var dots = 0; dots <= 2; dots++) {
    for (final base in DurationBase.values) {
      if (NoteDuration(base, dots: dots).toFraction() == fraction) {
        return NoteDuration(base, dots: dots);
      }
    }
  }
  return null;
}

/// [fraction] as an undotted note value inside a standard tuplet — p notes
/// in the time of the largest power of two below p, the simplest p first —
/// with that (p, q), or null.
(NoteDuration, int, int)? _scaledDurationOf(Fraction fraction) {
  for (var p = 3; p <= 15; p++) {
    if (p & (p - 1) == 0) continue; // a power of two: no standard tuplet
    var q = 1;
    while (q * 2 < p) {
      q *= 2;
    }
    final value = fraction * Fraction(p, q);
    for (final base in DurationBase.values) {
      if (NoteDuration(base).toFraction() == value) {
        return (NoteDuration(base), p, q);
      }
    }
  }
  return null;
}

/// Maps a whole-note [fraction] to the nearest notated duration (base + dots).
NoteDuration _durationOf(Fraction fraction) {
  // Derived from the model rather than restated. This was the FIFTH hand-copy
  // of the base-value table in the codebase, and like the others it had drifted:
  // it stopped at the breve, so a longa was clamped to half its length, and it
  // knew nothing shorter than a 64th. Longest first, so the search prefers an
  // undotted long value over a dotted shorter one.
  final bases = [
    for (final b in DurationBase.values) (b, b.wholeValue.$1 / b.wholeValue.$2),
  ]..sort((x, y) => y.$2.compareTo(x.$2));
  const dotMul = [1.0, 1.5, 1.75];
  final target = fraction.numerator / fraction.denominator;
  for (var dots = 0; dots < dotMul.length; dots++) {
    for (final (base, value) in bases) {
      if ((value * dotMul[dots] - target).abs() < 1e-9) {
        return NoteDuration(base, dots: dots);
      }
    }
  }
  var best = bases.first;
  var bestDiff = double.infinity;
  for (final b in bases) {
    final d = (b.$2 - target).abs();
    if (d < bestDiff) {
      bestDiff = d;
      best = b;
    }
  }
  return NoteDuration(best.$1);
}
