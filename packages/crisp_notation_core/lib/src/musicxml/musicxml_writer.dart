/// MusicXML export (same subset as the importer): [Score] / [GrandStaff]
/// → `score-partwise` document. Round-trips through `scoreFromMusicXml`.
library;

import 'dart:math';

import '../layout/grand_staff.dart';
import '../layout/multi_part.dart';
import '../layout/staff_system.dart';
import '../model/element.dart';
import '../model/measure.dart';
import '../model/page_setup.dart';
import '../model/score.dart';
import '../smufl/glyph_names.dart';
import '../theory/clef.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';
import '../theory/pitch.dart';
import '../theory/tempo.dart';
import '../theory/time_signature.dart';

/// Serializes [score] as a single-part `score-partwise` document.
String scoreToMusicXml(Score score, {String partName = 'Music'}) => _document(
      [_part('P1', score)],
      [('P1', score.metadata.instrument ?? partName)],
      score.metadata,
      voices: [score.metadata],
    );

/// Serializes [grandStaff] as two parts (`P1` upper, `P2` lower).
String grandStaffToMusicXml(GrandStaff grandStaff) => _document(
      [_part('P1', grandStaff.upper), _part('P2', grandStaff.lower)],
      [('P1', 'Upper'), ('P2', 'Lower')],
      grandStaff.upper.metadata,
      voices: [grandStaff.upper.metadata, grandStaff.lower.metadata],
    );

/// Serializes an N-part [score] as one `score-partwise` document that
/// round-trips through `multiPartScoreFromMusicXml`.
///
/// [partNames] overrides the per-part `<part-name>` (defaults to each part's
/// `metadata.instrument`, else `Part n`). Each part keeps its own
/// `<transpose>` (transposing instruments), so a concert-vs-written distinction
/// survives. `score.brackets` become `<part-group>`s with a `<group-symbol>`
/// (brace/bracket), and each multi-part group in
/// [MultiPartScore.effectiveBarlineGroups] adds a `<group-barline>yes</...>` so
/// the connected barlines round-trip. A fully-disconnected layout (every part
/// its own barline) has no connecting group to write, so it is marked with a
/// symbol-less `<group-barline>no</...>` over all parts to keep it from reading
/// back as the connected default.
String multiPartToMusicXml(MultiPartScore score, {List<String>? partNames}) {
  final parts = score.parts;
  // A braced pair of staves of one instrument (a piano, an organ manual) is
  // one MusicXML part with two staves, so other programs read one
  // instrument — and so a chord across its staves can be written at all.
  final units = <List<int>>[];
  for (var i = 0; i < parts.length; i++) {
    final staves = _staffRun(score, i);
    units.add([for (var k = 0; k < staves; k++) i + k]);
    i += staves - 1;
  }
  final unitOf = <int, int>{
    for (var u = 0; u < units.length; u++)
      for (final i in units[u]) i: u,
  };
  final partXml = <String>[];
  final names = <(String, String)>[];
  for (var u = 0; u < units.length; u++) {
    final id = 'P${u + 1}';
    final i = units[u].first;
    var xml = units[u].length > 1
        ? _multiStaffPart(
            id, [for (final k in units[u]) parts[k]], score.crossStaffChords)
        : _part(id, parts[i]);
    if (units[u].length == 1 && score.partialParts.contains(i)) {
      // A partial staff (ossia, divisi) is MusicXML's ossia staff type. Per
      // the schema `<staff-details>` follows the clef in `<attributes>`. A
      // cue-size one gives its size, in percent.
      final at = xml.indexOf('</clef>');
      if (at >= 0) {
        final cut = at + '</clef>'.length;
        final size = score.cueParts.contains(i)
            ? '<staff-size>${(cueStaffScale * 100).round()}</staff-size>'
            : '';
        xml = '${xml.substring(0, cut)}'
            '<staff-details><staff-type>ossia</staff-type>$size</staff-details>'
            '${xml.substring(cut)}';
      }
    }
    if (u == 0 &&
        (score.systemBreaks.isNotEmpty || score.pageBreaks.isNotEmpty)) {
      var index = -1;
      xml = xml.replaceAllMapped(RegExp(r'<measure(?=\s|>)[^>]*>'), (match) {
        index++;
        final directives = [
          if (score.pageBreaks.contains(index)) 'new-page="yes"',
          if (score.systemBreaks.contains(index)) 'new-system="yes"',
        ];
        return directives.isEmpty
            ? match[0]!
            : '${match[0]}\n      <print ${directives.join(' ')}/>';
      });
    }
    partXml.add(xml);
    final name = (partNames != null && i < partNames.length)
        ? partNames[i]
        : (parts[i].metadata.instrument ?? 'Part ${i + 1}');
    names.add((id, name));
  }
  final connecting = [
    for (final g in score.effectiveBarlineGroups)
      if (unitOf[g.last]! > unitOf[g.first]!) g,
  ];
  final groups = <_PartGroup>[
    for (final b in score.brackets)
      // A two-staff part's own brace is implied by the part.
      if (unitOf[b.last]! > unitOf[b.first]! ||
          units[unitOf[b.first]!].length == 1)
        (
          first: unitOf[b.first]!,
          last: unitOf[b.last]!,
          symbol: b.kind == StaffBracketKind.brace ? 'brace' : 'bracket',
          groupBarline: null,
        ),
    // Only multi-part groups connect barlines (a single-part group is a no-op).
    for (final g in connecting)
      (
        first: unitOf[g.first]!,
        last: unitOf[g.last]!,
        symbol: null,
        groupBarline: 'yes'
      ),
    // A fully-disconnected layout (every part its own barline) has no connecting
    // group to emit, and an absent group-barline reads back as the connected
    // default. Mark it explicitly with a symbol-less group-barline=no over all
    // parts so the disconnection survives the round-trip.
    if (connecting.isEmpty && units.length > 1)
      (first: 0, last: units.length - 1, symbol: null, groupBarline: 'no'),
  ];
  // Extras are per-PART data, but MusicXML has one `<identification>` for the
  // whole document — so each part's keys are written under its part id and the
  // reader hands them back to that part only. Without the scoping, every part
  // in a multi-part score would read back holding every other part's settings.
  final extras = <String, String>{
    for (var u = 0; u < units.length; u++)
      for (final e in parts[units[u].first].metadata.extras.entries)
        '${names[u].$1}$_partScopeSeparator${e.key}': e.value,
  };
  // ⚠️ This used to pass `const ScoreMetadata()`, so a multi-part export lost
  // its title, composer, lyricist and rights statement — the single-part path
  // has always carried them. MusicXML has one `<identification>` for the
  // document, and the rest of this library already takes the document-level
  // header from the first part (the MEI, MuseScore, kern and LilyPond writers
  // all do), so that is what it does now.
  final head = parts.isEmpty ? const ScoreMetadata() : parts.first.metadata;
  return _document(
    partXml,
    names,
    ScoreMetadata(
      title: head.title,
      composer: head.composer,
      lyricist: head.lyricist,
      copyright: head.copyright,
      extras: extras,
    ),
    groups: groups,
    voices: [for (final unit in units) parts[unit.first].metadata],
  );
}

/// A `<part-group>` to bracket/connect a run of score-parts [first]..[last]
/// (0-based part indices): [symbol] draws a `<group-symbol>` (brace/bracket),
/// [groupBarline] (`'yes'`/`'no'`/`null`) emits `<group-barline>` so the parts'
/// barlines explicitly connect (`yes`) or explicitly stay separate (`no`).
typedef _PartGroup = ({
  int first,
  int last,
  String? symbol,
  String? groupBarline
});

/// Writes a part's General-MIDI voice, when it has one.
///
/// ⚠️ This was missing entirely: every reader in this library fills
/// [ScoreMetadata.midiProgram] and [ScoreMetadata.isPercussion] — MusicXML,
/// MuseScore, MEI — and per-part GM voicing is built on them, but nothing ever
/// wrote them back. So a score with a bass part and a piano part reopened with
/// both on the default voice: the information survived every read and died on
/// the first save.
///
/// A `<midi-instrument>` must reference a `<score-instrument>` with the same id,
/// so both are written together. The channel is the part's own (1-based), except
/// that **percussion always takes channel 10**, which is how the reader — and
/// General MIDI itself — recognises a drum part. Channel 10 is skipped for
/// pitched parts for the same reason: a piano that landed there would read back
/// as drums.
void _writeMidiInstrument(
  StringBuffer buffer, {
  required String id,
  required String name,
  required ScoreMetadata meta,
  required int index,
}) {
  if (meta.midiProgram == null && !meta.isPercussion) return;
  final instrumentId = '$id-I1';
  buffer.write('<score-instrument id="$instrumentId">'
      '<instrument-name>${_escape(name)}</instrument-name>'
      '</score-instrument>');
  // 1-based, 10 reserved for percussion, wrapped into 1..16.
  final pitchedChannel = index % 15 + (index % 15 >= 9 ? 2 : 1);
  final channel = meta.isPercussion ? 10 : pitchedChannel;
  buffer.write('<midi-instrument id="$instrumentId">'
      '<midi-channel>$channel</midi-channel>');
  if (meta.midiProgram != null) {
    // MusicXML numbers programs from 1; the model, like MIDI itself, from 0.
    buffer.write('<midi-program>${meta.midiProgram! + 1}</midi-program>');
  }
  buffer.write('</midi-instrument>');
}

/// Separates a part id from an extras key in a multi-part document's
/// `<miscellaneous-field>` names. Shared with the reader, which splits on it.
const _partScopeSeparator = '/';

/// Writes [extras] as MusicXML's own free-form slot.
///
/// `<miscellaneous-field>` is what the format provides for data it does not
/// name, so this is not a private convention smuggled into another field:
/// another reader knows to leave it alone, and ours knows where to look. Per
/// the DTD it comes last in `<identification>`.
void _writeMiscellaneous(StringBuffer buffer, Map<String, String> extras) {
  buffer.writeln('    <miscellaneous>');
  for (final entry in extras.entries) {
    buffer.writeln('      <miscellaneous-field name="${_escape(entry.key)}">'
        '${_escape(entry.value)}</miscellaneous-field>');
  }
  buffer.writeln('    </miscellaneous>');
}

/// [page] as `<defaults>`: a staff space is 10 tenths, so the 40 tenths of
/// `<scaling>` are one staff height.
void _writeDefaults(StringBuffer buffer, PageSetup page) {
  String tenths(double mm) => _decimal(mm * 10 / page.staffSpace);
  String spaces(double s) => _decimal(s * 10);
  buffer
    ..writeln('  <defaults>')
    ..writeln('    <scaling><millimeters>${_decimal(page.staffSpace * 4)}'
        '</millimeters><tenths>40</tenths></scaling>')
    ..writeln('    <page-layout>'
        '<page-height>${tenths(page.height)}</page-height>'
        '<page-width>${tenths(page.width)}</page-width>'
        '<page-margins type="both">'
        '<left-margin>${tenths(page.marginLeft)}</left-margin>'
        '<right-margin>${tenths(page.marginRight)}</right-margin>'
        '<top-margin>${tenths(page.marginTop)}</top-margin>'
        '<bottom-margin>${tenths(page.marginBottom)}</bottom-margin>'
        '</page-margins></page-layout>');
  final system = [
    if (page.systemDistance case final d?)
      '<system-distance>${spaces(d)}</system-distance>',
    if (page.topSystemDistance case final d?)
      '<top-system-distance>${spaces(d)}</top-system-distance>',
  ];
  if (system.isNotEmpty) {
    buffer.writeln('    <system-layout>${system.join()}</system-layout>');
  }
  if (page.staffDistance case final d?) {
    buffer.writeln('    <staff-layout><staff-distance>${spaces(d)}'
        '</staff-distance></staff-layout>');
  }
  buffer.writeln('  </defaults>');
}

/// [value] with at most four decimals and no trailing zeros.
String _decimal(double value) {
  final fixed = value.toStringAsFixed(4);
  return fixed.contains('.')
      ? fixed.replaceFirst(RegExp(r'\.?0+$'), '')
      : fixed;
}

String _document(
    List<String> parts, List<(String, String)> names, ScoreMetadata meta,
    {List<_PartGroup> groups = const [],
    List<ScoreMetadata> voices = const []}) {
  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<score-partwise version="4.0">');
  if (meta.title != null) {
    buffer.writeln('  <work><work-title>${_escape(meta.title!)}'
        '</work-title></work>');
  }
  // `<movement-title>` follows `<work>` in the schema's order.
  if (meta.subtitle != null) {
    buffer.writeln(
        '  <movement-title>${_escape(meta.subtitle!)}</movement-title>');
  }
  // Always identified: a reader (or a corpus sweep) must be able to tell a
  // file this writer produced from a third-party export. Without the tag,
  // 121 stale single-part conversions in CometBeat's library passed for
  // OpenScore's own MusicXML and were taken for a broken exporter.
  buffer.writeln('  <identification>');
  if (meta.composer != null) {
    buffer.writeln('    <creator type="composer">'
        '${_escape(meta.composer!)}</creator>');
  }
  if (meta.lyricist != null) {
    buffer.writeln('    <creator type="lyricist">'
        '${_escape(meta.lyricist!)}</creator>');
  }
  if (meta.arranger != null) {
    buffer.writeln('    <creator type="arranger">'
        '${_escape(meta.arranger!)}</creator>');
  }
  if (meta.copyright != null) {
    buffer.writeln('    <rights>${_escape(meta.copyright!)}</rights>');
  }
  buffer
    ..writeln('    <encoding>')
    ..writeln('      <software>crisp_notation</software>')
    ..writeln('    </encoding>');
  if (meta.extras.isNotEmpty) _writeMiscellaneous(buffer, meta.extras);
  buffer.writeln('  </identification>');
  if (meta.pageSetup case final page?) _writeDefaults(buffer, page);
  buffer.writeln('  <part-list>');
  for (var i = 0; i < names.length; i++) {
    // Open groups starting here, widest first, so they nest correctly.
    final starting = [
      for (var g = 0; g < groups.length; g++)
        if (groups[g].first == i) g,
    ]..sort((a, b) =>
        (groups[b].last - groups[b].first) -
        (groups[a].last - groups[a].first));
    for (final g in starting) {
      final group = groups[g];
      buffer.write('    <part-group type="start" number="${g + 1}">');
      // `none` keeps a barline-only group from being read back as a bracket.
      buffer.write('<group-symbol>${group.symbol ?? 'none'}</group-symbol>');
      if (group.groupBarline != null) {
        buffer.write('<group-barline>${group.groupBarline}</group-barline>');
      }
      buffer.writeln('</part-group>');
    }
    final (id, name) = names[i];
    final voice = i < voices.length ? voices[i] : const ScoreMetadata();
    buffer.write('    <score-part id="$id">'
        '<part-name>${_escape(name)}</part-name>');
    _writeMidiInstrument(buffer, id: id, name: name, meta: voice, index: i);
    buffer.writeln('</score-part>');
    // Close groups ending here, narrowest first (reverse of opening order).
    final ending = [
      for (var g = 0; g < groups.length; g++)
        if (groups[g].last == i) g,
    ]..sort((a, b) =>
        (groups[a].last - groups[a].first) -
        (groups[b].last - groups[b].first));
    for (final g in ending) {
      buffer.writeln('    <part-group type="stop" number="${g + 1}"/>');
    }
  }
  buffer.writeln('  </part-list>');
  parts.forEach(buffer.write);
  buffer.writeln('</score-partwise>');
  return buffer.toString();
}

String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// MusicXML note-type name per [DurationBase].
const _typeNames = {
  DurationBase.breve: 'breve',
  DurationBase.whole: 'whole',
  DurationBase.half: 'half',
  DurationBase.quarter: 'quarter',
  DurationBase.eighth: 'eighth',
  DurationBase.sixteenth: '16th',
  DurationBase.thirtySecond: '32nd',
  DurationBase.sixtyFourth: '64th',
  DurationBase.oneHundredTwentyEighth: '128th',
  DurationBase.twoHundredFiftySixth: '256th',
  DurationBase.fiveHundredTwelfth: '512th',
  DurationBase.oneThousandTwentyFourth: '1024th',
  DurationBase.long: 'long',
  DurationBase.maxima: 'maxima',
};
String _typeName(DurationBase base) => _typeNames[base]!;

/// A bpm as a compact string (no trailing `.0`).
String _bpmStr(double bpm) =>
    bpm == bpm.roundToDouble() ? bpm.round().toString() : bpm.toString();

/// Divisions per quarter: the least common multiple of the denominators
/// of written durations and offsets, expressed in quarters.
int _divisionsFor(Score score) {
  var lcm = 1;
  void include(Fraction quarters) {
    var a = lcm, b = quarters.denominator;
    while (b != 0) {
      final t = a % b;
      a = b;
      b = t;
    }
    lcm = lcm ~/ a * quarters.denominator;
  }

  var meter = score.timeSignature;
  for (final measure in score.measures) {
    meter = measure.timeChange ?? meter;
    for (final change in measure.inlineTempos) {
      include(_quarters(change.onset));
    }
    for (final change in measure.inlineClefs) {
      include(_quarters(change.onset));
    }
    if (measure.multiRest != null && meter != null) {
      // The covered bars are written as whole-bar rests of the meter's length.
      include(_quarters(Fraction(meter.beats, meter.beatUnit)));
    }
    for (var voice = 0; voice < 4; voice++) {
      final elements = measure.voiceAt(voice);
      final barRest = _barRestLength(measure, elements, meter);
      for (var i = 0; i < elements.length; i++) {
        include(
            _quarters(barRest ?? measure.effectiveDurationAt(i, voice: voice)));
      }
    }
  }
  // A chord symbol's `<offset>` is in divisions too.
  for (final chord in score.chordSymbols) {
    include(_quarters(chord.offset));
  }
  return lcm;
}

/// A whole-note fraction expressed in quarters.
Fraction _quarters(Fraction wholeNotes) => wholeNotes * Fraction(4, 1);

/// A `<clef>` element for [clef] (sign + line, plus an octave shift where the
/// clef carries one). Shared by the leading measure attributes and the
/// mid-measure inline clef changes.
String _clefXml(Clef clef) {
  final (sign, line, octave) = switch (clef) {
    Clef.treble => ('G', 2, 0),
    Clef.bass => ('F', 4, 0),
    Clef.alto => ('C', 3, 0),
    Clef.tenor => ('C', 4, 0),
    Clef.treble8va => ('G', 2, 1),
    Clef.treble8vb => ('G', 2, -1),
    Clef.bass8vb => ('F', 4, -1),
    Clef.frenchViolin => ('G', 1, 0),
    Clef.soprano => ('C', 1, 0),
    Clef.mezzoSoprano => ('C', 2, 0),
    Clef.baritone => ('F', 3, 0),
    Clef.subbass => ('F', 5, 0),
    Clef.percussion => ('percussion', 2, 0),
  };
  return '<clef><sign>$sign</sign><line>$line</line>'
      '${octave == 0 ? '' : '<clef-octave-change>$octave</clef-octave-change>'}'
      '</clef>';
}

/// The serialized length of one whole-bar rest.
Fraction? _barRestLength(
    Measure measure, List<MusicElement> voice, TimeSignature? meter) {
  if (voice.length != 1) return null;
  final rest = voice.single;
  if (rest is! RestElement ||
      rest.hidden ||
      rest.duration != const NoteDuration(DurationBase.whole)) {
    return null;
  }
  final bar = measure.capacityGiven(meter);
  // Keep the ordinary whole-rest spelling in a whole-note measure.
  return bar == Fraction(1, 1) && measure.actualDuration == null ? null : bar;
}

String _part(String partId, Score score) {
  final buffer = StringBuffer()..writeln('  <part id="$partId">');
  final divisions = _divisionsFor(score);
  final writer = _PartWriter(score, divisions, buffer);
  writer.write();
  buffer.writeln('  </part>');
  return buffer.toString();
}

/// How many staves of one instrument start at part [i] of [score] — a brace
/// over exactly that run of full staves, all naming the same instrument (or,
/// for a pair, crossed by a chord) — or 1 for a part of its own.
int _staffRun(MultiPartScore score, int i) {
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

int _lcm(int a, int b) {
  var x = a, y = b;
  while (y != 0) {
    final t = x % y;
    x = y;
    y = t;
  }
  return a ~/ x * b;
}

final _noteBlock = RegExp(r'<note\b[^>]*>.*?</note>', dotAll: true);
final _directionBlock =
    RegExp(r'<direction\b[^>]*>.*?</direction>', dotAll: true);
final _harmonyBlock = RegExp(r'<harmony\b[^>]*>.*?</harmony>', dotAll: true);
final _measureBlock =
    RegExp(r'(<measure\b[^>]*>)(.*?)</measure>', dotAll: true);

/// [xml]'s notes, directions, and harmony placed on [staff], with voices moved up by
/// [voiceShift] (the lower staff's voices follow the upper's).
String _onStaff(String xml, int staff, int voiceShift) {
  String voice(String block) => voiceShift == 0
      ? block
      : block.replaceAllMapped(RegExp(r'<voice>(\d+)</voice>'),
          (m) => '<voice>${int.parse(m[1]!) + voiceShift}</voice>');
  xml = xml.replaceAllMapped(_noteBlock, (m) {
    if (m[0]!.contains('<staff>')) return m[0]!; // placed already
    final block = voice(m[0]!);
    // `<staff>` comes before `<beam>`, `<notations>` and `<lyric>`.
    final at = RegExp(r'<beam\b|<notations>|<lyric\b|</note>')
        .firstMatch(block)!
        .start;
    return '${block.substring(0, at)}<staff>$staff</staff>'
        '${block.substring(at)}';
  });
  xml = xml.replaceAllMapped(_directionBlock, (m) {
    if (m[0]!.contains('<staff>')) return m[0]!;
    final block = voice(m[0]!);
    final sound = block.indexOf('<sound');
    final at = sound >= 0 ? sound : block.lastIndexOf('</direction>');
    return '${block.substring(0, at)}<staff>$staff</staff>'
        '${block.substring(at)}';
  });
  return xml.replaceAllMapped(_harmonyBlock, (m) {
    final block = m[0]!;
    if (block.contains('<staff>')) return block;
    return block.replaceFirst('</harmony>', '<staff>$staff</staff></harmony>');
  });
}

/// Where a measure's flow ends, in divisions: notes (not chord tones or
/// grace notes) and forwards advance it, backups rewind it (never past the
/// bar's start).
int _flowEnd(String measure) {
  var cursor = 0;
  final events = RegExp(
      r'<note\b[^>]*>.*?</note>|<backup>.*?</backup>|<forward>.*?</forward>',
      dotAll: true);
  for (final m in events.allMatches(measure)) {
    final block = m[0]!;
    final d = int.tryParse(
            RegExp(r'<duration>(\d+)</duration>').firstMatch(block)?[1] ??
                '') ??
        0;
    if (block.startsWith('<backup')) {
      // A backup stops at the bar's start, as readers apply it.
      cursor = cursor - d < 0 ? 0 : cursor - d;
    } else if (block.startsWith('<forward') ||
        (!block.contains('<chord/>') && !block.contains('<grace'))) {
      cursor += d;
    }
  }
  return cursor;
}

/// Several staves of one instrument as one `<part>` with `<staves>n</staves>`:
/// each measure holds the first staff's music, then — after a backup to the
/// bar's start — each next staff's, its voices numbered on by four per
/// staff; the first staff carries the key, meter and barlines. A
/// cross-staff chord's lower half is written as chord tones of its upper
/// half on its own staff, and its place on that staff becomes a `<forward>`.
/// The tones then precede their staff's earlier music in the bar, which a
/// reader places by onset, not by document order.
String _multiStaffPart(
    String partId, List<Score> staves, List<CrossStaffChord> chords) {
  final divisions = staves.map(_divisionsFor).reduce((a, b) => _lcm(a, b));
  final bars = <List<RegExpMatch>>[];
  for (final staff in staves) {
    final buffer = StringBuffer();
    _PartWriter(staff, divisions, buffer, markIds: true).write();
    bars.add(_measureBlock.allMatches(buffer.toString()).toList());
  }
  final n = staves.length;
  final out = StringBuffer()..writeln('  <part id="$partId">');
  for (var i = 0; i < bars.first.length; i++) {
    final content = [
      for (var k = 0; k < n; k++) i < bars[k].length ? bars[k][i][2]! : '',
    ];
    // Cross-staff chords, top staff first, so a chord over three staves
    // (two linked chords) gathers on the top staff's note.
    for (var k = 1; k < n; k++) {
      for (final chord in chords) {
        final mark = '<!--id:${chord.lowerId}-->';
        final tones = [
          for (final m in _noteBlock.allMatches(content[k]))
            if (m[0]!.contains(mark)) m,
        ];
        if (tones.isEmpty) continue;
        final upperMark = '<!--id:${chord.upperId}-->';
        final host = content.indexWhere((c) => c.contains(upperMark));
        if (host < 0 || host >= k) continue;
        final first = tones.first[0]!;
        final duration =
            RegExp(r'<duration>(\d+)</duration>').firstMatch(first)?[1] ?? '0';
        final voice =
            RegExp(r'<voice>(\d+)</voice>').firstMatch(first)?[1] ?? '1';
        final moved = [
          for (final t in tones)
            _onStaff(
                t[0]!.contains('<chord/>')
                    ? t[0]!
                    : t[0]!.replaceFirst(mark, '$mark<chord/>'),
                k + 1,
                4 * k),
        ].join('\n');
        content[k] = '${content[k].substring(0, tones.first.start)}'
            '<forward><duration>$duration</duration>'
            '<voice>${int.parse(voice) + 4 * k}</voice><staff>${k + 1}</staff>'
            '</forward>${content[k].substring(tones.last.end)}';
        // After the upper half and any tones already gathered on it.
        final end = _contiguousEnd(content[host], upperMark);
        content[host] =
            '${content[host].substring(0, end)}\n$moved${content[host].substring(end)}';
      }
    }
    // The other staves give only their clefs; the first keeps key, meter
    // and barlines.
    final openingClefs = <String>[];
    for (var k = 1; k < n; k++) {
      var opening = i == 0;
      content[k] = content[k].replaceAllMapped(
          RegExp(r'<attributes>(.*?)</attributes>', dotAll: true), (m) {
        final clefs = RegExp(r'<clef\b[^>]*>.*?</clef>', dotAll: true)
            .allMatches(m[1]!)
            .map((c) => c[0]!.replaceFirst('<clef', '<clef number="${k + 1}"'))
            .join();
        if (opening) {
          opening = false;
          openingClefs.add(clefs);
          return '';
        }
        if (clefs.isEmpty) return '';
        return '<attributes>$clefs</attributes>';
      });
      content[k] = content[k]
          .replaceAll(RegExp(r'<barline\b.*?</barline>', dotAll: true), '')
          .replaceAll(RegExp(r'<print\b[^>]*/>|<print\b.*?</print>'), '')
          .replaceAll(
              RegExp(
                  r'<direction\b[^>]*>(?:(?!</direction>).)*<metronome\b.*?</direction>',
                  dotAll: true),
              '');
    }
    var top = content.first.replaceAll('<clef>', '<clef number="1">');
    if (i == 0) {
      final clefAt = top.indexOf('<clef number="1">');
      if (clefAt >= 0) {
        top = '${top.substring(0, clefAt)}<staves>$n</staves>'
            '${top.substring(clefAt)}';
        final clefEnd = top.indexOf('</clef>', clefAt) + '</clef>'.length;
        top = '${top.substring(0, clefEnd)}${openingClefs.join()}'
            '${top.substring(clefEnd)}';
      }
    }
    // The right barline closes the measure, after every staff.
    final barline =
        RegExp(r'<barline location="right">.*?</barline>', dotAll: true)
            .firstMatch(top);
    final closing = barline?[0] ?? '';
    if (barline != null) top = top.replaceRange(barline.start, barline.end, '');
    content[0] = top;
    out.writeln('    ${bars.first[i][1]}');
    for (var k = 0; k < n; k++) {
      out.write(_onStaff(content[k], k + 1, 4 * k));
      final back = _flowEnd(content[k]);
      if (k + 1 < n && back > 0) {
        out.writeln('      <backup><duration>$back</duration></backup>');
      }
    }
    if (closing.isNotEmpty) out.writeln('      $closing');
    out.writeln('    </measure>');
  }
  out.writeln('  </part>');
  return out.toString().replaceAll(RegExp(r'<!--id:[^>]*-->'), '');
}

/// The end of the run of notes in [xml] made of the last note marked
/// [upperMark] and the chord tones on other staves written right after it.
int _contiguousEnd(String xml, String upperMark) {
  final notes = _noteBlock.allMatches(xml).toList();
  var k = notes.lastIndexWhere((m) => m[0]!.contains(upperMark));
  var end = notes[k].end;
  while (k + 1 < notes.length &&
      notes[k + 1][0]!.contains('<chord/>') &&
      notes[k + 1][0]!.contains('<staff>') &&
      xml.substring(end, notes[k + 1].start).trim().isEmpty) {
    k++;
    end = notes[k].end;
  }
  return end;
}

class _PartWriter {
  final Score score;
  final int divisions;
  final StringBuffer out;
  final _pendingTies = <String, NoteElement>{};

  /// Marks each pitched note with its element id in a comment, so a
  /// two-staff part can move a cross-staff chord's lower half (see
  /// [_twoStaffPart]); the marks are removed before output.
  final bool markIds;
  _PartWriter(this.score, this.divisions, this.out, {this.markIds = false});

  late final List<Pedal> _pedals = () {
    if (score.pedals.isEmpty) return const <Pedal>[];
    final order = <String, (int, int)>{};
    var position = 0;
    for (final measure in score.measures) {
      for (var voice = 0; voice < 4; voice++) {
        for (final note in measure.voiceAt(voice).whereType<NoteElement>()) {
          if (note.id case final id?) order[id] = (voice, position++);
        }
      }
    }
    return score.pedals.toSet().where((pedal) {
      final start = order[pedal.startId];
      final end = order[pedal.endId];
      return start != null &&
          end != null &&
          start.$1 == end.$1 &&
          start.$2 <= end.$2;
    }).toList();
  }();

  late final Set<String> _pedalChanges = {
    for (final pedal in _pedals) pedal.startId,
  }.intersection({
    for (final pedal in _pedals)
      if (pedal.startId != pedal.endId) pedal.endId,
  });

  void _writePedal(String type, String voice, {required bool line}) {
    final number = voice == '1' ? '' : ' number="$voice"';
    out.writeln('      <direction><direction-type>'
        '<pedal type="$type" line="${line ? 'yes' : 'no'}"$number/>'
        '</direction-type><voice>$voice</voice></direction>');
  }

  /// Each note's primary `<beam>` value when the score states its beams:
  /// `begin`, `continue` or `end` along every stated group (and every beam
  /// over a barline), so a reader beams the same notes. A feathered beam is
  /// written whether or not the score states its other beams. Notes of no
  /// group carry none.
  late final Map<String, String> _beamOf = () {
    final beamOf = <String, String>{};
    if (!score.beamsExplicit && score.featheredBeams.isEmpty) return beamOf;
    final orderOf = <String, (int, int)>{}; // id → (voice, position)
    final byVoice = <List<String>>[[], [], [], []];
    for (final measure in score.measures) {
      for (var v = 0; v < 4; v++) {
        for (final e in measure.voiceAt(v)) {
          if (e is NoteElement && e.id != null) {
            orderOf[e.id!] = (v, byVoice[v].length);
            byVoice[v].add(e.id!);
          }
        }
      }
    }
    for (final (startId, endId) in [
      if (score.beamsExplicit) ...[
        for (final span in score.beamSpans) (span.startId, span.endId),
        for (final beam in score.crossMeasureBeams) (beam.startId, beam.endId),
      ],
      for (final fan in score.featheredBeams) (fan.startId, fan.endId),
    ]) {
      final start = orderOf[startId], end = orderOf[endId];
      if (start == null || end == null || start.$1 != end.$1) continue;
      if (end.$2 <= start.$2) continue;
      final ids = byVoice[start.$1];
      for (var k = start.$2; k <= end.$2; k++) {
        beamOf[ids[k]] =
            k == start.$2 ? 'begin' : (k == end.$2 ? 'end' : 'continue');
      }
    }
    return beamOf;
  }();

  /// The `fan` of each feathered beam's first note: `accel` when its beams
  /// spread out, `rit` when they close in. MusicXML keeps only the direction.
  late final Map<String, String> _fanOf = {
    for (final fan in score.featheredBeams)
      fan.startId: fan.endBeams > fan.beginBeams ? 'accel' : 'rit',
  };

  late final Map<String, List<Lyric>> _lyricsById = () {
    final map = <String, List<Lyric>>{};
    for (final lyric in score.lyrics) {
      (map[lyric.elementId] ??= []).add(lyric);
    }
    for (final list in map.values) {
      list.sort((a, b) => a.verse.compareTo(b.verse));
    }
    return map;
  }();

  /// Every annotation per note, in model order — a note may carry several
  /// ("Allegro" above and "dolce" below); a one-per-id map kept only the last.
  late final Map<String, List<Annotation>> _annotationsById = () {
    final byId = <String, List<Annotation>>{};
    for (final annotation in score.annotations) {
      (byId[annotation.elementId] ??= []).add(annotation);
    }
    return byId;
  }();
  // Several symbols can stand over one note, each at its own offset.
  late final Map<String, List<ChordSymbol>> _chordSymbolsById = () {
    final map = <String, List<ChordSymbol>>{};
    for (final chord in score.chordSymbols) {
      (map[chord.elementId] ??= []).add(chord);
    }
    return map;
  }();
  late final _tabStringsById = {
    for (final voicing in score.tabVoicings) voicing.noteId: voicing.strings,
  };
  late final Map<String, List<ChordDiagram>> _diagramsById = () {
    final map = <String, List<ChordDiagram>>{};
    for (final placed in score.chordDiagrams) {
      if (placed.diagram.frets.any((fret) => fret >= 0)) {
        (map[placed.elementId] ??= []).add(placed.diagram);
      }
    }
    return map;
  }();
  late final Map<String, List<DynamicMarking>> _dynamicsById = () {
    final map = <String, List<DynamicMarking>>{};
    for (final marking in score.dynamics) {
      (map[marking.elementId] ??= []).add(marking);
    }
    return map;
  }();
  late final Map<String, JazzArticulation> _jazzById = {
    for (final mark in score.jazzMarks) mark.noteId: mark.type,
  };
  late final Map<String, FiguredBass> _figuredBassById = {
    for (final fb in score.figuredBass) fb.noteId: fb,
  };
  late final Map<String, BreathSymbol> _breathById = {
    for (final bm in score.breathMarks) bm.noteId: bm.symbol,
  };
  late final Map<String, LaissezVibrer> _laissezVibrerById = {
    for (final lv in score.laissezVibrer) lv.noteId: lv,
  };

  /// The `<slur>` marks each note carries, as `(type, number)` in the order
  /// to write them.
  ///
  /// A reader pairs a stop with the open start of the same `number`, in
  /// document order. So numbers are allocated by sweeping the slurs in the
  /// order this writer emits notes (measure by measure, voice 1 then 2, 3, 4):
  /// each start takes the lowest number not held by an open slur (MusicXML
  /// allows 1–16), and a note that ends one slur and starts the next writes
  /// the stop first, so the number can be reused. The old per-id maps kept
  /// one start and one stop per note, losing a slur whenever two shared an
  /// endpoint, and numbered by list position (`i % 6 + 1`), so overlapping
  /// slurs could collide: ~300 corpus files lost slurs on a MusicXML round
  /// trip.
  late final Map<String, List<(String, int, String)>> _slurMarksById = () {
    final order = _noteOrder;
    // (position, phase, slur): at one note, phase 0 stops slurs opened
    // earlier, phase 1 starts slurs, phase 2 stops a slur opened right here.
    final events = <(int, int, int)>[];
    for (var i = 0; i < score.slurs.length; i++) {
      final a = order[score.slurs[i].startId];
      final b = order[score.slurs[i].endId];
      if (a == null || b == null) continue;
      events
        ..add((a, 1, i))
        ..add((b, b == a ? 2 : 0, i));
    }
    events.sort((x, y) => x.$1 != y.$1
        ? x.$1.compareTo(y.$1)
        : x.$2 != y.$2
            ? x.$2.compareTo(y.$2)
            : x.$3.compareTo(y.$3));
    final numberOf = <int, int>{};
    final open = <int>{};
    final marks = <String, List<(String, int, String)>>{};
    for (final (_, phase, i) in events) {
      final slur = score.slurs[i];
      if (phase == 1) {
        var n = 1;
        while (n <= 16 && open.contains(n)) {
          n++;
        }
        if (n > 16) n = i % 16 + 1; // more than 16 at once: best effort
        numberOf[i] = n;
        open.add(n);
        final side = switch (slur.placement) {
          SlurPlacement.above => ' placement="above"',
          SlurPlacement.below => ' placement="below"',
          SlurPlacement.auto => '',
        };
        (marks[slur.startId] ??= []).add(('start', n, side));
      } else {
        final n = numberOf[i];
        if (n == null) continue; // its start was never emitted
        open.remove(n);
        (marks[slur.endId] ??= []).add(('stop', n, ''));
      }
    }
    return marks;
  }();

  /// Every element id, in the order this writer emits notes (measure by
  /// measure, voice 1 then 2, 3, 4).
  late final Map<String, int> _noteOrder = () {
    final order = <String, int>{};
    var position = 0;
    for (final m in score.measures) {
      for (final voice in [m.elements, m.voice2, m.voice3, m.voice4]) {
        for (final e in voice) {
          if (e.id != null) order[e.id!] = position++;
        }
      }
    }
    return order;
  }();

  /// The `number` of each span (start id, end id), allocated like a slur's
  /// (see [_slurMarksById]): the lowest number not held by a span still open
  /// where it starts. By list position (`i % 6 + 1`) a long hairpin and the
  /// sixth one after it shared a number, and the second read back over the
  /// first.
  ///
  /// A `<direction>` span (wedge, octave shift) starts before its note and
  /// stops after it, so at one note its starts come first ([startsFirst]):
  /// a hairpin ending where the next begins must not hand it its number.
  List<int> _spanNumbers(List<(String, String)> spans,
      {bool startsFirst = false}) {
    final numbers = [for (var i = 0; i < spans.length; i++) i % 16 + 1];
    final events = <(int, int, int)>[];
    for (var i = 0; i < spans.length; i++) {
      final a = _noteOrder[spans[i].$1];
      final b = _noteOrder[spans[i].$2];
      if (a == null || b == null) continue;
      events
        ..add((a, 1, i))
        ..add((b, b == a || startsFirst ? 2 : 0, i));
    }
    events.sort((x, y) => x.$1 != y.$1
        ? x.$1.compareTo(y.$1)
        : x.$2 != y.$2
            ? x.$2.compareTo(y.$2)
            : x.$3.compareTo(y.$3));
    final open = <int>{};
    for (final (_, phase, i) in events) {
      if (phase == 1) {
        var n = 1;
        while (n <= 16 && open.contains(n)) {
          n++;
        }
        if (n <= 16) {
          numbers[i] = n;
          open.add(n);
        }
      } else {
        open.remove(numbers[i]);
      }
    }
    return numbers;
  }

  late final List<int> _hairpinNumbers = _spanNumbers(
      [for (final h in score.hairpins) (h.startId, h.endId)],
      startsFirst: true);
  late final List<int> _ottavaNumbers = _spanNumbers(
      [for (final o in score.ottavas) (o.startId, o.endId)],
      startsFirst: true);
  late final List<int> _glissNumbers =
      _spanNumbers([for (final g in score.glissandos) (g.startId, g.endId)]);
  late final List<int> _trillNumbers = _spanNumbers(
      [for (final t in score.trillExtensions) (t.startId, t.endId)]);
  late final List<int> _portNumbers =
      _spanNumbers([for (final p in score.portamentos) (p.startId, p.endId)]);

  late final Map<String, String> _glissStartsById = {
    for (var i = 0; i < score.glissandos.length; i++)
      score.glissandos[i].startId: '${_glissNumbers[i]}',
  };
  late final Map<String, (String, int?)> _trillStartsById = {
    for (var i = 0; i < score.trillExtensions.length; i++)
      score.trillExtensions[i].startId: (
        '${_trillNumbers[i]}',
        score.trillExtensions[i].auxiliaryAlter
      ),
  };
  late final Map<String, String> _trillStopsById = {
    for (var i = 0; i < score.trillExtensions.length; i++)
      score.trillExtensions[i].endId: '${_trillNumbers[i]}',
  };
  late final Map<String, String> _glissStopsById = {
    for (var i = 0; i < score.glissandos.length; i++)
      score.glissandos[i].endId: '${_glissNumbers[i]}',
  };
  // ⚠️ `<glissando>` and `<slide>` are DIFFERENT MusicXML elements, and the
  // model has both concepts. A glissando used to be written as `<slide>`,
  // which meant a real third-party `<glissando>` could not be read at all and
  // every real `<slide>` came back mis-modelled as a glissando.
  late final Set<String> _cueIds = score.cueNoteIds.toSet();
  late final Map<String, String> _portStartsById = {
    for (var i = 0; i < score.portamentos.length; i++)
      score.portamentos[i].startId: '${_portNumbers[i]}',
  };
  late final Map<String, String> _portStopsById = {
    for (var i = 0; i < score.portamentos.length; i++)
      score.portamentos[i].endId: '${_portNumbers[i]}',
  };

  void write() {
    var meter = score.timeSignature;
    for (var m = 0; m < score.measures.length; m++) {
      meter = score.measures[m].timeChange ?? meter;
      _writeMeasure(m, meter);
    }
  }

  void _writeMeasure(int index, TimeSignature? meter) {
    final measure = score.measures[index];
    // Pickups are number="0" implicit="yes" and are not counted; other
    // measures number sequentially from 1, a multi-measure rest counting
    // every bar it stands for and a bar's own `Measure.number` restarting the
    // count — exactly `Score.barNumberAt`.
    final number = score.barNumberAt(index) ?? 0;
    final implicit = measure.pickup ? ' implicit="yes"' : '';
    out.writeln('    <measure number="$number"$implicit>');

    var clef = measure.clefChange ?? (index == 0 ? score.clef : null);
    for (final change in measure.inlineClefs) {
      if (change.onset == Fraction.zero) clef = change.clef;
    }
    if (index == 0 ||
        clef != null ||
        measure.keyChange != null ||
        measure.timeChange != null ||
        measure.multiRest != null ||
        measure.measureRepeat != null) {
      out.writeln('      <attributes>');
      if (index == 0) out.writeln('        <divisions>$divisions</divisions>');
      final key = measure.keyChange ?? (index == 0 ? score.keySignature : null);
      if (key != null) {
        final custom = key.custom;
        if (custom != null) {
          // Non-traditional key signature: explicit key-step/key-alter pairs.
          out.writeln('        <key>');
          for (final acc in custom) {
            out.writeln(
                '          <key-step>${acc.step.name.toUpperCase()}</key-step>'
                '<key-alter>${acc.alter}</key-alter>');
          }
          out.writeln('        </key>');
        } else {
          out.writeln('        <key><fifths>${key.fifths}</fifths></key>');
        }
      }
      final time = index == 0 ? meter : measure.timeChange;
      if (time != null) {
        final timeSym = switch (time.symbol) {
          TimeSymbol.common => ' symbol="common"',
          TimeSymbol.cut => ' symbol="cut"',
          TimeSymbol.numeric => '',
        };
        final beatsText = time.components?.join('+') ?? '${time.beats}';
        final alt = time.alternate;
        final inter = alt == null
            ? ''
            : '<interchangeable>'
                '<beats>${alt.components?.join('+') ?? alt.beats}</beats>'
                '<beat-type>${alt.beatUnit}</beat-type></interchangeable>';
        out.writeln('        <time$timeSym><beats>$beatsText</beats>'
            '<beat-type>${time.beatUnit}</beat-type>$inter</time>');
      }
      if (clef != null) {
        out.writeln('        ${_clefXml(clef)}');
      }
      final transposition = index == 0 ? score.transposition : null;
      if (transposition != null) {
        final sign = transposition.down ? -1 : 1;
        final diatonic = (transposition.interval.number - 1) * sign;
        final chromatic = transposition.interval.semitones * sign;
        final octaveChange = transposition.octaves * sign;
        out.writeln('        <transpose>'
            '<diatonic>$diatonic</diatonic>'
            '<chromatic>$chromatic</chromatic>'
            '${octaveChange == 0 ? '' : '<octave-change>$octaveChange</octave-change>'}'
            '</transpose>');
      }
      if (measure.multiRest != null) {
        out.writeln('        <measure-style><multiple-rest>'
            '${measure.multiRest}</multiple-rest></measure-style>');
      }
      // The simile `%`. Its sibling `<multiple-rest>` has always been written;
      // this one never was, so `Measure.measureRepeat` was a channel nothing
      // could put on paper. `@slashes` is the number of bars it stands for.
      if (measure.measureRepeat != null) {
        out.writeln('        <measure-style><measure-repeat type="start" '
            'slashes="${measure.measureRepeat}">'
            '${measure.measureRepeat}</measure-repeat></measure-style>');
      }
      out.writeln('      </attributes>');
    }

    // A metronome mark: the initial tempo opens the first measure; a
    // `Measure.tempoChange` opens the measure it takes effect on.
    // Bar 1's own tempo change stands in when the score states no opening
    // tempo (the MEI reader puts it there); it was silently dropped.
    final tempo = measure.tempoChange ?? (index == 0 ? score.tempo : null);
    if (tempo != null) _writeTempo(tempo, Fraction.zero);
    for (final change in measure.inlineTempos) {
      _writeTempo(change.tempo, change.onset);
    }

    if (measure.startRepeat) {
      out.writeln('      <barline location="left">'
          '<repeat direction="forward"/></barline>');
    }
    // An ending over several bars opens on its first bar and stops on its
    // last (see the right barline below); a reader takes every bar between
    // as inside it.
    // `number` lists every pass ("1, 2"); text content is the printed label.
    final volta = measure.volta;
    final voltaNumber = measure.voltaPasses.join(', ');
    if (volta != null &&
        (index == 0 ||
            !score.measures[index - 1].voltaContinuesInto(measure))) {
      final text = measure.voltaText;
      final ending = text == null
          ? '<ending number="$voltaNumber" type="start"/>'
          : '<ending number="$voltaNumber" type="start">'
              '${_escape(text)}</ending>';
      out.writeln('      <barline location="left">$ending</barline>');
    }
    // A last ending left open (no closing hook) is a `discontinue`.
    final voltaStop = volta != null &&
            (index == score.measures.length - 1 ||
                !measure.voltaContinuesInto(score.measures[index + 1]))
        ? '<ending number="$voltaNumber" '
            'type="${measure.voltaOpenEnd ? 'discontinue' : 'stop'}"/>'
        : '';
    // Navigation targets (segno/coda) open the measure.
    final nav = measure.navigation;
    if (nav != null && nav.isTarget) {
      out.writeln('      <direction><direction-type>'
          '<${nav == NavigationMark.segno ? 'segno' : 'coda'}/>'
          '</direction-type></direction>');
    }

    // Route each voice ONLY its own tuplets (TupletSpan.voice, 0-based). Passing
    // the whole `measure.tuplets` to voice 1 stamped a voice-2/3/4 triplet onto
    // voice 1's notes at the same indices (whose <duration> is unscaled) while
    // the real voice-2 notes got none — corrupting BOTH voices' rhythm on
    // reopen. `tupletsForVoice` exists for exactly this.
    final barRestDivisions = _meterDurationInDivisions(meter);
    final barRest = '      <note><rest measure="yes"/>'
        '<duration>$barRestDivisions</duration><voice>1</voice></note>';
    final writesRest = measure.multiRest != null && measure.elements.isEmpty;
    if (writesRest) {
      out.writeln(barRest);
    }
    var cursor = _writeVoice(
        measure, measure.elements, '1', measure.tupletsForVoice(0),
        inlineClefs: measure.inlineClefs,
        startDivisions: writesRest ? barRestDivisions : 0,
        barRest: _barRestLength(measure, measure.elements, meter));
    // Rewind the actual amount written before starting each subsequent voice.
    for (final (elements, label, voiceIndex) in [
      (measure.voice2, '2', 1),
      (measure.voice3, '3', 2),
      (measure.voice4, '4', 3),
    ]) {
      if (elements.isEmpty) {
        _pendingTies.remove(label);
        continue;
      }
      _moveCursor(-cursor);
      cursor = _writeVoice(
          measure, elements, label, measure.tupletsForVoice(voiceIndex),
          barRest: _barRestLength(measure, elements, meter));
    }

    // Navigation instructions (D.C./D.S./To Coda/Fine) close the measure.
    if (nav != null && !nav.isTarget) {
      final sound = switch (nav) {
        NavigationMark.toCoda => '<sound tocoda="coda"/>',
        NavigationMark.daCapo ||
        NavigationMark.daCapoAlFine ||
        NavigationMark.daCapoAlCoda =>
          '<sound dacapo="yes"/>',
        NavigationMark.dalSegno ||
        NavigationMark.dalSegnoAlFine ||
        NavigationMark.dalSegnoAlCoda =>
          '<sound dalsegno="segno"/>',
        NavigationMark.fine => '<sound fine="yes"/>',
        _ => '',
      };
      // Only a return (D.C./D.S.) takes its repeats again.
      final withRepeats = score.repeatsOnReturn &&
              (sound.contains('dacapo') || sound.contains('dalsegno'))
          ? ' con rip.'
          : '';
      out.writeln('      <direction><direction-type><words>'
          '${_escape(SmuflGlyph.navigationLabel(nav)!)}$withRepeats'
          '</words></direction-type>$sound</direction>');
    }

    // MusicXML keeps every bar a `<multiple-rest>` covers: the style sits on
    // the first, and the rest follow as whole-bar rests. Writing only the
    // first made every other reader lose N-1 bars of silence.
    final covered = measure.multiRest ?? 1;
    for (var k = 1; k < covered; k++) {
      out.writeln('    </measure>');
      out.writeln('    <measure number="${number + k}">');
      out.writeln(barRest);
    }
    if (measure.endRepeat) {
      final times = switch (measure.repeatTimes) {
        final n? => ' times="$n"',
        null => '',
      };
      out.writeln('      <barline location="right">'
          '$voltaStop<repeat direction="backward"$times/></barline>');
    } else {
      final barStyle = switch (measure.barline) {
        BarlineStyle.normal => null,
        BarlineStyle.doubleBar => 'light-light',
        BarlineStyle.finalBar => 'light-heavy',
        BarlineStyle.heavy => 'heavy',
        BarlineStyle.dashed => 'dashed',
        BarlineStyle.dotted => 'dotted',
        BarlineStyle.tick => 'tick',
        BarlineStyle.short => 'short',
        BarlineStyle.reverseFinal => 'heavy-light',
        BarlineStyle.none => 'none',
      };
      if (barStyle != null || voltaStop.isNotEmpty) {
        out.writeln('      <barline location="right">'
            '${barStyle == null ? '' : '<bar-style>$barStyle</bar-style>'}'
            '$voltaStop</barline>');
      }
    }
    out.writeln('    </measure>');
  }

  int _meterDurationInDivisions(TimeSignature? meter) {
    final quarters = meter == null
        ? Fraction(4, 1)
        : _quarters(Fraction(meter.beats, meter.beatUnit));
    final d = quarters * Fraction(divisions, 1);
    return d.numerator ~/ d.denominator;
  }

  void _moveCursor(int delta) {
    if (delta == 0) return;
    final tag = delta > 0 ? 'forward' : 'backup';
    out.writeln('      <$tag><duration>${delta.abs()}</duration></$tag>');
  }

  void _writeTempo(Tempo tempo, Fraction onset) {
    final sound = _bpmStr(tempo.quarterBpm);
    final divisionsOffset = onset * Fraction(4 * divisions, 1);
    final offset = onset == Fraction.zero
        ? ''
        : '<offset sound="yes">${divisionsOffset.numerator}</offset>';
    if (!tempo.printed) {
      out.writeln(offset.isEmpty
          ? '      <sound tempo="$sound"/>'
          : '      <sound tempo="$sound">$offset</sound>');
      return;
    }
    final unit = _typeName(tempo.beatUnit);
    final dots = '<beat-unit-dot/>' * tempo.dots;
    out.writeln('      <direction placement="above"><direction-type>'
        '<metronome><beat-unit>$unit</beat-unit>$dots'
        '<per-minute>${_bpmStr(tempo.bpm)}</per-minute></metronome>'
        '</direction-type>$offset<sound tempo="$sound"/></direction>');
  }

  int _writeVoice(
    Measure measure,
    List<MusicElement> elements,
    String voice,
    List<TupletSpan> tuplets, {
    List<InlineClefChange> inlineClefs = const [],
    int startDivisions = 0,
    Fraction? barRest,
  }) {
    if (elements.isEmpty) _pendingTies.remove(voice);
    final pendingClefs = [
      for (final change in inlineClefs)
        if (change.onset > Fraction.zero)
          (
            at: (_quarters(change.onset) * Fraction(divisions, 1)).numerator,
            clef: change.clef
          ),
    ]..sort((a, b) => a.at.compareTo(b.at));
    final levels = _tupletLevels(tuplets);
    var elapsedDivisions = startDivisions;
    var clefIndex = 0;

    // Temporarily move to each clef's score position, then restore the cursor
    // for the next note or voice. A sustained note stays intact.
    void writeClefs({bool flush = false}) {
      var position = elapsedDivisions;
      while (clefIndex < pendingClefs.length &&
          (flush || pendingClefs[clefIndex].at <= elapsedDivisions)) {
        final change = pendingClefs[clefIndex++];
        _moveCursor(change.at - position);
        out.writeln('      <attributes>${_clefXml(change.clef)}</attributes>');
        position = change.at;
      }
      _moveCursor(elapsedDivisions - position);
    }

    for (var i = 0; i < elements.length; i++) {
      final element = elements[i];
      final previous = _pendingTies.remove(voice);
      if (element is NoteElement && element.hasOutgoingTie) {
        _pendingTies[voice] = element;
      }
      final id = element.id;
      writeClefs();
      // Every voice's tuplets scale its durations — voices 2–4 once wrote
      // the written value, so a triplet in a lower voice ran long and the
      // notes after it came back late.
      final wholeNotes = barRest ??
          measure.effectiveDurationAt(i, voice: int.parse(voice) - 1);
      final quarters = _quarters(wholeNotes);
      final scaled = quarters * Fraction(divisions, 1);
      final durationDivisions = scaled.numerator ~/ scaled.denominator;
      elapsedDivisions += durationDivisions;

      // Every span covering the note, outermost first: nested spans time it
      // by the product of their ratios, and each visible one draws its own
      // bracket (see [_tupletModification] and [_tupletMarks]).
      final spans = TupletSpan.outermostFirst([
        for (final t in tuplets)
          if (t.contains(i)) t
      ]);

      if (id != null) {
        for (final marking in _dynamicsById[id] ?? const <DynamicMarking>[]) {
          final placement = marking.above ? ' placement="above"' : '';
          final mark = switch (marking.text) {
            final text? => '<other-dynamics>${_escape(text)}</other-dynamics>',
            null => '<${marking.level.name}/>',
          };
          out.writeln('      <direction$placement><direction-type><dynamics>'
              '$mark</dynamics></direction-type>'
              '<voice>$voice</voice></direction>');
        }
        // ⚠️ `number` is REQUIRED to tell adjacent wedges apart. The reader
        // keys open wedges by it, so without one a note that ends one hairpin
        // and starts the next had its new start overwrite the old entry — the
        // first hairpin was lost and the second got the wrong end. Slurs have
        // numbered this way all along; wedges and octave shifts did not.
        for (var i = 0; i < score.hairpins.length; i++) {
          final hairpin = score.hairpins[i];
          if (hairpin.startId == id) {
            final type = hairpin.type == HairpinType.crescendo
                ? 'crescendo'
                : 'diminuendo';
            final placement = hairpin.above ? ' placement="above"' : '';
            out.writeln('      <direction$placement><direction-type>'
                '<wedge type="$type" number="${_hairpinNumbers[i]}"/>'
                '</direction-type><voice>$voice</voice></direction>');
          }
        }
        for (var i = 0; i < score.ottavas.length; i++) {
          final ottava = score.ottavas[i];
          if (ottava.startId == id) {
            out.writeln('      <direction><direction-type>'
                '<octave-shift type="${ottava.down ? 'up' : 'down'}" '
                'size="8" number="${_ottavaNumbers[i]}"/>'
                '</direction-type><voice>$voice</voice></direction>');
          }
        }
        for (final pedal in _pedals) {
          if (pedal.startId == id) {
            final change = _pedalChanges.contains(id);
            _writePedal(change ? 'change' : 'start', voice,
                line: change || _pedalChanges.contains(pedal.endId));
          }
        }
        final placedDiagrams = _diagramsById[id];
        final diagrams = placedDiagrams?.toList() ?? const <ChordDiagram>[];
        for (final chord in _chordSymbolsById[id] ?? const <ChordSymbol>[]) {
          out.write('      <harmony><root>'
              '<root-step>${chord.root.step.name.toUpperCase()}</root-step>');
          if (chord.root.alter != 0) {
            out.write('<root-alter>${chord.root.alter}</root-alter>');
          }
          out.write('</root><kind>${chord.quality.musicXmlKind}</kind>');
          final bass = chord.bass;
          if (bass != null) {
            out.write('<bass><bass-step>${bass.step.name.toUpperCase()}'
                '</bass-step>');
            if (bass.alter != 0) {
              out.write('<bass-alter>${bass.alter}</bass-alter>');
            }
            out.write('</bass>');
          }
          for (final d in chord.degrees) {
            out.write('<degree><degree-value>${d.value}</degree-value>'
                '<degree-alter>${d.alter}</degree-alter>'
                '<degree-type>${d.type.name}</degree-type></degree>');
          }
          if (chord.offset == Fraction.zero) {
            final index =
                diagrams.indexWhere((diagram) => diagram.name == null);
            if (index >= 0) _writeChordFrame(out, diagrams.removeAt(index));
          }
          // A chord between two notes: `<offset>` counts divisions from the
          // note the harmony stands before, and `sound` says the chord is
          // heard there too, not only drawn there.
          if (chord.offset != Fraction.zero) {
            final divs = chord.offset * Fraction(4 * divisions, 1);
            out.write('<offset sound="yes">${divs.numerator}</offset>');
          }
          out.writeln('</harmony>');
        }
        for (final diagram in diagrams) {
          final label = _escape(diagram.name ?? '');
          out.write(
              '      <harmony><function/><kind text="$label">none</kind>');
          _writeChordFrame(out, diagram);
          out.writeln('</harmony>');
        }
        for (final annotation in _annotationsById[id] ?? const <Annotation>[]) {
          final placement = annotation.placement == AnnotationPlacement.below
              ? 'below'
              : 'above';
          final style = '${annotation.italic ? ' font-style="italic"' : ''}'
              '${annotation.bold ? ' font-weight="bold"' : ''}';
          final tag = annotation.rehearsal ? 'rehearsal' : 'words';
          out.writeln('      <direction placement="$placement">'
              '<direction-type><$tag$style>'
              '${_escape(annotation.text)}</$tag></direction-type>'
              '<voice>$voice</voice></direction>');
        }
        final figuredBass = _figuredBassById[id];
        if (figuredBass != null) {
          out.write('      <figured-bass>');
          for (final figure in figuredBass.figures) {
            out.write(_figureXml(figure));
          }
          out.writeln('</figured-bass>');
        }
      }

      if (element is RestElement) {
        // A rest inside a tuplet needs the same <time-modification> and
        // start/stop notations a note gets. Without them a tuplet that OPENS on
        // a rest has no start, so the whole group is lost — and the loss is
        // silent, because the rest itself carries no pitch to go missing.
        final mod = _tupletModification(spans);
        final marks = _tupletMarks(spans, i, levels);
        final notations =
            marks.isEmpty ? '' : '<notations>${marks.join()}</notations>';
        // A spacer is a rest that prints nothing.
        final printObject = element.hidden ? ' print-object="no"' : '';
        if (barRest != null) {
          // A bar rest in a bar that is not four quarters long: its
          // duration is the bar's, and it has no note type of its own.
          out.writeln('      <note><rest measure="yes"/>'
              '<duration>$durationDivisions</duration>'
              '<voice>$voice</voice></note>');
        } else {
          out.writeln('      <note$printObject><rest/>'
              '<duration>$durationDivisions</duration>'
              '<voice>$voice</voice>${_typeAndDots(element.duration)}'
              '$mod$notations</note>');
        }
      } else if (element is NoteElement) {
        final slash =
            element.graceStyle == GraceStyle.acciaccatura ? 'yes' : 'no';
        for (var g = 0; g < element.graceNotes.length; g++) {
          // A grace tied into this note: `<tie>` says the principal does not
          // strike the pitch again, `<tied>` draws the tie.
          final tied = element.graceTiesInto(g);
          out.writeln('      <note><grace slash="$slash"/>'
              '${_pitchXml(element.graceNotes[g])}'
              '${tied ? '<tie type="start"/>' : ''}'
              '<type>eighth</type><voice>$voice</voice>'
              '${tied ? '<notations><tied type="start"/></notations>' : ''}'
              '</note>');
        }
        final tiedFromGrace = element.pitchesTiedFromGrace;
        final isCue = element.id != null && _cueIds.contains(element.id);
        final strings = _tabStringsById[id] ?? const <int>[];
        for (var p = 0; p < element.pitches.length; p++) {
          out.write(markIds && id != null
              ? '      <note><!--id:$id-->'
              : '      <note>');
          // `<cue/>` precedes `<chord/>` and the pitch in MusicXML's own
          // ordering. A cue note is a small-print reference to another part;
          // losing the flag turns it into a note the player is meant to play.
          if (isCue) out.write('<cue/>');
          if (p > 0) out.write('<chord/>');
          out.write(_pitchXml(element.pitches[p]));
          out.write('<duration>$durationDivisions</duration>');
          final pitch = element.pitches[p];
          final tiedIn = tiedFromGrace.contains(pitch) ||
              (previous?.tiesPitchToNext(pitch) ?? false);
          final tiedOut = element.tiesPitchToNext(pitch);
          if (tiedIn) out.write('<tie type="stop"/>');
          if (tiedOut) out.write('<tie type="start"/>');
          final tieMarks = [
            if (tiedIn) '<tied type="stop"/>',
            if (tiedOut) '<tied type="start"/>',
          ];
          out.write('<voice>$voice</voice>');
          out.write(_typeAndDots(element.duration));
          if (pitch.accidentalGlyph case final glyph?) {
            // A sign of its own (Sagittal, HEJI) cannot be inferred from the
            // alter, so it is always written.
            out.write(
                '<accidental smufl="${_escape(glyph)}">other</accidental>');
          } else if (element.showAccidental == true && p == 0) {
            final accidental = switch (pitch.microtone) {
              MicrotonalAccidental.halfFlat => 'quarter-flat',
              MicrotonalAccidental.halfSharp => 'quarter-sharp',
              MicrotonalAccidental.sesquiFlat => 'three-quarters-flat',
              MicrotonalAccidental.sesquiSharp => 'three-quarters-sharp',
              null => _accidentalName(pitch.alter),
            };
            out.write('<accidental>$accidental</accidental>');
          }
          out.write(_tupletModification(spans));
          // `<stem>` sits between `<time-modification>` and `<notehead>`.
          if (element.stemsDown case final down?) {
            out.write('<stem>${down ? 'down' : 'up'}</stem>');
          }
          final head = _noteheadName(element.noteheadForPitch(p));
          if (head != null) out.write('<notehead>$head</notehead>');
          if (_beamOf[id] case final beam? when p == 0) {
            final fan = switch (_fanOf[id]) {
              final f? when beam == 'begin' => ' fan="$f"',
              _ => '',
            };
            out.write('<beam number="1"$fan>$beam</beam>');
          }
          final technicalMarks = [
            ..._fingeringTags(element.fingeringsForPitch(p)),
            if (p < strings.length && strings[p] >= 0)
              '<string>${strings[p] + 1}</string>',
          ];
          if (p == 0) {
            out.write(_notationsXml(element, _tupletMarks(spans, i, levels),
                tieMarks: tieMarks, technicalMarks: technicalMarks));
          } else if (tieMarks.isNotEmpty || technicalMarks.isNotEmpty) {
            out.write('<notations>${tieMarks.join()}'
                '${_technicalXml(technicalMarks)}</notations>');
          }
          if (p == 0 && id != null) out.write(_lyricXml(id, voice));
          out.writeln('</note>');
        }
      }

      // Wedges/ottavas stop right after their end note (the importer
      // anchors a stop on the most recently read note).
      if (id != null) {
        for (var i = 0; i < score.hairpins.length; i++) {
          if (score.hairpins[i].endId == id) {
            out.writeln('      <direction><direction-type>'
                '<wedge type="stop" number="${_hairpinNumbers[i]}"/>'
                '</direction-type><voice>$voice</voice></direction>');
          }
        }
        for (var i = 0; i < score.ottavas.length; i++) {
          if (score.ottavas[i].endId == id) {
            out.writeln('      <direction><direction-type>'
                '<octave-shift type="stop" size="8" number="${_ottavaNumbers[i]}"/>'
                '</direction-type><voice>$voice</voice></direction>');
          }
        }
        for (final pedal in _pedals) {
          if (pedal.endId == id &&
              (pedal.startId == pedal.endId || !_pedalChanges.contains(id))) {
            _writePedal('stop', voice,
                line: _pedalChanges.contains(pedal.startId));
          }
        }
      }
    }
    writeClefs(flush: true);
    return elapsedDivisions;
  }

  /// The `<time-modification>` for a note inside [spans] (outermost first):
  /// the product of their ratios, as MusicXML times a note by its total
  /// modification; empty outside every span.
  static String _tupletModification(List<TupletSpan> spans) {
    if (spans.isEmpty) return '';
    var actual = 1, normal = 1;
    for (final t in spans) {
      actual *= t.actual;
      normal *= t.normal;
    }
    return '<time-modification><actual-notes>$actual</actual-notes>'
        '<normal-notes>$normal</normal-notes></time-modification>';
  }

  /// The bracket level of each visible span in [tuplets]: 1 for one inside no
  /// other visible span, 2 for one nested in a level-1 span, and so on. A
  /// hidden span draws no bracket and takes no level.
  static Map<TupletSpan, int> _tupletLevels(List<TupletSpan> tuplets) {
    final ordered = TupletSpan.outermostFirst(tuplets.where((t) => !t.hidden));
    final levels = <TupletSpan, int>{};
    for (var k = 0; k < ordered.length; k++) {
      final span = ordered[k];
      var level = 1;
      for (var j = 0; j < k; j++) {
        final outer = ordered[j];
        if (outer.startIndex <= span.startIndex &&
            span.endIndex <= outer.endIndex) {
          level = max(level, levels[outer]! + 1);
        }
      }
      levels[span] = level;
    }
    return levels;
  }

  /// The `<tuplet>` starts and stops a note at [index] carries: a start for
  /// each visible span opening on it (outermost first), a stop for each
  /// closing on it (innermost first). A hidden span is a bare
  /// `<time-modification>` and draws nothing.
  ///
  /// A lone bracket is written as it always was. Nested ones are numbered by
  /// level, and each states its own ratio in `<tuplet-actual>` and
  /// `<tuplet-normal>`, since the note's `<time-modification>` is now the
  /// product of all of them.
  static List<String> _tupletMarks(
      List<TupletSpan> spans, int index, Map<TupletSpan, int> levels) {
    final nested = spans.length > 1;
    String mark(TupletSpan t, String type) {
      if (!nested) return '<tuplet type="$type"/>';
      final level = levels[t] ?? 1;
      final number = level == 1 ? '' : ' number="$level"';
      if (type == 'stop') return '<tuplet type="stop"$number/>';
      return '<tuplet type="start"$number>'
          '<tuplet-actual><tuplet-number>${t.actual}</tuplet-number>'
          '</tuplet-actual><tuplet-normal><tuplet-number>${t.normal}'
          '</tuplet-number></tuplet-normal></tuplet>';
    }

    return [
      for (final t in spans)
        if (!t.hidden && t.startIndex == index) mark(t, 'start'),
      for (final t in spans.reversed)
        if (!t.hidden && t.endIndex == index) mark(t, 'stop'),
    ];
  }

  String _notationsXml(NoteElement element, List<String> tupletMarks,
      {required List<String> tieMarks, required List<String> technicalMarks}) {
    final parts = [...tieMarks];
    final id = element.id;
    if (id != null) {
      for (final (type, number, side) in _slurMarksById[id] ?? const []) {
        parts.add('<slur type="$type" number="$number"$side/>');
      }
      final gStart = _glissStartsById[id];
      if (gStart != null) {
        parts.add('<glissando type="start" line-type="wavy" '
            'number="$gStart"/>');
      }
      final gStop = _glissStopsById[id];
      if (gStop != null) parts.add('<glissando type="stop" number="$gStop"/>');
      final pStart = _portStartsById[id];
      if (pStart != null) {
        parts.add('<slide type="start" line-type="solid" number="$pStart"/>');
      }
      final pStop = _portStopsById[id];
      if (pStop != null) parts.add('<slide type="stop" number="$pStop"/>');
      final lv = _laissezVibrerById[id];
      if (lv != null) {
        final orient = lv.down == null
            ? ''
            : ' orientation="'
                '${lv.down! ? 'under' : 'over'}"';
        parts.add('<tied type="let-ring"$orient/>');
      }
    }
    parts.addAll(tupletMarks);
    if (element.articulations.contains(Articulation.fermata)) {
      parts.add('<fermata/>');
    }
    final wavyStart = id == null ? null : _trillStartsById[id];
    final auxiliary = element.ornament?.trillAccidentalAlter;
    final ornamentTag = switch (element.ornament) {
      Ornament.trill ||
      Ornament.trillSharp ||
      Ornament.trillFlat ||
      Ornament.trillNatural =>
        wavyStart == null
            ? '<trill-mark/>${_trillAccidentalMark(auxiliary)}'
            : '',
      Ornament.shortTrill => '<inverted-mordent/>',
      Ornament.mordent => '<mordent/>',
      Ornament.turn => '<turn/>',
      Ornament.invertedTurn => '<inverted-turn/>',
      Ornament.schleifer => '<schleifer/>',
      Ornament.haydn => '<haydn/>',
      Ornament.verticalTurn => '<vertical-turn/>',
      null => '',
    };
    // Flutter-tonguing is its strokes, named by `<other-technical>`.
    final strokes = element.tremolo ?? (element.flutterTongue ? 3 : null);
    final tremoloTag =
        strokes == null ? '' : '<tremolo type="single">$strokes</tremolo>';
    // Extended-trill wavy lines (a trill-mark + wavy-line start on the first
    // note, a wavy-line stop on the last).
    final wavyTag = StringBuffer();
    if (wavyStart case (final number, final alter)) {
      wavyTag.write('<trill-mark/>${_trillAccidentalMark(alter ?? auxiliary)}'
          '<wavy-line type="start" number="$number"/>');
    }
    final wavyStop = id == null ? null : _trillStopsById[id];
    if (wavyStop != null) {
      wavyTag.write('<wavy-line type="stop" number="$wavyStop"/>');
    }
    if (ornamentTag.isNotEmpty || tremoloTag.isNotEmpty || wavyTag.isNotEmpty) {
      parts.add('<ornaments>$ornamentTag$tremoloTag$wavyTag</ornaments>');
    }
    final jazz = id == null ? null : _jazzById[id];
    final marks = <String>[
      if (element.articulations.contains(Articulation.staccato)) '<staccato/>',
      if (element.articulations.contains(Articulation.tenuto)) '<tenuto/>',
      if (element.articulations.contains(Articulation.accent)) '<accent/>',
      if (element.articulations.contains(Articulation.marcato))
        '<strong-accent/>',
      if (element.articulations.contains(Articulation.staccatissimo))
        '<staccatissimo/>',
      // MusicXML files it under <articulations>, which is why the model does
      // too rather than giving it a class of its own.
      if (element.articulations.contains(Articulation.breath)) '<breath-mark/>',
      if (element.articulations.contains(Articulation.spiccato)) '<spiccato/>',
      if (element.articulations.contains(Articulation.stress)) '<stress/>',
      if (element.articulations.contains(Articulation.unstress)) '<unstress/>',
      if (element.articulations.contains(Articulation.softAccent))
        '<soft-accent/>',
      if (jazz == JazzArticulation.scoop) '<scoop/>',
      if (jazz == JazzArticulation.plop) '<plop/>',
      if (jazz == JazzArticulation.doit) '<doit/>',
      if (jazz == JazzArticulation.fall) '<falloff/>',
      if (id != null && _breathById[id] == BreathSymbol.comma) '<breath-mark/>',
      if (id != null && _breathById[id] == BreathSymbol.caesura) '<caesura/>',
    ];
    if (marks.isNotEmpty) {
      parts.add('<articulations>${marks.join()}</articulations>');
    }
    // <technical>: bow direction, fingering and string position.
    final technical = <String>[
      if (element.articulations.contains(Articulation.upBow)) '<up-bow/>',
      if (element.articulations.contains(Articulation.downBow)) '<down-bow/>',
      if (element.articulations.contains(Articulation.snapPizzicato))
        '<snap-pizzicato/>',
      if (element.articulations.contains(Articulation.stopped)) '<stopped/>',
      if (element.articulations.contains(Articulation.open)) '<open/>',
      if (element.articulations.contains(Articulation.harmonic))
        '<harmonic><natural/></harmonic>',
      if (element.articulations.contains(Articulation.doubleTongue))
        '<double-tongue/>',
      if (element.articulations.contains(Articulation.tripleTongue))
        '<triple-tongue/>',
      if (element.flutterTongue) '<other-technical>flz.</other-technical>',
      ...technicalMarks,
    ];
    if (technical.isNotEmpty) parts.add(_technicalXml(technical));
    if (element.arpeggio != null) {
      parts.add('<arpeggiate direction="${element.arpeggio!.name}"/>');
    }
    return parts.isEmpty ? '' : '<notations>${parts.join()}</notations>';
  }

  List<String> _fingeringTags(List<int> fingers) => [
        for (final finger in fingers)
          '<fingering>${finger == kFingeringThumb ? 'T' : finger}</fingering>',
      ];

  String _technicalXml(List<String> marks) =>
      marks.isEmpty ? '' : '<technical>${marks.join()}</technical>';

  // A hyphen joins adjacent syllables in the same part, voice and verse.
  final _unfinishedWords = <(String, int)>{};

  String _lyricXml(String id, String voice) {
    final lyrics = _lyricsById[id];
    if (lyrics == null) return '';
    // Syllables in the same verse on this one note are an elision group — one
    // <lyric> with the texts separated by <elision>.
    final byVerse = <int, List<Lyric>>{};
    for (final l in lyrics) {
      (byVerse[l.verse] ??= []).add(l);
    }
    final out = StringBuffer();
    for (final verse in byVerse.keys.toList()..sort()) {
      final syllables = byVerse[verse]!;
      // The group's hyphen leads on from it: the reader gives it to the last
      // syllable, but two lyrics of one verse on a note may carry it on any.
      final row = (voice, verse);
      final previous = _unfinishedWords.remove(row);
      final next = syllables.any((l) => l.hyphenToNext);
      if (next) _unfinishedWords.add(row);
      final syllabic = switch ((previous, next)) {
        (true, true) => 'middle',
        (true, false) => 'end',
        (false, true) => 'begin',
        (false, false) => 'single'
      };
      final extend = syllables.last.extender ? '<extend/>' : '';
      out.write('<lyric number="$verse"><syllabic>$syllabic</syllabic>');
      for (var i = 0; i < syllables.length; i++) {
        if (i > 0) out.write('<elision>‿</elision>');
        out.write('<text>${_escape(syllables[i].text)}</text>');
      }
      out.write('$extend</lyric>');
    }
    return out.toString();
  }

  static String _pitchXml(Pitch pitch) {
    // A microtonal accidental writes its quarter tones (-0.5, 1.5, …), and a
    // fine offset its cents as decimals (-0.14).
    final cents = pitch.alter * 100 + pitch.centsOffset;
    final alter = cents == 0
        ? ''
        : '<alter>${cents % 100 == 0 ? cents ~/ 100 : cents / 100}</alter>';
    return '<pitch><step>${pitch.step.name.toUpperCase()}</step>$alter'
        '<octave>${pitch.octave}</octave></pitch>';
  }

  static String _typeAndDots(NoteDuration duration) {
    const names = {
      DurationBase.breve: 'breve',
      DurationBase.whole: 'whole',
      DurationBase.half: 'half',
      DurationBase.quarter: 'quarter',
      DurationBase.eighth: 'eighth',
      DurationBase.sixteenth: '16th',
      DurationBase.thirtySecond: '32nd',
      DurationBase.sixtyFourth: '64th',
      DurationBase.oneHundredTwentyEighth: '128th',
      DurationBase.twoHundredFiftySixth: '256th',
      DurationBase.fiveHundredTwelfth: '512th',
      DurationBase.oneThousandTwentyFourth: '1024th',
      DurationBase.long: 'long',
      DurationBase.maxima: 'maxima',
    };
    return '<type>${names[duration.base]}</type>${'<dot/>' * duration.dots}';
  }

  // A figured-bass figure string → <figure> with a leading-accidental prefix,
  // the digits as <figure-number>, and a trailing +/accidental as <suffix>.
  static const _figAccidental = {
    '#': 'sharp',
    '♯': 'sharp',
    'b': 'flat',
    '♭': 'flat',
    'n': 'natural',
    '♮': 'natural',
  };
  static void _writeChordFrame(StringBuffer out, ChordDiagram diagram) {
    final size = diagram.frets.length;
    final (first, last) = diagram.barreStrings ?? (0, size - 1);
    final barre = diagram.barreFret;
    final hasBarre = barre != null &&
        barre > 0 &&
        first >= 0 &&
        first < last &&
        last < size &&
        diagram.frets[first] == barre &&
        diagram.frets[last] == barre;
    out.write('<frame unplayed="x"><frame-strings>$size</frame-strings>'
        '<frame-frets>${diagram.fretSpan}</frame-frets>'
        '<first-fret>${diagram.baseFret}</first-fret>');
    final fingers = diagram.fingers ?? const <int?>[];
    for (var index = size - 1; index >= 0; index--) {
      final fret = diagram.frets[index];
      if (fret < 0) continue;
      out.write('<frame-note><string>${index + 1}</string><fret>$fret</fret>');
      final finger = index < fingers.length ? fingers[index] : null;
      if (finger != null) out.write('<fingering>$finger</fingering>');
      if (hasBarre && (index == first || index == last)) {
        final type = index == last ? 'start' : 'stop';
        out.write('<barre type="$type"/>');
      }
      out.write('</frame-note>');
    }
    out.write('</frame>');
  }

  static String _figureXml(String figure) {
    if (figure.isEmpty) return '<figure/>';
    final hasExtension = figure.endsWith('_');
    final buf = StringBuffer('<figure>');
    var rest = hasExtension ? figure.substring(0, figure.length - 1) : figure;
    final prefix = _figAccidental[rest.isEmpty ? '' : rest[0]];
    if (prefix != null) {
      buf.write('<prefix>$prefix</prefix>');
      rest = rest.substring(1);
    }
    String? suffix;
    if (rest.contains(r'\')) {
      // A slashed (raised) digit round-trips as MusicXML <suffix>slash</suffix>.
      suffix = 'slash';
      rest = rest.replaceAll(r'\', '');
    } else if (rest.isNotEmpty) {
      final last = rest[rest.length - 1];
      if (last == '+') {
        suffix = 'sharp';
        rest = rest.substring(0, rest.length - 1);
      } else if (_figAccidental.containsKey(last)) {
        suffix = _figAccidental[last];
        rest = rest.substring(0, rest.length - 1);
      }
    }
    final number = rest.replaceAll(RegExp(r'[^0-9]'), '');
    if (number.isNotEmpty) buf.write('<figure-number>$number</figure-number>');
    if (suffix != null) buf.write('<suffix>$suffix</suffix>');
    if (hasExtension) buf.write('<extend/>');
    return (buf..write('</figure>')).toString();
  }

  static String? _noteheadName(NoteheadShape shape) => switch (shape) {
        NoteheadShape.normal => null,
        NoteheadShape.x => 'x',
        NoteheadShape.diamond => 'diamond',
        NoteheadShape.triangleUp => 'triangle',
        NoteheadShape.slash => 'slash',
        NoteheadShape.circleX => 'circle-x',
      };

  static String _trillAccidentalMark(int? alter) => alter == null
      ? ''
      : '<accidental-mark placement="above">${_accidentalName(alter)}'
          '</accidental-mark>';

  static String _accidentalName(int alter) => switch (alter) {
        2 => 'double-sharp',
        1 => 'sharp',
        -1 => 'flat',
        -2 => 'flat-flat',
        _ => 'natural',
      };
}
