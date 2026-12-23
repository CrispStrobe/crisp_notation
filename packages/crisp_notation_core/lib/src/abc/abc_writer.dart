/// ABC notation export.
///
/// Serializes a [Score] to an ABC tune string — the inverse of
/// [scoreFromAbc]. Emits the `M`/`L`/`K` header then a body with pitched notes
/// (accidental, octave marks, `L`-relative length), rests, chords, ties,
/// tuplets, slurs, grace notes, staccato, `"C"` chord symbols and bar lines
/// (repeats, double/final). Each lyric verse is written as a `w:` line.
/// Because both codecs funnel through the one [Score] model, a score
/// round-trips through ABC for the data ABC can represent.
library;

import '../internal/staff_tempos.dart';
import '../internal/volta.dart';
import '../layout/multi_part.dart';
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

/// Whether the ending bar [m] continues reaches the reader without being
/// restated: its ending closes at a `:|` with only plain bar lines (`|`,
/// `.|`) before it.
bool _voltaRunsOnToRepeat(List<Measure> measures, int m) {
  var last = m;
  while (!voltaEndsAt(measures, last)) {
    last++;
  }
  if (!measures[last].endRepeat) return false;
  var first = m;
  while (!voltaStartsAt(measures, first)) {
    first--;
  }
  for (var i = first; i < last; i++) {
    final b = measures[i].barline;
    if (b == BarlineStyle.doubleBar || b == BarlineStyle.finalBar) {
      return false;
    }
  }
  return true;
}

/// Serializes [score] to an ABC tune. [unitLength] is the `L:` field (default
/// 1/8); [index] is the `X:` tune number; [title] the optional `T:` field.
String scoreToAbc(
  Score score, {
  Fraction? unitLength,
  int index = 1,
  String? title,
}) {
  final unit = unitLength ?? Fraction(1, 8);
  final out = StringBuffer();
  _writeHeader(out, score, unit, index: index, title: title);
  _writeVoice(out, score, unit);
  _writeWords(out, score);
  return out.toString();
}

/// Writes one ABC tune with a named `V:` voice for each staff. Each staff
/// keeps its clef and overlays, with a local key or meter when needed.
/// Pitches are written at concert pitch for transposing instruments.
String multiPartScoreToAbc(
  MultiPartScore document, {
  List<String>? partNames,
  Fraction? unitLength,
  int index = 1,
  String? title,
}) {
  final parts = document.atConcertPitch().parts;
  final first = parts.first;
  final unit = unitLength ?? Fraction(1, 8);
  final out = StringBuffer();
  _writeHeader(out, first, unit, index: index, title: title, voices: [
    for (var i = 0; i < parts.length; i++)
      (
        clef: parts[i].clef,
        name: partNames != null && i < partNames.length
            ? partNames[i]
            : parts[i].metadata.instrument ?? 'Part ${i + 1}',
      ),
  ]);
  final tempoBars = mergeStaffTempoChanges(parts);
  for (var i = 0; i < parts.length; i++) {
    final part = parts[i];
    out.writeln('V:${i + 1}');
    if (part.keySignature != first.keySignature) {
      out.writeln('K:${_keyName(part.keySignature)}');
    }
    if (part.timeSignature != first.timeSignature) {
      out.writeln('M:${part.timeSignature ?? 'none'}');
    }
    _writeVoice(out, part, unit, i == 0 ? tempoBars : const {});
  }
  _writeWords(out, first);
  return out.toString();
}

void _writeHeader(
  StringBuffer b,
  Score score,
  Fraction unit, {
  required int index,
  String? title,
  List<({Clef clef, String name})> voices = const [],
}) {
  b.writeln('X:$index');
  // Fall back to the score's OWN title. The `title` parameter used to be the
  // only source, so `scoreToAbc(score)` — the ordinary call — wrote no `T:` at
  // all and every ABC export came out untitled. A self round trip lost it:
  // "001 - Antifona" -> null.
  final t = title ?? score.metadata.title;
  if (t != null && t.isNotEmpty) {
    b.writeln('T:${_oneLine(t)}');
  }
  if (score.metadata.composer case final c?) {
    if (c.isNotEmpty) {
      b.writeln('C:${_oneLine(c)}');
    }
  }
  final ts = score.timeSignature;
  // TimeSignature.toString() is C / C| / beats/beatUnit — exactly the ABC form.
  if (ts != null) b.writeln('M:$ts');
  b.writeln('L:${unit.numerator}/${unit.denominator}');
  // The play order of the sections the body's `[P:…]` fields open.
  if (score.sectionOrder.isNotEmpty) {
    b.writeln('P:${score.sectionOrder.join()}');
  }
  // The reader also provides the header's display annotation. Write its
  // label here so the annotation and the tempo field print only once in ABC.
  final tempo = score.tempo;
  if (tempo != null) {
    final label = _tempoLabel(score, tempo);
    b.writeln(
        'Q:${abcTempoField(tempo, label: label == null ? null : _escapeQuotedText(label))}');
  }
  // The header carries the initial clef (ABC `clef=…`); omit it for treble so a
  // plain treble tune's header is byte-unchanged. A non-treble clef was silently
  // dropped before (the reader parses it — see _parseKey).
  for (var i = 0; i < voices.length; i++) {
    final voice = voices[i];
    b.writeln('V:${i + 1} clef=${_clefName(voice.clef)} '
        'name="${_escapeQuotedText(voice.name)}"');
  }
  final headerClef = voices.isNotEmpty || score.clef == Clef.treble
      ? ''
      : ' clef=${_clefName(score.clef)}';
  b.writeln('K:${_keyName(score.keySignature)}$headerClef');
}

void _writeVoice(StringBuffer b, Score score, Fraction unit,
    [Map<int, Map<Fraction, Tempo>>? sharedTempos]) {
  final chords = {
    for (final c in score.chordSymbols) c.elementId: chordName(c),
  };
  // ⚠️ Annotations go out through the SAME quoted syntax as chord symbols, and
  // the reader now tells them apart by the position prefix. So an annotation
  // whose text happens to read as a chord name ("Am" as a rehearsal note, say)
  // must be written prefixed, or it comes back as harmony. Everything else
  // stays bare, which keeps the output of the 99% case byte-identical.
  // ⚠️ A note may carry SEVERAL annotations, so this is a list per id. Keyed
  // as id -> String it silently kept only the last one, which a note with both
  // a tempo mark and a direction on it makes visible.
  final skipAnn = _tempoAnnotationIndex(score);
  final texts = <String, List<String>>{};
  for (var i = 0; i < score.annotations.length; i++) {
    if (i == skipAnn) continue;
    final a = score.annotations[i];
    (texts[a.elementId] ??= []).add(a.text);
  }
  final dynamicsById = {for (final d in score.dynamics) d.elementId: d.level};
  // Spans as decorations before their first and last notes: ABC 2.1's
  // hairpins and trill lines, and abcm2ps/abcjs ottavas, pedals and slides.
  // On a note that ends one span and starts another, the end comes first.
  final spanEnds = <String, List<String>>{};
  final spanStarts = <String, List<String>>{};
  void spanMarks(String start, String end, String open, String close) {
    if (start == end) return;
    (spanStarts[start] ??= []).add(open);
    (spanEnds[end] ??= []).add(close);
  }

  for (final h in score.hairpins) {
    final c = h.type == HairpinType.crescendo ? '<' : '>';
    spanMarks(h.startId, h.endId, '!$c(!', '!$c)!');
  }
  for (final t in score.trillExtensions) {
    spanMarks(t.startId, t.endId, '!trill(!', '!trill)!');
  }
  for (final o in score.ottavas) {
    final v = o.down ? '8vb' : '8va';
    spanMarks(o.startId, o.endId, '!$v(!', '!$v)!');
  }
  for (final p in score.pedals) {
    spanMarks(p.startId, p.endId, '!ped!', '!ped-up!');
  }
  for (final g in score.glissandos) {
    spanMarks(g.startId, g.endId, '!-(!', '!-)!');
  }
  final slurStarts = <String, int>{};
  final slurEnds = <String, int>{};
  for (final s in score.slurs) {
    slurStarts[s.startId] = (slurStarts[s.startId] ?? 0) + 1;
    slurEnds[s.endId] = (slurEnds[s.endId] ?? 0) + 1;
  }

  final body = StringBuffer();
  final lyricContinuations = <(int, int), int>{};
  // The key in force, updated by mid-tune `[K:…]` changes. Accidentals are
  // written relative to *this* key, not the initial one — otherwise, after a
  // key change, a note the new key alters (e.g. E under 2 flats) would be
  // written bare and read back a semitone off.
  var currentKey = score.keySignature;
  var meter = score.timeSignature;
  final tempoBars = sharedTempos ?? mergeStaffTempoChanges([score]);
  for (var m = 0; m < score.measures.length; m++) {
    final measure = score.measures[m];
    meter = measure.timeChange ?? meter;
    if (measure.sectionLabel case final label?) {
      body.write('[P:${label.replaceAll(']', '')}]');
    }
    if (measure.startRepeat) {
      // As many colons as the section's closing `:|` (`|::` … `::|`).
      final close = score.measures.skip(m).where((x) => x.endRepeat);
      final times = close.isEmpty ? 2 : (close.first.repeatTimes ?? 2);
      // The bar line just written takes the colons (`||:`, `:|:`): a bar
      // line of its own beside it would read as one, `|` + `|:` as `||:`.
      final before = m == 0 ? null : _barlineToken(score.measures[m - 1]);
      final joins = m % 4 != 0 &&
          measure.sectionLabel == null &&
          (before == '|' || before == '||' || before!.endsWith(':|'));
      body.write('${joins ? '' : '|'}${':' * (times - 1)}');
    }
    // An ending: `[1,2` names its passes, `["text"` carries a label. The
    // reader runs an ending on over plain bars only up to a `:|`, so it is
    // stated once when a `:|` closes it and restated on each bar otherwise.
    if (measure.volta != null &&
        (voltaStartsAt(score.measures, m) ||
            !_voltaRunsOnToRepeat(score.measures, m))) {
      final text = measure.voltaText;
      body.write(text == null
          ? '[${measure.voltaPasses.join(',')}'
          : '["${text.replaceAll('"', "'")}"');
    }
    if (measure.navigation != null) {
      body.write(switch (measure.navigation!) {
        NavigationMark.segno => '!segno!',
        NavigationMark.coda => '!coda!',
        NavigationMark.toCoda => '!dacoda!',
        NavigationMark.daCapo => '!D.C.!',
        NavigationMark.daCapoAlFine => '!D.C.alfine!',
        NavigationMark.daCapoAlCoda => '!D.C.alcoda!',
        NavigationMark.dalSegno => '!D.S.!',
        NavigationMark.dalSegnoAlFine => '!D.S.alfine!',
        NavigationMark.dalSegnoAlCoda => '!D.S.alcoda!',
        NavigationMark.fine => '!fine!',
      });
    }
    // Mid-tune key / meter / unit changes, and multi-measure rests.
    // A mid-tune key and/or clef change share one `[K:…]` field. The key name
    // is always written (the reader needs a tonic to anchor `clef=…`, else a
    // bare `[K:clef=bass]` misreads "clef" as the tonic C); a clef-only change
    // re-states the running key, which the reader treats as no key change.
    if (measure.keyChange != null || measure.clefChange != null) {
      final keyName = _keyName(measure.keyChange ?? currentKey);
      final clef = measure.clefChange != null
          ? ' clef=${_clefName(measure.clefChange!)}'
          : '';
      body.write('[K:$keyName$clef]');
      if (measure.keyChange != null) currentKey = measure.keyChange!;
    }
    final tempoChanges = tempoBars[m] ?? const <Fraction, Tempo>{};
    final barTempo = tempoChanges[Fraction.zero];
    if (barTempo != null) body.write(_tempoToken(barTempo));
    if (measure.timeChange != null) {
      body.write('[M:${measure.timeChange}]');
    }
    // A `Z` REPLACES the bar's contents, so emit it only when there is nothing
    // to lose. A writer must never silently discard music it was handed, and
    // the model can be built directly by callers as well as read from a file.
    final multiRestIsEmpty =
        measure.voices.every((v) => !v.any((e) => e is NoteElement));
    if (measure.multiRest != null && multiRestIsEmpty) {
      _writeMultiRest(body, measure, meter, unit, tempoChanges);
      continue;
    }
    // Which element index each tuplet starts/ends at.
    // A tuplet in ABC is marked by `(p` before its first note and closes
    // implicitly after p notes, so only the start index is needed.
    // ONLY voice 1's spans. A TupletSpan addresses one voice by index, so the
    // whole list keys a voice-2 span by ITS start index and emits a spurious
    // `(3` in the middle of voice 1 — which then re-times three notes that are
    // not in any tuplet, and buries the real group that started there.
    final voice1Tuplets = measure.tupletsForVoice(0);
    final tempoSlices = _tempoSlices(measure, tempoChanges, meter);
    final extraNotes = {
      for (final MapEntry(key: i, value: slices) in tempoSlices.entries)
        if (i < measure.elements.length && slices.length > 1)
          i: slices.length - 1,
    };

    final acc = <String, int>{}; // accidental state in cents, by letter
    for (var i = 0; i < measure.elements.length; i++) {
      final element = measure.elements[i];
      final slices = tempoSlices[i] ??
          [
            (
              null,
              _wholeFraction(element.duration) * _hiddenScale(voice1Tuplets, i)
            )
          ];
      if (slices.first.$1 case final tempo?) body.write(_tempoToken(tempo));
      body.write(_tupletMarksAt(voice1Tuplets, i, extraNotes: extraNotes));
      if (element is RestElement) {
        // `x` is ABC's invisible rest.
        for (final (j, (tempo, length)) in slices.indexed) {
          if (j > 0 && tempo != null) body.write(_tempoToken(tempo));
          body.write(
              '${element.hidden ? 'x' : 'z'}${_lengthToken(length, unit)}');
        }
      } else if (element is NoteElement) {
        final id = element.id;
        if (id != null && chords.containsKey(id)) {
          body.write(_quoted(chords[id]!, isChord: true));
        }
        if (id != null) {
          for (final text in texts[id] ?? const <String>[]) {
            body.write(_quoted(text));
          }
        }
        // Grace notes live on the element itself (unlike the id-keyed chord
        // symbols / dynamics above and below), so they must NOT be gated on the
        // note having an id — that dropped grace notes from any id-less note.
        if (element.graceNotes.isNotEmpty) {
          // `{/…}` is an acciaccatura (slashed), `{…}` an appoggiatura.
          final slash =
              element.graceStyle == GraceStyle.acciaccatura ? '/' : '';
          // A grace tied into the principal (NoteElement.graceTiesToMain)
          // is `{g-}G`: the tie written INSIDE the braces, on the grace —
          // abcm2ps's convention (a `-` after the `}` would tie the note
          // BEFORE the graces).
          body.write('{$slash');
          for (var g = 0; g < element.graceNotes.length; g++) {
            body.write(_bareNote(element.graceNotes[g], acc));
            if (element.graceTiesInto(g)) body.write('-');
          }
          body.write('}');
        }
        if (id != null && dynamicsById.containsKey(id)) {
          body.write('!${dynamicsById[id]!.name}!');
        }
        if (id != null) {
          body.writeAll(spanEnds[id] ?? const []);
          body.writeAll(spanStarts[id] ?? const []);
        }
        // Decorations: `.` for staccato, `!…!` for the rest and ornaments.
        for (final a in element.articulations) {
          body.write(switch (a) {
            Articulation.staccato => '.',
            Articulation.accent => '!accent!',
            Articulation.tenuto => '!tenuto!',
            Articulation.marcato => '!marcato!',
            Articulation.fermata => '!fermata!',
            Articulation.upBow => 'u',
            Articulation.downBow => 'v',
            // ABC spells both of these as long decorations.
            Articulation.staccatissimo => '!staccatissimo!',
            Articulation.breath => '!breath!',
            Articulation.snapPizzicato => '!snap!',
            Articulation.stopped => '!plus!',
            Articulation.open => '!open!',
            // ABC 2.1 has no decoration for these; they are dropped.
            Articulation.spiccato ||
            Articulation.stress ||
            Articulation.unstress ||
            Articulation.softAccent ||
            Articulation.doubleTongue ||
            Articulation.tripleTongue ||
            Articulation.harmonic =>
              '',
          });
        }
        final orn = switch (element.ornament) {
          Ornament.trill => '!trill!',
          Ornament.shortTrill => '!uppermordent!',
          Ornament.mordent => '!lowermordent!',
          Ornament.turn => '!turn!',
          Ornament.invertedTurn => '!invertedturn!',
          // ABC 2.1 has no decoration for these; they are dropped.
          Ornament.schleifer || Ornament.haydn || Ornament.verticalTurn => '',
          // ABC has no trill-with-accidental sign; fall back to a plain trill.
          Ornament.trillSharp ||
          Ornament.trillFlat ||
          Ornament.trillNatural =>
            '!trill!',
          null => '',
        };
        body.write(orn);
        for (var k = 0; k < (id == null ? 0 : slurStarts[id] ?? 0); k++) {
          body.write('(');
        }
        for (final (j, (tempo, length)) in slices.indexed) {
          if (j > 0 && tempo != null) body.write(_tempoToken(tempo));
          final len = _lengthToken(length, unit);
          body.write(_pitchedToken(element, len, acc, currentKey,
              continues: j + 1 < slices.length));
        }
        if (slices.length > 1) lyricContinuations[(m, i)] = slices.length - 1;
        for (var k = 0; k < (id == null ? 0 : slurEnds[id] ?? 0); k++) {
          body.write(')');
        }
      }
      body.write(' ');
    }
    for (final (tempo, length) in tempoSlices[measure.elements.length] ??
        const <(Tempo?, Fraction)>[]) {
      if (tempo != null) body.write(_tempoToken(tempo));
      if (length > Fraction.zero) body.write('x${_lengthToken(length, unit)} ');
    }
    // Inner voices (stems-down voice 2, etc.) are written as ABC voice overlays:
    // `voice1 … & voice2 …` within the same bar. Each overlay carries its own
    // tuplets (voiceAt index: voice2→1 … voice4→3); slurs/lyrics stay voice 1.
    //
    // An `&` overlay is POSITIONAL, so an empty voice cannot simply be skipped:
    // dropping it moves every later voice up a slot, and a bar whose voice 2 is
    // empty has its voice 3 read back as voice 2. Empty slots are written out
    // up to the last voice that HAS content; trailing ones would invent voices.
    final overlays = [
      (1, measure.voice2),
      (2, measure.voice3),
      (3, measure.voice4),
    ];
    var lastVoice = -1;
    for (var i = 0; i < overlays.length; i++) {
      if (overlays[i].$2.isNotEmpty) lastVoice = i;
    }
    for (var i = 0; i <= lastVoice; i++) {
      final (vi, voice) = overlays[i];
      body.write('& ');
      _emitOverlayVoice(
          body, voice, unit, currentKey, measure.tupletsForVoice(vi));
    }
    body.write(_barlineToken(measure));
    // Wrap bodies at a sensible width by breaking every 4 bars.
    if ((m + 1) % 4 == 0) body.write('\n');
  }
  b.writeln(body.toString().trimRight());

  // Align w: syllables to the NOTES by id (rests carry none), emitting `*` for
  // an unsung note. The previous positional join of only the present lyrics
  // shifted every syllable after a gap onto the wrong note on reopen (a lyric on
  // notes 1 and 3 wrote `w:la la`, which the reader aligned to notes 1 and 2).
  // One `w:` line per verse, verse 1 first: consecutive `w:` lines are
  // successive verses.
  final verses = {for (final l in score.lyrics) l.verse}.toList()..sort();
  var nextVerse = 1;
  for (final verse in verses) {
    while (nextVerse < verse) {
      b.writeln('w:*');
      nextVerse++;
    }
    nextVerse = verse + 1;
    final byId = {
      for (final l in score.lyrics)
        if (l.verse == verse) l.elementId: l,
    };
    final tokens = <String>[];
    // After a syllable with an extender, the unsung notes hold it (`_`).
    var holding = false;
    for (final (m, measure) in score.measures.indexed) {
      for (final (i, e) in measure.elements.indexed) {
        if (e is! NoteElement) continue; // rests take no syllable
        final l = e.id == null ? null : byId[e.id];
        // A syllable with internal whitespace uses `~` (the reader maps it
        // back). ANY whitespace, not just a space: a `w:` line ends at the
        // newline, so a syllable carrying one splits the line and everything
        // after it lands in the TUNE BODY, where it parses as notes. A corpus
        // file picked up four phantom notes from its own lyrics that way.
        // `|` advances to the next BAR in a `w:` line, so a syllable carrying
        // one is cut short there. ABC already spells a literal hyphen `\-`, so
        // the same backslash shields the other syllable-breaking characters;
        // the reader undoes it.
        // Escape the syllable-breaking characters FIRST, then turn whitespace
        // into the hard space `~` — the other way round escapes the separators
        // this very line just created.
        final text = l == null
            ? ''
            : l.text
                .replaceAllMapped(RegExp(r'[\\|*~_%-]'), (m) => '\\${m[0]}')
                // Same rule as everywhere else: a line break (CRLF included)
                // becomes ONE space because it would break the `w:` line, and
                // then each remaining space becomes one `~`. ⚠️ One `~` per
                // SPACE, not per run — the reader turns each back into a
                // single space, so collapsing here reflowed the syllable.
                .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
                .replaceAll(' ', '~');
        final syllable = l == null || text.isEmpty
            ? (holding ? '_' : '*')
            : text + (l.hyphenToNext ? '-' : '');
        if (l != null && text.isNotEmpty) holding = l.extender;
        tokens.add(syllable);
        tokens.addAll(List.filled(lyricContinuations[(m, i)] ?? 0, '*'));
      }
    }
    while (tokens.isNotEmpty && tokens.last == '*') {
      tokens.removeLast(); // trailing skips are noise
    }
    // An empty verse still takes its line, so later verses keep their number.
    b.writeln(tokens.isEmpty ? 'w:*' : 'w:${tokens.join(' ')}');
  }
}

String _tempoToken(Tempo tempo) => '[Q:${abcTempoField(tempo)}]';

String _barlineToken(Measure measure) => measure.endRepeat
    // ABC 2.1: one colon per pass beyond the first (`::|` plays it 3 times).
    ? '${':' * ((measure.repeatTimes ?? 2) - 1)}|'
    : switch (measure.barline) {
        BarlineStyle.doubleBar => '||',
        BarlineStyle.finalBar => '|]',
        BarlineStyle.reverseFinal => '[|',
        BarlineStyle.dotted => '.|',
        BarlineStyle.none => '[|]',
        _ => '|',
      };

/// Keeps unaffected bars compressed and spells only the bars whose rests
/// need to advance to a tempo change.
void _writeMultiRest(StringBuffer body, Measure measure, TimeSignature? meter,
    Fraction unit, Map<Fraction, Tempo> tempos) {
  final count = measure.multiRest!;
  final barLength = meter?.toFraction() ?? Fraction(1, 1);
  final end = barLength * Fraction(count, 1);
  final byBar = <int, List<(Fraction, Tempo)>>{};
  final points = tempos.keys
      .where((point) => point > Fraction.zero && point <= end)
      .toList()
    ..sort();
  for (final point in points) {
    final bars = point * Fraction(barLength.denominator, barLength.numerator);
    final index = (bars.numerator ~/ bars.denominator).clamp(0, count - 1);
    final within = point - barLength * Fraction(index, 1);
    (byBar[index] ??= []).add((within, tempos[point]!));
  }
  var atBar = 0;
  for (final MapEntry(key: index, value: events) in byBar.entries) {
    if (index > atBar) body.write('Z${index - atBar} |');
    var at = Fraction.zero;
    for (final (onset, tempo) in events) {
      if (onset > at) body.write('z${_lengthToken(onset - at, unit)} ');
      body.write(_tempoToken(tempo));
      at = onset;
    }
    if (at < barLength) body.write('z${_lengthToken(barLength - at, unit)} ');
    atBar = index + 1;
    if (atBar < count) body.write('|');
  }
  if (atBar < count) body.write('Z${count - atBar} ');
  body.write(_barlineToken(measure));
}

/// Splits the first voice at tempo events. Each slice carries the ABC length
/// before visible tuplet scaling. Events after a short first voice use spacer
/// rests in that voice up to the change, so MIDI players can use its clock.
Map<int, List<(Tempo?, Fraction)>> _tempoSlices(
    Measure measure, Map<Fraction, Tempo> changes, TimeSignature? meter) {
  final points = changes.keys.where((time) => time > Fraction.zero).toList()
    ..sort();
  if (points.isEmpty) return const {};
  var endOfBar = measure.actualDuration ?? Fraction.zero;
  for (var voice = 0; voice < 4; voice++) {
    var end = Fraction.zero;
    for (var i = 0; i < measure.voiceAt(voice).length; i++) {
      end += measure.effectiveDurationAt(i, voice: voice);
    }
    if (end > endOfBar) endOfBar = end;
  }
  if (endOfBar == Fraction.zero) {
    endOfBar = meter?.toFraction() ?? Fraction(1, 1);
  }
  points.removeWhere((time) => time > endOfBar);
  if (points.isEmpty) return const {};
  final tuplets = measure.tupletsForVoice(0);
  final slices = <int, List<(Tempo?, Fraction)>>{};
  var at = Fraction.zero;
  var next = 0;
  for (var i = 0; i < measure.elements.length; i++) {
    final effective = measure.effectiveDurationAt(i);
    final end = at + effective;
    if (next < points.length && points[next] < end) {
      final written = _wholeFraction(measure.elements[i].duration) *
          _hiddenScale(tuplets, i);
      final ratio =
          written * Fraction(effective.denominator, effective.numerator);
      final parts = <(Tempo?, Fraction)>[];
      var boundary = at;
      Tempo? tempo;
      while (next < points.length && points[next] < end) {
        final point = points[next++];
        if (point > boundary) parts.add((tempo, (point - boundary) * ratio));
        tempo = changes[point];
        boundary = point;
      }
      parts.add((tempo, (end - boundary) * ratio));
      slices[i] = parts;
    }
    at = end;
  }
  if (next < points.length) {
    final tail = <(Tempo?, Fraction)>[];
    Tempo? tempo;
    for (final point in points.skip(next)) {
      if (point > at) tail.add((tempo, point - at));
      tempo = changes[point];
      at = point;
    }
    tail.add((tempo, endOfBar - at));
    slices[measure.elements.length] = tail;
  }
  return slices;
}

void _writeWords(StringBuffer b, Score score) {
  // `W:` (uppercase) is the unaligned verse text, one line each, printed after
  // the tune. Whitespace is flattened for the same reason a `w:` syllable's is:
  // the field ends at the newline, so an embedded one would end the line and
  // drop the rest into the tune body.
  for (final line in score.metadata.words) {
    // A BLANK `W:` is kept: it separates stanzas, so dropping it silently
    // reflows a four-verse hymn into one block. Only the whitespace inside a
    // line is flattened, for the reason above.
    b.writeln('W:${_oneLine(line)}');
  }
}

/// Emits an overlay voice's notes/chords/rests (with durations, ties and
/// tuplets) into [body] — the part after an `&` in a bar. Slurs, lyrics and
/// chord symbols still ride voice 1, so this stays compact.
void _emitOverlayVoice(
  StringBuffer body,
  List<MusicElement> elements,
  Fraction unit,
  KeySignature key,
  List<TupletSpan> tuplets,
) {
  final acc = <String, int>{}; // fresh accidental state for this overlay voice
  for (var i = 0; i < elements.length; i++) {
    final element = elements[i];
    body.write(_tupletMarksAt(tuplets, i));
    final scale = _hiddenScale(tuplets, i);
    if (element is RestElement) {
      // `x` is ABC's invisible rest.
      body.write('${element.hidden ? 'x' : 'z'}'
          '${_lengthOf(element.duration, unit, scale)}');
    } else if (element is NoteElement) {
      final len = _lengthOf(element.duration, unit, scale);
      body.write(_pitchedToken(element, len, acc, key));
    }
    body.write(' ');
  }
}

String _pitchedToken(
    NoteElement note, String length, Map<String, int> acc, KeySignature key,
    {bool continues = false}) {
  final wholeTie = continues || note.tieToNext;
  if (note.pitches.length == 1) {
    final pitch = note.pitches.single;
    final tie = wholeTie || note.tiesPitchToNext(pitch) ? '-' : '';
    return '${_noteToken(pitch, acc, key)}$length$tie';
  }
  final inner = note.pitches.map((pitch) {
    final tie = !wholeTie && note.tiedPitches.contains(pitch) ? '-' : '';
    return '${_noteToken(pitch, acc, key)}$tie';
  }).join();
  return '[$inner]$length${wholeTie ? '-' : ''}';
}

/// The ABC token for [pitch] — octave letter with an explicit accidental only
/// when it differs from the running accidental ([acc], keyed per pitch+octave to
/// match the reader) or the [key].
String _noteToken(Pitch pitch, Map<String, int> acc, KeySignature key) {
  final letter = _letter(pitch.step);
  final keyAlter =
      key.alteredSteps.contains(pitch.step) ? (key.fifths >= 0 ? 1 : -1) : 0;
  // The running accidental carries only to the same pitch in the same octave
  // (ABC 2.1); the key signature still applies per letter. Both are kept in
  // cents from the natural note, so a quarter-tone carries like a sharp.
  final accKey = '$letter${pitch.octave}';
  final effective = acc[accKey] ?? keyAlter * 100;
  final cents = _accidentalCents(pitch);
  var prefix = '';
  if (cents != effective) {
    prefix = _accidentalPrefix(pitch);
    acc[accKey] = cents;
  }
  return '$prefix${_octaveLetter(pitch)}';
}

/// [pitch]'s alteration in cents from its natural note: a semitone sign is
/// 100, a quarter-tone 50 (the reader keeps the same running state).
int _accidentalCents(Pitch pitch) => pitch.alter * 100 + pitch.centsOffset;

/// The explicit ABC accidental for [pitch], including the ABC 2.1 microtone
/// forms `^/` `_/` (quarter-tone) and `^3/2` `_3/2` (three quarter-tones).
String _accidentalPrefix(Pitch pitch) => switch (pitch.microtone) {
      MicrotonalAccidental.halfSharp => '^/',
      MicrotonalAccidental.halfFlat => '_/',
      MicrotonalAccidental.sesquiSharp => '^3/2',
      MicrotonalAccidental.sesquiFlat => '_3/2',
      null => switch (pitch.alter) {
          2 => '^^',
          1 => '^',
          0 => '=',
          -1 => '_',
          _ => '__',
        },
    };

/// The pitch as a bare octave letter with an always-explicit accidental
/// (for grace notes).
///
/// Each grace carries an EXPLICIT accidental — including a natural (`=`) — so
/// it does not inherit a preceding one. It must also RECORD itself in [acc]:
/// ABC keeps an accidental in force for the rest of the measure and a grace
/// note is a note, so `{/^C}E … C` sounds the plain `C` as C sharp. Leaving
/// [acc] untouched meant the writer thought the C was still natural and emitted
/// no natural sign, so the pitch changed on read-back.
String _bareNote(Pitch pitch, Map<String, int> acc) {
  final prefix = _accidentalPrefix(pitch);
  acc['${_letter(pitch.step)}${pitch.octave}'] = _accidentalCents(pitch);
  return '$prefix${_octaveLetter(pitch)}';
}

String _octaveLetter(Pitch pitch) {
  final letter = _letter(pitch.step);
  if (pitch.octave >= 5) {
    return letter.toLowerCase() + "'" * (pitch.octave - 5);
  }
  return letter + ',' * (4 - pitch.octave);
}

String _letter(Step step) => switch (step) {
      Step.c => 'C',
      Step.d => 'D',
      Step.e => 'E',
      Step.f => 'F',
      Step.g => 'G',
      Step.a => 'A',
      Step.b => 'B',
    };

/// A quoted ABC string (chord symbol or annotation) with its content escaped.
///
/// The delimiter is `"`, so a text carrying one closes the string early and the
/// words after it land bare in the tune body, where every a-g letter reads as a
/// NOTE. A hymn whose lyric quotes speech gained six phantom notes that way.
/// A newline would end the tune line outright.
/// The INDEX of the annotation the reader derived from this score's `Q:`, if
/// any — the one the header now carries instead.
///
/// An index, not an element id: a note routinely carries the tempo mark AND a
/// real direction, and skipping by id would drop both.
///
/// Matched on the rendering rather than on position: the tempo annotation is
/// exactly `abcTempoDisplay` of the score's own tempo, optionally prefixed by a
/// text label the model cannot hold. Anything else that merely sits on the
/// first note is a real annotation and stays.
int? _tempoAnnotationIndex(Score score) {
  final tempo = score.tempo;
  if (tempo == null) return null;
  final bare = abcTempoDisplay(tempo);
  for (var i = 0; i < score.annotations.length; i++) {
    final t = score.annotations[i].text;
    if (t == bare || t.endsWith(' $bare')) return i;
  }
  return null;
}

/// The text label on that annotation, if it carried one ("Allegro ♩ = 120").
String? _tempoLabel(Score score, Tempo tempo) {
  final bare = abcTempoDisplay(tempo);
  for (final a in score.annotations) {
    if (a.text.endsWith(' $bare')) {
      return a.text.substring(0, a.text.length - bare.length - 1);
    }
  }
  return null;
}

/// Flattens a value onto ONE line, without touching its spacing.
///
/// ⚠️ Only what would BREAK the format: an ABC field ends at a newline. A run
/// of ordinary SPACES is content — hymn and psalm texts use them for alignment
/// — and collapsing it corrupted every such third-party title and lyric line.
String _oneLine(String value) =>
    value.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();

String _escapeQuotedText(String value) => _oneLine(value)
    .replaceAll(r'\', r'\\')
    .replaceAll('"', r'\"')
    // `%` starts a comment in ABC, and comment-stripping runs BEFORE the tune
    // body is parsed — so it must be escaped even inside a quoted string.
    .replaceAll('%', r'\%');

String _quoted(String text, {bool isChord = false}) {
  final escaped = _escapeQuotedText(text);
  // Two reasons a text needs an explicit `^` (above) in front of it, and both
  // are the same concern: making the reader route the string back into the
  // channel it came from.
  //
  //  - A leading `^ _ < > @` is ABC's POSITION marker, which the reader
  //    strips, so a text genuinely starting with one loses that character.
  //  - An UNPREFIXED string is a chord symbol by ABC's own rule, so an
  //    annotation whose text happens to read as a chord name ("Eb" as a
  //    rehearsal note) would come back as harmony.
  //
  // A real chord symbol never needs either: it BELONGS in the bare channel.
  // Only texts that need it are shielded, so every ordinary chord symbol —
  // and every annotation that reads as prose — is written exactly as before.
  final needsShield = !isChord &&
      escaped.isNotEmpty &&
      ('^_<>@'.contains(escaped[0]) || parseChordName(escaped) != null);
  return '"${needsShield ? '^' : ''}$escaped"';
}

/// The tuplet marks opening at element [index] of a voice with [tuplets],
/// outermost first: `(3:2:5d(3e/f/g/a` is a triplet of eighths whose middle
/// eighth is itself a triplet.
///
/// ⚠️ An outer mark's r counts every NOTE it covers, those of an inner tuplet
/// one by one — abcm2ps's reading (`set_tuplet` takes the inner tuplet's r off
/// the outer's count), so the count is the span's element count as for any
/// other mark. abcm2ps draws two levels at most; the reader takes any depth.
///
/// A hidden span writes no mark at all: see [_hiddenScale].
String _tupletMarksAt(List<TupletSpan> tuplets, int index,
        {Map<int, int> extraNotes = const {}}) =>
    [
      for (final t in TupletSpan.outermostFirst(tuplets))
        if (t.startIndex == index && !t.hidden)
          _tupletMark(
              t,
              extraNotes.entries
                  .where((entry) => t.contains(entry.key))
                  .fold(0, (total, entry) => total + entry.value)),
    ].join();

/// How much the HIDDEN spans covering element [index] scale it (1 when none).
///
/// ABC has no tuplet that draws nothing — `(p` always prints its number — so
/// a hidden span (LilyPond's `\scaleDurations`) is written into the note
/// LENGTHS instead: `\scaleDurations 2/3 { c4 d e }` is `c4/3 d4/3 e4/3`
/// under `L:1/8`. The time is exact; the notated value is not, and the reader
/// re-derives it (and the span) from a length no plain value states.
/// ⚠️ When the scaled length IS a plain value (a halving, or a 3:2 on a
/// dotted note), it reads back as that value and the span is gone, though
/// the music still sounds the same.
Fraction _hiddenScale(List<TupletSpan> tuplets, int index) {
  var scale = Fraction(1, 1);
  for (final t in tuplets) {
    if (t.hidden && t.contains(index)) {
      scale = scale * Fraction(t.normal, t.actual);
    }
  }
  return scale;
}

/// The ABC tuplet mark opening [t].
///
/// `(p` does NOT mean "p notes in the time of p−1". ABC gives each p a DEFAULT
/// q, and it is 2 for every p except 2, 4 and 8, which default to 3. Writing the
/// bare form for any other ratio silently re-times the group: a 5:4 quintuplet
/// read back under the default 5:2 sounds twice as fast, and every ratio in the
/// corpus except 3:2 and 6:4 was being written that way. The explicit `(p:q:r`
/// form is used whenever q is not p's default.
///
/// 5, 7 and 9 always take the explicit form even when q happens to match: the
/// standard makes their default depend on whether the METER is compound, so the
/// bare mark is not portable — a reader in 6/8 would give them q=3.
///
/// The bare form also implies r = p, i.e. that the group spans exactly p
/// written notes. It often does not: tie two members of a triplet together and
/// the span covers 2 elements while p stays 3. Left bare, the reader swallows
/// whatever follows to make up the count, which then loses the NEXT tuplet in
/// the bar — so r is stated whenever it differs from p.
String _tupletMark(TupletSpan t, int extraNotes) {
  final count = t.endIndex - t.startIndex + 1 + extraNotes;
  final defaultQ = switch (t.actual) {
    2 || 4 || 8 => 3,
    3 || 6 => 2,
    _ => null,
  };
  if (defaultQ != null && t.normal == defaultQ && count == t.actual) {
    return '(${t.actual}';
  }
  return '(${t.actual}:${t.normal}:$count';
}

/// The ABC length suffix for [duration] relative to the [unit] note length,
/// scaled by [scale] (see [_hiddenScale]).
String _lengthOf(NoteDuration duration, Fraction unit, [Fraction? scale]) {
  final whole = _wholeFraction(duration) * (scale ?? Fraction(1, 1));
  return _lengthToken(whole, unit);
}

String _lengthToken(Fraction whole, Fraction unit) {
  final mult = whole * Fraction(unit.denominator, unit.numerator);
  final n = mult.numerator, d = mult.denominator;
  if (n == 1 && d == 1) return '';
  if (d == 1) return '$n';
  if (n == 1) return '/$d';
  return '$n/$d';
}

Fraction _wholeFraction(NoteDuration duration) {
  final (bn, bd) = duration.base.wholeValue;
  final base = Fraction(bn, bd);
  // Dots: 1 → ×3/2, 2 → ×7/4.
  final dotMul = switch (duration.dots) {
    1 => Fraction(3, 2),
    2 => Fraction(7, 4),
    _ => Fraction(1, 1),
  };
  return base * dotMul;
}

const _fifthsToKey = {
  0: 'C', 1: 'G', 2: 'D', 3: 'A', 4: 'E', 5: 'B', 6: 'F#', 7: 'C#', //
  -1: 'F', -2: 'Bb', -3: 'Eb', -4: 'Ab', -5: 'Db', -6: 'Gb', -7: 'Cb',
};

String _keyName(KeySignature key) => _fifthsToKey[key.fifths] ?? 'C';

/// The ABC `clef=` token for [clef]. ABC — as this library's reader parses it —
/// represents the five common clefs (treble/bass/alto/tenor/perc); the
/// octave-displaced and rarer C/F clefs collapse to their nearest base clef on
/// round-trip.
String _clefName(Clef clef) => switch (clef) {
      Clef.treble ||
      Clef.treble8va ||
      Clef.treble8vb ||
      Clef.frenchViolin =>
        'treble',
      Clef.bass || Clef.bass8vb || Clef.subbass || Clef.baritone => 'bass',
      Clef.alto || Clef.soprano || Clef.mezzoSoprano => 'alto',
      Clef.tenor => 'tenor',
      Clef.percussion => 'perc',
    };
