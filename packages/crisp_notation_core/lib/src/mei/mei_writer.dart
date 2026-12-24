/// MEI (Music Encoding Initiative) export: [Score] → an `<mei>` document, a
/// **subset** codec that round-trips through `scoreFromMei`.
///
/// MEI is the open, standards-body XML for notation used across digital
/// musicology (Verovio, music21). Covered subset: clef (with mid-score
/// changes), key and time signatures (numeric + common/cut + additive),
/// measures, notes/chords, rests, durations (breve…64th with dots), two
/// voices (layers), ties, pickup measures, articulations (`@artic`/`@fermata`)
/// and ornaments (`<trill>`/`<mordent>`/`<turn>` control events). Pitch
/// spelling round-trips via gestural accidentals (`accid.ges`). Slurs
/// (`<slur>`), dynamics (`<dynam>`), tuplets (`<tuplet>`), lyrics
/// (`<verse>/<syl>`), repeats/voltas (`@left/@right` + `<ending>`), navigation
/// (`<repeatMark>`), single-note tremolo (`@stem.mod`) and stated, feathered
/// and slanted beams (`<beam>`, `<beamSpan>`) round-trip. Pure Dart
/// (web-safe).
library;

import 'dart:math' as math;

import '../internal/volta.dart';
import '../layout/multi_part.dart';
import '../model/element.dart';
import '../model/measure.dart';
import '../model/page_setup.dart';
import '../model/score.dart';
import '../smufl/glyph_names.dart';
import '../theory/chord_name.dart';
import '../theory/clef.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';
import '../theory/key_signature.dart';
import '../theory/pitch.dart';
import '../theory/tempo.dart';
import '../theory/time_signature.dart';
import 'mei_timing.dart';

const _meiNs = 'http://www.music-encoding.org/ns/mei';

/// MEI `@dur` value for each undotted [DurationBase].
const _durValues = {
  DurationBase.maxima: 'maxima',
  DurationBase.long: 'long',
  DurationBase.breve: 'breve',
  DurationBase.whole: '1',
  DurationBase.half: '2',
  DurationBase.quarter: '4',
  DurationBase.eighth: '8',
  DurationBase.sixteenth: '16',
  DurationBase.thirtySecond: '32',
  DurationBase.sixtyFourth: '64',
  // MEI's @dur runs on to 2048; without these a 128th fell out of the map and
  // was written with no duration at all, which reads back as a whole note.
  DurationBase.oneHundredTwentyEighth: '128',
  DurationBase.twoHundredFiftySixth: '256',
  DurationBase.fiveHundredTwelfth: '512',
  DurationBase.oneThousandTwentyFourth: '1024',
};

/// Accidental code per alteration (written `@accid` / gestural `@accid.ges`).
const _accidCodes = {2: 'x', 1: 's', 0: 'n', -1: 'f', -2: 'ff'};

/// The (shape, line, dis, disPlace) of a clef for MEI's clef attributes.
(String, int, int?, String?) _clefParts(Clef clef) => switch (clef) {
      Clef.treble => ('G', 2, null, null),
      Clef.bass => ('F', 4, null, null),
      Clef.alto => ('C', 3, null, null),
      Clef.tenor => ('C', 4, null, null),
      Clef.treble8va => ('G', 2, 8, 'above'),
      Clef.treble8vb => ('G', 2, 8, 'below'),
      Clef.bass8vb => ('F', 4, 8, 'below'),
      Clef.frenchViolin => ('G', 1, null, null),
      Clef.soprano => ('C', 1, null, null),
      Clef.mezzoSoprano => ('C', 2, null, null),
      Clef.baritone => ('F', 3, null, null),
      Clef.subbass => ('F', 5, null, null),
      Clef.percussion => ('perc', 3, null, null),
    };

/// MEI `@keysig`/`@sig` string for [key]: `0`, `2s`, `3f`.
String meiKeySig(KeySignature key) => key.fifths == 0
    ? '0'
    : key.fifths > 0
        ? '${key.fifths}s'
        : '${-key.fifths}f';

/// Serializes [score] as a single-staff MEI document. [title] fills the
/// header. Round-trips through `scoreFromMei` for the data the subset shares.
String scoreToMei(Score score, {String title = 'Music'}) {
  final meta = score.metadata;
  final resp = StringBuffer();
  if (meta.composer != null) {
    resp.write('<persName role="composer">${_escape(meta.composer!)}'
        '</persName>');
  }
  if (meta.lyricist != null) {
    resp.write('<persName role="lyricist">${_escape(meta.lyricist!)}'
        '</persName>');
  }
  final titleStmt = '<title>${_escape(meta.title ?? title)}</title>'
      '${resp.isEmpty ? '' : '<respStmt>$resp</respStmt>'}';
  final pubStmt = meta.copyright == null
      ? '<pubStmt/>'
      : '<pubStmt><availability>${_escape(meta.copyright!)}</availability>'
          '</pubStmt>';
  final out = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<mei xmlns="$_meiNs" meiversion="5.0">')
    ..writeln('  <meiHead><fileDesc><titleStmt>$titleStmt</titleStmt>'
        '$pubStmt</fileDesc></meiHead>')
    ..writeln('  <music><body><mdiv><score>');

  final diagrams = _chordDiagramControls([score]);
  // Leading scoreDef: key + meter on the scoreDef, clef on the staffDef.
  final (shape, line, dis, disPlace) = _clefParts(score.clef);
  final meterAttrs = score.timeSignature == null
      ? ''
      : ' ${_meterAttrs(score.timeSignature!, dotted: true)}';
  final mm = _tempoAttributes(score.tempo);
  out.writeln('    <scoreDef keysig="${meiKeySig(score.keySignature)}"'
      '$meterAttrs$mm${_pageAttributes(score.metadata.pageSetup)}>');
  final label = score.metadata.instrument == null
      ? ''
      : ' label="${_escape(score.metadata.instrument!)}"';
  out.writeln('      <staffGrp><staffDef n="1"$label lines="5" '
      'clef.shape="$shape" clef.line="$line"'
      '${dis == null ? '' : ' clef.dis="$dis" clef.dis.place="$disPlace"'}'
      '/></staffGrp>');
  out.write(diagrams.table);
  out.writeln('    </scoreDef>');
  out.writeln('    <section>');
  final sections = _repeatSections(score.measures);
  if (sections.expansion case final e?) out.writeln(e);

  // Lyrics are `<verse>/<syl>` children of their note, keyed by note id and
  // ordered by verse so stacked verses stay in reading order.
  final lyricsById = <String, List<Lyric>>{};
  for (final lyric in score.lyrics) {
    (lyricsById[lyric.elementId] ??= []).add(lyric);
  }
  for (final list in lyricsById.values) {
    list.sort((a, b) => a.verse.compareTo(b.verse));
  }

  final pedalControls = _pedalControls(score);
  final spans = _spanningControls(score);
  final harmony = _harmonyControls([score], score.measures.length);
  var meter = score.timeSignature;
  for (var m = 0; m < score.measures.length; m++) {
    if (sections.opens[m] case final id?) {
      out.writeln('      <section xml:id="$id">');
    }
    // A volta (1st/2nd ending) is an <ending n="…"> wrapping its measure(s).
    if (voltaStartsAt(score.measures, m)) {
      out.writeln(_endingTag(score.measures, m));
    }
    meter = score.measures[m].timeChange ?? meter;
    _writeMeasure(
        out,
        score,
        m,
        lyricsById,
        meter?.beatUnit ?? 4,
        pedalControls[m] ?? '',
        '${harmony[m] ?? ''}${diagrams.controls[m] ?? ''}',
        spans);
    if (voltaEndsAt(score.measures, m)) out.writeln('      </ending>');
    if (sections.closes.contains(m)) out.writeln('      </section>');
  }

  out
    ..writeln('    </section>')
    ..writeln('  </score></mdiv></body></music>')
    ..writeln('</mei>');
  return out.toString();
}

/// A [multiPart] score → a multi-staff MEI document: one `<staffDef>` and one
/// `<staff>` per part per measure, so an orchestral score keeps EVERY part
/// (unlike [scoreToMei], which writes a single staff). Round-trips through
/// `multiPartScoreFromMei`. Key/meter come from the first part; each part keeps
/// its own clef, and its element ids are part-prefixed so control events
/// (ornaments/slurs/dynamics) stay unique across staves. Repeats/voltas and
/// navigation are document-global in MEI, so they follow the first part. A
/// [MultiPartScore.crossStaffChords] link (a piano chord across two staves on
/// one stem) is written as one merged `<chord>` with `@staff` — see below.
String multiPartToMei(MultiPartScore multiPart,
    {String title = 'Music', List<String>? partNames}) {
  final parts = multiPart.parts;
  if (parts.isEmpty) {
    return scoreToMei(Score(clef: Clef.treble, measures: const []),
        title: title);
  }
  if (parts.length == 1) return scoreToMei(parts.first, title: title);

  // A piano chord across two staves on one stem (`CrossStaffChord`) is MEI's
  // `<chord>` with the OTHER half's notes added in, carrying `@staff` — see
  // `_rewriteCrossStaffChords` in the reader for the convention this mirrors.
  // The merged chord is written where the UPPER half lives; the lower half's
  // own position becomes a same-duration `<space>` so timing still lines up.
  final crossSources = {
    for (final chord in multiPart.crossStaffChords) ...[
      chord.upperId,
      chord.lowerId
    ],
  };
  final elementIndex = <String, (NoteElement, int, Map<Pitch, String>)>{};
  if (crossSources.isNotEmpty) {
    for (final (p, part) in parts.indexed) {
      for (final (m, measure) in part.measures.indexed) {
        for (var voice = 0; voice < 4; voice++) {
          for (final (i, element) in measure.voiceAt(voice).indexed) {
            if (element is NoteElement && crossSources.contains(element.id)) {
              final (before, after) =
                  _adjacentNotes(part.measures, m, voice, i);
              elementIndex[element.id!] =
                  (element, p + 1, _tieAttributes(element, before, after));
            }
          }
        }
      }
    }
  }
  final crossMerge = <String, (NoteElement, int, bool, Map<Pitch, String>)>{};
  final crossSuppress = <String>{};
  for (final c in multiPart.crossStaffChords) {
    final upper = elementIndex[c.upperId];
    final lower = elementIndex[c.lowerId];
    if (upper == null || lower == null) continue;
    crossMerge[c.upperId] = (lower.$1, lower.$2, c.stemsDown, lower.$3);
    crossSuppress.add(c.lowerId);
  }

  final lead = parts.first;
  final meta = lead.metadata;
  final resp = StringBuffer();
  if (meta.composer != null) {
    resp.write('<persName role="composer">${_escape(meta.composer!)}'
        '</persName>');
  }
  if (meta.lyricist != null) {
    resp.write('<persName role="lyricist">${_escape(meta.lyricist!)}'
        '</persName>');
  }
  final titleStmt = '<title>${_escape(meta.title ?? title)}</title>'
      '${resp.isEmpty ? '' : '<respStmt>$resp</respStmt>'}';
  final pubStmt = meta.copyright == null
      ? '<pubStmt/>'
      : '<pubStmt><availability>${_escape(meta.copyright!)}</availability>'
          '</pubStmt>';
  final out = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<mei xmlns="$_meiNs" meiversion="5.0">')
    ..writeln('  <meiHead><fileDesc><titleStmt>$titleStmt</titleStmt>'
        '$pubStmt</fileDesc></meiHead>')
    ..writeln('  <music><body><mdiv><score>');

  final diagrams =
      _chordDiagramControls(parts, prefixIds: true, suppressed: crossSuppress);
  final meterAttrs = lead.timeSignature == null
      ? ''
      : ' ${_meterAttrs(lead.timeSignature!, dotted: true)}';
  final mm = _tempoAttributes(lead.tempo);
  out.writeln('    <scoreDef keysig="${meiKeySig(lead.keySignature)}"'
      '$meterAttrs$mm${_pageAttributes(lead.metadata.pageSetup)}>');
  out.writeln('      <staffGrp>');
  for (var p = 0; p < parts.length; p++) {
    final (shape, line, dis, disPlace) = _clefParts(parts[p].clef);
    final name = (partNames != null && p < partNames.length)
        ? partNames[p]
        : parts[p].metadata.instrument;
    final label = name == null ? '' : ' label="${_escape(name)}"';
    out.writeln('        <staffDef n="${p + 1}"$label lines="5" '
        'clef.shape="$shape" clef.line="$line"'
        '${dis == null ? '' : ' clef.dis="$dis" clef.dis.place="$disPlace"'}/>');
  }
  out
    ..writeln('      </staffGrp>')
    ..write(diagrams.table)
    ..writeln('    </scoreDef>')
    ..writeln('    <section>');
  final sections = _repeatSections(lead.measures);
  if (sections.expansion case final e?) out.writeln(e);

  final lyricMaps = [for (final part in parts) _lyricsByIdOf(part)];
  final measureCount =
      parts.map((p) => p.measures.length).reduce((a, b) => a > b ? a : b);

  final pedalControls = [
    for (final (index, part) in parts.indexed)
      _pedalControls(part, prefix: 'p${index}_'),
  ];
  final spans = [
    for (final (index, part) in parts.indexed)
      _spanningControls(part, prefix: 'p${index}_', suppressed: crossSuppress),
  ];
  final harmony = _harmonyControls(parts, measureCount,
      prefixIds: true, suppressed: crossSuppress);
  var meter = lead.timeSignature;
  for (var m = 0; m < measureCount; m++) {
    final master = m < lead.measures.length ? lead.measures[m] : null;
    meter = master?.timeChange ?? meter;
    final endingOpens = master != null && voltaStartsAt(lead.measures, m);
    final endingCloses = master != null && voltaEndsAt(lead.measures, m);
    if (sections.opens[m] case final id?) {
      out.writeln('      <section xml:id="$id">');
    }
    if (endingOpens) out.writeln(_endingTag(lead.measures, m));
    final metcon = (master?.pickup ?? false) ? ' metcon="false"' : '';
    final number = lead.barNumberAt(m) ?? 0;
    final left = (master?.startRepeat ?? false) ? ' left="rptstart"' : '';
    final right = (master?.endRepeat ?? false) ? ' right="rptend"' : '';
    out.writeln('      <measure n="$number"$metcon$left$right>');

    for (var p = 0; p < parts.length; p++) {
      final measure =
          m < parts[p].measures.length ? parts[p].measures[m] : null;
      out.writeln('        <staff n="${p + 1}">');
      if (measure != null) {
        // Each voice gets ONLY its own spans. A TupletSpan addresses one
        // voice by index, so handing voice 1 the whole list stamps an inner
        // voice's triplet onto voice 1's notes — and since its endIndex is
        // usually out of range there, the group never closes and swallows the
        // rest of the layer. Inner voices used to get no spans at all, which
        // silently un-tripleted every one of their tuplets.
        _writeLayer(out, 1, parts[p].measures, _midChanges(measure),
            measureIndex: m,
            tuplets: measure.tupletsForVoice(0),
            lyricsById: lyricMaps[p],
            lvIds: {for (final l in parts[p].laissezVibrer) l.noteId},
            cueIds: parts[p].cueNoteIds.toSet(),
            inlineClefs: measure.inlineClefs,
            idPrefix: 'p${p}_',
            crossMerge: crossMerge,
            crossSuppress: crossSuppress,
            beamSource: parts[p]);
        for (final (n, voice) in [
          (2, measure.voice2),
          (3, measure.voice3),
          (4, measure.voice4),
        ]) {
          if (voice.isNotEmpty) {
            _writeLayer(out, n, parts[p].measures, '',
                measureIndex: m,
                tuplets: measure.tupletsForVoice(n - 1),
                lyricsById: lyricMaps[p],
                lvIds: {for (final l in parts[p].laissezVibrer) l.noteId},
                cueIds: parts[p].cueNoteIds.toSet(),
                idPrefix: 'p${p}_',
                crossMerge: crossMerge,
                crossSuppress: crossSuppress,
                beamSource: parts[p]);
          }
        }
      } else {
        out.writeln('          <layer n="1"/>'); // a shorter part rests here
      }
      out.writeln('        </staff>');
    }

    final controls = StringBuffer();
    for (var p = 0; p < parts.length; p++) {
      final measure =
          m < parts[p].measures.length ? parts[p].measures[m] : null;
      if (measure != null) {
        controls
            .write(_measureControls(parts[p], measure, m, 'p${p}_', spans[p]));
        controls.write(pedalControls[p][m] ?? '');
      }
    }
    controls.write(harmony[m] ?? '');
    controls.write(diagrams.controls[m] ?? '');
    if (master?.navigation != null) {
      controls.write('<repeatMark func="${master!.navigation!.name}"/>');
    }
    _writeTempos(
      controls,
      [
        for (final (p, part) in parts.indexed)
          if (m < part.measures.length) (part.measures[m], 'p${p}_'),
      ],
      meter?.beatUnit ?? 4,
      staff: 1,
      suppressed: crossSuppress,
    );
    if (controls.isNotEmpty) out.writeln('        $controls');
    out.writeln('      </measure>');
    if (endingCloses) out.writeln('      </ending>');
    if (sections.closes.contains(m)) out.writeln('      </section>');
  }

  out
    ..writeln('    </section>')
    ..writeln('  </score></mdiv></body></music>')
    ..writeln('</mei>');
  return out.toString();
}

/// Verse-sorted lyric syllables of [score] keyed by note id.
Map<String, List<Lyric>> _lyricsByIdOf(Score score) {
  final map = <String, List<Lyric>>{};
  for (final lyric in score.lyrics) {
    (map[lyric.elementId] ??= []).add(lyric);
  }
  for (final list in map.values) {
    list.sort((a, b) => a.verse.compareTo(b.verse));
  }
  return map;
}

/// The inline `<clef>/<keySig>/<meterSig>` prefix for a measure's mid-score
/// changes (opens layer 1).
String _midChanges(Measure measure) {
  final changes = StringBuffer();
  if (measure.clefChange != null) {
    final (shape, line, dis, disPlace) = _clefParts(measure.clefChange!);
    changes.write('<clef shape="$shape" line="$line"'
        '${dis == null ? '' : ' dis="$dis" dis.place="$disPlace"'}/>');
  }
  if (measure.keyChange != null) {
    changes.write('<keySig sig="${meiKeySig(measure.keyChange!)}"/>');
  }
  if (measure.timeChange != null) {
    changes.write(
        '<meterSig ${_meterAttrs(measure.timeChange!, dotted: false)}/>');
  }
  return changes.toString();
}

/// The ornament/slur/dynamic control events for one part's [measure] (navigation
/// is handled once at the document level). Note ids are [prefix]-qualified to
/// stay unique across staves.
String _measureControls(Score score, Measure measure, int index, String prefix,
    _SpanningControls spans) {
  final controls = StringBuffer();
  // An extended trill is ONE `<trill>` carrying `@endid`, not a separate span
  // element beside the ornament — emitting both would print the trill sign
  // twice. `_meiIdFor` yields `prefix + element.id`, the same id space the
  // other control events address a note in, so the two line up.
  for (final (voiceNum, voice) in [
    (1, measure.elements),
    (2, measure.voice2),
    (3, measure.voice3),
    (4, measure.voice4),
  ]) {
    for (var i = 0; i < voice.length; i++) {
      final element = voice[i];
      if (element is NoteElement && element.ornament != null) {
        final id = _meiIdFor(element, index, voiceNum, i, prefix: prefix);
        if (id != null) {
          controls.write(_ornamentEvent(element.ornament!, id,
              trillSpan: spans.trillSpans[id]));
        }
      }
    }
  }
  final measureIds = {
    for (final e in [
      ...measure.elements,
      ...measure.voice2,
      ...measure.voice3,
      ...measure.voice4,
    ])
      if (e.id != null) e.id!,
  };
  // Fingering is `<fing>`, a control event anchored to its note like the
  // others. MusicXML was the only format carrying it.
  for (final e in [
    ...measure.elements,
    ...measure.voice2,
    ...measure.voice3,
    ...measure.voice4,
  ]) {
    if (e is! NoteElement || e.fingerings.isEmpty || e.id == null) continue;
    if (!measureIds.contains(e.id)) continue;
    for (final f in e.fingerings) {
      controls.write('<fing startid="#$prefix${e.id}">${_fingText(f)}</fing>');
    }
  }
  for (final e in [
    ...measure.elements,
    ...measure.voice2,
    ...measure.voice3,
    ...measure.voice4,
  ]) {
    if (e is! NoteElement || e.arpeggio == null || e.id == null) continue;
    if (!measureIds.contains(e.id)) continue;
    controls.write('<arpeg startid="#$prefix${e.id}" '
        'order="${e.arpeggio == Arpeggio.down ? 'down' : 'up'}"/>');
  }
  _writeFiguredBass(controls, score, measureIds, prefix: prefix);
  for (final slur in score.slurs) {
    if (measureIds.contains(slur.startId)) {
      controls.write('<slur startid="#$prefix${slur.startId}" '
          'endid="#$prefix${slur.endId}"${_curvedir(slur)}/>');
    }
  }
  for (final dyn in score.dynamics) {
    if (measureIds.contains(dyn.elementId)) {
      controls.write(_dynamicControl(dyn, prefix));
    }
  }
  for (final h in score.hairpins) {
    if (measureIds.contains(h.startId)) {
      controls.write(_hairpinControl(h, prefix));
    }
  }
  // A breath is `<breath>`, a control event of its own — MEI has no @artic for
  // it, which is why the model files it under Articulation but the writer does
  // not go through the @artic table.
  for (final e in [
    ...measure.elements,
    ...measure.voice2,
    ...measure.voice3,
    ...measure.voice4,
  ]) {
    if (e is NoteElement &&
        e.id != null &&
        e.articulations.contains(Articulation.breath)) {
      controls.write('<breath startid="#$prefix${e.id}"/>');
    }
  }
  for (final a in score.annotations) {
    if (measureIds.contains(a.elementId)) {
      controls.write(_textControl(a, prefix));
    }
  }
  controls.write(spans.events[index] ?? '');
  return controls.toString();
}

String _meterAttrs(TimeSignature time, {required bool dotted}) {
  final count = time.components?.join('+') ?? '${time.beats}';
  final p = dotted ? 'meter.' : '';
  final sym = switch (time.symbol) {
    TimeSymbol.common => ' ${p}sym="common"',
    TimeSymbol.cut => ' ${p}sym="cut"',
    TimeSymbol.numeric => '',
  };
  return '${p}count="$count" ${p}unit="${time.beatUnit}"$sym';
}

void _writeMeasure(
    StringBuffer out,
    Score score,
    int index,
    Map<String, List<Lyric>> lyricsById,
    int beatUnit,
    String pedalControls,
    String harmony,
    _SpanningControls spans) {
  final measure = score.measures[index];
  final metcon = measure.pickup ? ' metcon="false"' : '';
  final number = score.barNumberAt(index) ?? 0;
  // Repeats are barline attributes on the measure itself — and so is the
  // barline STYLE, which shares `@right` with them. A repeat wins the slot:
  // `right="rptend"` says more than `right="dbl"`, and MEI has no way to say
  // both.
  final left = measure.startRepeat ? ' left="rptstart"' : '';
  final rightVal = measure.endRepeat ? 'rptend' : _meiBarline[measure.barline];
  final right = rightVal == null ? '' : ' right="$rightVal"';
  out.writeln('      <measure n="$number"$metcon$left$right>');
  out.writeln('        <staff n="1">');

  // Mid-score changes open layer 1 as inline clef/keySig/meterSig.
  final changes = StringBuffer();
  if (measure.clefChange != null) {
    final (shape, line, dis, disPlace) = _clefParts(measure.clefChange!);
    changes.write('<clef shape="$shape" line="$line"'
        '${dis == null ? '' : ' dis="$dis" dis.place="$disPlace"'}/>');
  }
  if (measure.keyChange != null) {
    changes.write('<keySig sig="${meiKeySig(measure.keyChange!)}"/>');
  }
  if (measure.timeChange != null) {
    changes.write('<meterSig ${_meterAttrs(measure.timeChange!, dotted: false)}'
        '/>');
  }

  _writeLayer(out, 1, score.measures, changes.toString(),
      measureIndex: index,
      tuplets: measure.tupletsForVoice(0),
      lyricsById: lyricsById,
      lvIds: {for (final l in score.laissezVibrer) l.noteId},
      cueIds: score.cueNoteIds.toSet(),
      inlineClefs: measure.inlineClefs,
      beamSource: score);
  for (final (n, voice) in [
    (2, measure.voice2),
    (3, measure.voice3),
    (4, measure.voice4),
  ]) {
    if (voice.isNotEmpty) {
      _writeLayer(out, n, score.measures, '',
          measureIndex: index,
          tuplets: measure.tupletsForVoice(n - 1),
          lyricsById: lyricsById,
          lvIds: {for (final l in score.laissezVibrer) l.noteId},
          cueIds: score.cueNoteIds.toSet(),
          beamSource: score);
    }
  }
  out.writeln('        </staff>');

  // Ornaments and slurs are control events anchored to a note by its xml:id.
  // A note that carries an ornament but no id of its own gets a deterministic
  // position-derived id (see _meiIdFor) — the same one _writeLayer stamps on
  // the <note> — so the ornament keeps its anchor instead of being dropped.
  final controls = StringBuffer();
  // An extended trill is ONE `<trill>` carrying `@endid`, not a separate span
  // element beside the ornament — emitting both would print the trill sign
  // twice. `_meiIdFor` yields `prefix + element.id`, the same id space the
  // other control events address a note in, so the two line up.
  for (final (voiceNum, voice) in [
    (1, measure.elements),
    (2, measure.voice2),
    (3, measure.voice3),
    (4, measure.voice4),
  ]) {
    for (var i = 0; i < voice.length; i++) {
      final element = voice[i];
      if (element is NoteElement && element.ornament != null) {
        final id = _meiIdFor(element, index, voiceNum, i);
        if (id != null) {
          controls.write(_ornamentEvent(element.ornament!, id,
              trillSpan: spans.trillSpans[id]));
        }
      }
    }
  }
  // A slur is emitted in the measure that holds its start note.
  final measureIds = {
    for (final e in [
      ...measure.elements,
      ...measure.voice2,
      ...measure.voice3,
      ...measure.voice4,
    ])
      if (e.id != null) e.id!,
  };
  // Fingering is `<fing>`, a control event anchored to its note like the
  // others. MusicXML was the only format carrying it.
  for (final e in [
    ...measure.elements,
    ...measure.voice2,
    ...measure.voice3,
    ...measure.voice4,
  ]) {
    if (e is! NoteElement || e.fingerings.isEmpty || e.id == null) continue;
    if (!measureIds.contains(e.id)) continue;
    for (final f in e.fingerings) {
      controls.write('<fing startid="#${e.id}">${_fingText(f)}</fing>');
    }
  }
  for (final e in [
    ...measure.elements,
    ...measure.voice2,
    ...measure.voice3,
    ...measure.voice4,
  ]) {
    if (e is! NoteElement || e.arpeggio == null || e.id == null) continue;
    if (!measureIds.contains(e.id)) continue;
    controls.write('<arpeg startid="#${e.id}" '
        'order="${e.arpeggio == Arpeggio.down ? 'down' : 'up'}"/>');
  }
  _writeFiguredBass(controls, score, measureIds);
  for (final slur in score.slurs) {
    if (measureIds.contains(slur.startId)) {
      controls.write('<slur startid="#${slur.startId}" '
          'endid="#${slur.endId}"${_curvedir(slur)}/>');
    }
  }
  // Dynamics are `<dynam>` control events anchored to their note by id, the
  // dynamic word (pp…fff, sf…) carried as the element's text.
  for (final dyn in score.dynamics) {
    if (measureIds.contains(dyn.elementId)) {
      controls.write(_dynamicControl(dyn, ''));
    }
  }
  for (final h in score.hairpins) {
    if (measureIds.contains(h.startId)) {
      controls.write(_hairpinControl(h, ''));
    }
  }
  // Same for the single-Score emitter — see the two-emitter warning above.
  for (final e in [
    ...measure.elements,
    ...measure.voice2,
    ...measure.voice3,
    ...measure.voice4,
  ]) {
    if (e is NoteElement &&
        e.id != null &&
        e.articulations.contains(Articulation.breath)) {
      controls.write('<breath startid="#${e.id}"/>');
    }
  }
  for (final a in score.annotations) {
    if (measureIds.contains(a.elementId)) {
      controls.write(_textControl(a, ''));
    }
  }
  controls.write(harmony);
  controls.write(spans.events[index] ?? '');
  controls.write(pedalControls);
  _writeTempos(controls, [(measure, '')], beatUnit);
  // A navigation mark (D.C., D.S., segno, coda, fine, …) is a measure-level
  // <repeatMark>; @func carries the model's own name so every variant (incl.
  // the compound al-fine/al-coda forms) round-trips exactly.
  if (measure.navigation != null) {
    controls.write('<repeatMark func="${measure.navigation!.name}"/>');
  }
  if (controls.isNotEmpty) out.writeln('        $controls');
  out.writeln('      </measure>');
}

void _writeFiguredBass(StringBuffer out, Score score, Set<String> measureIds,
    {String prefix = ''}) {
  for (final stack in score.figuredBass) {
    if (!measureIds.contains(stack.noteId)) continue;
    out.write('<harm startid="#${_escape('$prefix${stack.noteId}')}"><fb>');
    for (final figure in stack.figures) {
      if (figure == '_') {
        out.write('<f extender="true"/>');
      } else if (figure.endsWith('_')) {
        final text = _escape(figure.substring(0, figure.length - 1));
        out.write('<f extender="true">$text</f>');
      } else {
        out.write('<f>${_escape(figure)}</f>');
      }
    }
    out.write('</fb></harm>');
  }
}

({String table, Map<int, String> controls}) _chordDiagramControls(
    List<Score> parts,
    {bool prefixIds = false,
    Set<String> suppressed = const {}}) {
  if (parts.every((part) => part.chordDiagrams.isEmpty)) {
    return (table: '', controls: const {});
  }
  final reserved = <String>{};
  final anchors = <(int, String), int>{};
  for (final (staff, part) in parts.indexed) {
    final prefix = prefixIds ? 'p${staff}_' : '';
    final diagramIds = {
      for (final diagram in part.chordDiagrams) diagram.elementId
    };
    for (final (bar, measure) in part.measures.indexed) {
      for (var voice = 0; voice < 4; voice++) {
        for (final event in measure.voiceAt(voice)) {
          final id = event.id;
          if (id == null) continue;
          reserved.add('$prefix$id');
          if (diagramIds.contains(id) && !suppressed.contains(id)) {
            anchors[(staff, id)] = bar;
          }
        }
      }
    }
  }

  var nextId = 0;
  String newId() {
    var id = 'grid${nextId++}';
    while (reserved.contains(id)) {
      id = 'grid${nextId++}';
    }
    return id;
  }

  final table = StringBuffer();
  final definitions = <ChordDiagram, String>{};
  final controls = <int, StringBuffer>{};
  for (final (staff, part) in parts.indexed) {
    final prefix = prefixIds ? 'p${staff}_' : '';
    for (final placed in part.chordDiagrams) {
      final bar = anchors[(staff, placed.elementId)];
      if (bar == null || placed.diagram.frets.isEmpty) continue;
      final diagram = placed.diagram;
      final id = definitions.putIfAbsent(diagram, () {
        final id = newId();
        _writeChordDefinition(table, id, diagram, newId);
        return id;
      });
      final anchor = _escape('$prefix${placed.elementId}');
      final name = diagram.name;
      final label = name == null ? '' : ' label="${_escape(name)}"';
      (controls[bar] ??= StringBuffer()).write(
          '<harm startid="#$anchor" chordref="#$id" rendgrid="grid"$label/>');
    }
  }
  return (
    table:
        table.isEmpty ? '' : '      <chordTable>\n$table      </chordTable>\n',
    controls: controls.map((bar, value) => MapEntry(bar, value.toString())),
  );
}

void _writeChordDefinition(StringBuffer out, String id, ChordDiagram diagram,
    String Function() newId) {
  final (start, end) = diagram.barreStrings ?? (0, diagram.frets.length - 1);
  final fret = diagram.barreFret;
  final hasBarre = fret != null &&
      fret > 0 &&
      start >= 0 &&
      start < end &&
      end < diagram.frets.length;
  final startId = hasBarre ? newId() : null;
  final endId = hasBarre ? newId() : null;
  out.writeln('        <chordDef xml:id="$id" tab.pos="${diagram.baseFret}">');
  final fingers = diagram.fingers ?? const <int?>[];
  for (final (index, position) in diagram.frets.indexed) {
    final memberId = index == start
        ? startId
        : index == end
            ? endId
            : null;
    final idAttr = memberId == null ? '' : ' xml:id="$memberId"';
    final finger = index < fingers.length ? fingers[index] : null;
    final fingering = finger == null ? '' : ' tab.fing="$finger"';
    final stop =
        position < 0 ? 'tab.fing="x"' : 'tab.fret="$position"$fingering';
    out.writeln(
        '          <chordMember$idAttr tab.course="${index + 1}" $stop/>');
  }
  if (hasBarre) {
    out.writeln(
        '          <barre startid="#$startId" endid="#$endId" fret="$fret"/>');
  }
  out.writeln('        </chordDef>');
}

Map<int, String> _harmonyControls(List<Score> parts, int measureCount,
    {bool prefixIds = false, Set<String> suppressed = const {}}) {
  if (parts.every((part) => part.chordSymbols.isEmpty)) return const {};
  final chordIds = [
    for (final part in parts)
      {for (final chord in part.chordSymbols) chord.elementId},
  ];
  final anchors = <(int, String), ({int bar, int voice, Fraction onset})>{};
  final meters = List.filled(parts.length, parts.first.timeSignature);
  final starts = <Fraction>[];
  final layers =
      <(int, int), ({int beatUnit, Fraction end, Set<int> voices})>{};
  var start = Fraction.zero;
  for (var index = 0; index < measureCount; index++) {
    starts.add(start);
    var barLength = Fraction.zero;
    final lead = parts.first.measures;
    final pickup = index < lead.length && lead[index].pickup;
    for (final (staff, part) in parts.indexed) {
      if (index >= part.measures.length) continue;
      final measure = part.measures[index];
      final meter = meters[staff] = measure.timeChange ?? meters[staff];
      final capacity = measure.capacityGiven(meter);
      var staffLength = pickup && measure.actualDuration == null
          ? Fraction.zero
          : capacity ?? Fraction.zero;
      final voices = <int>{};
      for (var voice = 0; voice < 4; voice++) {
        final layer = measure.voiceAt(voice);
        if (layer.isNotEmpty) voices.add(voice);
        var onset = Fraction.zero;
        for (final (i, event) in layer.indexed) {
          final id = event.id;
          if (id != null && chordIds[staff].contains(id)) {
            anchors[(staff, id)] = (bar: index, voice: voice, onset: onset);
          }
          onset += meiEventDuration(measure, voice, i, capacity);
        }
        if (onset > staffLength) staffLength = onset;
      }
      layers[(index, staff)] =
          (beatUnit: meter?.beatUnit ?? 4, end: staffLength, voices: voices);
      if (staffLength > barLength) barLength = staffLength;
    }
    start += barLength;
  }

  // At a barline use the following measure's clock and beat unit.
  int barAt(Fraction time) {
    var low = 0;
    var high = starts.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (starts[mid] <= time) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low - 1;
  }

  final controls = <int, StringBuffer>{};
  for (final (staff, part) in parts.indexed) {
    final prefix = prefixIds ? 'p${staff}_' : '';
    for (final chord in part.chordSymbols) {
      final anchor = anchors[(staff, chord.elementId)];
      if (anchor == null) continue;
      var bar = anchor.bar;
      var position = 'startid="#${_escape('$prefix${chord.elementId}')}"';
      if (chord.offset != Fraction.zero) {
        final time = starts[bar] + anchor.onset + chord.offset;
        if (time >= Fraction.zero && time < start) {
          final target = barAt(time);
          final onset = time - starts[target];
          final layer = layers[(target, staff)];
          if (layer != null &&
              onset < layer.end &&
              layer.voices.contains(anchor.voice)) {
            final stamp = Fraction(1, 1) + onset * Fraction(layer.beatUnit, 1);
            bar = target;
            final eventId = _timestampScale % stamp.denominator == 0
                ? null
                : _harmonyAnchorAt(
                    part.measures[target], target, anchor.voice, onset,
                    prefix: prefix, suppressed: suppressed);
            position = eventId != null
                ? 'startid="#${_escape(eventId)}"'
                : 'staff="${staff + 1}" layer="${anchor.voice + 1}" '
                    'tstamp="${_beatText(stamp)}"';
          }
        }
      }
      var durationAttr = '';
      if (chord.duration case final duration? when duration >= Fraction.zero) {
        final beatUnit = layers[(bar, staff)]!.beatUnit;
        final beats = duration * Fraction(beatUnit, 1);
        durationAttr = ' dur.metrical="${_beatText(beats)}"';
      }
      (controls[bar] ??= StringBuffer()).write(
          '<harm $position$durationAttr>${_escape(chordName(chord))}</harm>');
    }
  }
  return controls.map((bar, value) => MapEntry(bar, value.toString()));
}

/// A recurring timestamp can round to the wrong side of an event boundary.
String? _harmonyAnchorAt(Measure measure, int bar, int voice, Fraction onset,
    {required String prefix, required Set<String> suppressed}) {
  var time = Fraction.zero;
  for (final (index, event) in measure.voiceAt(voice).indexed) {
    if (time == onset) {
      if (event is NoteElement && !suppressed.contains(event.id)) {
        return _meiIdFor(event, bar, voice + 1, index, prefix: prefix);
      }
      if (event case RestElement(:final id?)) {
        return '$prefix$id';
      }
      return null;
    }
    time += measure.effectiveDurationAt(index, voice: voice);
    if (time > onset) break;
  }
  return null;
}

Map<int, String> _pedalControls(Score score, {String prefix = ''}) {
  if (score.pedals.isEmpty) return const {};
  final locations = <String, (int, int, int)>{};
  for (final (bar, measure) in score.measures.indexed) {
    for (var voice = 0; voice < 4; voice++) {
      for (final (index, event) in measure.voiceAt(voice).indexed) {
        if (event.id case final id?) locations[id] = (bar, voice, index);
      }
    }
  }
  final starts = <String>{};
  final releases = <String>{};
  final singleNoteReleases = <String>{};
  final controls = <int, StringBuffer>{};
  for (final pedal in score.pedals.toSet()) {
    final start = locations[pedal.startId];
    final end = locations[pedal.endId];
    if (start == null || end == null || start.$1 > end.$1) continue;
    if (start.$2 != end.$2) {
      // The legacy spanning form also represents cross-layer references.
      (controls[start.$1] ??= StringBuffer())
          .write('<pedal startid="#$prefix${pedal.startId}" '
              'endid="#$prefix${pedal.endId}" dir="down"/>');
      continue;
    }
    if (start.$1 == end.$1 && start.$3 > end.$3) continue;
    starts.add(pedal.startId);
    if (pedal.startId == pedal.endId) {
      singleNoteReleases.add(pedal.endId);
    } else {
      releases.add(pedal.endId);
    }
  }
  for (final entry in locations.entries) {
    final id = entry.key;
    final bar = entry.value.$1;
    final retake = starts.contains(id) && releases.contains(id);
    void write(String dir) => (controls[bar] ??= StringBuffer())
        .write('<pedal startid="#$prefix$id" dir="$dir"/>');
    if (starts.contains(id)) write(retake ? 'bounce' : 'down');
    if (singleNoteReleases.contains(id) || (releases.contains(id) && !retake)) {
      write('up');
    }
  }
  return controls.map((bar, value) => MapEntry(bar, value.toString()));
}

String _tempoAttributes(Tempo? tempo) {
  if (tempo == null) return '';
  final midi = ' midi.bpm="${_bpm(tempo.quarterBpm)}"';
  if (!tempo.printed) return midi;
  return ' mm="${_bpm(tempo.bpm)}" mm.unit="${_durValues[tempo.beatUnit]}"'
      '${tempo.dots == 0 ? '' : ' mm.dots="${tempo.dots}"'}$midi';
}

const _timestampScale = 100000000;

String _beatText(Fraction stamp) =>
    stamp.toDouble().toStringAsFixed(8).replaceFirst(RegExp(r'\.?0+$'), '');

void _writeTempos(
    StringBuffer out, List<(Measure, String)> staves, int beatUnit,
    {int? staff, Set<String> suppressed = const {}}) {
  final tempos = {
    for (final (measure, _) in staves.reversed) ...{
      if (measure.tempoChange case final tempo?) Fraction.zero: tempo,
      for (final change in measure.inlineTempos)
        if (change.onset >= Fraction.zero) change.onset: change.tempo,
    },
  };
  if (tempos.isEmpty) return;
  final onsets = tempos.keys.toList()..sort();
  final anchors = <Fraction, String>{};
  // Recurring fractions (for example a tuplet subdivision) can use a note
  // reference to preserve their exact timing through MEI's decimal clock.
  final stamps = {
    for (final onset in onsets)
      onset: Fraction(1, 1) + onset * Fraction(beatUnit, 1),
  };
  if (stamps.values.any((stamp) => _timestampScale % stamp.denominator != 0)) {
    for (final (staffMeasure, prefix) in staves) {
      for (var voice = 0; voice < 4; voice++) {
        var onset = Fraction.zero;
        for (final (index, note) in staffMeasure.voiceAt(voice).indexed) {
          if (note case NoteElement(:final id?) when !suppressed.contains(id)) {
            anchors.putIfAbsent(onset, () => _escape('$prefix$id'));
          }
          onset += staffMeasure.effectiveDurationAt(index, voice: voice);
        }
      }
    }
  }
  for (final onset in onsets) {
    final tempo = tempos[onset]!;
    final stamp = stamps[onset]!;
    final anchor =
        _timestampScale % stamp.denominator == 0 ? null : anchors[onset];
    final position =
        anchor != null ? 'startid="#$anchor"' : 'tstamp="${_beatText(stamp)}"';
    final target = staff == null ? '' : ' staff="$staff"';
    out.write('<tempo $position$target${_tempoAttributes(tempo)}');
    if (!tempo.printed) {
      out.write('/>');
      continue;
    }
    final glyph = SmuflGlyph.metronomeNote(tempo.beatUnit);
    out.write('><symbol glyph.auth="smufl" glyph.name="$glyph"/>'
        '${'<symbol glyph.auth="smufl" glyph.name="metAugmentationDot"/>' * tempo.dots}'
        ' = ${_bpm(tempo.bpm)}</tempo>');
  }
}

/// The xml:id used to anchor a note's control events (its ornament). A note
/// keeps its own [NoteElement.id]; an ornamented note that lacks one is given a
/// deterministic, position-derived id (`o<measure>_<voice>_<index>`) so the
/// ornament still has a `startid` to point at — previously such notes silently
/// lost their ornament. Position is unique within a document, so these never
/// collide, and only ornamented notes get one (unornamented id-less notes stay
/// id-free, keeping the output minimal). Returns null when there is nothing to
/// anchor.
String? _meiIdFor(NoteElement e, int measure, int voice, int index,
    {String prefix = ''}) {
  final base =
      e.id ?? (e.ornament != null ? 'o${measure}_${voice}_$index' : null);
  return base == null ? null : '$prefix$base';
}

/// The `<verse>/<syl>` children for a note's [lyrics] (already verse-sorted).
/// `@con` carries the continuation to the next syllable: `d`=hyphen (word
/// continues), `u`=melisma extender, `b`=elision.
String _verses(List<Lyric>? lyrics) {
  if (lyrics == null || lyrics.isEmpty) return '';
  final out = StringBuffer();
  for (final l in lyrics) {
    final con = l.elidesToNext
        ? ' con="b"'
        : l.hyphenToNext
            ? ' con="d"'
            : l.extender
                ? ' con="u"'
                : '';
    out.write('<verse n="${l.verse}"><syl$con>${_escape(l.text)}</syl>'
        '</verse>');
  }
  return out.toString();
}

/// A `<trill>`/`<mordent>`/`<turn>` control event anchored to note [id].
///
String _ornamentEvent(Ornament ornament, String id, {_TrillSpan? trillSpan}) =>
    switch (ornament) {
      Ornament.trill ||
      Ornament.trillSharp ||
      Ornament.trillFlat ||
      Ornament.trillNatural =>
        '<trill startid="#$id"'
            '${trillSpan == null ? '' : ' endid="#${trillSpan.$1}"'}'
            '${_trillAccidental(trillSpan?.$2 ?? _ornamentAlter(ornament))}/>',
      Ornament.shortTrill => '<mordent form="upper" startid="#$id"/>',
      Ornament.mordent => '<mordent form="lower" startid="#$id"/>',
      Ornament.turn => '<turn startid="#$id"/>',
      Ornament.invertedTurn => '<turn form="lower" startid="#$id"/>',
      // MEI has no element of its own for these; the generic `<ornam>` names
      // the SMuFL glyph, which the reader maps back.
      Ornament.schleifer ||
      Ornament.haydn ||
      Ornament.verticalTurn =>
        '<ornam startid="#$id" glyph.auth="smufl" '
            'glyph.name="${SmuflGlyph.ornamentGlyph(ornament)}"/>',
    };

int? _ornamentAlter(Ornament ornament) => switch (ornament) {
      Ornament.trillSharp => 1,
      Ornament.trillFlat => -1,
      Ornament.trillNatural => 0,
      _ => null,
    };

String _trillAccidental(int? alter) =>
    alter == null ? '' : ' accidupper="${_accidCodes[alter]}"';

(MusicElement?, MusicElement?) _adjacentNotes(
    List<Measure> measures, int bar, int voice, int index) {
  final lane = measures[bar].voiceAt(voice);
  final previous = index > 0
      ? lane[index - 1]
      : bar > 0
          ? measures[bar - 1].voiceAt(voice).lastOrNull
          : null;
  final next = index + 1 < lane.length
      ? lane[index + 1]
      : bar + 1 < measures.length
          ? measures[bar + 1].voiceAt(voice).firstOrNull
          : null;
  return (previous, next);
}

Map<Pitch, String> _tieAttributes(
    NoteElement element, MusicElement? before, MusicElement? after) {
  final gracePitches =
      element.pitchesTiedFromGrace.map((p) => p.midiNumber).toSet();
  return {
    for (final pitch in element.pitches)
      pitch: switch ((
        (before is NoteElement && before.tiesPitchToNext(pitch)) ||
            gracePitches.contains(pitch.midiNumber),
        element.tiesPitchToNext(pitch) &&
            after is NoteElement &&
            after.pitches.contains(pitch),
      )) {
        (true, true) => ' tie="m"',
        (true, false) => ' tie="t"',
        (false, true) => ' tie="i"',
        (false, false) => '',
      },
  };
}

void _writeLayer(StringBuffer out, int n, List<Measure> measures, String prefix,
    {required int measureIndex,
    Map<String, List<Lyric>> lyricsById = const {},
    List<TupletSpan> tuplets = const [],
    Set<String> lvIds = const {},
    Set<String> cueIds = const {},
    List<InlineClefChange> inlineClefs = const [],
    String idPrefix = '',
    // A piano chord across two staves on one stem: `crossMerge[upperId]` is
    // the other half's (element, its staff number, the shared stem's
    // direction) to fold into the UPPER element's `<chord>`, and
    // `crossSuppress` holds every LOWER half's id — written as a same-
    // duration `<space>` instead, since its notes now live on the merged
    // chord. See `multiPartToMei`.
    Map<String, (NoteElement, int, bool, Map<Pitch, String>)> crossMerge =
        const {},
    Set<String> crossSuppress = const {},
    Score? beamSource}) {
  out.write('          <layer n="$n">$prefix');
  final elements = measures[measureIndex].voiceAt(n - 1);
  final beams = beamSource == null
      ? const <_LayerBeam>[]
      : _layerBeams(beamSource, elements, tuplets);
  // The containers open at this point, innermost last: each entry is the
  // closing tag. `<tuplet>`s and `<beam>`s nest (see [_layerBeams]), so the
  // ones ending at an element are always the innermost.
  final open = <String>[];
  // A MID-BAR clef is a `<clef>` INSIDE the layer at its own onset. The
  // measure-level ones ride the layer PREFIX (`_midChanges`), which is why
  // this needs its own pass rather than another entry there.
  // // ⚠️ REACHED-OR-PASSED, not an exact match. An inline clef's onset is a
  // position in the BAR, and it need not coincide with a boundary in THIS
  // voice — a piano score whose left hand crosses staves puts clefs at 3/8
  // and 1/8 while voice 1 holds longer notes. Requiring equality dropped 22
  // of 37 clef changes in one corpus file, identically in every format.
  final pendingClefs = [...inlineClefs]
    ..sort((a, b) => a.onset.compareTo(b.onset));
  var clefAt = Fraction.zero;
  for (var i = 0; i < elements.length; i++) {
    final element = elements[i];
    while (pendingClefs.isNotEmpty && !(clefAt < pendingClefs.first.onset)) {
      final ic = pendingClefs.removeAt(0);
      final (shape, line, dis, disPlace) = _clefParts(ic.clef);
      out.write('<clef shape="$shape" line="$line"'
          '${dis == null ? '' : ' dis="$dis" dis.place="$disPlace"'}/>');
    }
    clefAt =
        clefAt + measures[measureIndex].effectiveDurationAt(i, voice: n - 1);
    // Outermost first, so nested `<tuplet>`s nest in the document too. A
    // `<beam>` opens outside the tuplets it holds and inside the ones that
    // hold it; one over exactly a tuplet's notes goes inside it.
    final opening = <(int, String, String)>[]; // (last index, open, close)
    for (final t in TupletSpan.outermostFirst(tuplets)) {
      if (t.startIndex == i) {
        // A hidden span (LilyPond's `\scaleDurations`) is still a `<tuplet>`
        // — MEI's way to scale its notes — that draws neither bracket nor
        // number. The reader takes the two `false`s back as hidden.
        opening.add((
          math.min(t.endIndex, elements.length - 1),
          '<tuplet num="${t.actual}" numbase="${t.normal}"'
              '${t.hidden ? ' bracket.visible="false" num.visible="false"' : ''}'
              '>',
          '</tuplet>',
        ));
      }
    }
    for (final beam in beams) {
      if (beam.start != i) continue;
      final at = opening.indexWhere((o) => o.$1 < beam.end);
      final entry = (beam.end, '<beam${beam.attributes}>', '</beam>');
      if (at < 0) {
        opening.add(entry);
      } else {
        opening.insert(at, entry);
      }
    }
    for (final (_, tag, close) in opening) {
      out.write(tag);
      open.add(close);
    }
    if (element is RestElement) {
      // `<space>` is MEI's invisible rest.
      final id = element.id;
      final xmlId = id == null ? '' : 'xml:id="$idPrefix$id" ';
      out.write('<${element.hidden ? 'space' : 'rest'} '
          '$xmlId${_durAttrs(element.duration)}/>');
    } else if (element is NoteElement && crossSuppress.contains(element.id)) {
      // This half moved onto the other staff's merged chord; only its time
      // (for this layer's later onsets) still belongs here.
      out.write('<space ${_durAttrs(element.duration)}/>');
    } else if (element is NoteElement) {
      // Grace notes precede the principal note (MEI `<note grace="acc|unacc">`;
      // acc = appoggiatura, unacc = acciaccatura). No duration in the model, so
      // they are written as small eighths.
      if (element.graceNotes.isNotEmpty) {
        final g =
            element.graceStyle == GraceStyle.appoggiatura ? 'acc' : 'unacc';
        // A grace tied into the principal (NoteElement.graceTiesToMain)
        // opens a tie with `@tie="i"`; the principal's matching pitch closes
        // it below.
        for (var gi = 0; gi < element.graceNotes.length; gi++) {
          final tied = element.graceTiesInto(gi) ? ' tie="i"' : '';
          out.write('<note grace="$g" dur="8" '
              '${_pitchAttrs(element.graceNotes[gi], null)}$tied/>');
        }
      }
      final (before, after) = _adjacentNotes(measures, measureIndex, n - 1, i);
      final ties = _tieAttributes(element, before, after);
      final merge = element.id == null ? null : crossMerge[element.id];
      final commonTie = merge == null && ties.values.toSet().length == 1
          ? ties.values.first
          : '';
      final tiesOnNotes = commonTie.isEmpty;
      final artic = _articAttrs(element.articulations);
      // A single-note tremolo is N slashes through the stem (MEI @stem.mod);
      // flutter-tonguing the Z stroke, `z`, which carries no count.
      final trem = element.flutterTongue
          ? ' stem.mod="z"'
          : element.tremolo == null
              ? ''
              : ' stem.mod="${element.tremolo}slash"';
      final anchorId = _meiIdFor(element, measureIndex, n, i, prefix: idPrefix);
      final xmlId = anchorId == null ? '' : ' xml:id="$anchorId"';
      // Let-ring is an ATTRIBUTE on the note in MEI, not a control event, so
      // it rides here rather than with the spans.
      final lv =
          element.id != null && lvIds.contains(element.id) ? ' lv="true"' : '';
      // `@head.shape` is an ATTRIBUTE on the note, like `@lv` — not a control
      // event. `normal` writes nothing so an ordinary note is unchanged.
      final cue = element.id != null && cueIds.contains(element.id)
          ? ' cue="true"'
          : '';
      final headShape = _meiHead[element.notehead];
      final headAttr = headShape == null ? '' : ' head.shape="$headShape"';
      // A cross-staff merge's stem direction is the LINK's (the shared
      // stem), not necessarily this element's own `stemsDown`.
      final stem = merge != null
          ? (merge.$3 ? ' stem.dir="down"' : ' stem.dir="up"')
          : switch (element.stemsDown) {
              true => ' stem.dir="down"',
              false => ' stem.dir="up"',
              null => '',
            };
      final verses = element.id == null ? '' : _verses(lyricsById[element.id]);
      if (merge != null) {
        final (other, otherStaffN, _, otherTies) = merge;
        out.write('<chord$xmlId ${_durAttrs(element.duration)}'
            '$commonTie$artic$trem$lv$headAttr$cue$stem>');
        for (final pitch in element.pitches) {
          out.write('<note ${_pitchAttrs(pitch, element.showAccidental)}'
              '${tiesOnNotes ? ties[pitch] : ''}'
              '${_closeNote(_accidChild(pitch))}');
        }
        for (final pitch in other.pitches) {
          out.write('<note staff="$otherStaffN" '
              '${_pitchAttrs(pitch, other.showAccidental)}${otherTies[pitch]}'
              '${_closeNote(_accidChild(pitch))}');
        }
        out.write('$verses</chord>');
      } else if (element.pitches.length == 1) {
        final head = '<note$xmlId ${_durAttrs(element.duration)} '
            '${_pitchAttrs(element.pitches.single, element.showAccidental)}'
            '$commonTie$artic$trem$lv$headAttr$cue$stem';
        out.write(
            '$head${_closeNote('${_accidChild(element.pitches.single)}$verses')}');
      } else {
        out.write('<chord$xmlId ${_durAttrs(element.duration)}'
            '$commonTie$artic$trem$lv$headAttr$cue$stem>');
        for (final pitch in element.pitches) {
          out.write('<note ${_pitchAttrs(pitch, element.showAccidental)}'
              '${tiesOnNotes ? ties[pitch] : ''}'
              '${_closeNote(_accidChild(pitch))}');
        }
        out.write('$verses</chord>');
      }
    }
    var closing = 0;
    for (final t in tuplets) {
      // Close at the span's end OR at the last element, whichever comes first.
      // A span whose endIndex runs past this layer's elements — which happens
      // whenever a span addressing another voice reaches this one — otherwise
      // opened a `<tuplet>` that was never closed, and the document would not
      // parse back at all.
      if (t.endIndex == i ||
          (i == elements.length - 1 && t.endIndex > i && t.startIndex <= i)) {
        closing++;
      }
    }
    closing += beams.where((beam) => beam.end == i).length;
    for (; closing > 0; closing--) {
      out.write(open.isEmpty ? '</tuplet>' : open.removeLast());
    }
  }
  // ⚠️ A clef at the bar's END onset sits PAST the last element, so the loop
  // above never reaches it — that is exactly where kern puts a `*clef` change
  // announced at the end of a measure, and it was 22 of 37 in one file.
  for (final ic in pendingClefs) {
    final (shape, line, dis, disPlace) = _clefParts(ic.clef);
    out.write('<clef shape="$shape" line="$line"'
        '${dis == null ? '' : ' dis="$dis" dis.place="$disPlace"'}/>');
  }
  out.writeln('</layer>');
}

/// One `<beam>` of a layer: the indices of its first and last element and
/// the attributes it carries (`@form`, `@slope`), each with a leading space.
typedef _LayerBeam = ({int start, int end, String attributes});

/// The `<beam>` groups [score] states for one layer's [elements]: every
/// [FeatheredBeam] (`@form`), every [BeamSlant] (`@slope`) and, when the
/// score states its beams, every [BeamSpan] — each only when both ends lie
/// in this layer. Groups over the same notes merge into one `<beam>`; one
/// that overlaps an earlier group without matching it is dropped (layout
/// claims notes in the same order: fans, then slants, then stated groups).
///
/// A beam must nest with every `<tuplet>` of the layer — hold it whole, sit
/// wholly inside it, or miss it — or it is dropped rather than written as
/// XML that does not nest. A layer whose tuplets cross each other gets none.
List<_LayerBeam> _layerBeams(
    Score score, List<MusicElement> elements, List<TupletSpan> tuplets) {
  if (score.featheredBeams.isEmpty &&
      score.beamSlants.isEmpty &&
      (!score.beamsExplicit || score.beamSpans.isEmpty)) {
    return const [];
  }
  final indexOf = <String, int>{
    for (final (i, e) in elements.indexed)
      if (e is NoteElement && e.id != null) e.id!: i,
  };
  if (indexOf.isEmpty) return const [];
  final last = elements.length - 1;
  final spans = [
    for (final t in tuplets)
      if (t.startIndex <= last) (t.startIndex, math.min(t.endIndex, last)),
  ];
  bool nests((int, int) a, (int, int) b) =>
      a.$2 < b.$1 ||
      b.$2 < a.$1 ||
      (a.$1 <= b.$1 && b.$2 <= a.$2) ||
      (b.$1 <= a.$1 && a.$2 <= b.$2);
  for (var x = 0; x < spans.length; x++) {
    for (var y = x + 1; y < spans.length; y++) {
      if (!nests(spans[x], spans[y])) return const [];
    }
  }
  final groups = <(int, int), String>{};
  void add(String startId, String endId, String attribute) {
    final a = indexOf[startId], b = indexOf[endId];
    if (a == null || b == null || b <= a) return;
    final range = (a, b);
    final existing = groups[range];
    if (existing != null) {
      // The same notes again: one `<beam>` carries both shapes, but never
      // the same attribute twice.
      final name = attribute.split('=').first;
      if (attribute.isNotEmpty && !existing.contains(name)) {
        groups[range] = '$existing$attribute';
      }
      return;
    }
    if (groups.keys.any((g) => !(g.$2 < a || b < g.$1))) return;
    if (!spans.every((t) => nests(range, t))) return;
    groups[range] = attribute;
  }

  for (final fan in score.featheredBeams) {
    add(fan.startId, fan.endId,
        ' form="${fan.endBeams > fan.beginBeams ? 'acc' : 'rit'}"');
  }
  for (final slant in score.beamSlants) {
    add(slant.startId, slant.endId, ' slope="${_slopeOf(slant.slant)}"');
  }
  if (score.beamsExplicit) {
    for (final span in score.beamSpans) {
      add(span.startId, span.endId, '');
    }
  }
  return [
    for (final MapEntry(key: (start, end), value: attributes) in groups.entries)
      (start: start, end: end, attributes: attributes),
  ];
}

/// A [BeamSlant]'s `@slope`. MEI says only that the value is a decimal, with
/// no unit, so this codec fixes one: the beam's rise from its first stem to
/// its last in staff spaces, positive upward (the model's slant is y-down).
/// A horizontal beam is `0` in any reading.
String _slopeOf(double slant) {
  final rise = slant == 0 ? 0.0 : -slant;
  return rise == rise.roundToDouble()
      ? rise.round().toString()
      : rise.toString();
}

String _durAttrs(NoteDuration duration) {
  final dots = duration.dots == 0 ? '' : ' dots="${duration.dots}"';
  return 'dur="${_durValues[duration.base]}"$dots';
}

/// MEI `@artic` token per articulation (fermata is a separate `@fermata`).
const meiArtic = {
  Articulation.staccato: 'stacc',
  Articulation.tenuto: 'ten',
  Articulation.accent: 'acc',
  Articulation.marcato: 'marc',
  Articulation.upBow: 'upbow',
  Articulation.downBow: 'dnbow',
  Articulation.staccatissimo: 'stacciss',
  Articulation.spiccato: 'spicc',
  Articulation.stress: 'stress',
  Articulation.unstress: 'unstress',
  Articulation.softAccent: 'acc-soft',
  Articulation.snapPizzicato: 'snap',
  Articulation.stopped: 'stop',
  Articulation.open: 'open',
  Articulation.harmonic: 'harm',
  Articulation.doubleTongue: 'dbltongue',
  Articulation.tripleTongue: 'trpltongue',
  // MEI has no @artic for a breath; it is a `<breath/>` control event, so it is
  // handled separately rather than mapped here.
};

/// The `@artic`/`@fermata` attributes for an element's [articulations].
String _articAttrs(Set<Articulation> articulations) {
  final tokens = [
    for (final a in Articulation.values)
      if (articulations.contains(a) && meiArtic[a] != null) meiArtic[a],
  ];
  final artic = tokens.isEmpty ? '' : ' artic="${tokens.join(' ')}"';
  final fermata =
      articulations.contains(Articulation.fermata) ? ' fermata="above"' : '';
  return '$artic$fermata';
}

/// The sounding (`accid.ges`) and written (`accid`) accidental codes of
/// [pitch]. A quarter tone sounds as a natural/sharp/flat raised or lowered
/// by a quarter (`nu`, `nd`, `su`, `fd`) and is written with the
/// Stein-Zimmermann sign it is drawn with.
(String?, String) _accidOf(Pitch pitch) => switch (pitch.microtone) {
      MicrotonalAccidental.halfSharp => ('nu', '1qs'),
      MicrotonalAccidental.halfFlat => ('nd', '1qf'),
      MicrotonalAccidental.sesquiSharp => ('su', '3qs'),
      MicrotonalAccidental.sesquiFlat => ('fd', '3qf'),
      null => (
          pitch.alter == 0 ? null : _accidCodes[pitch.alter],
          _accidCodes[pitch.alter]!
        ),
    };

String _pitchAttrs(Pitch pitch, bool? showAccidental) {
  final (ges, written) = _accidOf(pitch);
  final accidGes = ges == null ? '' : ' accid.ges="$ges"';
  // A sign of its own is an `<accid>` child ([_accidChild]); a quarter tone
  // is always written.
  final shown = pitch.accidentalGlyph == null &&
      (pitch.microtone != null || pitch.cents != 0 || showAccidental == true);
  final accid = shown ? ' accid="$written"' : '';
  // MEI has no attribute for a fine offset; a `cents:N` type carries it.
  final cents = pitch.cents == 0 ? '' : ' type="cents:${pitch.cents}"';
  return 'pname="${pitch.step.name}" oct="${pitch.octave}"'
      '$accidGes$accid$cents';
}

/// An `<accid>` naming the SMuFL sign [pitch] is drawn with (a Sagittal or
/// HEJI sign, [Pitch.accidentalGlyph]), or '' when it has none.
String _accidChild(Pitch pitch) {
  final glyph = pitch.accidentalGlyph;
  if (glyph == null) return '';
  return '<accid accid="${_accidOf(pitch).$2}" glyph.auth="smufl" '
      'glyph.name="${_escape(glyph)}"/>';
}

/// A fingering as written: its digit, or `T` for the thumb.
String _fingText(int finger) => finger == kFingeringThumb ? 'T' : '$finger';

/// A `<note>` closed after [children], or self-closed when there are none.
String _closeNote(String children) =>
    children.isEmpty ? '/>' : '>$children</note>';

/// A page setup as `<scoreDef>` attributes, in millimetres; the staff size
/// as `vu.height`, half a staff space.
String _pageAttributes(PageSetup? page) {
  if (page == null) return '';
  String mm(double v) =>
      '${v == v.roundToDouble() ? v.round() : double.parse(v.toStringAsFixed(3))}mm';
  return ' page.width="${mm(page.width)}" page.height="${mm(page.height)}"'
      ' page.topmar="${mm(page.marginTop)}"'
      ' page.botmar="${mm(page.marginBottom)}"'
      ' page.leftmar="${mm(page.marginLeft)}"'
      ' page.rightmar="${mm(page.marginRight)}"'
      ' vu.height="${mm(page.staffSpace / 2)}"';
}

/// Sections that let `<expansion>` say a repeat is played more than twice,
/// by listing it that many times (`plist="#r1 #r1 #r1 #r2"`): MEI's repeat
/// barlines alone cannot count. Only written when a repeat has a count and
/// there are no endings, as in Humdrum; [opens] maps a bar to the section it
/// opens and [closes] holds each section's last bar.
({Map<int, String> opens, Set<int> closes, String? expansion}) _repeatSections(
    List<Measure> measures) {
  if (measures.any((m) => m.volta != null) ||
      !measures.any((m) => m.endRepeat && (m.repeatTimes ?? 2) > 2)) {
    return (opens: const {}, closes: const {}, expansion: null);
  }
  final opens = <int, String>{};
  final closes = <int>{};
  final order = <String>[];
  for (var m = 0; m < measures.length; m++) {
    if (m == 0 || measures[m].startRepeat || measures[m - 1].endRepeat) {
      opens[m] = 'r${opens.length + 1}';
    }
    if (m + 1 == measures.length ||
        measures[m + 1].startRepeat ||
        measures[m].endRepeat) {
      closes.add(m);
      final times = measures[m].endRepeat ? (measures[m].repeatTimes ?? 2) : 1;
      order.addAll(List.filled(times, '#${opens.values.last}'));
    }
  }
  return (
    opens: opens,
    closes: closes,
    expansion: '      <expansion plist="${order.join(' ')}"/>',
  );
}

/// The `<ending>` opening the ending that starts at bar [m]: `@n` names its
/// passes ("1", "1-3", "1 3"), `@label` is its printed label when that is
/// text or several passes, and `@lendsym="none"` leaves its last bar open.
String _endingTag(List<Measure> measures, int m) {
  final measure = measures[m];
  final passes = measure.voltaPasses;
  final contiguous = passes.length > 1 &&
      passes.last - passes.first == passes.length - 1 &&
      [for (var i = 1; i < passes.length; i++) passes[i] > passes[i - 1]]
          .every((up) => up);
  final n = passes.length == 1
      ? '${passes.single}'
      : contiguous
          ? '${passes.first}-${passes.last}'
          : passes.join(' ');
  final label = measure.voltaText != null || passes.length > 1
      ? ' label="${_escape(measure.voltaLabel!)}"'
      : '';
  var last = m;
  while (!voltaEndsAt(measures, last)) {
    last++;
  }
  final open = measures[last].voltaOpenEnd ? ' lendsym="none"' : '';
  return '      <ending n="$n"$label$open>';
}

String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// A bpm as a compact string (no trailing `.0`).
String _bpm(double bpm) =>
    bpm == bpm.roundToDouble() ? bpm.round().toString() : bpm.toString();

typedef _TrillSpan = (String, int?);
typedef _SpanningControls = ({
  Map<int, String> events,
  Map<String, _TrillSpan> trillSpans,
});

/// Writes each span with its first note's measure, including forward references.
_SpanningControls _spanningControls(Score score,
    {String prefix = '', Set<String> suppressed = const {}}) {
  if (score.glissandos.isEmpty &&
      score.portamentos.isEmpty &&
      score.ottavas.isEmpty &&
      score.trillExtensions.isEmpty &&
      (!score.beamsExplicit || score.crossMeasureBeams.isEmpty)) {
    return (events: const {}, trillSpans: const {});
  }
  final anchors = <String, (int, MusicElement)>{
    for (final (bar, measure) in score.measures.indexed)
      for (var voice = 0; voice < 4; voice++)
        for (final event in measure.voiceAt(voice))
          if (event.id != null && !suppressed.contains(event.id))
            event.id!: (bar, event),
  };
  final events = <int, StringBuffer>{};
  final trillSpans = <String, _TrillSpan>{};
  void write(String tag, String startId, String endId,
      [String attributes = '']) {
    final start = anchors[startId];
    final end = anchors[endId];
    if (start == null || end == null) return;
    if (tag != 'octave' &&
        (start.$2 is! NoteElement || end.$2 is! NoteElement)) {
      return;
    }
    (events[start.$1] ??= StringBuffer()).write(
        '<$tag startid="#$prefix$startId" endid="#$prefix$endId"$attributes/>');
  }

  for (final span in score.glissandos) {
    write('gliss', span.startId, span.endId, ' lform="wavy"');
  }
  for (final span in score.portamentos) {
    write('gliss', span.startId, span.endId, ' lform="solid"');
  }
  for (final span in score.ottavas) {
    final place = span.down ? 'below' : 'above';
    write('octave', span.startId, span.endId, ' dis="8" dis.place="$place"');
  }
  // A beam over a barline cannot be a `<beam>` (that lives in one layer of
  // one bar), so it is MEI's control-event form. Written only where the
  // score states its beams, as MusicXML does.
  if (score.beamsExplicit) {
    for (final beam in score.crossMeasureBeams) {
      write('beamSpan', beam.startId, beam.endId);
    }
  }
  for (final span in score.trillExtensions) {
    final start = anchors[span.startId]?.$2;
    if (start is NoteElement &&
        switch (start.ornament) {
          Ornament.trill ||
          Ornament.trillSharp ||
          Ornament.trillFlat ||
          Ornament.trillNatural =>
            true,
          _ => false,
        } &&
        anchors[span.endId]?.$2 is NoteElement) {
      trillSpans.putIfAbsent('$prefix${span.startId}',
          () => ('$prefix${span.endId}', span.auxiliaryAlter));
    } else {
      write('trill', span.startId, span.endId,
          _trillAccidental(span.auxiliaryAlter));
    }
  }
  return (
    events: events.map((bar, value) => MapEntry(bar, value.toString())),
    trillSpans: trillSpans,
  );
}

/// The model's barline styles in MEI's `@right`/`@left` vocabulary. `normal` is
/// the default and writes nothing, so an ordinary bar stays byte-identical.
const Map<BarlineStyle, String?> _meiBarline = {
  BarlineStyle.normal: null,
  BarlineStyle.doubleBar: 'dbl',
  BarlineStyle.finalBar: 'end',
  BarlineStyle.heavy: 'heavy',
  BarlineStyle.dashed: 'dashed',
  BarlineStyle.dotted: 'dotted',
  BarlineStyle.tick: 'single',
  BarlineStyle.short: 'single',
  BarlineStyle.reverseFinal: 'rptstart',
  BarlineStyle.none: 'invis',
};

/// The model's notehead shapes in MEI's `@head.shape` vocabulary.
const Map<NoteheadShape, String?> _meiHead = {
  NoteheadShape.normal: null,
  NoteheadShape.x: 'x',
  NoteheadShape.diamond: 'diamond',
  NoteheadShape.triangleUp: 'isotriangle',
  NoteheadShape.slash: 'slash',
  NoteheadShape.circleX: 'circle',
};

/// MEI's `@curvedir` for a slur with a stated side.
String _curvedir(Slur slur) => switch (slur.placement) {
      SlurPlacement.above => ' curvedir="above"',
      SlurPlacement.below => ' curvedir="below"',
      SlurPlacement.auto => '',
    };

String _dynamicControl(DynamicMarking mark, String prefix) {
  final place = mark.above ? ' place="above"' : '';
  final text = _escape(mark.text ?? mark.level.name);
  return '<dynam startid="#$prefix${mark.elementId}"$place>$text</dynam>';
}

String _hairpinControl(Hairpin wedge, String prefix) {
  final form = wedge.type == HairpinType.crescendo ? 'cres' : 'dim';
  final place = wedge.above ? ' place="above"' : '';
  return '<hairpin form="$form" startid="#$prefix${wedge.startId}" '
      'endid="#$prefix${wedge.endId}"$place/>';
}

String _textControl(Annotation annotation, String prefix) {
  final tag = annotation.rehearsal ? 'reh' : 'dir';
  final place =
      annotation.placement == AnnotationPlacement.below ? 'below' : 'above';
  return '<$tag place="$place" startid="#$prefix${annotation.elementId}">'
      '${_styledText(annotation)}</$tag>';
}

/// [a]'s text, in a `<rend>` carrying its style when it has one.
String _styledText(Annotation a) {
  if (!a.italic && !a.bold) return _escape(a.text);
  final style = [
    if (a.italic) 'fontstyle="italic"',
    if (a.bold) 'fontweight="bold"',
  ].join(' ');
  return '<rend $style>${_escape(a.text)}</rend>';
}
