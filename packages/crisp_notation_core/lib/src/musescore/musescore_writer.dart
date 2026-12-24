/// MuseScore export: [Score] → a `.mscx` (MuseScore XML) document, a
/// **subset** codec that round-trips through `scoreFromMscx`.
///
/// Writes notation, tempo events, and common spanners in Dart. The
/// `.mscz` ZIP container is handled in `crisp_notation_cli`.
library;

import '../internal/staff_tempos.dart';
import '../layout/grand_staff.dart' show CrossStaffChord;
import '../layout/multi_part.dart';
import '../layout/staff_system.dart' show StaffBracketKind;
import '../layout/title_block.dart';
import '../model/element.dart';
import '../model/measure.dart';
import '../model/score.dart';
import '../smufl/glyph_names.dart';
import '../theory/clef.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';
import '../theory/pitch.dart';
import '../theory/tempo.dart';
import '../theory/time_signature.dart';

/// The MuseScore file-format version this writer targets.
const _mscVersion = '4.20';

/// MuseScore `<durationType>` names, keyed by [DurationBase].
const _durationNames = {
  // MuseScore has no maxima (its duration types stop at the longa): written
  // as a longa it reads half as long, which beats the `quarter` fallback.
  DurationBase.maxima: 'long',
  DurationBase.long: 'long',
  DurationBase.breve: 'breve',
  DurationBase.whole: 'whole',
  DurationBase.half: 'half',
  DurationBase.quarter: 'quarter',
  DurationBase.eighth: 'eighth',
  DurationBase.sixteenth: '16th',
  DurationBase.thirtySecond: '32nd',
  DurationBase.sixtyFourth: '64th',
  // Absent, these hit the `!` in `_durationXml` and CRASHED the writer outright
  // — the same gap that made MEI emit no @dur and kern the literal text "null",
  // but louder. A real PDMX file reaches it.
  DurationBase.oneHundredTwentyEighth: '128th',
  DurationBase.twoHundredFiftySixth: '256th',
  DurationBase.fiveHundredTwelfth: '512th',
  DurationBase.oneThousandTwentyFourth: '1024th',
};

/// The MuseScore concert clef-type code for each crisp_notation [Clef].
const _clefCodes = {
  Clef.treble: 'G',
  Clef.bass: 'F',
  Clef.alto: 'C3',
  Clef.tenor: 'C4',
  Clef.treble8va: 'G8va',
  Clef.treble8vb: 'G8vb',
  Clef.bass8vb: 'F8vb',
  Clef.frenchViolin: 'G1',
  Clef.soprano: 'C1',
  Clef.mezzoSoprano: 'C2',
  Clef.baritone: 'F_B',
  Clef.subbass: 'F_C',
  Clef.percussion: 'PERC',
};

/// MuseScore `<Articulation>` subtype (SMuFL glyph name) per articulation.
const museScoreArtic = {
  Articulation.staccato: 'articStaccatoAbove',
  Articulation.tenuto: 'articTenutoAbove',
  Articulation.accent: 'articAccentAbove',
  Articulation.marcato: 'articMarcatoAbove',
  Articulation.fermata: 'fermataAbove',
  Articulation.upBow: 'stringsUpBow',
  Articulation.downBow: 'stringsDownBow',
  Articulation.staccatissimo: 'articStaccatissimoAbove',
  Articulation.spiccato: 'articStaccatissimoStrokeAbove',
  Articulation.stress: 'articStressAbove',
  Articulation.unstress: 'articUnstressAbove',
  Articulation.softAccent: 'articSoftAccentAbove',
  Articulation.snapPizzicato: 'pluckedSnapPizzicatoAbove',
  Articulation.stopped: 'brassMuteClosed',
  Articulation.open: 'brassMuteOpen',
  Articulation.harmonic: 'stringsHarmonic',
  Articulation.doubleTongue: 'doubleTongueAbove',
  Articulation.tripleTongue: 'tripleTongueAbove',
  // MuseScore models a breath as its own `<Breath>` element, not an
  // articulation subtype, so it is written separately.
};

/// MuseScore stores ornaments as `<Articulation>` subtypes too (SMuFL names).
const museScoreOrnament = {
  Ornament.trill: 'ornamentTrill',
  Ornament.shortTrill: 'ornamentShortTrill',
  Ornament.mordent: 'ornamentMordent',
  Ornament.turn: 'ornamentTurn',
  Ornament.invertedTurn: 'ornamentTurnInverted',
  Ornament.schleifer: 'ornamentPrecompSlide',
  Ornament.haydn: 'ornamentHaydn',
  Ornament.verticalTurn: 'ornamentTurnUp',
  // MuseScore renders an accidental trill as a trill plus a separate accidental
  // symbol, not a single ornament, so the accidental degrades to a plain trill
  // (as it does in the MEI/kern/ABC codecs) rather than dropping the ornament.
  Ornament.trillSharp: 'ornamentTrill',
  Ornament.trillFlat: 'ornamentTrill',
  Ornament.trillNatural: 'ornamentTrill',
};

// A native export needs a playback channel even for the default instrument.
const _pianoPlayback = '<instrumentId>keyboard.piano</instrumentId><Channel/>';

/// Serializes [score] as a single-part, single-staff MuseScore `.mscx`
/// document. [partName] labels the instrument track. Round-trips through
/// `scoreFromMscx` for the data the subset shares.
String scoreToMscx(Score score, {String partName = 'Music'}) {
  final meta = score.metadata;
  final track = meta.instrument ?? partName;
  final out = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<museScore version="$_mscVersion">')
    ..writeln('  <Score>');
  for (final (name, value) in [
    ('workTitle', meta.title),
    ('composer', meta.composer),
    ('lyricist', meta.lyricist),
    ('copyright', meta.copyright),
  ]) {
    if (value != null) {
      out.writeln('    <metaTag name="$name">${_escape(value)}</metaTag>');
    }
  }
  out
    ..writeln('    <Division>480</Division>')
    ..writeln('    <Part id="1">')
    ..writeln('      <Staff id="1"><StaffType group="pitched">'
        '<name>stdNormal</name></StaffType></Staff>')
    ..writeln('      <trackName>${_escape(track)}</trackName>')
    ..writeln('      <Instrument id="">'
        '<longName>${_escape(track)}</longName>'
        '$_pianoPlayback</Instrument>')
    ..writeln('    </Part>')
    ..writeln('    <Staff id="1">');
  _MscxWriter(score, out).write();
  out
    ..writeln('    </Staff>')
    ..writeln('  </Score>')
    ..writeln('</museScore>');
  return out.toString();
}

/// A [multiPart] score → a multi-staff `.mscx`: one `<Part>` and one `<Staff>`
/// music block per part, so an orchestral score keeps EVERY part (unlike
/// [scoreToMscx], which writes one staff). Each staff reads back with
/// `scoreFromMscx(mscx, staffIndex: i)`. mscx staves are independent measure
/// lists (no cross-staff time-alignment) and this codec's slur/dynamic/lyric
/// markup is per-`_MscxWriter` (positional/inline, not id-referenced), so no
/// cross-part id handling is needed — each part is written self-contained.
///
/// A braced pair of staves of ONE instrument (a piano, an organ manual) — or
/// a pair joined only by a [MultiPartScore.crossStaffChords] link — is one
/// `<Part>` with TWO `<Staff>` declarations (real MuseScore's own shape for a
/// multi-staff instrument), mirroring the MusicXML writer's `_staffRun` rule;
/// every other part keeps its own `<Part>`. A piano chord across two staves on
/// one stem ([CrossStaffChord]) is written as MuseScore's own idiom: the
/// LOWER half becomes its own `<Chord>` in an extra `<voice>` on the UPPER
/// half's staff, carrying `<staffMove>` — co-located at the same onset with
/// the upper half, which is how [staffSystemFromMscx] pairs them back into one
/// link on read. The lower half's own native spot becomes a plain `<Rest>`.
String multiPartToMscx(MultiPartScore multiPart, {List<String>? partNames}) {
  final parts = multiPart.parts;
  if (parts.isEmpty) {
    return scoreToMscx(Score(clef: Clef.treble, measures: const []));
  }
  if (parts.length == 1) {
    return _withFrames(scoreToMscx(parts.first), multiPart.textFrames);
  }

  // Index every element by id once, so a `CrossStaffChord` link (named by
  // element id) resolves to its NoteElement and the 0-based part index that
  // owns it.
  final elementIndex = <String, (NoteElement, int)>{};
  for (var p = 0; p < parts.length; p++) {
    for (final m in parts[p].measures) {
      for (final e in m.voices.expand((v) => v)) {
        if (e is NoteElement && e.id != null) elementIndex[e.id!] = (e, p);
      }
    }
  }
  final crossMoves = <String, (NoteElement, int, bool)>{};
  final crossSuppress = <String>{};
  for (final c in multiPart.crossStaffChords) {
    final upper = elementIndex[c.upperId];
    final lower = elementIndex[c.lowerId];
    if (upper == null || lower == null) continue;
    crossMoves[c.upperId] = (lower.$1, lower.$2, c.stemsDown);
    crossSuppress.add(c.lowerId);
  }

  final meta = parts.first.metadata;
  final out = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<museScore version="$_mscVersion">')
    ..writeln('  <Score>');
  for (final (name, value) in [
    ('workTitle', meta.title),
    ('composer', meta.composer),
    ('lyricist', meta.lyricist),
    ('copyright', meta.copyright),
  ]) {
    if (value != null) {
      out.writeln('    <metaTag name="$name">${_escape(value)}</metaTag>');
    }
  }
  out.writeln('    <Division>480</Division>');

  String trackOf(int p) =>
      (partNames != null && p < partNames.length ? partNames[p] : null) ??
      parts[p].metadata.instrument ??
      'Part ${p + 1}';

  // Group consecutive staves into <Part> units — a braced run of one
  // instrument, or (for exactly two) a pair joined by a cross-staff chord.
  final units = <List<int>>[];
  for (var i = 0; i < parts.length; i++) {
    final run = _mscxStaffRun(multiPart, i);
    units.add([for (var k = 0; k < run; k++) i + k]);
    i += run - 1;
  }

  // One <Part> declaration per unit …
  for (final unit in units) {
    final track = trackOf(unit.first);
    out.writeln('    <Part>');
    for (var k = 0; k < unit.length; k++) {
      final extra = k == 0 && unit.length > 1
          ? '<bracket type="1" span="${unit.length}" col="0"/>'
              '<barLineSpan>1</barLineSpan>'
          : '';
      out.writeln('      <Staff id="${unit[k] + 1}"><StaffType '
          'group="pitched"><name>stdNormal</name></StaffType>$extra</Staff>');
    }
    out
      ..writeln('      <trackName>${_escape(track)}</trackName>')
      ..writeln('      <Instrument id=""><longName>${_escape(track)}</longName>'
          '$_pianoPlayback</Instrument>')
      ..writeln('    </Part>');
  }
  // … then one <Staff> music block per part.
  for (var p = 0; p < parts.length; p++) {
    out.writeln('    <Staff id="${p + 1}">');
    final staff = StringBuffer();
    _MscxWriter(parts[p], staff,
            ownStaffIndex: p,
            crossMoves: crossMoves,
            crossSuppress: crossSuppress,
            tempoStaves: p == 0 ? parts : const [])
        .write();
    out.write(p == 0 ? _withFrames('$staff', multiPart.textFrames) : staff);
    out.writeln('    </Staff>');
  }
  out
    ..writeln('  </Score>')
    ..writeln('</museScore>');
  return out.toString();
}

/// [staff] (the first staff's measures) with a vertical frame (`<VBox>`)
/// before each bar that has a text frame: one `<Text>` per line, the
/// frame's height in spaces.
String _withFrames(String staff, Map<int, TextFrame> frames) {
  if (frames.isEmpty) return staff;
  var bar = -1;
  return staff.replaceAllMapped(RegExp(r'^(\s*)<Measure\b', multiLine: true),
      (m) {
    final frame = frames[++bar];
    if (frame == null || bar == 0) return m[0]!;
    final style = frame.size >= 1.4 ? 'Title' : 'Frame';
    final texts = [
      for (final line in frame.text.split('\n'))
        if (line.trim().isNotEmpty)
          '${m[1]}  <Text><style>$style</style>'
              '<text>${_escape(line.trim())}</text></Text>\n',
    ].join();
    return '${m[1]}<VBox>\n'
        '${m[1]}  <height>${frame.height.toStringAsFixed(1)}</height>\n'
        '$texts${m[1]}</VBox>\n${m[0]}';
  });
}

/// How many staves starting at part [i] of [score] belong in ONE `<Part>` —
/// a brace over exactly that run of staves, all naming the same instrument,
/// or (for a pair) crossed by a chord — mirroring the MusicXML writer's own
/// `_staffRun`. Returns 1 for a part of its own.
int _mscxStaffRun(MultiPartScore score, int i) {
  for (final b in score.brackets) {
    if (b.kind != StaffBracketKind.brace || b.first != i || b.last <= i) {
      continue;
    }
    if (b.last >= score.parts.length) continue;
    final run = [for (var k = i; k <= b.last; k++) k];
    if (run.any(score.partialParts.contains)) continue;
    final name = score.parts[i].metadata.instrument;
    if (name != null &&
        run.every((k) => score.parts[k].metadata.instrument == name)) {
      return run.length;
    }
    if (run.length == 2 && score.crossStaffChords.isNotEmpty) {
      Set<String> idsOf(Score s) => {
            for (final m in s.measures)
              for (final e in m.voices.expand((v) => v))
                if (e.id != null) e.id!,
          };
      final upper = idsOf(score.parts[i]), lower = idsOf(score.parts[i + 1]);
      if (score.crossStaffChords
          .any((c) => upper.contains(c.upperId) && lower.contains(c.lowerId))) {
        return 2;
      }
    }
  }
  return 1;
}

/// Undotted durations in descending length, for padding the cross-staff
/// voice [_MscxWriter._writeCrossStaffVoice] opens up to its first onset.
const _spaceBases = [
  DurationBase.long,
  DurationBase.breve,
  DurationBase.whole,
  DurationBase.half,
  DurationBase.quarter,
  DurationBase.eighth,
  DurationBase.sixteenth,
  DurationBase.thirtySecond,
  DurationBase.sixtyFourth,
];

/// [gap] as a greedy largest-duration-first run of [NoteDuration]s.
List<NoteDuration> _spaceDurations(Fraction gap) {
  var left = gap;
  final out = <NoteDuration>[];
  final floor = Fraction(1, 128);
  while (left >= floor) {
    NoteDuration? pick;
    for (final base in _spaceBases) {
      for (final dots in const [1, 0]) {
        final d = NoteDuration(base, dots: dots);
        if (d.toFraction() <= left) {
          pick = d;
          break;
        }
      }
      if (pick != null) break;
    }
    if (pick == null) break;
    out.add(pick);
    left -= pick.toFraction();
  }
  return out;
}

/// [mark] as a `<Dynamic>`: its level as the subtype, or — for worded
/// dynamics ("poco f") — `other-dynamics` with the words as `<text>`, each
/// word of dynamic letters in `<sym>` glyphs as MuseScore sets them.
String _dynamicElement(DynamicMarking mark) {
  final text = mark.text;
  // Over the staff, as a vocal line's dynamics stand.
  final placement = mark.above ? '<placement>above</placement>' : '';
  if (text == null) {
    return '<Dynamic><subtype>${mark.level.name}</subtype>$placement</Dynamic>';
  }
  const letters = {
    'p': 'dynamicPiano',
    'm': 'dynamicMezzo',
    'f': 'dynamicForte',
    'r': 'dynamicRinforzando',
    's': 'dynamicSforzando',
    'z': 'dynamicZ',
    'n': 'dynamicNiente',
  };
  final words = [
    for (final word in text.split(' '))
      if (word.isNotEmpty && word.split('').every(letters.containsKey))
        [for (final c in word.split('')) '<sym>${letters[c]}</sym>'].join()
      else
        _escape(word),
  ];
  return '<Dynamic><subtype>other-dynamics</subtype>'
      '<text>${words.join(' ')}</text>$placement</Dynamic>';
}

String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// The MuseScore tonal-pitch-class (line-of-fifths) code for [pitch]: C = 14,
/// G = 15, F = 13, C♯ = 21, B♭ = 12, … (each fifth up/down is ±1).
int tpcOf(Pitch pitch) {
  const stepFifths = {
    Step.f: -1,
    Step.c: 0,
    Step.g: 1,
    Step.d: 2,
    Step.a: 3,
    Step.e: 4,
    Step.b: 5,
  };
  return stepFifths[pitch.step]! + 7 * pitch.alter + 14;
}

class _MscxWriter {
  final Score score;
  final StringBuffer out;

  /// This writer's own 0-based part/staff index — needed to compute
  /// `<staffMove>` for a cross-staff chord's lower half (see [crossMoves]).
  final int ownStaffIndex;

  /// Upper-half element id → (the lower half's own [NoteElement], its
  /// 0-based staff index, the link's shared stem direction) — every
  /// `CrossStaffChord` whose UPPER half lives in this score. The lower half
  /// is written here too, in an extra `<voice>` at the upper half's onset,
  /// carrying `<staffMove>`; see `multiPartToMscx`.
  final Map<String, (NoteElement, int, bool)> crossMoves;

  /// Element ids this score keeps SILENT (written as a plain `<Rest>`)
  /// because they are a cross-staff chord's LOWER half, written instead on
  /// the upper half's staff (see [crossMoves] there).
  final Set<String> crossSuppress;
  final Map<int, Map<Fraction, Tempo>> tempoBars;
  final Tempo? openingTempo;
  // Slur spanner offsets by note id: the start note carries a `<next>` to the
  // end, the end note a `<prev>` back. The offset is the whole-note distance
  // between their onsets.
  // ⚠️ LISTS, not one slot each: a note may open two slurs, or close one and
  // open the next. A map keyed by note id silently kept only the last.
  final Map<String, List<String>> _slurNext = {};
  final Map<String, List<String>> _slurPrev = {};
  // Hairpins ride the SAME `<Spanner>` mechanism as slurs — a `<next>` on the
  // start note and a `<prev>` on the end — plus a `<subtype>` for the
  // direction. 6,807 of the 8,445 corpus `.mscx` files (81%) carry one and we
  // wrote none of them.
  // ⚠️ LISTS, like the slur maps: a note may open a degenerate hairpin AND a
  // real one — the corpus has `292-292:crescendo` on the same note as
  // `292-293:diminuendo`. One slot per id kept only the last, and the survivor
  // took the other's direction.
  final Map<String, List<(String, HairpinType)>> _hairpinNext = {};
  final Map<String, List<String>> _hairpinPrev = {};
  final Map<String, String> _pedalNext = {};
  final Map<String, String> _pedalPrev = {};
  final Map<String, String> _ottavaNext = {};
  final Map<String, String> _ottavaPrev = {};
  final Map<String, bool> _ottavaDown = {};
  final Map<String, String> _glissNext = {};
  final Map<String, String> _glissPrev = {};
  final Map<String, bool> _glissIsPort = {};

  /// Cue notes are `<small>` on the chord — 3,060 of them in the corpus.
  late final Set<String> _cueIds = score.cueNoteIds.toSet();

  /// Figured bass by note id. A `<FiguredBass>` is a voice-level SIBLING
  /// preceding its chord, the same shape as `<Harmony>` and `<StaffText>`.
  ///
  /// ⚠️ The whole figure goes in `<digit>`. Real MuseScore splits a leading
  /// accidental into `<prefix>` with its own numeric code; keeping the text
  /// whole is lossless for us and renders a plain numeric figure identically,
  /// which is what continuo mostly is.
  late final Map<String, List<String>> _figuredBassById = {
    for (final f in score.figuredBass) f.noteId: f.figures,
  };
  final Map<String, String> _trillNext = {};
  final Map<String, String> _trillPrev = {};
  // A note's dynamic by note id.
  late final Map<String, DynamicMarking> _dynamicsById = {
    for (final d in score.dynamics) d.elementId: d
  };

  /// Melisma length in MuseScore ticks, by "noteId#verse".
  ///
  /// `Lyric.extender` records only the FACT of a melisma — as MusicXML's
  /// `<extend/>` and LilyPond's `__` do — but MuseScore wants the DURATION it
  /// spans. It is derivable: a melisma runs from its own note until the next
  /// note carrying a syllable in the SAME verse, or to the end of the score.
  late final Map<String, int> _melismaTicks = () {
    // Notes in play order, with the onset each one starts at.
    final order = <(String, Fraction)>[];
    var at = Fraction.zero;
    for (final m in score.measures) {
      for (final e in m.elements) {
        if (e.id != null) order.add((e.id!, at));
        at = at + e.duration.toFraction();
      }
    }
    final byId = {for (final (id, on) in order) id: on};
    final end = at;
    final out = <String, int>{};
    for (final l in score.lyrics) {
      if (!l.extender) continue;
      final start = byId[l.elementId];
      if (start == null) continue;
      // The next note in the same verse that carries a syllable ends it.
      var stop = end;
      for (final other in score.lyrics) {
        if (other.verse != l.verse) continue;
        final o = byId[other.elementId];
        if (o == null || o.compareTo(start) <= 0) continue;
        if (o.compareTo(stop) < 0) stop = o;
      }
      final span = stop - start;
      // MuseScore ticks are 480 per QUARTER, so a whole note is 4 x 480.
      final ticks = span.numerator * 4 * 480 ~/ span.denominator;
      if (ticks > 0) out['${l.elementId}#${l.verse}'] = ticks;
    }
    return out;
  }();

  /// Text marks by note id. MuseScore writes them as `<StaffText>`, a
  /// voice-level SIBLING that precedes its chord — the same shape as the
  /// spanners and `<Dynamic>`.
  late final Map<String, List<Annotation>> _annotationsById = () {
    final byId = <String, List<Annotation>>{};
    for (final a in score.annotations) {
      (byId[a.elementId] ??= []).add(a);
    }
    return byId;
  }();

  /// Chord symbols by note id, as `<Harmony>` — another voice-level SIBLING
  /// preceding its chord, exactly like `<StaffText>` and the spanners.
  ///
  /// Root and bass go out as MuseScore's tonal pitch class, the inverse of the
  /// reader's `_pitchFromTpc`: TPC walks the line of fifths from F, so
  /// 13 = F, 14 = C, 20 = F#, 6 = Fb. Writing a MIDI number here would look
  /// right and read back a semitone-spelled-wrong root.
  late final Map<String, List<ChordSymbol>> _chordsById = () {
    final map = <String, List<ChordSymbol>>{};
    for (final c in score.chordSymbols) {
      (map[c.elementId] ??= []).add(c);
    }
    return map;
  }();

  static int _tpcOf(Pitch p) {
    const order = [Step.f, Step.c, Step.g, Step.d, Step.a, Step.e, Step.b];
    return order.indexOf(p.step) - 1 + (p.alter + 2) * 7;
  }

  static String _harmonyXml(ChordSymbol c) {
    final b = StringBuffer('<Harmony><root>${_tpcOf(c.root)}</root>');
    // The reader takes `<name>` over the 1.x integer `<extension>`, and the
    // model's own suffix — degrees and all, `7(b9)` — is what its chord-name
    // parser reads back.
    final name = c.suffixText;
    if (name.isNotEmpty) b.write('<name>${_escape(name)}</name>');
    if (c.bass != null) b.write('<base>${_tpcOf(c.bass!)}</base>');
    return (b..write('</Harmony>')).toString();
  }

  // A note's lyric syllables (verse-sorted) by note id.
  late final Map<String, List<Lyric>> _lyricsById = () {
    final map = <String, List<Lyric>>{};
    for (final l in score.lyrics) {
      (map[l.elementId] ??= []).add(l);
    }
    for (final list in map.values) {
      list.sort((a, b) => a.verse.compareTo(b.verse));
    }
    return map;
  }();

  _MscxWriter(this.score, this.out,
      {this.ownStaffIndex = 0,
      this.crossMoves = const {},
      this.crossSuppress = const {},
      List<Score>? tempoStaves})
      : tempoBars = mergeStaffTempoChanges(tempoStaves ?? [score]),
        openingTempo = (tempoStaves ?? [score])
            .map((staff) => staff.tempo)
            .nonNulls
            .firstOrNull {
    // ⚠️ NO early-out on "which spanner lists are empty". There used to be one
    // naming slurs/hairpins/pedals/ottavas, so adding glissandi built no onset
    // map at all for a score that carried only those — every span silently
    // dropped, with the emitting code present and correct. A guard that has to
    // be extended for each new spanner type will eventually not be, and the
    // map is one pass over elements the writer walks several times anyway.
    final onset = <String, Fraction>{};
    var measureStart = Fraction.zero;
    for (final m in score.measures) {
      // Voice 1 defines the measure's length; every voice restarts at the
      // measure's start onset, so a slur within voice 2/3/4 measures its own
      // span rather than being dropped for want of an onset.
      var acc = measureStart;
      for (final e in m.elements) {
        if (e.id != null) onset[e.id!] = acc;
        acc = acc + e.duration.toFraction();
      }
      final measureEnd = acc;
      for (final voice in [m.voice2, m.voice3, m.voice4]) {
        var vacc = measureStart;
        for (final e in voice) {
          if (e.id != null) onset[e.id!] = vacc;
          vacc = vacc + e.duration.toFraction();
        }
      }
      measureStart = measureEnd;
    }
    for (final s in score.slurs) {
      final a = onset[s.startId];
      final b = onset[s.endId];
      if (a == null || b == null) continue;
      final delta = _fraction(b - a);
      (_slurNext[s.startId] ??= []).add(delta);
      (_slurPrev[s.endId] ??= []).add('-$delta');
    }
    for (final h in score.hairpins) {
      final a = onset[h.startId];
      final b = onset[h.endId];
      if (a == null || b == null) continue;
      final delta = _fraction(b - a);
      (_hairpinNext[h.startId] ??= []).add((delta, h.type));
      (_hairpinPrev[h.endId] ??= []).add('-$delta');
    }
    for (final g in score.glissandos) {
      final a = onset[g.startId];
      final b = onset[g.endId];
      if (a == null || b == null) continue;
      final delta = _fraction(b - a);
      _glissNext[g.startId] = delta;
      _glissPrev[g.endId] = '-$delta';
    }
    for (final t in score.trillExtensions) {
      final a = onset[t.startId];
      final b = onset[t.endId];
      if (a == null || b == null) continue;
      final delta = _fraction(b - a);
      _trillNext[t.startId] = delta;
      _trillPrev[t.endId] = '-$delta';
    }
    for (final p in score.portamentos) {
      final a = onset[p.startId];
      final b = onset[p.endId];
      if (a == null || b == null) continue;
      final delta = _fraction(b - a);
      _glissNext[p.startId] = delta;
      _glissPrev[p.endId] = '-$delta';
      _glissIsPort[p.startId] = true;
    }
    for (final ped in score.pedals) {
      final a = onset[ped.startId];
      final b = onset[ped.endId];
      if (a == null || b == null) continue;
      final delta = _fraction(b - a);
      _pedalNext[ped.startId] = delta;
      _pedalPrev[ped.endId] = '-$delta';
    }
    for (final o in score.ottavas) {
      final a = onset[o.startId];
      final b = onset[o.endId];
      if (a == null || b == null) continue;
      final delta = _fraction(b - a);
      _ottavaNext[o.startId] = delta;
      _ottavaPrev[o.endId] = '-$delta';
      _ottavaDown[o.startId] = o.down;
    }
  }

  /// The `<Spanner>` markup a note or rest opens/closes, for the spanner types
  /// that sit at VOICE level rather than inside the chord.
  ///
  /// ⚠️ Emitted for rests too — a pedal is held through rests by definition and
  /// the corpus file that surfaced this opens its pedal on one.
  String _voiceSpanners(String? id) {
    if (id == null) return '';
    final buf = StringBuffer();
    for (final (delta, type) in _hairpinNext[id] ?? const []) {
      final sub = type == HairpinType.diminuendo ? 1 : 0;
      buf.write('<Spanner type="HairPin"><HairPin><subtype>$sub</subtype>'
          '</HairPin><next><location>'
          '<fractions>$delta</fractions></location></next>'
          '</Spanner>');
    }
    for (final delta in _hairpinPrev[id] ?? const []) {
      buf.write('<Spanner type="HairPin"><prev><location>'
          '<fractions>$delta</fractions></location></prev>'
          '</Spanner>');
    }
    if (_pedalNext.containsKey(id)) {
      buf.write('<Spanner type="Pedal"><Pedal/><next><location>'
          '<fractions>${_pedalNext[id]}</fractions></location></next>'
          '</Spanner>');
    }
    if (_pedalPrev.containsKey(id)) {
      buf.write('<Spanner type="Pedal"><prev><location>'
          '<fractions>${_pedalPrev[id]}</fractions></location></prev>'
          '</Spanner>');
    }
    if (_ottavaNext.containsKey(id)) {
      // `down` in the model means the notes are written LOWER (an 8va bracket
      // above), which MuseScore spells `8va`; the other way is `8vb`.
      final sub = (_ottavaDown[id] ?? false) ? '8va' : '8vb';
      buf.write('<Spanner type="Ottava"><Ottava><subtype>$sub</subtype>'
          '</Ottava><next><location>'
          '<fractions>${_ottavaNext[id]}</fractions></location></next>'
          '</Spanner>');
    }
    if (_glissNext.containsKey(id)) {
      // MuseScore spells both with one spanner: subtype 1 is the WAVY line (a
      // glissando), 0 the straight one (a portamento).
      buf.write('<Spanner type="Glissando"><Glissando><subtype>'
          '${_glissIsPort[id] == true ? 0 : 1}</subtype></Glissando>'
          '<next><location>'
          '<fractions>${_glissNext[id]}</fractions></location></next>'
          '</Spanner>');
    }
    if (_glissPrev.containsKey(id)) {
      buf.write('<Spanner type="Glissando"><prev><location>'
          '<fractions>${_glissPrev[id]}</fractions></location></prev>'
          '</Spanner>');
    }
    if (_trillNext.containsKey(id)) {
      buf.write('<Spanner type="Trill"><Trill><subtype>trill</subtype>'
          '</Trill><next><location>'
          '<fractions>${_trillNext[id]}</fractions></location></next>'
          '</Spanner>');
    }
    if (_trillPrev.containsKey(id)) {
      buf.write('<Spanner type="Trill"><prev><location>'
          '<fractions>${_trillPrev[id]}</fractions></location></prev>'
          '</Spanner>');
    }
    if (_ottavaPrev.containsKey(id)) {
      buf.write('<Spanner type="Ottava"><prev><location>'
          '<fractions>${_ottavaPrev[id]}</fractions></location></prev>'
          '</Spanner>');
    }
    return buf.toString();
  }

  /// The number MuseScore shows on the last counted bar written.
  var _shownNumber = 0;

  void write() {
    for (var m = 0; m < score.measures.length; m++) {
      _writeMeasure(m);
    }
  }

  void _writeMeasure(int index) {
    final measure = score.measures[index];
    // A pickup / irregular measure declares its actual length.
    final len =
        measure.pickup ? ' len="${_fraction(measure.totalDuration)}"' : '';
    out.writeln('      <Measure$len>');
    if (measure.pickup) {
      out.writeln('        <irregular>1</irregular>');
    } else if (score.barNumberAt(index) case final number?) {
      // MuseScore counts one per bar; a number that jumps says by how much.
      final offset = number - (_shownNumber + 1);
      if (offset != 0) out.writeln('        <noOffset>$offset</noOffset>');
      _shownNumber = number;
    }
    // Repeats are Measure-level flags in mscx.
    if (measure.startRepeat) out.writeln('        <startRepeat/>');
    if (measure.endRepeat) {
      out.writeln('        <endRepeat>${measure.repeatTimes ?? 2}</endRepeat>');
    }
    // Navigation rides a Measure-level <Marker>; @subtype carries the model's
    // own name so every variant (incl. the compound al-fine/al-coda forms)
    // round-trips (the simple segno/coda/fine subtypes match mscx's own).
    if (measure.navigation != null) {
      out.writeln('        <Marker><subtype>${measure.navigation!.name}'
          '</subtype></Marker>');
    }
    // A volta (real mscx uses a multi-measure <Spanner type="Volta">; the per-
    // measure model rides a simpler Measure-level <Volta><endings>).
    // It lists every pass, carries its own label, and states an open end.
    if (measure.volta != null) {
      final text = measure.voltaText;
      out.writeln('        <Volta>'
          '<endings>${measure.voltaPasses.join(', ')}</endings>'
          '${text == null ? '' : '<text>${_escape(text)}</text>'}'
          '${measure.voltaOpenEnd ? '<endHookType>0</endHookType>' : ''}'
          '</Volta>');
    }
    out.writeln('        <voice>');

    // Leading signatures (measure 0) and any mid-score changes open the voice.
    final clef = index == 0 ? score.clef : measure.clefChange;
    if (clef != null) {
      final code = _clefCodes[clef] ?? 'G';
      out.writeln('          <Clef><concertClefType>$code</concertClefType>'
          '<transposingClefType>$code</transposingClefType></Clef>');
    }
    final key = index == 0 ? score.keySignature : measure.keyChange;
    if (key != null) {
      out.writeln('          <KeySig><concertKey>${key.fifths}</concertKey>'
          '</KeySig>');
    }
    // A first bar's own meter is the opening one.
    final time = index == 0
        ? measure.timeChange ?? score.timeSignature
        : measure.timeChange;
    if (time != null) {
      // MuseScore's TimeSigType: 1 = common (C), 2 = alla breve (¢), absent
      // = plain numerals. Measured in the corpus — 644 `4/4 subtype=1` and
      // 39 `2/2 subtype=2` — rather than guessed, because inventing an
      // encoding would round-trip with ourselves and mislead.
      final sub = switch (time.symbol) {
        TimeSymbol.common => '<subtype>1</subtype>',
        TimeSymbol.cut => '<subtype>2</subtype>',
        TimeSymbol.numeric => '',
      };
      out.writeln('          <TimeSig>$sub<sigN>${time.beats}</sigN>'
          '<sigD>${time.beatUnit}</sigD></TimeSig>');
    }
    // Each voice gets ONLY its own spans. A TupletSpan addresses one voice by
    // index, so the whole list stamps an inner voice's triplet onto voice 1's
    // notes; and inner voices used to get no spans at all, which silently
    // un-tripleted every tuplet they had.
    _writeElements(_withCrossSuppressed(measure.elements), index, 0,
        tuplets: measure.tupletsForVoice(0),
        inlineClefs: measure.inlineClefs,
        tempos: {
          if (index == 0 && openingTempo != null) Fraction.zero: openingTempo!,
          ...?tempoBars[index],
        });
    out.writeln('        </voice>');

    // A MuseScore `<voice>` carries no number, so POSITION is its identity: an
    // empty one that is simply skipped moves every later voice up a slot, and a
    // staff whose voice 3 is empty gets its voice 4 read back as voice 3. Write
    // the gap out as an empty voice, but only up to the last one that has
    // content — trailing empties would add voices the score does not have.
    final inner = [measure.voice2, measure.voice3, measure.voice4];
    var last = -1;
    for (var v = 0; v < inner.length; v++) {
      if (inner[v].isNotEmpty) last = v;
    }
    for (var v = 0; v <= last; v++) {
      out.writeln('        <voice>');
      _writeElements(_withCrossSuppressed(inner[v]), index, v + 1,
          tuplets: measure.tupletsForVoice(v + 1));
      out.writeln('        </voice>');
    }
    _writeCrossStaffVoice(measure.elements);
    // The barline STYLE is a <BarLine> inside the LAST voice, at the end —
    // MuseScore treats it as a segment like any other, not a Measure flag the
    // way the repeats above are.
    final bar = _mscxBarline[measure.barline];
    if (bar != null) {
      out.writeln('        <voice><BarLine><subtype>$bar</subtype>'
          '</BarLine></voice>');
    }
    out.writeln('      </Measure>');
  }

  /// [voice] with every element named in [crossSuppress] swapped for a
  /// same-duration rest — it is a cross-staff chord's lower half, written
  /// instead on the upper half's staff (see [crossMoves]); only its time
  /// still belongs in this voice.
  List<MusicElement> _withCrossSuppressed(List<MusicElement> voice) {
    if (crossSuppress.isEmpty) return voice;
    return [
      for (final e in voice)
        if (e is NoteElement && crossSuppress.contains(e.id))
          RestElement(e.duration, hidden: true)
        else
          e,
    ];
  }

  /// Writes an extra `<voice>` holding every [elements] (voice 1) cross-staff
  /// chord's LOWER half — each at the same onset as its upper half, with
  /// `<staffMove>` pointing at the lower half's own staff — so a later read
  /// pairs the two back into one link (see `_rewriteCrossStaffChords` in the
  /// reader). No-op when this measure's voice 1 opens none.
  void _writeCrossStaffVoice(List<MusicElement> elements) {
    if (crossMoves.isEmpty) return;
    final crossing = <(Fraction, NoteElement, int, bool)>[];
    var at = Fraction.zero;
    for (final e in elements) {
      if (e is NoteElement && crossMoves.containsKey(e.id)) {
        final (lower, lowerStaffN, stemsDown) = crossMoves[e.id]!;
        crossing.add((at, lower, lowerStaffN, stemsDown));
      }
      at = at + e.duration.toFraction();
    }
    if (crossing.isEmpty) return;
    out.writeln('        <voice>');
    var cursor = Fraction.zero;
    for (final (onset, lower, lowerStaffN, stemsDown) in crossing) {
      final gap = onset - cursor;
      if (gap > Fraction.zero) {
        for (final d in _spaceDurations(gap)) {
          out.writeln('          <Rest>${_durationXml(d)}</Rest>');
        }
      }
      final move = lowerStaffN - ownStaffIndex;
      final stem = stemsDown
          ? '<StemDirection>down</StemDirection>'
          : '<StemDirection>up</StemDirection>';
      out.write('          <Chord><staffMove>$move</staffMove>'
          '${_durationXml(lower.duration)}$stem');
      for (final pitch in lower.pitches) {
        out.write('<Note><pitch>${pitch.midiNumber}</pitch>'
            '<tpc>${tpcOf(pitch)}</tpc></Note>');
      }
      out.writeln('</Chord>');
      cursor = onset + lower.duration.toFraction();
    }
    out.writeln('        </voice>');
  }

  void _writeElements(List<MusicElement> elements, int measureIndex, int voice,
      {List<TupletSpan> tuplets = const [],
      List<InlineClefChange> inlineClefs = const [],
      Map<Fraction, Tempo> tempos = const {}}) {
    // A MID-BAR clef is a `<Clef>` at its own onset inside the voice, not a
    // measure-level one — writing it at the barline re-clefs every note before
    // it.
    // // ⚠️ REACHED-OR-PASSED, not an exact match. An inline clef's onset is a
    // position in the BAR, and it need not coincide with a boundary in THIS
    // voice — a piano score whose left hand crosses staves puts clefs at 3/8
    // and 1/8 while voice 1 holds longer notes. Requiring equality dropped 22
    // of 37 clef changes in one corpus file, identically in every format.
    final pendingClefs = [...inlineClefs]
      ..sort((a, b) => a.onset.compareTo(b.onset));
    final marks = tempos.entries
        .where((mark) => mark.key >= Fraction.zero)
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final measure = score.measures[measureIndex];
    var clock = Fraction.zero;
    var tempoIndex = 0;
    void temposBefore(Fraction? end) {
      while (tempoIndex < marks.length &&
          (end == null || marks[tempoIndex].key < end)) {
        final mark = marks[tempoIndex++];
        _writeTempo(mark.value, mark.key - clock);
      }
    }

    var at = Fraction.zero;
    for (var i = 0; i < elements.length; i++) {
      final element = elements[i];
      final onset = clock;
      final end = onset + measure.effectiveDurationAt(i, voice: voice);
      temposBefore(end);
      clock = end;
      while (pendingClefs.isNotEmpty && !(at < pendingClefs.first.onset)) {
        final ic = pendingClefs.removeAt(0);
        out.writeln('          <Clef>'
            '<concertClefType>${_clefCodes[ic.clef] ?? 'G'}'
            '</concertClefType>'
            '<transposingClefType>${_clefCodes[ic.clef] ?? 'G'}'
            '</transposingClefType></Clef>');
      }
      at = end;
      // Outermost first: MuseScore nests a tuplet inside a tuplet by opening
      // the inner `<Tuplet>` before the outer's `<endTuplet/>`.
      for (final t in TupletSpan.outermostFirst(tuplets)) {
        if (t.startIndex == i) {
          final base = _durationNames[_tupletBase(elements, tuplets, t)] ??
              _durationNames[element.duration.base] ??
              'eighth';
          // A hidden span (LilyPond's `\scaleDurations`) draws neither number
          // nor bracket: `<numberType>`/`<bracketType>` 2 are MuseScore's
          // "nothing".
          final hidden = t.hidden
              ? '<numberType>2</numberType><bracketType>2</bracketType>'
              : '';
          out.writeln('          <Tuplet><normalNotes>${t.normal}</normalNotes>'
              '<actualNotes>${t.actual}</actualNotes>'
              '<baseNote>$base</baseNote>$hidden</Tuplet>');
        }
      }
      if (element is RestElement) {
        // A rest can anchor a voice-level spanner — a pedal is held through
        // rests by definition — so it carries them exactly as a chord does.
        // A rest can anchor a voice-level spanner — a pedal is held through
        // rests by definition — so it gets the same sibling treatment.
        final rs = _voiceSpanners(element.id);
        if (rs.isNotEmpty) out.writeln('          $rs');
        out.writeln('          <Rest>'
            '${element.hidden ? '<visible>0</visible>' : ''}'
            '${_durationXml(element.duration)}</Rest>');
      } else if (element is NoteElement) {
        // Grace notes are separate <Chord>s (tagged acciaccatura/appoggiatura)
        // that precede their principal chord.
        if (element.graceNotes.isNotEmpty) {
          final tag = element.graceStyle == GraceStyle.appoggiatura
              ? 'appoggiatura'
              : 'acciaccatura';
          // A grace tied into the principal (NoteElement.graceTiesToMain)
          // starts a tie whose `<next>` is the principal itself (an empty
          // `<location>`); the principal's note points `<prev>` back to it by
          // its `<grace>` index, as MuseScore 3/4 write it.
          for (var g = 0; g < element.graceNotes.length; g++) {
            final pitch = element.graceNotes[g];
            final tie = element.graceTiesInto(g)
                ? '<Spanner type="Tie"><Tie/><next><location/></next>'
                    '</Spanner>'
                : '';
            out.writeln('          <Chord><$tag/>'
                '<durationType>eighth</durationType>'
                '<Note>$tie<pitch>${pitch.midiNumber}</pitch>'
                '<tpc>${tpcOf(pitch)}</tpc></Note></Chord>');
          }
        }
        // A dynamic is a voice element placed just before its note.
        final did = element.id;
        if (_dynamicsById[did] case final dynamic?) {
          out.writeln('          ${_dynamicElement(dynamic)}');
        }
        // ⚠️ Voice-level spanners are SIBLINGS of `<Chord>`/`<Rest>` in real
        // MuseScore, not children. Writing them inside the element produced
        // files our own reader could not read back — the same sibling-vs-child
        // trap that hid every corpus hairpin, in the other direction.
        // A chord between two notes steps there with `<location>` and back,
        // as MuseScore itself writes a symbol where its voice has no chord.
        for (final chord in _chordsById[element.id] ?? const <ChordSymbol>[]) {
          final o = chord.offset;
          out.writeln(o == Fraction.zero
              ? '          ${_harmonyXml(chord)}'
              : '          <location><fractions>$o</fractions></location>'
                  '${_harmonyXml(chord)}'
                  '<location><fractions>${Fraction.zero - o}</fractions></location>');
        }
        final figures = _figuredBassById[element.id];
        if (figures != null) {
          out.writeln('          <FiguredBass>'
              '${figures.map((f) => '<FiguredBassItem><digit>'
                  '${_escape(f)}</digit></FiguredBassItem>').join()}'
              '</FiguredBass>');
        }
        for (final ann
            in _annotationsById[element.id] ?? const <Annotation>[]) {
          var text = _escape(ann.text);
          if (ann.bold) text = '<b>$text</b>';
          if (ann.italic) text = '<i>$text</i>';
          final below = ann.placement == AnnotationPlacement.below
              ? '<placement>below</placement>'
              : '';
          out.writeln('          <StaffText><text>$text</text>$below'
              '</StaffText>');
        }
        final vs = _voiceSpanners(element.id);
        if (vs.isNotEmpty) out.writeln('          $vs');
        final stem = switch (element.stemsDown) {
          true => '<StemDirection>down</StemDirection>',
          false => '<StemDirection>up</StemDirection>',
          null => '',
        };
        out.write('          <Chord>${_durationXml(element.duration)}$stem'
            '${_articXml(element.articulations)}'
            '${_ornamentXml(_visibleOrnament(element))}'
            '${element.flutterTongue ? _flutterXml : _tremoloXml(element.tremolo)}'
            '${_arpeggioXml(element.arpeggio)}'
            '${_cueIds.contains(element.id) ? '<small>1</small>' : ''}');
        final id = element.id;
        for (final delta in (id == null ? null : _slurNext[id]) ?? const []) {
          out.write('<Spanner type="Slur"><Slur/><next><location>'
              '<fractions>$delta</fractions></location></next>'
              '</Spanner>');
        }
        for (final delta in (id == null ? null : _slurPrev[id]) ?? const []) {
          out.write('<Spanner type="Slur"><prev><location>'
              '<fractions>$delta</fractions></location></prev>'
              '</Spanner>');
        }
        final previousMeasure =
            measureIndex > 0 ? score.measures[measureIndex - 1] : null;
        final nextMeasure = measureIndex + 1 < score.measures.length
            ? score.measures[measureIndex + 1]
            : null;
        final previous = i > 0
            ? elements[i - 1]
            : previousMeasure?.voiceAt(voice).lastOrNull;
        final next = i + 1 < elements.length
            ? elements[i + 1]
            : nextMeasure?.voiceAt(voice).firstOrNull;
        final before = previous is NoteElement &&
                previous.hasOutgoingTie &&
                !crossSuppress.contains(previous.id)
            ? previous
            : null;
        final after = next is NoteElement && !crossSuppress.contains(next.id)
            ? next
            : null;
        final previousOnset = before == null
            ? Fraction.zero
            : i > 0
                ? onset - measure.effectiveDurationAt(i - 1, voice: voice)
                : _lastOnset(previousMeasure!, voice);
        for (final pitch in element.pitches) {
          out.write('<Note>');
          // The end of a tie from a grace note: the last grace of this pitch
          // that ties into it.
          for (var g = element.graceNotes.length - 1; g >= 0; g--) {
            if (element.graceTiesInto(g) &&
                element.graceNotes[g].midiNumber == pitch.midiNumber) {
              out.write('<Spanner type="Tie"><prev><location>'
                  '<grace>$g</grace></location></prev></Spanner>');
              break;
            }
          }
          if (before != null && before.tiesPitchToNext(pitch)) {
            _writeTie(
              forward: false,
              measures: i == 0 ? -1 : 0,
              fractions: previousOnset - onset,
              notes: _noteIndex(before, pitch) - _noteIndex(element, pitch),
            );
          }
          if (after != null &&
              element.tiesPitchToNext(pitch) &&
              after.pitches.contains(pitch)) {
            final atBarline = i + 1 == elements.length;
            _writeTie(
              forward: true,
              measures: atBarline ? 1 : 0,
              fractions: (atBarline ? Fraction.zero : clock) - onset,
              notes: _noteIndex(after, pitch) - _noteIndex(element, pitch),
            );
          }
          out.write('<pitch>${pitch.midiNumber}</pitch>'
              '<tpc>${tpcOf(pitch)}</tpc>'
              '${_microtoneXml(pitch)}'
              '${_noteheadXml(element.notehead)}');
          // Fingering is a `<Fingering>` CHILD of the note, not a sibling of
          // the chord the way the spanners are. Written on the first pitch
          // only: the model holds one list per element, not per pitch.
          if (pitch == element.pitches.first) {
            for (final f in element.fingerings) {
              out.write('<Fingering><text>'
                  '${f == kFingeringThumb ? 'T' : f}</text></Fingering>');
            }
          }
          out.write('</Note>');
        }
        // Lyrics are <Lyrics> children of the chord, one per verse; a syllable
        // that continues its word is `syllabic=begin` (else `single`).
        if (id != null) {
          for (final l in _lyricsById[id] ?? const <Lyric>[]) {
            final syllabic = l.hyphenToNext ? 'begin' : 'single';
            final ticks = _melismaTicks['$id#${l.verse}'];
            final melisma = ticks == null ? '' : '<ticks>$ticks</ticks>';
            out.write('<Lyrics><no>${l.verse - 1}</no>'
                '<syllabic>$syllabic</syllabic>$melisma'
                '<text>${_escape(l.text)}</text></Lyrics>');
          }
        }
        out.writeln('</Chord>');
        // A breath is its own element in MuseScore, a SIBLING that FOLLOWS the
        // chord — you breathe after the note, not on it.
        if (element.articulations.contains(Articulation.breath)) {
          out.writeln('          <Breath><symbol>breathMarkComma</symbol>'
              '</Breath>');
        }
      }
      for (final t in tuplets) {
        if (t.endIndex == i) out.writeln('          <endTuplet/>');
      }
    }
    temposBefore(null);
    // ⚠️ A clef at the bar's END onset sits PAST the last element, so the loop
    // never reaches it — that is where kern puts a `*clef` announced at the
    // end of a measure, and it was 22 of 37 in one file.
    for (final ic in pendingClefs) {
      out.writeln('          <Clef>'
          '<concertClefType>${_clefCodes[ic.clef] ?? 'G'}</concertClefType>'
          '<transposingClefType>${_clefCodes[ic.clef] ?? 'G'}'
          '</transposingClefType></Clef>');
    }
  }

  void _writeTempo(Tempo tempo, Fraction offset) {
    // The relative move places the mark at its own position, then restores
    // the voice cursor so even a held note can span the tempo change.
    void move(Fraction by) {
      if (by == Fraction.zero) return;
      out.writeln('          <location><fractions>${_fraction(by)}'
          '</fractions></location>');
    }

    move(offset);
    final beat = SmuflGlyph.metronomeNote(tempo.beatUnit);
    final dots = tempo.dots == 0
        ? ''
        : '<sym>space</sym>${'<sym>metAugmentationDot</sym>' * tempo.dots}';
    final bpm = tempo.bpm == tempo.bpm.roundToDouble()
        ? tempo.bpm.round().toString()
        : tempo.bpm.toString();
    out.writeln('          <Tempo><tempo>${tempo.quarterBpm / 60}</tempo>'
        '${tempo.printed ? '' : '<visible>0</visible>'}'
        '<text><sym>$beat</sym>$dots = $bpm</text></Tempo>');
    move(Fraction.zero - offset);
  }

  /// The `<baseNote>` of tuplet [span] over [elements]: the value of each of
  /// its [TupletSpan.actual] notes, which MuseScore multiplies by
  /// `normalNotes` for the time the tuplet fills. The notated durations of
  /// its elements, scaled by any tuplet nested inside it, divided by
  /// `actual`; null when that is no plain note value.
  ///
  /// ⚠️ Not just the first element's value: the outer span of a nested pair
  /// often starts on a note of the inner one (a sixteenth of a triplet that
  /// stands for one eighth of the outer), and MuseScore then reads the outer
  /// tuplet as filling a third of its real length.
  static DurationBase? _tupletBase(
      List<MusicElement> elements, List<TupletSpan> tuplets, TupletSpan span) {
    var total = Fraction.zero;
    for (var k = span.startIndex;
        k <= span.endIndex && k < elements.length;
        k++) {
      var d = elements[k].duration.toFraction();
      for (final inner in tuplets) {
        if (!identical(inner, span) &&
            inner.contains(k) &&
            inner.startIndex >= span.startIndex &&
            inner.endIndex <= span.endIndex &&
            (inner.startIndex > span.startIndex ||
                inner.endIndex < span.endIndex)) {
          d = d * Fraction(inner.normal, inner.actual);
        }
      }
      total = total + d;
    }
    final unit = total * Fraction(1, span.actual);
    for (final b in DurationBase.values) {
      if (Fraction(b.wholeValue.$1, b.wholeValue.$2) == unit) return b;
    }
    return null;
  }

  /// Single-note tremolo as `<Tremolo><subtype>rN</subtype></Tremolo>`: N slashes
  /// map to r8/r16/r32/… (r-value 8·2^(N-1)).
  static String _tremoloXml(int? tremolo) => tremolo == null || tremolo < 1
      ? ''
      : '<Tremolo><subtype>r${8 << (tremolo - 1)}</subtype></Tremolo>';

  /// Flutter-tonguing: MuseScore's buzz-roll tremolo, the Z stroke.
  static const _flutterXml = '<Tremolo><subtype>buzzroll</subtype></Tremolo>';

  static String _durationXml(NoteDuration duration) {
    // Never `!` on this lookup: an unmapped value must not take the whole
    // export down. Falling back to the written value's own name keeps the file
    // readable even if a future duration is added and missed here.
    final name = _durationNames[duration.base] ?? 'quarter';
    final dots = duration.dots == 0 ? '' : '<dots>${duration.dots}</dots>';
    return '<durationType>$name</durationType>$dots';
  }

  /// MuseScore `<Articulation><subtype>…</subtype></Articulation>` children
  /// for an element's [articulations] (SMuFL glyph-name subtypes).
  static String _articXml(Set<Articulation> articulations) {
    final buf = StringBuffer();
    for (final a in Articulation.values) {
      final subtype = museScoreArtic[a];
      if (subtype != null && articulations.contains(a)) {
        buf.write('<Articulation><subtype>$subtype</subtype></Articulation>');
      }
    }
    return buf.toString();
  }

  /// The ornament to PRINT on [element].
  ///
  /// A note that starts a trill extension gets no `<Trill>` ornament: the
  /// spanner already draws the "tr" and its wavy line, so emitting both prints
  /// the sign twice. An extended trill is the span alone — the same convention
  /// the MusicXML, MEI and LilyPond codecs apply.
  Ornament? _visibleOrnament(NoteElement element) =>
      element.id != null && _trillNext.containsKey(element.id)
          ? null
          : element.ornament;

  /// `<Arpeggio>` is a CHILD of the chord. MuseScore's ArpeggioType has 0 as
  /// the plain rolled arpeggio — 7,173 of 7,597 in the corpus — and 2 as the
  /// downward one, so `up` takes the common spelling rather than a rarer
  /// synonym.
  static String _arpeggioXml(Arpeggio? a) => switch (a) {
        null => '',
        Arpeggio.up => '<Arpeggio><subtype>0</subtype></Arpeggio>',
        Arpeggio.down => '<Arpeggio><subtype>2</subtype></Arpeggio>',
      };

  /// `<head>` is a child of the NOTE. `normal` writes nothing, so an ordinary
  /// note stays byte-identical.
  static String _noteheadXml(NoteheadShape head) => switch (head) {
        NoteheadShape.normal => '',
        NoteheadShape.x => '<head>cross</head>',
        NoteheadShape.diamond => '<head>diamond</head>',
        NoteheadShape.triangleUp => '<head>triangle</head>',
        NoteheadShape.slash => '<head>slash</head>',
        NoteheadShape.circleX => '<head>xcircle</head>',
      };

  static String _ornamentXml(Ornament? ornament) {
    final subtype = museScoreOrnament[ornament];
    return subtype == null
        ? ''
        : '<Articulation><subtype>$subtype</subtype></Articulation>';
  }

  static Fraction _lastOnset(Measure measure, int voice) {
    var onset = Fraction.zero;
    for (var i = 0; i + 1 < measure.voiceAt(voice).length; i++) {
      onset += measure.effectiveDurationAt(i, voice: voice);
    }
    return onset;
  }

  // MuseScore orders chord notes by pitch when loading the XML.
  static int _noteIndex(NoteElement chord, Pitch pitch) =>
      chord.pitches.where((p) => p.midiNumber < pitch.midiNumber).length;

  void _writeTie({
    required bool forward,
    required int measures,
    required Fraction fractions,
    required int notes,
  }) {
    final endpoint = forward ? 'next' : 'prev';
    out.write('<Spanner type="Tie">${forward ? '<Tie/>' : ''}'
        '<$endpoint><location>'
        '${measures == 0 ? '' : '<measures>$measures</measures>'}'
        '${fractions == Fraction.zero ? '' : '<fractions>${_fraction(fractions)}</fractions>'}'
        '${notes == 0 ? '' : '<notes>$notes</notes>'}'
        '</location></$endpoint></Spanner>');
  }

  /// A whole-note [fraction] as MuseScore's `n/d` string (already reduced).
  static String _fraction(Fraction fraction) =>
      '${fraction.numerator}/${fraction.denominator}';
}

/// The model's barline styles in MuseScore's `<BarLine><subtype>` vocabulary.
/// `normal` writes nothing, so an ordinary bar stays byte-identical.
const Map<BarlineStyle, String?> _mscxBarline = {
  BarlineStyle.normal: null,
  BarlineStyle.doubleBar: 'double',
  BarlineStyle.finalBar: 'end',
  BarlineStyle.heavy: 'heavy',
  BarlineStyle.dashed: 'dashed',
  BarlineStyle.dotted: 'dotted',
  BarlineStyle.tick: 'normal',
  BarlineStyle.short: 'normal',
  BarlineStyle.reverseFinal: 'reverse-end',
  BarlineStyle.none: 'none',
};

/// A microtonal [pitch]'s sign and tuning: the `<Accidental>` glyph it is
/// drawn with and `<tuning>` in cents from its tempered key. Empty for a
/// tempered pitch with no sign of its own.
String _microtoneXml(Pitch pitch) {
  final glyph = pitch.accidentalGlyph ?? pitch.microtone?.defaultGlyph;
  final cents = pitch.centsOffset;
  final sign =
      glyph == null ? '' : '<Accidental><subtype>$glyph</subtype></Accidental>';
  return '$sign${cents == 0 ? '' : '<tuning>$cents</tuning>'}';
}
