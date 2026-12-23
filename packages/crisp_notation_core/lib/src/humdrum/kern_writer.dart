/// Humdrum `**kern` export: [Score] → a `**kern` spine, a **subset** codec
/// that round-trips through `scoreFromKern`.
///
/// Humdrum is the open, documented representation used in computational
/// musicology (the format spec is public; no toolkit code is used here).
/// Covered subset: a single voice/spine — clef (with mid-score changes),
/// key/time signatures (incl. common/cut and additive), measures,
/// notes/chords, rests, durations (breve…64th with dots), ties, articulations
/// and ornaments, and tuplets (as reciprocal durations). Repeats ride the
/// barline signs (`:|`/`|:`); dynamics, lyrics, harmony and figured bass
/// ride parallel `**dynam`, `**text`, `**mxhm` and `**fb` spines. Pure Dart.
library;

import '../internal/staff_tempos.dart';
import '../internal/volta.dart';
import '../layout/multi_part.dart';
import '../model/element.dart';
import '../model/measure.dart';
import '../model/score.dart';
import '../model/slur_levels.dart';
import '../theory/chord_name.dart';
import '../theory/clef.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';
import '../theory/key_signature.dart';
import '../theory/pitch.dart';
import '../theory/tempo.dart';
import '../theory/time_signature.dart';
import 'kern_rhythm.dart';

const _clefCodes = {
  Clef.treble: 'G2',
  Clef.bass: 'F4',
  Clef.alto: 'C3',
  Clef.tenor: 'C4',
  Clef.treble8va: 'G^2',
  Clef.treble8vb: 'Gv2',
  Clef.bass8vb: 'Fv4',
  Clef.frenchViolin: 'G1',
  Clef.soprano: 'C1',
  Clef.mezzoSoprano: 'C2',
  Clef.baritone: 'F3',
  Clef.subbass: 'F5',
  Clef.percussion: 'X',
};

/// Reciprocal duration value per [DurationBase] (kern: 4 = quarter, 0 = breve).
const _durRecip = {
  // Humdrum extends the reciprocal series downward with zeros:
  // 0 = breve, 00 = longa, 000 = maxima.
  DurationBase.maxima: '000',
  DurationBase.long: '00',
  DurationBase.breve: '0',
  DurationBase.whole: '1',
  DurationBase.half: '2',
  DurationBase.quarter: '4',
  DurationBase.eighth: '8',
  DurationBase.sixteenth: '16',
  DurationBase.thirtySecond: '32',
  DurationBase.sixtyFourth: '64',
  // Absent, these fell through to the null-coalescing-free interpolation below
  // and wrote the literal text "null" as the duration.
  DurationBase.oneHundredTwentyEighth: '128',
  DurationBase.twoHundredFiftySixth: '256',
  DurationBase.fiveHundredTwelfth: '512',
  DurationBase.oneThousandTwentyFourth: '1024',
};

/// Metadata flattened to a single line.
///
/// A `!!!` reference record and a `*I"` instrument tag both occupy exactly one
/// line, so an embedded newline does not extend them — it ENDS them and leaves
/// the remaining text sitting in the spine, where the reader parses it as
/// music. A CPDL source whose LYR field ran over four lines put a bare `C1` in
/// the data column, and it read back as a phantom C3 whole note ahead of the
/// first real one. Corpus metadata carries line breaks routinely.
/// Flattens a value onto ONE line, without touching its spacing.
///
/// ⚠️ Only the characters that would BREAK the format are replaced: a newline
/// ends a `!!!` record and a tab separates spines, so both must go. A run of
/// ordinary SPACES is content — hymn texts are full of them for alignment —
/// and collapsing it was silent corruption of every third-party lyric line.
String _oneLine(String value) =>
    value.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();

/// [value] made safe as a DATA token in a spine.
///
/// Humdrum decides a record's kind from its first character: `*` is an
/// interpretation, `!` a comment, `=` a barline. A syllable starting with one
/// does not merely get lost — it changes the row's meaning, and `*-` in
/// particular TERMINATES the spine mid-data, so the file stops being valid
/// Humdrum at all. A leading backslash keeps it a data token; the reader strips
/// it back off.
String _spineToken(String value) =>
    value.isNotEmpty && '*!='.contains(value[0]) ? '\\$value' : value;

/// The `*k[...]` content for [key]: sharps `f#c#…`, flats `b-e-…`, order as
/// written on the staff.
String kernKeyContent(KeySignature key) {
  const sharps = ['f', 'c', 'g', 'd', 'a', 'e', 'b'];
  const flats = ['b', 'e', 'a', 'd', 'g', 'c', 'f'];
  if (key.fifths > 0) {
    return [for (var i = 0; i < key.fifths; i++) '${sharps[i]}#'].join();
  }
  if (key.fifths < 0) {
    return [for (var i = 0; i < -key.fifths; i++) '${flats[i]}-'].join();
  }
  return '';
}

/// The slur markers each element id carries, as kern's `(`/`)` with one `&`
/// per nesting level (`&(`, `&&(` …). See [slurLevels] for why levels exist.
({Map<String, String> opens, Map<String, String> closes}) _slurMarks(
    Score score) {
  final levels = slurLevels(score);
  final opens = <String, String>{};
  final closes = <String, String>{};
  for (var i = 0; i < score.slurs.length; i++) {
    final s = score.slurs[i];
    final mark = '&' * levels[i];
    opens[s.startId] = '${opens[s.startId] ?? ''}$mark(';
    closes[s.endId] = '${closes[s.endId] ?? ''}$mark)';
  }
  return (opens: opens, closes: closes);
}

/// Serializes [score] as a single-spine `**kern` document.
String scoreToKern(Score score) {
  final meta = score.metadata;
  final marks = _slurMarks(score);
  final slurStarts = marks.opens;
  final slurEnds = marks.closes;
  final lines = <String>[];
  // Bibliographic reference records precede the spine.
  for (final (key, value) in [
    ('OTL', meta.title),
    ('COM', meta.composer),
    ('LYR', meta.lyricist),
    ('YEC', meta.copyright),
  ]) {
    if (value != null) lines.add('!!!$key: ${_oneLine(value)}');
  }

  // The number of voices to write (1–4) = the highest voice used anywhere.
  var voiceCount = 1;
  for (final m in score.measures) {
    if (m.voice2.isNotEmpty && voiceCount < 2) voiceCount = 2;
    if (m.voice3.isNotEmpty && voiceCount < 3) voiceCount = 3;
    if (m.voice4.isNotEmpty) {
      voiceCount = 4;
      break;
    }
  }
  final multiVoice = voiceCount > 1;
  // Dynamics, lyrics, harmony and figured bass ride parallel spines
  // ([_KernParallel]); ottavas and pedals are interpretation rows, glissandos
  // note signifiers. A single-voice score with any of them takes the paired
  // path; the multi-voice path below adds the same spines beside its split.
  // Emitting the extra spines ONLY when a marking exists keeps every other
  // score byte-identical.
  final hasSpans = score.ottavas.isNotEmpty ||
      score.pedals.isNotEmpty ||
      score.glissandos.isNotEmpty;
  if ((_KernParallel(score).count > 0 || hasSpans) && !multiVoice) {
    _kernWithExtraSpines(lines, score, slurStarts, slurEnds);
    return _withTempoChanges(lines, [score]);
  }

  lines.add('**kern');
  lines.add('*clef${_clefCodes[score.clef]}');
  if (meta.instrument != null) lines.add('*I"${_oneLine(meta.instrument!)}');
  lines.add('*k[${kernKeyContent(score.keySignature)}]');
  // A first bar's own meter is the opening one.
  final opening = score.measures.firstOrNull?.timeChange ?? score.timeSignature;
  if (opening != null) {
    lines.addAll(_meterLines(opening));
  }
  if (score.tempo != null) lines.add(_mmLine(score.tempo!));
  final sections = _kernSections(score.measures);
  if (sections.expansion case final e?) lines.add(e);
  // Text marks ride LOCAL COMMENTS (`!text`), which Humdrum attaches to the
  // next data record in that spine — so kern needs no extra spine for them.
  // It was the only codec of six carrying no annotations at all.
  final annById = _annotationsById(score);

  // Multi-voice: split the spine into `voiceCount` sub-spines (one per voice,
  // time-merged), then merge them back. Control lines are copied across every
  // sub-spine; `dup` builds the tab-joined columns.
  if (multiVoice) {
    // Dynamics, lyrics and harmony ride parallel spines to the right of the
    // split kern spine, as on the single-voice path.
    final parallel = _KernParallel(score);
    String fill(String row, String filler) =>
        '$row${'\t$filler' * parallel.count}';
    String dup(String x) => fill(List.filled(voiceCount, x).join('\t'), '*');
    String bars(String x) => fill(List.filled(voiceCount, x).join('\t'), x);
    final header = lines.indexOf('**kern');
    for (var i = header; i < lines.length; i++) {
      lines[i] = i == header
          ? ['**kern', ...parallel.headers].join('\t')
          : fill(lines[i], '*');
    }
    final spans = _KernSpans(score);
    // Split 1 → voiceCount, one voice per line (splitting the last sub-spine),
    // so the columns stay in voice order (v1, v2, …).
    lines.add(fill('*^', '*')); // 1 → 2
    for (var k = 3; k <= voiceCount; k++) {
      lines.add(fill([...List.filled(k - 2, '*'), '*^'].join('\t'), '*'));
    }
    for (var m = 0; m < score.measures.length; m++) {
      final measure = score.measures[m];
      if (m > 0) {
        final bar = _repeatBar(score.measures[m - 1].endRepeat,
            measure.startRepeat, score.measures[m - 1].barline);
        lines.add(bars(bar));
        if (measure.clefChange != null) {
          lines.add(dup('*clef${_clefCodes[measure.clefChange!]}'));
        }
        if (measure.keyChange != null) {
          lines.add(dup('*k[${kernKeyContent(measure.keyChange!)}]'));
        }
        if (measure.timeChange != null) {
          for (final l in _meterLines(measure.timeChange!)) {
            lines.add(dup(l));
          }
        }
      } else if (measure.startRepeat) {
        lines.add(bars('=!|:'));
      }
      lines.addAll(_marksFor(
          measure, voiceCount - 1 + parallel.count, sections.labels[m]));
      lines.addAll(_multiVoiceRows(score.measures, m, voiceCount, slurStarts,
          slurEnds, spans, parallel));
    }
    final lastEnd = score.measures.isNotEmpty && score.measures.last.endRepeat;
    lines.add(bars(lastEnd ? '=:|!' : _closingBar(score)));
    // Merge the sub-spines back into one.
    lines.add(fill(List.filled(voiceCount, '*v').join('\t'), '*'));
    lines.add(fill('*-', '*-'));
    return _withTempoChanges(lines, [score]);
  }

  for (var m = 0; m < score.measures.length; m++) {
    final measure = score.measures[m];
    if (m > 0) {
      lines.add(_repeatBar(score.measures[m - 1].endRepeat, measure.startRepeat,
          score.measures[m - 1].barline));
      if (measure.clefChange != null) {
        lines.add('*clef${_clefCodes[measure.clefChange!]}');
      }
      if (measure.keyChange != null) {
        lines.add('*k[${kernKeyContent(measure.keyChange!)}]');
      }
      if (measure.timeChange != null) {
        lines.addAll(_meterLines(measure.timeChange!));
      }
    } else if (measure.startRepeat) {
      lines.add('=!|:'); // a repeat that starts at the very beginning
    }
    lines.addAll(_marksFor(measure, 0, sections.labels[m]));
    // A MID-BAR clef is a `*clefX` interpretation at its own onset, not one at
    // the barline — kern places it between data records like any other.
    final pendingClefs = [...measure.inlineClefs]
      ..sort((a, b) => a.onset.compareTo(b.onset));
    var elapsedAt = Fraction.zero;
    for (var i = 0; i < measure.elements.length; i++) {
      final element = measure.elements[i];
      // Grace notes precede the principal, one record each, marked `q`
      // (acciaccatura) or `qq` (appoggiatura). They carry a display duration but
      // no rhythmic time (kern ignores `q` notes when summing the measure).
      if (element is NoteElement) lines.addAll(_graceTokens(element));
      // REACHED-OR-PASSED, not an exact match — an onset need not land on a
      // boundary in THIS voice.
      while (
          pendingClefs.isNotEmpty && !(elapsedAt < pendingClefs.first.onset)) {
        lines.add('*clef${_clefCodes[pendingClefs.removeAt(0).clef]}');
      }
      elapsedAt = elapsedAt + measure.effectiveDurationAt(i);
      for (final text in annById[element.id] ?? const <String>[]) {
        lines.add(_localComment(text));
      }
      lines.add(_token(score.measures, m, 0, i,
          slurStart: slurStarts[element.id] ?? '',
          slurEnd: slurEnds[element.id] ?? ''));
    }
    // ⚠️ A clef at the bar's END onset sits PAST the last element, so the loop
    // never reaches it — and kern is where such a change COMES FROM, since a
    // `*clef` record announced at the end of a measure reads back at exactly
    // that onset. 22 of 37 in one file.
    for (final ic in pendingClefs) {
      lines.add('*clef${_clefCodes[ic.clef]}');
    }
  }

  lines.add(score.measures.isNotEmpty && score.measures.last.endRepeat
      ? '=:|!'
      : _closingBar(score));
  lines.add('*-');
  return _withTempoChanges(lines, [score]);
}

/// The Humdrum sections that carry the endings of [measures]: a section
/// label to emit at the head of each bar that opens a section, by bar index,
/// and the expansion list naming the order they are played in — or nothing
/// when there are no endings.
///
/// A section runs until the next label, so every stretch gets one: `A` from
/// the start, a new letter at each `|:` and after each run of endings, and
/// each ending its section's letter plus its first pass (`B1`, `B2`). The
/// expansion list plays a section followed by endings once per pass, each
/// time into the ending taken on that pass — which is how Humdrum says an
/// ending is taken on several passes (`[A,A1,A,A1,A,A2]`).
({Map<int, String> labels, String? expansion}) _kernSections(
    List<Measure> measures) {
  String letter(int i) => i < 26
      ? String.fromCharCode(65 + i)
      : '${String.fromCharCode(65 + i % 26)}${"'" * (i ~/ 26)}';
  if (!measures.any((m) => m.volta != null)) {
    // No endings: sections are needed only to say a repeat is played more
    // than twice, by listing it that many times (`[A,A,A,B]`).
    if (!measures.any((m) => m.endRepeat && (m.repeatTimes ?? 2) > 2)) {
      return (labels: const {}, expansion: null);
    }
    final labels = <int, String>{};
    final order = <String>[];
    for (var m = 0; m < measures.length; m++) {
      final opens =
          m == 0 || measures[m].startRepeat || measures[m - 1].endRepeat;
      if (opens) labels[m] = letter(labels.length);
      final label = labels.values.last;
      final last = m + 1 == measures.length ||
          measures[m + 1].startRepeat ||
          measures[m].endRepeat;
      if (last) {
        final times =
            measures[m].endRepeat ? (measures[m].repeatTimes ?? 2) : 1;
        order.addAll(List.filled(times, label));
      }
    }
    return (labels: labels, expansion: '*>[${order.join(',')}]');
  }
  final labels = <int, String>{};
  // The sections in order: a plain one, or one ending with its passes.
  final sections = <(String, List<int>?)>[];
  var section = -1;
  for (var m = 0; m < measures.length; m++) {
    final measure = measures[m];
    if (measure.volta != null) {
      if (!voltaStartsAt(measures, m)) continue;
      if (section < 0) {
        section = 0;
        sections.add((letter(0), null));
      }
      final label = '${letter(section)}${measure.volta}';
      labels[m] = label;
      sections.add((label, measure.voltaPasses));
    } else if (m == 0 || measures[m - 1].volta != null || measure.startRepeat) {
      section++;
      labels[m] = letter(section);
      sections.add((letter(section), null));
    }
  }
  final order = <String>[];
  for (var i = 0; i < sections.length; i++) {
    final (label, passes) = sections[i];
    if (passes != null) continue; // played from its section, below
    final endings = [
      for (var j = i + 1; j < sections.length && sections[j].$2 != null; j++)
        sections[j],
    ];
    if (endings.isEmpty) {
      order.add(label);
      continue;
    }
    final last =
        endings.expand((e) => e.$2!).fold<int>(0, (a, b) => a > b ? a : b);
    for (var pass = 1; pass <= last; pass++) {
      order.add(label);
      for (final (ending, passes) in endings) {
        if (passes!.contains(pass)) order.add(ending);
      }
    }
  }
  return (labels: labels, expansion: '*>[${order.join(',')}]');
}

/// Volta / navigation records for bar [m], to emit just after its opening
/// barline. A volta rides its [sectionLabel] (spanning the
/// kern column + its [extraSpines] parallel spines); navigation — which has
/// no standard kern token — rides a `!!nav:` global comment (a single line,
/// all spines).
List<String> _marksFor(Measure measure, int extraSpines,
        [String? sectionLabel]) =>
    [
      if (sectionLabel != null)
        '*>$sectionLabel${'\t*>$sectionLabel' * extraSpines}',
      if (measure.navigation != null) '!!nav:${measure.navigation!.name}',
    ];

/// A kern barline token carrying repeat signs: `:|` ends a repeat, `|:` starts
/// one. [endPrev] closes the measure before this barline, [startCur] opens the
/// one after it.
String _repeatBar(bool endPrev, bool startCur,
        [BarlineStyle style = BarlineStyle.normal]) =>
    endPrev && startCur
        ? '=:|!|:'
        : endPrev
            ? '=:|!'
            : startCur
                ? '=!|:'
                // A repeat token wins the slot: it says more than the style,
                // and kern has one token for both.
                : (_kernBarline[style] ?? '=');

/// The parallel spines a kern staff carries beside it: harmony (`**mxhm`),
/// figured bass (`**fb`), dynamics and hairpins (`**dynam`) and one `**text`
/// spine per lyric verse, each present only when the score uses it.
class _KernParallel {
  final bool _chords;
  final bool _figures;
  final bool _dynamics;
  final int _verses;
  final Map<String, String> _chordById;
  final Map<String, String> _figuresById;
  final Map<String, String> _dynById = {};
  final Map<String, String> _syllables = {};

  _KernParallel(Score score)
      : _chords = score.chordSymbols.isNotEmpty,
        _figures = score.figuredBass.isNotEmpty,
        _dynamics = score.dynamics.isNotEmpty || score.hairpins.isNotEmpty,
        _verses =
            score.lyrics.fold<int>(0, (mx, l) => l.verse > mx ? l.verse : mx),
        // Harmony tokens are chord LABELS, so they go out through the shared
        // canonical formatter — the same text ABC and MEI carry.
        _chordById = {
          for (final c in score.chordSymbols)
            c.elementId: _spineToken(chordName(c)),
        },
        // Figured bass stacks the figures of one bass note on a space.
        _figuresById = {
          for (final f in score.figuredBass)
            f.noteId: _spineToken(f.figures.join(' ')),
        } {
    // A `**dynam` token: the dynamic, then hairpin ends (`[` crescendo, `]`
    // diminuendo), then starts (`<`, `>`), space-separated.
    final dynParts = <String, List<String>>{};
    for (final d in score.dynamics) {
      (dynParts[d.elementId] ??= []).add(d.level.name);
    }
    for (final h in score.hairpins) {
      if (h.startId == h.endId) continue;
      final crescendo = h.type == HairpinType.crescendo;
      (dynParts[h.endId] ??= []).add(crescendo ? '[' : ']');
    }
    for (final h in score.hairpins) {
      if (h.startId == h.endId) continue;
      final crescendo = h.type == HairpinType.crescendo;
      (dynParts[h.startId] ??= []).add(crescendo ? '<' : '>');
    }
    for (final MapEntry(key: id, value: parts) in dynParts.entries) {
      _dynById[id] = parts.join(' ');
    }
    for (final l in score.lyrics) {
      // A `**text` token occupies one TAB-separated cell on one line, so a
      // syllable carrying a newline or a tab does not extend it — it ends the
      // row and the remainder is read as a new one, i.e. as MUSIC. `*-` inside
      // a syllable would close the spine outright; `_oneLine` flattens the
      // whitespace that carries it there.
      final text = _spineToken(_oneLine(l.text));
      _syllables['${l.elementId}#${l.verse}'] =
          l.hyphenToNext ? '$text-' : (text.isEmpty ? '.' : text);
    }
  }

  /// How many parallel spines there are.
  int get count =>
      (_chords ? 1 : 0) + (_figures ? 1 : 0) + (_dynamics ? 1 : 0) + _verses;

  /// Their exclusive interpretations, in column order.
  List<String> get headers => [
        if (_chords) '**mxhm',
        if (_figures) '**fb',
        if (_dynamics) '**dynam',
        for (var v = 0; v < _verses; v++) '**text',
      ];

  /// The tokens of the record holding [ids]: for each spine, the first of
  /// them with a marking there, else `.`.
  List<String> cells(String? id, [List<String> others = const []]) {
    final ids = [if (id != null) id, ...others];
    String first(String? Function(String) of) =>
        ids.map(of).firstWhere((t) => t != null, orElse: () => '.')!;
    return [
      if (_chords) first((i) => _chordById[i]),
      if (_figures) first((i) => _figuresById[i]),
      if (_dynamics) first((i) => _dynById[i]),
      for (var v = 1; v <= _verses; v++) first((i) => _syllables['$i#$v']),
    ];
  }
}

/// Single-voice `**kern` paired with its parallel spines ([_KernParallel]).
/// [lines] already holds the leading `!!!` reference records. A syllable that
/// continues its word (hyphenToNext) is written with a trailing `-`; a note
/// with no marking in a spine gets a null token (`.`).
void _kernWithExtraSpines(List<String> lines, Score score,
    Map<String, String> slurStarts, Map<String, String> slurEnds) {
  final meta = score.metadata;
  final spans = _KernSpans(score);
  final annById = _annotationsById(score);
  final parallel = _KernParallel(score);
  final extraCount = parallel.count;
  // A row whose extra spines all carry the same filler (interps `*`, a shared
  // barline token, terminators `*-`).
  String across(String kern, String filler) =>
      '$kern${'\t$filler' * extraCount}';
  // A note row: its parallel tokens, `.` where it has none.
  String dataRow(String kern, String? id) =>
      [kern, ...parallel.cells(id)].join('\t');

  lines.add(['**kern', ...parallel.headers].join('\t'));
  lines.add(across('*clef${_clefCodes[score.clef]}', '*'));
  if (meta.instrument != null) {
    lines.add(across('*I"${_oneLine(meta.instrument!)}', '*'));
  }
  lines.add(across('*k[${kernKeyContent(score.keySignature)}]', '*'));
  final opening = score.measures.firstOrNull?.timeChange ?? score.timeSignature;
  if (opening != null) {
    for (final l in _meterLines(opening)) {
      lines.add(across(l, '*'));
    }
  }
  final t = score.tempo;
  if (t != null) {
    final f = NoteDuration(t.beatUnit, dots: t.dots).toFraction();
    final quarters = t.bpm * f.numerator * 4 / f.denominator;
    final s = quarters == quarters.roundToDouble()
        ? quarters.round().toString()
        : quarters.toString();
    lines.add(across('*MM$s', '*'));
  }
  final sections = _kernSections(score.measures);
  if (sections.expansion case final e?) lines.add(across(e, '*'));

  for (var m = 0; m < score.measures.length; m++) {
    final measure = score.measures[m];
    if (m > 0) {
      final bar = _repeatBar(score.measures[m - 1].endRepeat,
          measure.startRepeat, score.measures[m - 1].barline);
      lines.add(across(bar, bar));
      if (measure.clefChange != null) {
        lines.add(across('*clef${_clefCodes[measure.clefChange!]}', '*'));
      }
      if (measure.keyChange != null) {
        lines.add(across('*k[${kernKeyContent(measure.keyChange!)}]', '*'));
      }
      if (measure.timeChange != null) {
        for (final l in _meterLines(measure.timeChange!)) {
          lines.add(across(l, '*'));
        }
      }
    } else if (measure.startRepeat) {
      lines.add(across('=!|:', '=!|:'));
    }
    lines.addAll(_marksFor(measure, extraCount, sections.labels[m]));
    // Mid-bar clefs at their onsets, as on the plain path.
    final pendingClefs = [...measure.inlineClefs]
      ..sort((a, b) => a.onset.compareTo(b.onset));
    var elapsedAt = Fraction.zero;
    for (var i = 0; i < measure.elements.length; i++) {
      final element = measure.elements[i];
      if (element is NoteElement) {
        for (final grace in _graceTokens(element)) {
          lines.add(dataRow(grace, null));
        }
      }
      while (
          pendingClefs.isNotEmpty && !(elapsedAt < pendingClefs.first.onset)) {
        lines.add(
            across('*clef${_clefCodes[pendingClefs.removeAt(0).clef]}', '*'));
      }
      elapsedAt = elapsedAt + measure.effectiveDurationAt(i);
      final tok = _token(score.measures, m, 0, i,
          slurStart: slurStarts[element.id] ?? '',
          slurEnd: slurEnds[element.id] ?? '',
          gliss: spans.gliss[element.id] ?? '');
      // A local comment line carries the SAME token in every spine — it is a
      // full record, not a cell — so the parallel spines get `!` too.
      for (final text in annById[element.id] ?? const <String>[]) {
        lines.add(across(_localComment(text), '!'));
      }
      for (final row in spans.before(element.id)) {
        lines.add(across(row, '*'));
      }
      lines.add(dataRow(tok, element is NoteElement ? element.id : null));
      for (final row in spans.after(element.id)) {
        lines.add(across(row, '*'));
      }
    }
    for (final ic in pendingClefs) {
      lines.add(across('*clef${_clefCodes[ic.clef]}', '*'));
    }
  }
  final lastEnd = score.measures.isNotEmpty && score.measures.last.endRepeat;
  final fbar = lastEnd ? '=:|!' : _closingBar(score);
  lines.add(across(fbar, fbar));
  lines.add(across('*-', '*-'));
}

/// Ottavas (`*8va` … `*X8va`, `*8ba` … `*X8ba`; notes at sounding pitch) and
/// pedals (`*ped`, then `*Xped` before the note the release is under) as
/// interpretation rows; glissandos as `H` … `h` on their notes.
class _KernSpans {
  final Map<String, bool> _ottavaStarts;
  final Map<String, bool> _ottavaEnds;
  final Set<String> _pedalStarts;
  final Set<String> _pedalEnds;

  /// The glissando signifiers each note carries.
  final Map<String, String> gliss = {};

  _KernSpans(Score score)
      : _ottavaStarts = {for (final o in score.ottavas) o.startId: o.down},
        _ottavaEnds = {for (final o in score.ottavas) o.endId: o.down},
        _pedalStarts = {for (final p in score.pedals) p.startId},
        _pedalEnds = {for (final p in score.pedals) p.endId} {
    for (final g in score.glissandos) {
      gliss[g.endId] = '${gliss[g.endId] ?? ''}h';
    }
    for (final g in score.glissandos) {
      gliss[g.startId] = '${gliss[g.startId] ?? ''}H';
    }
  }

  /// The interpretations to write before the record holding [id].
  List<String> before(String? id) => [
        if (_pedalEnds.contains(id)) '*Xped',
        if (_pedalStarts.contains(id)) '*ped',
        if (_ottavaStarts[id] case final down?) down ? '*8ba' : '*8va',
      ];

  /// The interpretations to write after the record holding [id].
  List<String> after(String? id) => [
        if (_ottavaEnds[id] case final down?) down ? '*X8ba' : '*X8va',
      ];
}

/// Data rows for one measure as tab-separated voices, time-merged
/// so a token appears in a sub-spine only where a note/rest starts, and a null
/// token (`.`) marks where that voice is sustaining across the other's event.
/// Absent voices use rests aligned to voice 1.
List<String> _multiVoiceRows(
    List<Measure> measures,
    int bar,
    int voiceCount,
    Map<String, String> slurStarts,
    Map<String, String> slurEnds,
    _KernSpans spans,
    _KernParallel parallel) {
  final measure = measures[bar];
  String fill(String row, String filler) =>
      '$row${'\t$filler' * parallel.count}';

  // (onset, token) pairs for a voice. Both the reciprocal written into the
  // token and the onset advance are tuplet-scaled — otherwise a triplet in a
  // multi-voice measure exports as a plain note and drifts the sub-spine.
  // ⚠️ Grace notes are collected SEPARATELY, keyed by the onset of the note
  // they precede. They carry no rhythmic time, so they cannot ride the onset
  // merge with everything else — they need their own rows ahead of it, with
  // `.` in every other spine. This path emitted none at all while the
  // single-voice path did, so any multi-voice score lost every grace note.
  final gracesAt = <int, Map<Fraction, List<String>>>{};
  // The element ids starting at each onset, for the span interpretations.
  final idsAt = <Fraction, List<String>>{};
  List<({Fraction at, String tok})> events(int voiceIndex) {
    final voice = measure.voiceAt(voiceIndex);
    var t = Fraction(0, 1);
    final out = <({Fraction at, String tok})>[];
    for (var i = 0; i < voice.length; i++) {
      final e = voice[i];
      if (e is NoteElement && e.graceNotes.isNotEmpty) {
        (gracesAt[voiceIndex] ??= {})[t] = _graceTokens(e);
      }
      out.add((
        at: t,
        tok: _token(measures, bar, voiceIndex, i,
            slurStart: slurStarts[e.id] ?? '',
            slurEnd: slurEnds[e.id] ?? '',
            gliss: spans.gliss[e.id] ?? '')
      ));
      if (e.id case final id?) (idsAt[t] ??= []).add(id);
      t = t + measure.effectiveDurationAt(i, voice: voiceIndex);
    }
    return out;
  }

  // Fill an absent sub-spine with rests aligned to voice 1's rhythm, matching
  // its (tuplet-scaled) reciprocals so the sub-spines stay consistent.
  List<({Fraction at, String tok})> restFill() {
    var t = Fraction(0, 1);
    final filled = <({Fraction at, String tok})>[];
    for (var i = 0; i < measure.elements.length; i++) {
      filled.add((
        at: t,
        tok:
            '${_durString(measure.elements[i].duration, _ratioOf(measure.tupletsAt(i)))}r',
      ));
      t = t + measure.effectiveDurationAt(i);
    }
    return filled;
  }

  // One event list per sub-spine (voice), rest-filling voices absent here.
  final voices = <List<({Fraction at, String tok})>>[];
  for (var vi = 0; vi < voiceCount; vi++) {
    final v = measure.voiceAt(vi);
    voices.add(vi > 0 && v.isEmpty ? restFill() : events(vi));
  }

  // Merged, sorted set of onsets across every voice; each row is one token per
  // sub-spine (`.` where a voice has no event at that onset).
  final onsets = <Fraction>{
    for (final v in voices)
      for (final e in v) e.at,
  }.toList()
    ..sort((a, b) => (a - b).numerator.sign);
  // ⚠️ A mid-bar clef is an INTERPRETATION record, and a Humdrum
  // interpretation must span every spine — so it is its own row with one
  // `*clef…` per sub-spine, not a token inside a data row. This path emitted
  // none at all while the single-voice path did, so any piano score (which is
  // always multi-voice) lost every mid-bar clef it had.
  final pendingClefs = [...measure.inlineClefs]
    ..sort((a, b) => a.onset.compareTo(b.onset));
  String clefRow(InlineClefChange ic) => fill(
      List.filled(voiceCount, '*clef${_clefCodes[ic.clef]}').join('\t'), '*');
  final rows = <String>[];
  for (final t in onsets) {
    // REACHED-OR-PASSED — an onset need not land on a boundary in any voice.
    while (pendingClefs.isNotEmpty && !(t < pendingClefs.first.onset)) {
      rows.add(clefRow(pendingClefs.removeAt(0)));
    }
    // Grace rows come before the note they decorate: one row per grace, that
    // voice's token in its own column and `.` in the rest.
    final depth = [
      for (var vi = 0; vi < voiceCount; vi++)
        (gracesAt[vi]?[t] ?? const <String>[]).length
    ].fold<int>(0, (a, b) => a > b ? a : b);
    for (var g = 0; g < depth; g++) {
      rows.add(fill(
          [
            for (var vi = 0; vi < voiceCount; vi++)
              (gracesAt[vi]?[t] ?? const <String>[]).length > g
                  ? gracesAt[vi]![t]![g]
                  : '.'
          ].join('\t'),
          '.'));
    }
    // Span interpretations span every sub-spine, like a clef.
    final ids = idsAt[t] ?? const <String>[];
    String across(String x) => fill(List.filled(voiceCount, x).join('\t'), '*');
    for (final x in {for (final id in ids) ...spans.before(id)}) {
      rows.add(across(x));
    }
    // The parallel spines: voice 1's markings at this onset, else an inner
    // voice's.
    rows.add([
      ...voices.map((v) =>
          v.firstWhere((e) => e.at == t, orElse: () => (at: t, tok: '.')).tok),
      ...parallel.cells(null, ids),
    ].join('\t'));
    for (final x in {for (final id in ids) ...spans.after(id)}) {
      rows.add(across(x));
    }
  }
  // A clef at the bar's END onset sits past every row above.
  for (final ic in pendingClefs) {
    rows.add(clefRow(ic));
  }
  return rows;
}

/// A part's voice-1 events for one measure as `(onset, token)` pairs. Onsets
/// are tuplet-scaled so a triplet stays aligned across the merged spines.
List<({Fraction at, String tok})> _kernEvents(List<Measure> measures, int bar,
    Map<String, String> slurStarts, Map<String, String> slurEnds) {
  var t = Fraction(0, 1);
  final measure = measures[bar];
  final out = <({Fraction at, String tok})>[];
  for (var i = 0; i < measure.elements.length; i++) {
    final e = measure.elements[i];
    out.add((
      at: t,
      tok: _token(measures, bar, 0, i,
          slurStart: slurStarts[e.id] ?? '', slurEnd: slurEnds[e.id] ?? ''),
    ));
    t = t + measure.effectiveDurationAt(i);
  }
  return out;
}

/// Expands every part that uses voices 2-4 into one single-voice part per voice,
/// so a downstream one-voice-per-part writer keeps all notes. Measure-level
/// signature/repeat/barline changes ride the first flattened voice only.
MultiPartScore _flattenPartVoices(MultiPartScore mp) {
  final flat = <Score>[];
  for (final p in mp.parts) {
    var maxV = 1;
    for (final m in p.measures) {
      if (m.voice4.isNotEmpty) {
        maxV = 4;
        break;
      }
      if (m.voice3.isNotEmpty && maxV < 3) maxV = 3;
      if (m.voice2.isNotEmpty && maxV < 2) maxV = 2;
    }
    if (maxV == 1) {
      flat.add(p);
      continue;
    }
    for (var v = 0; v < maxV; v++) {
      flat.add(Score(
        clef: p.clef,
        keySignature: p.keySignature,
        timeSignature: p.timeSignature,
        tempo: p.tempo,
        metadata: p.metadata,
        measures: [
          for (final m in p.measures)
            Measure(
              m.voiceAt(v),
              clefChange: v == 0 ? m.clefChange : null,
              keyChange: v == 0 ? m.keyChange : null,
              timeChange: v == 0 ? m.timeChange : null,
              startRepeat: v == 0 && m.startRepeat,
              endRepeat: v == 0 && m.endRepeat,
              barline: m.barline,
            ),
        ],
      ));
    }
  }
  return MultiPartScore(flat.isEmpty ? mp.parts : flat);
}

/// A [multiPart] score → a multi-spine `**kern` document: one `**kern` spine per
/// part, the parts' events **time-merged** row by row (a spine sustaining across
/// another's onset gets a null token `.`), so an orchestral score keeps EVERY
/// part (unlike [scoreToKern]'s single spine). Round-trips through
/// `staffSystemFromKern`. Each part keeps its own clef/key; meter, tempo and
/// repeats are shared by all parts.
String multiPartToKern(MultiPartScore multiPart, {List<String>? partNames}) {
  // Each part's row here carries only ONE voice (voice 1) — so a part that uses
  // voices 2-4 (e.g. a Chopin grand-staff hand with divisi) would lose them.
  // Flatten every multi-voice part into one single-voice part per voice first,
  // so the per-part row-merge below keeps EVERY note. (Single-voice parts pass
  // through unchanged; `scoreToKern` already handles the one-part multi-voice
  // case via `*^` splits.)
  final originalParts = multiPart.parts;
  // Endings, like repeats, follow the lead part.
  final sections = multiPart.parts.isEmpty
      ? (labels: const <int, String>{}, expansion: null)
      : _kernSections(multiPart.parts.first.measures);
  multiPart = _flattenPartVoices(multiPart);
  final parts = multiPart.parts;
  if (parts.isEmpty) {
    return scoreToKern(Score(clef: Clef.treble, measures: const []));
  }
  if (parts.length == 1) return scoreToKern(parts.first);

  final n = parts.length;
  // Levels are assigned PER PART: each part is its own spine, so its slurs
  // only ever have to be distinguishable from that part's others.
  final partMarks = [for (final p in parts) _slurMarks(p)];
  final slurStarts = [for (final m in partMarks) m.opens];
  final slurEnds = [for (final m in partMarks) m.closes];
  final lead = parts.first;
  final meta = lead.metadata;
  final lines = <String>[];
  for (final (key, value) in [
    ('OTL', meta.title),
    ('COM', meta.composer),
    ('LYR', meta.lyricist),
    ('YEC', meta.copyright),
  ]) {
    if (value != null) lines.add('!!!$key: ${_oneLine(value)}');
  }
  String row(String Function(int p) cell) =>
      [for (var p = 0; p < n; p++) cell(p)].join('\t');
  String nameOf(int p) =>
      (partNames != null && p < partNames.length ? partNames[p] : null) ??
      parts[p].metadata.instrument ??
      'Part ${p + 1}';

  lines.add(row((_) => '**kern'));
  lines.add(row((p) => '*clef${_clefCodes[parts[p].clef]}'));
  if (partNames != null || parts.any((p) => p.metadata.instrument != null)) {
    lines.add(row((p) => '*I"${_oneLine(nameOf(p))}'));
  }
  lines.add(row((p) => '*k[${kernKeyContent(parts[p].keySignature)}]'));
  if (lead.timeSignature != null) {
    for (final l in _meterLines(lead.timeSignature!)) {
      lines.add(row((_) => l));
    }
  }
  final tempo = originalParts.map((score) => score.tempo).nonNulls.firstOrNull;
  if (tempo != null) lines.add(row((_) => _mmLine(tempo)));
  if (sections.expansion case final e?) lines.add(row((_) => e));

  Measure? measureOf(int p, int m) =>
      m < parts[p].measures.length ? parts[p].measures[m] : null;
  final measureCount =
      parts.map((p) => p.measures.length).reduce((a, b) => a > b ? a : b);

  for (var m = 0; m < measureCount; m++) {
    if (m > 0) {
      final bar = _repeatBar(measureOf(0, m - 1)?.endRepeat ?? false,
          measureOf(0, m)?.startRepeat ?? false);
      lines.add(row((_) => bar));
      if (parts
          .any((p) => measureOf(parts.indexOf(p), m)?.clefChange != null)) {
        lines.add(row((p) {
          final c = measureOf(p, m)?.clefChange;
          return c == null ? '*' : '*clef${_clefCodes[c]}';
        }));
      }
      if (parts.any((p) => measureOf(parts.indexOf(p), m)?.keyChange != null)) {
        lines.add(row((p) {
          final k = measureOf(p, m)?.keyChange;
          return k == null ? '*' : '*k[${kernKeyContent(k)}]';
        }));
      }
      final timeChange = measureOf(0, m)?.timeChange;
      if (timeChange != null) {
        for (final l in _meterLines(timeChange)) {
          lines.add(row((_) => l));
        }
      }
    } else if (measureOf(0, 0)?.startRepeat ?? false) {
      lines.add(row((_) => '=!|:'));
    }
    if (sections.labels[m] case final label?) {
      lines.add(row((_) => '*>$label'));
    }

    final perPart = <List<({Fraction at, String tok})>>[];
    for (var p = 0; p < n; p++) {
      if (measureOf(p, m) == null) {
        perPart.add([(at: Fraction(0, 1), tok: '1r')]);
      } else {
        perPart
            .add(_kernEvents(parts[p].measures, m, slurStarts[p], slurEnds[p]));
      }
    }
    final onsets = <Fraction>{
      for (final evs in perPart)
        for (final e in evs) e.at
    }.toList()
      ..sort((a, b) => (a - b).numerator.sign);
    for (final onset in onsets) {
      lines.add(row((p) => perPart[p]
          .firstWhere((e) => e.at == onset, orElse: () => (at: onset, tok: '.'))
          .tok));
    }
  }

  final lastEnd = lead.measures.isNotEmpty && lead.measures.last.endRepeat;
  final fbar = lastEnd ? '=:|!' : _closingBar(lead);
  lines.add(row((_) => fbar));
  lines.add(row((_) => '*-'));
  return _withTempoChanges(lines, originalParts);
}

List<String> _meterLines(TimeSignature time) {
  final count = time.components?.join('+') ?? '${time.beats}';
  final lines = <String>['*M$count/${time.beatUnit}'];
  if (time.symbol == TimeSymbol.common) lines.add('*met(C)');
  if (time.symbol == TimeSymbol.cut) lines.add('*met(C|)');
  return lines;
}

/// The combined ratio of [spans] — nested spans multiply — or null for none.
({int actual, int normal})? _ratioOf(List<TupletSpan> spans) {
  if (spans.isEmpty) return null;
  var actual = 1, normal = 1;
  for (final t in spans) {
    actual *= t.actual;
    normal *= t.normal;
  }
  return (actual: actual, normal: normal);
}

/// The kern reciprocal for [dur], scaled to the tuplet [ratio] when present.
///
/// `**kern` records only how long a note SOUNDS — there is no tuplet bracket in
/// the format — so this writes the sounding duration exactly and lets the reader
/// re-derive a bracket from it. A written value with reciprocal `w` in an
/// `actual:normal` tuplet sounds `normal/actual` of `w`, so a quarter (`4`) in a
/// 3:2 triplet is `6`.
///
/// It used to fall back to the PLAIN reciprocal whenever that scaling was not an
/// integer, which silently discarded the tuplet and changed the music: a 2:3
/// duplet quarter sounds 3/8 of a whole and was written `4`, i.e. 1/4. Two
/// exact forms cover every case:
///  * a dotted note value, which is what a duplet or quadruplet actually is
///    (2:3 quarter = `4.`, 4:3 quarter = `8.`) — and the conventional spelling;
///  * Humdrum's rational reciprocal `N%M`, a duration of `M/N` whole notes, for
///    ratios no dotted value reaches (7:8 quarter = 2/7 of a whole = `7%2`).
String _durString(NoteDuration dur, ({int actual, int normal})? ratio) {
  var sounding = dur.toFraction();
  if (ratio != null && ratio.actual > 0) {
    sounding = Fraction(
      sounding.numerator * ratio.normal,
      sounding.denominator * ratio.actual,
    );
  }
  // Prefer a plain or dotted note value whenever one sounds exactly this long.
  // Dots first so 3/8 comes out as the conventional `4.` and not `8%3`.
  for (var dots = 0; dots <= 2; dots++) {
    for (final entry in _durRecip.entries) {
      if (NoteDuration(entry.key, dots: dots)
              .toFraction()
              .compareTo(sounding) ==
          0) {
        return '${entry.value}${'.' * dots}';
      }
    }
  }
  if (sounding.numerator == 1) return '${sounding.denominator}';
  return '${sounding.denominator}%${sounding.numerator}';
}

/// The grace-note records before [note], one each: an eighth marked `q`
/// (acciaccatura) or `qq` (appoggiatura), which kern leaves out of the bar's
/// time. A grace tied into the principal (NoteElement.graceTiesToMain) opens
/// the tie with `[`, and the principal's matching pitch closes it with `]`
/// as from any tied note — the convention verovio reads.
List<String> _graceTokens(NoteElement note) {
  final mark = note.graceStyle == GraceStyle.appoggiatura ? 'qq' : 'q';
  return [
    for (var g = 0; g < note.graceNotes.length; g++)
      '${note.graceTiesInto(g) ? '[' : ''}8'
          '${_kernPitch(note.graceNotes[g], null)}$mark',
  ];
}

String _token(List<Measure> measures, int bar, int voice, int index,
    {String slurStart = '', String slurEnd = '', String gliss = ''}) {
  final measure = measures[bar];
  final lane = measure.voiceAt(voice);
  final element = lane[index];
  final durStr = _durString(
      element.duration, _ratioOf(measure.tupletsAt(index, voice: voice)));
  // Kern's convention: `(` prefixes the token, `)` suffixes it. A note that
  // both closes and opens is `(4c)`, which is unambiguous because the reader
  // takes every CLOSE in a token before any OPEN.
  final slurOpen = slurStart;
  final slurClose = slurEnd;
  if (element is RestElement) {
    // `yy`: an invisible rest.
    return '$slurOpen${durStr}r${element.hidden ? 'yy' : ''}$slurClose';
  }

  final note = element as NoteElement;
  final previous = index > 0
      ? lane[index - 1]
      : (bar > 0 ? measures[bar - 1].voiceAt(voice).lastOrNull : null);
  final next = index + 1 < lane.length
      ? lane[index + 1]
      : (bar + 1 < measures.length
          ? measures[bar + 1].voiceAt(voice).firstOrNull
          : null);
  // A pitch held on from a grace note tied into this one closes that tie
  // like any other (see [_graceTokens]).
  final fromGrace = {for (final p in note.pitchesTiedFromGrace) p.midiNumber};
  // `/` stem up, `\` stem down — the direction the score states.
  final stem = switch (note.stemsDown) {
    true => r'\',
    false => '/',
    null => '',
  };
  final marks = '${_kernArtic(note.articulations)}'
      '${_kernOrnament(note.ornament)}$stem';
  final body = note.pitches.map((p) {
    final incoming = (previous is NoteElement && previous.tiesPitchToNext(p)) ||
        fromGrace.contains(p.midiNumber);
    final outgoing = next is NoteElement &&
        note.tiesPitchToNext(p) &&
        next.pitches.contains(p);
    final prefix = outgoing && !incoming ? '[' : '';
    final suffix = incoming ? (outgoing ? '_' : ']') : '';
    return '$prefix$durStr${_kernPitch(p, note.showAccidental)}$marks$suffix';
  }).join(' ');
  return '$slurOpen$body$gliss$slurClose';
}

/// Humdrum ornament signifier for [ornament].
String _kernOrnament(Ornament? ornament) => switch (ornament) {
      Ornament.trill => 'T',
      Ornament.shortTrill => 'm',
      Ornament.mordent => 'M',
      Ornament.turn => 'S',
      Ornament.invertedTurn => r'$',
      // kern has no trill-with-accidental token; fall back to a plain trill.
      Ornament.trillSharp || Ornament.trillFlat || Ornament.trillNatural => 'T',
      // kern has no signifier for these; they are dropped.
      Ornament.schleifer || Ornament.haydn || Ornament.verticalTurn => '',
      null => '',
    };

/// Humdrum articulation signifiers appended to a note (marcato `^^` wins over
/// accent `^` when both are present).
String _kernArtic(Set<Articulation> a) {
  final b = StringBuffer();
  if (a.contains(Articulation.staccato)) b.write("'");
  // Humdrum signifiers verified against the corpus, not assumed: a backtick is
  // staccatissimo (20 of 800 sampled `.krn`) and a comma a breath mark (469).
  // `^^` is already marcato here, so it was not available.
  if (a.contains(Articulation.staccatissimo)) b.write('`');
  if (a.contains(Articulation.breath)) b.write(',');
  if (a.contains(Articulation.tenuto)) b.write('~');
  if (a.contains(Articulation.marcato)) {
    b.write('^^');
  } else if (a.contains(Articulation.accent)) {
    b.write('^');
  }
  if (a.contains(Articulation.fermata)) b.write(';');
  // `o`: a harmonic.
  if (a.contains(Articulation.harmonic)) b.write('o');
  return b.toString();
}

String _kernPitch(Pitch pitch, bool? showAccidental) {
  final letter = pitch.step.name;
  final repeated = pitch.octave >= 4
      ? letter * (pitch.octave - 3)
      : letter.toUpperCase() * (4 - pitch.octave);
  final accid = pitch.alter > 0
      ? '#' * pitch.alter
      : pitch.alter < 0
          ? '-' * -pitch.alter
          : (showAccidental == true ? 'n' : '');
  return '$repeated$accid';
}

/// The model's barline styles as kern tokens. Only the three Humdrum actually
/// spells get one; the rest fall back to a plain `=` rather than inventing a
/// token no other tool would read.
/// Humdrum barline signifiers (https://www.humdrum.org/rep/barlines/): `!`
/// heavy, `"` dotted, `'` a partial (mid-staff) bar, `` ` `` a tick across
/// the top, `-` none; `!|` combines a heavy and a light line. Humdrum has no
/// dashed barline.
const Map<BarlineStyle, String?> _kernBarline = {
  BarlineStyle.doubleBar: '=||',
  BarlineStyle.finalBar: '==',
  BarlineStyle.none: '=-',
  BarlineStyle.heavy: '=!',
  BarlineStyle.reverseFinal: '=!|',
  BarlineStyle.dotted: '="',
  BarlineStyle.short: "='",
  BarlineStyle.tick: '=`',
};

/// The token closing the last measure.
///
/// ⚠️ This used to be a hard-coded `==` on every export — Humdrum's convention,
/// since a piece conventionally ends with a final barline. But `==` IS a final
/// barline, so reading it back set `finalBar` on scores that never had one, and
/// `normal` in came out `finalBar`. The model decides it now; `=` is a perfectly
/// ordinary way for a kern file to end.
String _closingBar(Score score) =>
    _kernBarline[score.measures.isEmpty
        ? BarlineStyle.normal
        : score.measures.last.barline] ??
    '=';

/// A kern `*MM` line for [t]. `*MM` is QUARTER-notes per minute, so a dotted or
/// non-quarter beat unit is normalised rather than written as-is.
String _mmLine(Tempo t) {
  final q = t.quarterBpm;
  return '*MM${q == q.roundToDouble() ? q.round() : q}';
}

/// Inserts time-aligned interpretations in any of the writer's spine layouts.
String _withTempoChanges(List<String> lines, List<Score> parts) {
  final changes = mergeStaffTempoChanges(parts);
  if (changes.isEmpty) return '${lines.join('\n')}\n';

  final rhythm = KernRhythm();
  final rows = <({String text, Fraction? dataTime, String clockCell})>[];
  var needsClockSpine = false;
  var bar = 0;
  var barStart = Fraction.zero;
  final startsWithRepeat =
      parts.first.measures.firstOrNull?.startRepeat ?? false;
  var leadingBar = startsWithRepeat;

  List<MapEntry<Fraction, Tempo>> changesInBar(int index) => [
        for (final event
            in changes[index]?.entries ?? const <MapEntry<Fraction, Tempo>>[])
          if (Fraction.zero <= event.key) event,
      ]..sort((a, b) => a.key.compareTo(b.key));

  var pending = changesInBar(0);
  var next = 0;
  for (final line in lines) {
    final cells = line.split('\t');
    if (line.startsWith('!!')) {
      rows.add((text: line, dataTime: null, clockCell: ''));
      continue;
    }
    final isBar = line.startsWith('=');
    final isInterpretation = line.startsWith('*');
    final isLocalComment = line.startsWith('!');
    if (!isInterpretation && !isLocalComment && rhythm.alignWrittenRow(cells)) {
      needsClockSpine = true;
    }
    final at = rhythm.time;
    if (!isInterpretation && !(isBar && leadingBar)) {
      while (next < pending.length && pending[next].key <= at - barStart) {
        final event = pending[next++];
        final when = barStart + event.key;
        // A leading barline distinguishes a first measure override from the
        // opening tempo, which was emitted above the measure.
        if (bar == 0 && when == Fraction.zero && !startsWithRepeat) {
          rows.add((
            text: List.filled(cells.length, '=1').join('\t'),
            dataTime: null,
            clockCell: '=1'
          ));
        }
        rows.add((
          text: [
            for (var c = 0; c < cells.length; c++)
              rhythm.isKernAt(c) ? _mmLine(event.value) : '*'
          ].join('\t'),
          dataTime: null,
          clockCell: '*'
        ));
        if (when < at) {
          needsClockSpine = true;
          rows.add((
            text: List.filled(cells.length, '.').join('\t'),
            dataTime: when,
            clockCell: ''
          ));
        }
      }
    }

    final timed = rhythm.advance(cells);
    rows.add((
      text: line,
      dataTime: timed ? at : null,
      clockCell: switch (line[0]) {
        '=' => cells.first,
        '!' => '!',
        '*' when line.startsWith('**') => '**recip',
        '*' when cells.every((cell) => cell == '*-') => '*-',
        '*' => '*',
        _ => 'q',
      },
    ));
    if (isBar) {
      if (leadingBar) {
        leadingBar = false;
      } else {
        bar++;
      }
      barStart = at;
      pending = changesInBar(bar);
      next = 0;
    }
  }

  if (!needsClockSpine) return '${rows.map((row) => row.text).join('\n')}\n';
  // A leading **recip spine supplies the duration of each data record.
  // Notes in **kern retain their original durations even when a new record
  // is needed between their starts and ends.
  var nextTime = rhythm.time;
  final output = <String>[];
  for (final row in rows.reversed) {
    if (row.clockCell.isEmpty && row.dataTime == null) {
      output.add(row.text); // Global comments have no spine columns.
      continue;
    }
    var cell = row.clockCell;
    if (row.dataTime case final start?) {
      final duration = nextTime - start;
      cell = duration.numerator == 1
          ? '${duration.denominator}'
          : '${duration.denominator}%${duration.numerator}';
      nextTime = start;
    }
    output.add('$cell\t${row.text}');
  }
  return '${output.reversed.join('\n')}\n';
}

/// A score's annotations grouped by the element they sit on.
///
/// A note may carry SEVERAL, so this is a list per id — the same lesson the
/// ABC writer learned when a note with both a tempo mark and a direction on it
/// kept only the last.
/// A text mark as a Humdrum local comment.
///
/// ⚠️ A SPACE after the `!` when the text would otherwise read as a structured
/// directive (`Note: play softly` looks exactly like `!LO:`). No real directive
/// carries one, so the space is what tells the two apart on the way back.
String _localComment(String text) {
  final flat = _oneLine(text);
  return RegExp(r'^[A-Za-z]{1,8}:').hasMatch(flat) ? '! $flat' : '!$flat';
}

Map<String?, List<String>> _annotationsById(Score score) {
  final out = <String?, List<String>>{};
  for (final a in score.annotations) {
    (out[a.elementId] ??= []).add(a.text);
  }
  return out;
}
