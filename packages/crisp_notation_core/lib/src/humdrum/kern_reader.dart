/// Humdrum `**kern` import (subset): a `**kern` document → [Score]. Reads the
/// subset the writer emits — per spine: clef (with mid-score changes),
/// key/time signatures (incl. common/cut and additive), measures,
/// notes/chords, rests, durations (breve…64th with dots), ties, articulations,
/// ornaments and tuplets (reciprocal durations → `TupletSpan`s). Unsupported
/// records are ignored. Pickup is detected from a short first measure.
///
/// A single spine parses to a [Score]; two spines to a [GrandStaff]
/// ([grandStaffFromKern]); any number to a [StaffSystem] ([staffSystemFromKern]).
/// Pure Dart.
library;

import '../internal/staff_tempos.dart';
import '../internal/volta.dart';
import '../layout/grand_staff.dart';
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
import 'kern_rhythm.dart';

/// `**dynam` token → the model dynamic level (the inverse of `level.name`).
final _dynamLevels = {for (final l in DynamicLevel.values) l.name: l};

/// `!!nav:` comment value → the model navigation mark (inverse of `.name`).
final _navMarks = {for (final n in NavigationMark.values) n.name: n};

const _recipBases = {
  '0': DurationBase.breve,
  // Humdrum `00` = long, `000` = maxima (Renaissance polyphony), both exact.
  //
  // Both used to collapse onto `breve` because the model stopped there, which
  // halved every long — a cross-format round-trip caught it once the LilyPond
  // side started reading `\longa` correctly.
  '00': DurationBase.long,
  '000': DurationBase.maxima,
  '1': DurationBase.whole,
  '2': DurationBase.half,
  '4': DurationBase.quarter,
  '8': DurationBase.eighth,
  '16': DurationBase.sixteenth,
  '32': DurationBase.thirtySecond,
  '64': DurationBase.sixtyFourth,
  '128': DurationBase.oneHundredTwentyEighth,
  '256': DurationBase.twoHundredFiftySixth,
  '512': DurationBase.fiveHundredTwelfth,
  '1024': DurationBase.oneThousandTwentyFourth,
};

/// Splits a kern reciprocal token into its numerator and denominator.
///
/// A plain `12` is the reciprocal 12/1. Humdrum also writes RATIONAL
/// reciprocals as `N%M`, meaning a duration of `M/N` whole notes — the only way
/// to record a tuplet whose sounding value is not a unit fraction, such as the
/// 2/7 of a whole that a septuplet quarter in the time of 8 occupies. Returns
/// null when the token carries no reciprocal at all.
({int n, int m})? _recipParts(String subtoken) {
  final match = RegExp(r'(\d+)(?:%(\d+))?').firstMatch(subtoken);
  if (match == null) return null;
  final n = int.tryParse(match[1]!);
  final m = match[2] == null ? 1 : int.tryParse(match[2]!);
  if (n == null || m == null || n <= 0 || m <= 0) return null;
  return (n: n, m: m);
}

/// The written note value a reciprocal of `n/m` is notated with: the largest
/// power-of-two reciprocal that does not exceed it. `12` (a triplet eighth)
/// notates as an eighth; `7%2` notates as a half.
int _writtenRecipFor(int n, int m) {
  var p = 1;
  while ((p * 2) * m <= n && p < 1024) {
    p *= 2;
  }
  return p;
}

/// Parses a `**kern` document into a single-staff [Score]. The first `**kern`
/// spine supplies the notes. Tempo comes from the shared document clock.
///
/// Throws [FormatException] on documents this subset cannot represent.
Score scoreFromKern(String kern) {
  final lines = kern.split('\n');
  final cols = _kernSpineColumns(lines);
  if (cols.isEmpty) throw const FormatException('not a **kern document');
  return _KernReader(lines, _spineLayout(lines), _kernTempos(lines),
          staffIndex: 0)
      .read();
}

/// Parses a two-spine `**kern` document into a [GrandStaff]. The two `**kern`
/// spines are assigned to the upper and lower staves by their leading clef
/// (treble family → upper, bass family → lower); when the clefs don't
/// disambiguate, the right-hand (higher-numbered) column is taken as the upper
/// staff, matching the Humdrum convention that spines run low-to-high left to
/// right. Element ids are unique across both staves.
///
/// This is the shape optical music recognition produces for piano/grand-staff
/// scores (see `omr/omr.dart`). Throws [FormatException] if the document does
/// not hold at least two `**kern` spines.
GrandStaff grandStaffFromKern(String kern) {
  final lines = kern.split('\n');
  final cols = _kernSpineColumns(lines);
  if (cols.length < 2) {
    throw const FormatException('grand staff needs two **kern spines');
  }
  final layout = _spineLayout(lines);
  final tempos = _kernTempos(lines);
  final a = _spineScore(lines, layout, tempos, 0);
  final b = _spineScore(lines, layout, tempos, 1);
  final aUpper = _isUpperClef(a.clef);
  final bUpper = _isUpperClef(b.clef);
  // Clef-based assignment; fall back to column order (rightmost = upper).
  final upperIsA = aUpper == bUpper ? false : aUpper;
  return GrandStaff(
    upper: upperIsA ? a : b,
    lower: upperIsA ? b : a,
  );
}

/// Imports Humdrum `**kern` straight into a paginating [MultiPartScore] — its
/// spines line-break together into aligned systems and paginate (feed it to
/// `layoutMultiPartPages` / `MultiPartView`).
MultiPartScore multiPartScoreFromKern(String kern) =>
    MultiPartScore.fromStaffSystem(staffSystemFromKern(kern));

/// Parses every `**kern` spine into a [StaffSystem], ordered top to bottom
/// (rightmost Humdrum spine — the highest-sounding part — on top). Element ids
/// are unique across staves. Throws [FormatException] if there are no spines.
StaffSystem staffSystemFromKern(String kern) {
  final lines = kern.split('\n');
  final cols = _kernSpineColumns(lines);
  if (cols.isEmpty) throw const FormatException('not a **kern document');
  final layout = _spineLayout(lines);
  // Kern staves are tagged 0..N-1 left to right; the rightmost (highest tag) is
  // the highest-sounding part, so it goes on top.
  final tempos = _kernTempos(lines);
  final staves = [
    for (var s = cols.length - 1; s >= 0; s--)
      _spineScore(lines, layout, tempos, s)
  ];
  return StaffSystem(staves);
}

/// Reads one kern staff (by its 0-based index) into a [Score], giving its
/// element ids a staff-specific prefix so they stay unique across staves.
Score _spineScore(List<String> lines, List<List<int>> layout,
        _KernTempos tempos, int staffIndex) =>
    _KernReader(lines, layout, tempos,
            staffIndex: staffIndex, idPrefix: 's${staffIndex}e')
        .read();

/// Per line, the original **kern staff index for each tab column (or -1 for a
/// non-kern spine such as `**dynam`); with [origins], every column's index
/// in the exclusive-interpretation header instead. Follows Humdrum spine manipulators — `*^`
/// (split into two sub-spines), `*v` (merge adjacent sub-spines), `*-`
/// (terminate) — so a staff can be located in its *current* columns even after
/// a spine to its **left** splits (which shifts everything right of it).
List<List<int>> _spineLayout(List<String> lines, {bool origins = false}) {
  var spines = <int>[];
  var kernNext = 0;
  final perLine = <List<int>>[];
  for (final raw in lines) {
    final line = raw.trimRight();
    if (line.isEmpty || line.startsWith('!')) {
      perLine.add(List.of(spines));
      continue;
    }
    final cols = line.split('\t');
    if (cols.any((t) => t.startsWith('**'))) {
      spines = origins
          ? [for (var c = 0; c < cols.length; c++) c]
          : [for (final t in cols) isKernSpine(t) ? kernNext++ : -1];
      perLine.add(List.of(spines));
      continue;
    }
    if (cols.length == spines.length &&
        cols.every((t) => t.startsWith('*')) &&
        cols.any((t) => t == '*^' || t == '*v' || t == '*-')) {
      final next = <int>[];
      for (var i = 0; i < cols.length; i++) {
        switch (cols[i]) {
          case '*^': // split: two sub-spines keep the parent's staff tag
            next.add(spines[i]);
            next.add(spines[i]);
          case '*-': // terminate: drop this column
            break;
          case '*v': // merge this and following *v columns into one
            next.add(spines[i]);
            while (i + 1 < cols.length && cols[i + 1] == '*v') {
              i++;
            }
          default:
            next.add(spines[i]);
        }
      }
      spines = next;
      perLine.add(List.of(spines));
      continue;
    }
    perLine.add(List.of(spines));
  }
  return perLine;
}

/// The tab-column indices that carry a kern-family exclusive interpretation,
/// taken from the first record that declares any. Empty when the document has
/// none.
List<int> _kernSpineColumns(List<String> lines) {
  for (final raw in lines) {
    final cols = raw.trimRight().split('\t');
    if (!cols.any(isKernSpine)) continue;
    return [
      for (var i = 0; i < cols.length; i++)
        if (isKernSpine(cols[i])) i,
    ];
  }
  return const [];
}

/// Whether [clef] belongs to the treble (upper-staff) family.
bool _isUpperClef(Clef clef) => switch (clef) {
      Clef.treble ||
      Clef.treble8va ||
      Clef.treble8vb ||
      Clef.frenchViolin ||
      Clef.soprano ||
      Clef.mezzoSoprano =>
        true,
      _ => false,
    };

typedef _KernTempos = ({
  Tempo? initial,
  Map<int, (Fraction, Tempo)> atLine,
});

_KernTempos _kernTempos(List<String> lines) {
  final changes = <int, (Fraction, Tempo)>{};
  if (!lines.any((line) => line.contains('*MM'))) {
    return (initial: null, atLine: changes);
  }
  final rhythm = KernRhythm();
  Tempo? initial;
  var barStart = Fraction.zero;
  var inMeasure = false;
  for (final (index, line) in lines.indexed) {
    final cells = line.trimRight().split('\t');
    if (cells.first.startsWith('=')) {
      barStart = rhythm.time;
      inMeasure = true;
    }
    // A conflicting mark in the rightmost kern spine wins (upper staff).
    for (var c = cells.length - 1; c >= 0; c--) {
      final token = cells[c];
      if (!rhythm.isKernAt(c) || !token.startsWith('*MM')) continue;
      final bpm = double.tryParse(token.substring(3));
      if (bpm == null || !bpm.isFinite || bpm <= 0) continue;
      final tempo = Tempo(bpm);
      if (inMeasure) {
        changes[index] = (rhythm.time - barStart, tempo);
      } else {
        initial = tempo;
      }
      break;
    }
    if (rhythm.advance(cells)) inMeasure = true;
  }
  return (initial: initial, atLine: changes);
}

class _KernReader {
  final List<String> lines;
  // Per-line staff tag for each tab column (from `_spineLayout`).
  final List<List<int>> layout;
  // Which kern staff this reader extracts (its columns are those tagged with
  // this index in [layout]; the first is voice 1, a second is voice 2).
  final int staffIndex;
  final String idPrefix;
  final _KernTempos tempos;
  _KernReader(this.lines, this.layout, this.tempos,
      {required this.staffIndex, this.idPrefix = 'e'});

  int _nextId = 0;
  bool _started = false;
  // A `|:` on a barline marks the NEXT measure as a repeat start.
  bool _pendingStartRepeat = false;
  // A `!!nav:` comment marks the measure it precedes.
  // The passes of the ending a section label opened, over every bar until
  // the next label; null outside an ending.
  List<int>? _sectionVolta;
  // The document's expansion list (`*>[A,A1,A,A2]`), section labels in the
  // order they are played; null when it has none.
  List<String>? _expansion;

  // The section label (not an ending) the bars are in, for repeat counts.
  String? _plainSection;

  /// The most times [label] is played in a row in the expansion list.
  int _longestRun(String label) {
    var best = 0, run = 0;
    for (final s in _expansion ?? const <String>[]) {
      run = s == label ? run + 1 : 0;
      if (run > best) best = run;
    }
    return best;
  }

  // A section label naming an ending: an optional section letter (with any
  // primes), then the ending's number.
  static final _endingLabel = RegExp(r"^([A-Z]?'*)(\d+)$");

  /// The passes the expansion list takes ending [label] (of section [base])
  /// on: each time it plays the ending, how many times its section has been
  /// played in that stretch (or, for a bare `*>1`, how many endings). The
  /// count restarts when another section comes between, so a da capo
  /// replaying `A,A1,A,A2` adds no passes.
  List<int> _expansionPasses(String label, String base) {
    final passes = <int>[];
    var played = 0;
    for (final s in _expansion ?? const <String>[]) {
      final sBase = _endingLabel.firstMatch(s)?[1];
      if (base.isEmpty ? sBase == '' : s == base) {
        played++;
      } else if (sBase != base) {
        played = 0; // another section: a new stretch
      }
      if (s == label && played > 0 && !passes.contains(played)) {
        passes.add(played);
      }
    }
    return passes;
  }

  NavigationMark? _pendingNav;
  // Column indices of parallel `**text` lyric spines, in verse order.
  final _textCols = <int>[];
  // Column index of a parallel `**dynam` spine, if any.
  int? _dynamCol;
  // Column index of a parallel `**mxhm` harmony spine, if any.
  int? _harmCol;

  /// Column index of a parallel `**fb` figured-bass spine, if any.
  int? _fbCol;
  final _figuredBass = <FiguredBass>[];
  // Lyrics gathered from the `**text` spines, anchored to their note's id.
  final _lyrics = <Lyric>[];
  // Dynamics gathered from the `**dynam` spine.
  final _dynamics = <DynamicMarking>[];

  // Spans: hairpins from `**dynam` (`<`/`>` … `[`/`]`), ottavas and pedals
  // from interpretations, glissandos from `H` … `h` on notes.
  final _hairpins = <Hairpin>[];
  final _ottavas = <Ottava>[];
  final _pedals = <Pedal>[];
  final _glissandos = <Glissando>[];
  (String, HairpinType)? _openHairpin;
  bool? _ottavaPending; // the next note starts an ottava (true: down)
  (String, bool)? _openOttava;
  var _pedalPending = false;
  var _pedalReleasePending = false;
  String? _openPedal;
  String? _openGliss;
  // A glissando open in each inner voice (sub-spines 2-4).
  final _openExtraGliss = List<String?>.filled(3, null);
  String? _lastNoteId;
  // Chord symbols gathered from the `**mxhm` spine.
  final _chordSymbols = <ChordSymbol>[];

  /// [cols] of line [li] placed at their header columns. Where a spine is
  /// split, its first sub-spine stands for it.
  List<String> _byOrigin(List<String> cols, int li) {
    final origins = li < _origins.length ? _origins[li] : const <int>[];
    if (origins.length != cols.length) return cols;
    final width = origins.fold<int>(0, (w, o) => o + 1 > w ? o + 1 : w);
    final out = List.filled(width, '.');
    for (var c = cols.length - 1; c >= 0; c--) {
      out[origins[c]] = cols[c];
    }
    return out;
  }

  /// Reads this row's parallel `**text`/`**dynam` columns as [note]'s syllables
  /// (one per verse) and its dynamic. A trailing `-` on a syllable marks a word
  /// that continues onto the next note; leading/trailing hyphens are stripped.
  void _readMarkings(List<String> cols, MusicElement note) {
    if (note is! NoteElement || note.id == null) return;
    for (var v = 0; v < _textCols.length; v++) {
      final c = _textCols[v];
      if (c >= cols.length) continue;
      var raw = cols[c];
      if (raw == '.' || raw.isEmpty || raw.startsWith('*') || raw == '=') {
        continue;
      }
      // Humdrum reads a record's kind from its first character, so a syllable
      // beginning with `*`, `!` or `=` is written with a leading backslash to
      // keep the row DATA — see `_spineToken` in the writer. Strip it back off.
      if (raw.length > 1 && raw[0] == r'\' && '*!='.contains(raw[1])) {
        raw = raw.substring(1);
      }
      final hyphen = raw.endsWith('-');
      final text = raw.replaceAll(RegExp(r'^-+|-+$'), '');
      if (text.isNotEmpty) {
        _lyrics.add(Lyric(note.id!, text, verse: v + 1, hyphenToNext: hyphen));
      }
    }
    final dc = _dynamCol;
    if (dc != null && dc < cols.length) {
      // Space-separated subtokens: a dynamic and hairpin marks.
      for (final part in cols[dc].trim().split(' ')) {
        if (_dynamLevels[part] case final level?) {
          _dynamics.add(DynamicMarking(note.id!, level));
        } else if (part == '[' || part == ']') {
          if (_openHairpin case (final start, final type)
              when start != note.id) {
            _hairpins.add(Hairpin(start, note.id!, type));
          }
          _openHairpin = null;
        } else if (part == '<' || part == '>') {
          _openHairpin = (
            note.id!,
            part == '<' ? HairpinType.crescendo : HairpinType.diminuendo,
          );
        }
      }
    }
    final fc = _fbCol;
    if (fc != null && fc < cols.length) {
      var raw = cols[fc].trim();
      if (raw.length > 1 && raw[0] == r'\' && '*!='.contains(raw[1])) {
        raw = raw.substring(1);
      }
      if (raw.isNotEmpty && raw != '.') {
        _figuredBass.add(FiguredBass(note.id!, raw.split(' ')));
      }
    }
    final hc = _harmCol;
    if (hc != null && hc < cols.length) {
      var raw = cols[hc].trim();
      if (raw.length > 1 && raw[0] == r'\' && '*!='.contains(raw[1])) {
        raw = raw.substring(1);
      }
      // `**mxhm` tokens are chord LABELS, read by the parser that reads ABC's
      // quoted strings and MEI's `<harm>`. A token that names no chord is left
      // alone rather than forced into a triad.
      final parsed = parseChordName(raw);
      if (parsed != null) {
        _chordSymbols.add(ChordSymbol(note.id!, parsed.root, parsed.kind,
            bass: parsed.bass, degrees: parsed.degrees));
      }
    }
  }

  Clef _clef = Clef.treble;
  KeySignature _key = const KeySignature(0);

  final _measures = <Measure>[];
  var _current = <MusicElement>[];
  // Grace notes (`q`/`qq`) awaiting attachment to the next principal note.
  var _pendingGraces = <Pitch>[];
  var _pendingGraceStyle = GraceStyle.acciaccatura;
  // Which of [_pendingGraces] tie into the principal (`[8gq` then `4g]`).
  var _pendingGraceTies = <int>{};
  // The same, per extra sub-spine (voices 2-4).
  final _extraGraces = [<Pitch>[], <Pitch>[], <Pitch>[]];
  final _extraGraceStyles = [
    GraceStyle.acciaccatura,
    GraceStyle.acciaccatura,
    GraceStyle.acciaccatura,
  ];
  final _extraGraceTies = [<int>{}, <int>{}, <int>{}];
  // Voices 2-4 — the extra sub-spines after `*^` split(s) of this staff.
  var _extraVoices = [<MusicElement>[], <MusicElement>[], <MusicElement>[]];
  // Per-element tuplet ratio (null = not a tuplet), aligned with [_current].
  var _currentRatios = <({int actual, int normal})?>[];

  /// Per-element tuplet ratios for the sub-spines that become voices 2-4. The
  /// reader used to collect these for the MAIN spine only, so a tuplet living
  /// entirely in an inner voice was silently un-tripleted — a triplet eighth in
  /// voice 2 came back an eighth, a third too long.
  var _extraRatios = [
    <({int actual, int normal})?>[],
    <({int actual, int normal})?>[],
    <({int actual, int normal})?>[],
  ];
  final _slurs = <Slur>[];

  /// The unclosed slur start at each nesting LEVEL.
  ///
  /// ⚠️ Humdrum marks a second, concurrent slur `&(`/`&)` and a third
  /// `&&(`/`&&)`. Reading those as plain `(`/`)` merged two overlapping slurs
  /// into one and lost the outer of a nested pair — and a chain sharing a
  /// boundary note (`a-b` then `b-c`) collapsed to a slur from b to itself.
  final _openSlurs = <int, String>{};
  Clef? _pendingClef;
  KeySignature? _pendingKey;
  TimeSignature? _pendingTime;

  /// Per line, each column's index in the header: the parallel spines are
  /// found by it, so a kern split to their left does not shift them.
  late final _origins = _spineLayout(lines, origins: true);

  String _newId() => '$idPrefix${_nextId++}';

  Score read() {
    for (var li = 0; li < lines.length; li++) {
      final line = lines[li].trimRight();
      if (line.isEmpty) continue;
      if (tempos.atLine[li] case (final onset, final tempo)) {
        _pendingTempos[onset] = tempo;
      }
      if (line.startsWith('!')) {
        if (line.startsWith('!!!')) {
          _reference(line);
        } else if (line.startsWith('!!nav:')) {
          // Navigation has no standard kern token; carried as a local comment.
          _pendingNav = _navMarks[line.substring(6).trim()];
        } else if (!line.startsWith('!!')) {
          // A LOCAL comment (single `!`) attaches to the next data record in
          // its spine — which is exactly what a text mark on a note is. `!!`
          // is global and `!!!` a reference record, so neither applies.
          //
          // ⚠️ But a STRUCTURED directive is not a text mark, and real corpora
          // are made of almost nothing else: 68,161 `!LO:…` layout directives
          // against 58 plain comments across 3,000 corpus files — and those 58
          // are `null` and `.`. Reading them all cost 204 round trips.
          final cells = line.split('\t');
          final firstKern = layout[li].indexWhere((tag) => tag >= 0);
          final body = cells[firstKern.clamp(0, cells.length - 1)].substring(1);
          if (!_localDirective.hasMatch(body)) {
            final text = body.trim();
            if (text.isNotEmpty) _pendingAnnotations.add(text);
          }
        }
        continue; // reference records handled; other comments skipped
      }
      final cols = line.split('\t');
      // Detect parallel `**text` (lyric) and `**dynam` spines once, at the
      // exclusive-interp header (the paired writer keeps their columns fixed).
      if (_textCols.isEmpty && cols.contains('**text')) {
        for (var c = 0; c < cols.length; c++) {
          if (cols[c] == '**text') _textCols.add(c);
        }
      }
      if (_harmCol == null && cols.contains('**mxhm')) {
        _harmCol = cols.indexOf('**mxhm');
      }
      if (_fbCol == null && cols.contains('**fb')) {
        _fbCol = cols.indexOf('**fb');
      }
      if (_dynamCol == null && cols.contains('**dynam')) {
        _dynamCol = cols.indexOf('**dynam');
      }
      // This staff's columns on this line — first is voice 1, a second (from a
      // `*^` split) is voice 2. Spine splits in *other* staves shift columns;
      // the layout tracks that so we always read the right ones.
      final tags = li < layout.length ? layout[li] : const <int>[];
      final myCols = [
        for (var c = 0; c < cols.length && c < tags.length; c++)
          if (tags[c] == staffIndex) c,
      ];
      if (myCols.isEmpty) continue;
      String at(int c) => c < cols.length ? cols[c] : cols.last;
      final token = at(myCols.first);
      if (token.startsWith('**')) continue; // exclusive-interpretation header
      if (token == '*-') continue; // this staff's spine terminates
      if (token == '*^' || token == '*v') continue; // splits: handled by layout
      if (token.startsWith('=')) {
        // Repeat barlines: `:|` ends a repeat (on the measure just closed),
        // `|:` starts one (on the measure about to begin). A leading start-
        // repeat barline (no measure yet accumulated) only stages the flag.
        final endRep = token.contains(':|');
        // The token also carries the barline STYLE. A repeat token occupies the
        // same slot and is already read above, so it leaves the style normal
        // rather than being mistaken for one.
        final style = endRep || token.contains('|:')
            ? BarlineStyle.normal
            : switch (token.replaceAll(RegExp(r'[0-9]'), '')) {
                '==' || '==|!' => BarlineStyle.finalBar,
                '=||' => BarlineStyle.doubleBar,
                '=-' => BarlineStyle.none,
                '=!' => BarlineStyle.heavy,
                '=!|' => BarlineStyle.reverseFinal,
                '="' => BarlineStyle.dotted,
                "='" => BarlineStyle.short,
                '=`' => BarlineStyle.tick,
                _ => BarlineStyle.normal,
              };
        if (_current.isNotEmpty || _extraVoices.any((v) => v.isNotEmpty)) {
          _finishMeasure(endRepeat: endRep, barline: style);
        } else if (endRep && _measures.isNotEmpty) {
          _measures[_measures.length - 1] =
              _measures.last.copyWith(endRepeat: true);
        }
        // A section the expansion list plays more than twice running
        // (`[A,A,A,B]`) is a repeat with that count.
        if (endRep && _measures.isNotEmpty) {
          if (_plainSection case final label?) {
            final times = _longestRun(label);
            if (times > 2) {
              _measures[_measures.length - 1] =
                  _measures.last.copyWith(repeatTimes: times);
            }
          }
        }
        _pendingTempos.clear();
        _pendingStartRepeat = token.contains('|:');
      } else if (token.startsWith('*>[')) {
        // The expansion list: the order sections are played in. It says which
        // passes each ending is taken on (`[A,A1,A,A1,A,A2]`: A1 twice).
        _expansion ??= token
            .substring(3, token.endsWith(']') ? token.length - 1 : null)
            .split(',')
            .map((s) => s.trim())
            .toList();
      } else if (token.startsWith('*>')) {
        // A section label. One ending in a number (`*>A1`, `*>B2`, or a bare
        // `*>1`) opens that ending; any other closes it. The section — and
        // the ending — runs on over every bar until the next label.
        final label = token.substring(2).trim();
        final ending = _endingLabel.firstMatch(label);
        if (ending == null) {
          _sectionVolta = null;
          _plainSection = label;
        } else {
          final base = ending[1]!;
          var passes = _expansionPasses(label, base);
          // Two endings of one section on the same pass (`[A,B,B1,B2,C]`,
          // played straight through) say nothing about passes: their
          // numbers do.
          final others = {
            for (final s in _expansion ?? const <String>[])
              if (s != label && _endingLabel.firstMatch(s)?[1] == base) s,
          };
          if (others
              .any((o) => _expansionPasses(o, base).any(passes.contains))) {
            passes = const [];
          }
          _sectionVolta = passes.isEmpty ? [int.parse(ending[2]!)] : passes;
          if (_sectionVolta!.first < 1) _sectionVolta = null;
        }
      } else if (token.startsWith('*')) {
        _interpretation(token);
      } else if (!token.startsWith('.')) {
        // `.` and its null-token variants (`..`, `./`, `.\`) carry no event.
        // Grace note (`q` acciaccatura / `qq` appoggiatura): accumulate for the
        // next principal note rather than adding a timed element.
        MusicElement? el;
        try {
          if (token.contains('q')) {
            _pendingGraceStyle =
                _addGrace(token, _pendingGraces, _pendingGraceTies) ??
                    _pendingGraceStyle;
          } else {
            _started = true;
            el = _element(token,
                graceNotes: _pendingGraces,
                graceStyle: _pendingGraceStyle,
                graceTies: _pendingGraceTies);
          }
        } on FormatException {
          // A single unparseable token (exotic/editorial marker, unmeasured
          // chant note without a duration): skip it rather than reject the
          // whole score. Robustness for large real-world corpora.
          el = null;
        }
        if (el != null) {
          _current.add(el);
          _currentRatios.add(_tupletRatioOf(token.split(' ').first));
          _trackSlur(token, el.id);
          if (el is NoteElement) _trackSpans(token, el.id);
          if (_pendingAnnotations.isNotEmpty && el.id != null) {
            for (final t in _pendingAnnotations) {
              _annotations.add(Annotation(el.id!, t));
            }
          }
          _pendingAnnotations.clear();
          _readMarkings(_byOrigin(cols, li), el);
          _pendingGraces = [];
          _pendingGraceStyle = GraceStyle.acciaccatura;
          _pendingGraceTies = {};
        }
      }
      // Extra sub-spines → voices 2-4 (the model holds four; tuplets/slurs stay
      // on voice 1). Data tokens only; skip nulls and control tokens.
      // Where voice 1 is silent, the row's dynamics, lyrics and harmony
      // belong to the first inner voice sounding.
      var marked = !token.startsWith('.') && !token.contains('r');
      for (var v = 1; v < myCols.length && v <= 3; v++) {
        final tv = at(myCols[v]);
        if (!tv.startsWith('.') &&
            !tv.startsWith('*') &&
            !tv.startsWith('=') &&
            !tv.startsWith('!')) {
          try {
            // ⚠️ Graces here too: read as notes, each was an extra eighth in
            // the inner voice, and the voice overran its bar.
            if (tv.contains('q')) {
              _extraGraceStyles[v - 1] =
                  _addGrace(tv, _extraGraces[v - 1], _extraGraceTies[v - 1]) ??
                      _extraGraceStyles[v - 1];
              continue;
            }
            final inner = _element(tv,
                graceNotes: List.of(_extraGraces[v - 1]),
                graceStyle: _extraGraceStyles[v - 1],
                graceTies: Set.of(_extraGraceTies[v - 1]));
            _extraVoices[v - 1].add(inner);
            if (!marked && inner is NoteElement) {
              _readMarkings(_byOrigin(cols, li), inner);
              marked = true;
            }
            if (inner case NoteElement(:final id?)) {
              _openExtraGliss[v - 1] =
                  _trackGliss(tv, id, _openExtraGliss[v - 1]);
            }
            _extraGraces[v - 1].clear();
            _extraGraceTies[v - 1].clear();
            _extraGraceStyles[v - 1] = GraceStyle.acciaccatura;
            _extraRatios[v - 1].add(_tupletRatioOf(tv.split(' ').first));
          } on FormatException {
            // skip an unparseable voice token (see above)
          }
        }
      }
    }
    if (_current.isNotEmpty || _extraVoices.any((v) => v.isNotEmpty)) {
      _finishMeasure();
    }
    return Score(
      clef: _leadingClef,
      keySignature: _leadingKey,
      timeSignature: _leadingTime,
      measures: withDetectedPickup(
          withVoltaOpenEnds(
              _measures, (last) => !voltaHookedByBarline(_measures, last)),
          _leadingTime),
      slurs: _slurs,
      lyrics: _lyrics,
      dynamics: _dynamics,
      hairpins: _hairpins,
      ottavas: _ottavas,
      pedals: _pedals,
      glissandos: _glissandos,
      annotations: _annotations,
      chordSymbols: _chordSymbols,
      figuredBass: _figuredBass,
      tempo: tempos.initial,
      metadata: ScoreMetadata(
        title: _title,
        composer: _composer,
        lyricist: _lyricist,
        copyright: _copyright,
        instrument: _instrument,
      ),
    );
  }

  String? _title, _composer, _lyricist, _copyright, _instrument;

  /// Parses a `!!!KEY: value` bibliographic reference record.
  void _reference(String line) {
    final match = RegExp(r'^!!!([A-Za-z0-9]+):\s?(.*)$').firstMatch(line);
    if (match == null) return;
    final value = match[2]!.trim();
    if (value.isEmpty) return;
    switch (match[1]) {
      case 'OTL':
        _title = value;
      case 'COM':
        _composer = value;
      case 'LYR':
        _lyricist = value;
      case 'YEC':
        _copyright = value;
    }
  }

  // Leading (document-initial) signatures, captured before the first note.
  Clef _leadingClef = Clef.treble;
  KeySignature _leadingKey = const KeySignature(0);
  TimeSignature? _leadingTime;

  /// Opens and closes the spans that wait on the next note [id]: an ottava
  /// or pedal an interpretation announced, a pedal release, and a glissando
  /// (`H` starts one, `h` ends it).
  void _trackSpans(String token, String? id) {
    if (id == null) return;
    if (_ottavaPending case final down?) {
      _openOttava = (id, down);
      _ottavaPending = null;
    }
    if (_pedalReleasePending) {
      if (_openPedal case final start? when start != id) {
        _pedals.add(Pedal(start, id));
      }
      _openPedal = null;
      _pedalReleasePending = false;
    }
    if (_pedalPending) {
      _openPedal = id;
      _pedalPending = false;
    }
    _openGliss = _trackGliss(token, id, _openGliss);
    _lastNoteId = id;
  }

  /// Ends the glissando [open] on [id] at an `h`, and returns the one left
  /// open after [token] (`H` starts one).
  String? _trackGliss(String token, String id, String? open) {
    if (token.contains('h')) {
      if (open case final start? when start != id) {
        _glissandos.add(Glissando(start, id));
      }
      open = null;
    }
    return token.contains('H') ? id : open;
  }

  /// Records kern slur markers on [id].
  ///
  /// Each marker carries its own level in the number of leading `&`, so a note
  /// closing one slur and opening another is unambiguous. ⚠️ CLOSES are taken
  /// before OPENS, so a shared boundary note ends the running slur rather than
  /// starting one that immediately closes.
  void _trackSlur(String token, String? id) {
    if (id == null) return;
    for (final m in RegExp(r'(&*)\)').allMatches(token)) {
      final level = m[1]!.length;
      final open = _openSlurs.remove(level);
      if (open != null) _slurs.add(Slur(open, id));
    }
    for (final m in RegExp(r'(&*)\(').allMatches(token)) {
      _openSlurs[m[1]!.length] = id;
    }
  }

  final _pendingTempos = <Fraction, Tempo>{};
  final _pendingInlineClefs = <InlineClefChange>[];

  /// A Humdrum local DIRECTIVE (`!LO:…` layout and friends) rather than a text
  /// mark. Our own writer shields a text that would look like one by putting a
  /// space after the `!`, which no directive has.
  static final _localDirective = RegExp(r'^[A-Za-z]{1,8}:');

  /// Local comments seen since the last data record, awaiting their note.
  final _pendingAnnotations = <String>[];
  final _annotations = <Annotation>[];

  void _finishMeasure(
      {bool endRepeat = false, BarlineStyle barline = BarlineStyle.normal}) {
    final (main, mainSpans) = _nestedSpansOf(_current, _currentRatios);
    final extra = [
      for (var v = 0; v < _extraRatios.length; v++)
        _nestedSpansOf(_extraVoices[v], _extraRatios[v]),
    ];
    final measure = Measure(
      main,
      barline: barline,
      inlineClefs: List.of(_pendingInlineClefs),
      voice2: extra[0].$1,
      voice3: extra[1].$1,
      voice4: extra[2].$1,
      clefChange: _pendingClef,
      keyChange: _pendingKey,
      timeChange: _pendingTime,
      tuplets: [
        ...mainSpans,
        for (var v = 0; v < extra.length; v++)
          ...extra[v].$2.map((t) => TupletSpan(t.startIndex, t.endIndex,
              actual: t.actual, normal: t.normal, voice: v + 1)),
      ],
      startRepeat: _pendingStartRepeat,
      endRepeat: endRepeat,
      volta: _sectionVolta?.first,
      voltaNumbers:
          (_sectionVolta?.length ?? 0) > 1 ? _sectionVolta! : const [],
      navigation: _pendingNav,
    );
    _measures.add(_pendingTempos.isEmpty
        ? measure
        : withMeasureTempoChanges(measure, _pendingTempos));
    _pendingStartRepeat = false;
    _pendingNav = null;
    _pendingInlineClefs.clear();
    _current = <MusicElement>[];
    _extraVoices = [<MusicElement>[], <MusicElement>[], <MusicElement>[]];
    _currentRatios = <({int actual, int normal})?>[];
    _extraRatios = [
      <({int actual, int normal})?>[],
      <({int actual, int normal})?>[],
      <({int actual, int normal})?>[],
    ];
    _pendingClef = null;
    _pendingKey = null;
    _pendingTime = null;
  }

  /// The tuplet ratio of a kern reciprocal (e.g. `6` → 3:2, `12` → 3:2), or null
  /// for a power-of-two (non-tuplet) value. The written note value is the
  /// largest power-of-two reciprocal ≤ N (see [_durationOf]); the ratio scales
  /// it — a note of reciprocal N sounds `p/N` of that written value.
  static ({int actual, int normal})? _tupletRatioOf(String subtoken) {
    final parts = _recipParts(subtoken);
    if (parts == null) return null;
    final (:n, :m) = parts;
    // A plain power-of-two reciprocal is a normal note, not a tuplet.
    if (m == 1 && _recipBases.containsKey('$n')) return null;
    final p = _writtenRecipFor(n, m);
    // The note sounds m/n of a whole and is written as 1/p, so the group fits
    // n·(1/p) into m·... — i.e. `n` written values in the time of `p·m`.
    final g = _gcd(n, p * m);
    final actual = n ~/ g;
    final normal = (p * m) ~/ g;
    return actual >= 2 ? (actual: actual, normal: normal) : null;
  }

  static int _gcd(int a, int b) => b == 0 ? a : _gcd(b, a % b);

  /// [elements] with their tuplet spans, re-deriving a NESTED tuplet where
  /// the per-note ratios show one; otherwise [_tupletSpansOf] as it was.
  ///
  /// kern writes only the combined sounding duration, so a triplet sixteenth
  /// inside a triplet of eighths is `36`, which on its own reads as a 32nd in
  /// 9:8 — the right time, but a value nobody wrote, beside `12`s that read
  /// as eighths in 3:2. When a run of one ratio sits next to a run of
  /// another, and the first is the second times a plain tuplet ratio (3:2,
  /// 5:4, 7:4, 9:8 …, written a value larger where that is what makes it
  /// one), it is read as that tuplet INSIDE the other: `12 36 36 36 12` is a
  /// triplet of eighths whose middle eighth is a triplet of sixteenths. The
  /// outer groups are then counted in time, not notes; when they do not come
  /// out whole, the flat reading stands.
  static (List<MusicElement>, List<TupletSpan>) _nestedSpansOf(
      List<MusicElement> elements, List<({int actual, int normal})?> ratios) {
    final flat = (elements, _tupletSpansOf(ratios));
    if (ratios.length != elements.length) return flat;
    // Maximal runs of one ratio.
    final runs = <(int, int, ({int actual, int normal}))>[];
    for (var i = 0; i < ratios.length;) {
      final r = ratios[i];
      var j = i;
      while (j + 1 < ratios.length && ratios[j + 1] == r) {
        j++;
      }
      if (r != null) runs.add((i, j, r));
      i = j + 1;
    }
    // For each run: the outer ratio it nests in, its own ratio inside that,
    // and how many times its written value doubles (0 or 1).
    final inner =
        <int, (({int actual, int normal}), ({int actual, int normal}), int)>{};
    for (var k = 0; k < runs.length; k++) {
      final (_, _, r) = runs[k];
      for (final n in [
        if (k > 0 && runs[k - 1].$2 + 1 == runs[k].$1) runs[k - 1].$3,
        if (k + 1 < runs.length && runs[k].$2 + 1 == runs[k + 1].$1)
          runs[k + 1].$3,
      ]) {
        final t = _innerRatio(r, n);
        if (t != null) {
          inner[k] = (n, t.$1, t.$2);
          break;
        }
      }
    }
    if (inner.isEmpty) return flat;
    final out = List<MusicElement>.of(elements);
    final spans = <TupletSpan>[];
    final innerAt = <int, ({int actual, int normal})>{};
    final outerOf = <int, ({int actual, int normal})>{};
    for (var k = 0; k < runs.length; k++) {
      final (a, b, r) = runs[k];
      final nest = inner[k];
      if (nest == null) {
        for (var i = a; i <= b; i++) {
          outerOf[i] = r;
        }
        continue;
      }
      final (outer, t, doubling) = nest;
      for (var i = a; i <= b; i++) {
        if (doubling == 1) {
          final d = _doubled(out[i]);
          if (d == null) return flat;
          out[i] = d;
        }
        innerAt[i] = t;
        outerOf[i] = outer;
      }
      for (var start = a; start <= b; start += t.actual) {
        final end = start + t.actual - 1 < b ? start + t.actual - 1 : b;
        spans.add(TupletSpan(start, end, actual: t.actual, normal: t.normal));
      }
    }
    // The outer groups, counted in time: a group is full when its notes, an
    // inner tuplet's scaled by its ratio, make `actual` of its first plain
    // note's value.
    for (var i = 0; i < out.length;) {
      final r = outerOf[i];
      if (r == null) {
        i++;
        continue;
      }
      var j = i;
      while (j + 1 < out.length && outerOf[j + 1] == r) {
        j++;
      }
      var start = i;
      Fraction? unit;
      var sum = Fraction.zero;
      for (var k = i; k <= j; k++) {
        final t = innerAt[k];
        final d = out[k].duration.toFraction();
        unit ??= t == null ? d : null;
        sum = sum + (t == null ? d : d * Fraction(t.normal, t.actual));
        if (unit != null) {
          final full = unit * Fraction(r.actual, 1);
          if (full < sum) return flat;
          if (sum == full || k == j) {
            spans.add(TupletSpan(start, k, actual: r.actual, normal: r.normal));
            start = k + 1;
            unit = null;
            sum = Fraction.zero;
          }
        } else if (k == j) {
          spans.add(TupletSpan(start, k, actual: r.actual, normal: r.normal));
        }
      }
      i = j + 1;
    }
    // Every inner span must lie inside one outer one, or they cross.
    for (final s in spans) {
      for (final o in spans) {
        final crosses = (o.startIndex < s.startIndex &&
                s.startIndex <= o.endIndex &&
                o.endIndex < s.endIndex) ||
            (s.startIndex < o.startIndex &&
                o.startIndex <= s.endIndex &&
                s.endIndex < o.endIndex);
        if (crosses) return flat;
      }
    }
    return (out, spans);
  }

  /// The plain tuplet ratio t with which a note read in ratio [r] is a tuplet
  /// inside ratio [outer] — `r = outer · t`, the written value doubled once
  /// where that is what it takes — with that doubling (0 or 1), or null.
  static (({int actual, int normal}), int)? _innerRatio(
      ({int actual, int normal}) r, ({int actual, int normal}) outer) {
    if (r == outer) return null;
    for (var doubling = 0; doubling <= 1; doubling++) {
      // t = r · 2^doubling / outer, as actual:normal.
      var a = r.actual * outer.normal * (doubling == 1 ? 2 : 1);
      var n = r.normal * outer.actual;
      final g = _gcd(a, n);
      a ~/= g;
      n ~/= g;
      if (a < 3 || a > 15 || a & (a - 1) == 0) continue;
      var q = 1;
      while (q * 2 < a) {
        q *= 2;
      }
      if (n == q) return ((actual: a, normal: n), doubling);
    }
    return null;
  }

  /// [e] written one value longer (a sixteenth as an eighth), or null when
  /// there is none.
  static MusicElement? _doubled(MusicElement e) {
    final (num, den) = e.duration.base.wholeValue;
    final target = Fraction(num * 2, den);
    for (final b in DurationBase.values) {
      final (bn, bd) = b.wholeValue;
      if (Fraction(bn, bd) == target) {
        final d = NoteDuration(b, dots: e.duration.dots);
        return switch (e) {
          NoteElement() => e.copyWith(duration: d),
          RestElement() => RestElement(d, id: e.id, hidden: e.hidden),
        };
      }
    }
    return null;
  }

  /// Groups the per-element tuplet ratios into [TupletSpan]s: each maximal run
  /// of same-ratio elements is chunked into groups of `actual` elements. Uniform
  /// tuplets (the common case) round-trip exactly; a trailing partial group
  /// keeps the ratio.
  ///
  /// A group of ONE is kept. The ratio is derived per note from that note's own
  /// reciprocal, so a run breaks wherever a member happens to notate as a plain
  /// value — in Chopin's Op. 7/12 a triplet runs eighth, dotted-eighth,
  /// sixteenth, and the middle member sounds exactly one eighth, which kern
  /// writes as the ordinary `8`. That splits the run into two runs of one, and
  /// requiring two elements per span dropped BOTH neighbours' ratios and made
  /// them a third too long. A one-element span is odd to bracket but exactly
  /// right for duration, which is all kern encodes.
  static List<TupletSpan> _tupletSpansOf(
      List<({int actual, int normal})?> ratios) {
    final spans = <TupletSpan>[];
    var i = 0;
    while (i < ratios.length) {
      final r = ratios[i];
      if (r == null) {
        i++;
        continue;
      }
      var j = i;
      while (j < ratios.length && ratios[j] == r) {
        j++;
      }
      for (var start = i; start < j; start += r.actual) {
        final end = (start + r.actual - 1) < j ? start + r.actual - 1 : j - 1;
        spans.add(TupletSpan(start, end, actual: r.actual, normal: r.normal));
      }
      i = j;
    }
    return spans;
  }

  void _interpretation(String token) {
    if (token.startsWith('*clef')) {
      final clef = _clefOf(token.substring(5));
      _apply(clef: clef);
    } else if (token.startsWith('*k[')) {
      final end = token.indexOf(']');
      if (end < 0) return;
      _apply(key: _keyOf(token.substring(3, end)));
    } else if (token.startsWith('*M') && RegExp(r'^\*M\d').hasMatch(token)) {
      _apply(time: _meterOf(token.substring(2)));
    } else if (token.startsWith('*met(')) {
      _apply(symbol: token.contains('C|') ? TimeSymbol.cut : TimeSymbol.common);
    } else if (token == '*8va' || token == '*8ba') {
      _ottavaPending = token == '*8ba';
    } else if (token == '*X8va' || token == '*X8ba') {
      if ((_openOttava, _lastNoteId)
          case ((final start, final down), final end?) when start != end) {
        _ottavas.add(Ottava(start, end, down: down));
      }
      _openOttava = null;
    } else if (token == '*ped') {
      _pedalPending = true;
    } else if (token == '*Xped') {
      _pedalReleasePending = true;
    } else if (token.startsWith('*I"')) {
      final name = token.substring(3).trim();
      if (name.isNotEmpty) _instrument = name;
    }
  }

  void _apply(
      {Clef? clef,
      KeySignature? key,
      TimeSignature? time,
      TimeSymbol? symbol}) {
    if (!_started && _measures.isEmpty && _current.isEmpty) {
      // Leading signatures.
      if (clef != null) _leadingClef = _clef = clef;
      if (key != null) _leadingKey = _key = key;
      if (time != null) _leadingTime = time;
      if (symbol != null && _leadingTime != null) {
        _leadingTime = _withSymbol(_leadingTime!, symbol);
      }
      return;
    }
    // Mid-score changes, attached to the measure being built.
    if (clef != null && clef != _clef) {
      // ⚠️ POSITION decides. A `*clef` after data records have already been
      // read is a MID-BAR change at that onset; folding it into the measure's
      // clefChange moved it to the barline and re-clefed the notes before it.
      // Each record at the time it sounds: a `12` is a triplet eighth.
      var at = Fraction.zero;
      for (var i = 0; i < _current.length; i++) {
        final ratio = i < _currentRatios.length ? _currentRatios[i] : null;
        final written = _current[i].duration.toFraction();
        at = at +
            (ratio == null
                ? written
                : written * Fraction(ratio.normal, ratio.actual));
      }
      if (at > Fraction.zero) {
        _pendingInlineClefs.add(InlineClefChange(at, clef));
      } else {
        _pendingClef = clef;
      }
      _clef = clef;
    }
    if (key != null && key != _key) {
      _pendingKey = key;
      _key = key;
    }
    if (time != null) {
      // ⚠️ A RESTATED meter is recorded, not suppressed. A file that writes its
      // meter again mid-piece is saying something, and dropping it broke the
      // round trip for ~16% of kern files — the single largest remaining cause
      // in `krn -> lilypond`. The old fear was that redundant exports would draw
      // a meter at every bar; they cannot, because `layout_engine` guards
      // `timeChange != _time` before DRAWING one. Measured first: only 2 of 681
      // MusicXML files and 0 of 25 kern files restate in >50% of bars.
      _pendingTime = time;
    }
    if (symbol != null && _pendingTime != null) {
      _pendingTime = _withSymbol(_pendingTime!, symbol);
    }
  }

  static TimeSignature _withSymbol(TimeSignature t, TimeSymbol symbol) =>
      TimeSignature(t.beats, t.beatUnit,
          symbol: symbol, components: t.components);

  /// Adds the pitches of grace [token] (`q`/`qq`) to [graces], and to [ties]
  /// the indices of those it ties into the principal — a `[` (or `_`) on the
  /// grace's subtoken. Returns the token's grace style, or null when it holds
  /// no note.
  GraceStyle? _addGrace(String token, List<Pitch> graces, Set<int> ties) {
    final parsed = _element(token.replaceAll('q', ''));
    if (parsed is! NoteElement) return null;
    final heads = [
      for (final sub in token.split(' '))
        if (sub.isNotEmpty && _pitchOf(sub).$1 != null) sub,
    ];
    for (var i = 0; i < heads.length && i < parsed.pitches.length; i++) {
      if (heads[i].contains('[') || heads[i].contains('_')) {
        ties.add(graces.length + i);
      }
    }
    graces.addAll(parsed.pitches);
    return token.contains('qq')
        ? GraceStyle.appoggiatura
        : GraceStyle.acciaccatura;
  }

  MusicElement _element(String token,
      {List<Pitch> graceNotes = const [],
      GraceStyle graceStyle = GraceStyle.acciaccatura,
      Set<int> graceTies = const {}}) {
    final subtokens = token.split(' ').where((s) => s.isNotEmpty).toList();
    if (subtokens.isEmpty) {
      throw const FormatException('Empty **kern data token');
    }
    if (subtokens.length == 1 && subtokens.first.contains('r')) {
      // `yy` marks the rest invisible.
      return RestElement(_durationOf(subtokens.first),
          id: _newId(), hidden: subtokens.first.contains('yy'));
    }
    final pitches = <Pitch>[];
    final tiedPitches = <Pitch>{};
    var showAccidental = false;
    for (final sub in subtokens) {
      final (pitch, forced) = _pitchOf(sub);
      if (pitch == null) continue;
      if (forced) showAccidental = true;
      pitches.add(pitch);
      if (sub.contains('[') || sub.contains('_')) tiedPitches.add(pitch);
    }
    if (pitches.isEmpty) {
      return RestElement(_durationOf(subtokens.first), id: _newId());
    }
    return NoteElement(
      pitches: pitches,
      duration: _durationOf(subtokens.first),
      showAccidental: showAccidental ? true : null,
      articulations: _articOf(subtokens.first),
      ornament: _ornamentOf(subtokens.first),
      graceNotes: graceNotes,
      graceStyle: graceStyle,
      graceTiesToMain: graceTies,
      // `/` stem up, `\` stem down.
      stemsDown: subtokens.first.contains('\\')
          ? true
          : subtokens.first.contains('/')
              ? false
              : null,
      id: _newId(),
    ).withTiedPitches(tiedPitches);
  }

  /// Humdrum ornament signifier on a note token (one ornament per note).
  static Ornament? _ornamentOf(String token) {
    if (token.contains('T')) return Ornament.trill;
    if (token.contains('m')) return Ornament.shortTrill;
    if (token.contains('M')) return Ornament.mordent;
    if (token.contains(r'$')) return Ornament.invertedTurn;
    if (token.contains('S')) return Ornament.turn;
    return null;
  }

  /// Humdrum articulation signifiers on a note token.
  static Set<Articulation> _articOf(String token) {
    final result = <Articulation>{};
    if (token.contains("'")) result.add(Articulation.staccato);
    if (token.contains('`')) result.add(Articulation.staccatissimo);
    if (token.contains(',')) result.add(Articulation.breath);
    if (token.contains('~')) result.add(Articulation.tenuto);
    if (token.contains('^^')) {
      result.add(Articulation.marcato);
    } else if (token.contains('^')) {
      result.add(Articulation.accent);
    }
    if (token.contains(';')) result.add(Articulation.fermata);
    if (token.contains('o')) result.add(Articulation.harmonic);
    return result;
  }

  NoteDuration _durationOf(String subtoken) {
    final match = RegExp(r'(\d+)(\.*)').firstMatch(subtoken);
    if (match == null) throw FormatException('bad kern duration: "$subtoken"');
    final recip = match[1]!;
    final dots = match[2]!.length.clamp(0, 2);
    // Only a reciprocal with no `%` denominator names a note value directly.
    // Reading the leading digits of a RATIONAL reciprocal as one is badly wrong
    // rather than approximate: `8%9` is nine-eighths of a whole note, and
    // taking its `8` for an eighth makes it 64 times too short. Tested on the
    // token rather than on a parsed numerator because the early-music values
    // `0`, `00` and `000` are keys here but not positive integers.
    final base = subtoken.contains('%') ? null : _recipBases[recip];
    if (base != null) return NoteDuration(base, dots: dots);
    // Tuplet reciprocal (not a power of two, e.g. 6 = quarter-note triplet).
    // The written note value is the largest power-of-two reciprocal ≤ N; the
    // tuplet ratio is captured separately by [_tupletRatioOf] and attached to
    // the measure as a [TupletSpan], so the sounding rhythm is preserved.
    final parts = _recipParts(subtoken);
    if (parts != null) {
      final approx = _recipBases['${_writtenRecipFor(parts.n, parts.m)}'];
      if (approx != null) return NoteDuration(approx, dots: dots);
    }
    throw FormatException('bad kern duration: "$subtoken"');
  }

  static (Pitch?, bool) _pitchOf(String subtoken) {
    // Strip duration, tie and articulation markers; keep the pitch letters +
    // accidentals.
    final match = RegExp(r'([a-gA-G]+)(#+|-+|n)?').firstMatch(subtoken);
    if (match == null) return (null, false);
    final letters = match[1]!;
    final step = Step.values.asNameMap()[letters[0].toLowerCase()];
    if (step == null) return (null, false);
    final lower = letters[0] == letters[0].toLowerCase();
    final octave = lower ? 3 + letters.length : 4 - letters.length;
    final accid = match[2];
    final alter = accid == null
        ? 0
        : accid.startsWith('#')
            ? accid.length
            : accid.startsWith('-')
                ? -accid.length
                : 0; // 'n'
    return (Pitch(step, alter: alter, octave: octave), accid == 'n');
  }

  static Clef _clefOf(String code) {
    if (code.startsWith('X')) return Clef.percussion;
    final match = RegExp(r'([GFC])(v|\^)?(\d)').firstMatch(code);
    if (match == null) return Clef.treble;
    final shape = match[1];
    final mod = match[2];
    final line = int.parse(match[3]!);
    return switch (shape) {
      'G' when line == 1 => Clef.frenchViolin,
      'G' when mod == '^' => Clef.treble8va,
      'G' when mod == 'v' => Clef.treble8vb,
      'G' => Clef.treble,
      'F' when line == 5 => Clef.subbass,
      'F' when line == 3 => Clef.baritone,
      'F' when mod == 'v' => Clef.bass8vb,
      'F' => Clef.bass,
      'C' when line == 1 => Clef.soprano,
      'C' when line == 2 => Clef.mezzoSoprano,
      'C' when line == 4 => Clef.tenor,
      'C' => Clef.alto,
      _ => Clef.treble,
    };
  }

  static KeySignature _keyOf(String content) {
    final sharps = '#'.allMatches(content).length;
    final flats = '-'.allMatches(content).length;
    final fifths = sharps > 0 ? sharps : -flats;
    return KeySignature(fifths.clamp(-7, 7));
  }

  static TimeSignature? _meterOf(String spec) {
    final match = RegExp(r'^([\d+]+)/(\d+)$').firstMatch(spec);
    if (match == null) return null;
    final count = match[1]!;
    final unit = int.parse(match[2]!);
    if (count.contains('+')) {
      return TimeSignature.additive(
          count.split('+').map(int.parse).toList(), unit);
    }
    // A non-power-of-2 denominator (e.g. `*M3/3`, `*M2/21`) is a non-standard /
    // exotic meter that appears in some early-music kern. Skip the meter change
    // rather than reject the whole score (the MIDI reader degrades the same way);
    // the caller (`*M` branch) applies null as a no-op.
    return TimeSignature.tryParse(int.parse(count), unit);
  }
}
