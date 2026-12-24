/// MusicXML import (subset): score-partwise → [Score] / [GrandStaff] /
/// [StaffSystem].
///
/// Covers the v0.3/v0.4 feature set: pitches/chords/rests, durations
/// (breve…64th, dots), accidentals, ties, slurs, tuplets, articulations,
/// grace notes, dynamics, hairpin wedges, lyrics, chord symbols
/// (`<harmony>`), key/time/clef with mid-score changes, repeat barlines
/// and voltas, and two voices per staff. Unsupported markup is ignored.
library;

import 'dart:math' show min;

import '../internal/bar_numbers.dart';
import '../internal/tuplets.dart';
import '../internal/util.dart';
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
import '../theory/interval.dart';
import '../theory/key_signature.dart';
import '../theory/pitch.dart';
import '../theory/tempo.dart';
import '../theory/time_signature.dart';
import '../theory/transposition.dart';
import 'xml_reader.dart';

/// Parses a `score-partwise` (or `score-timewise`) MusicXML document into a
/// single-staff [Score], reading part [partIndex] (default: the first part).
///
/// With [inheritGlobalDirections] (the default), a part other than the first
/// also takes the score-wide tempo from the TOP part: its opening tempo, its
/// tempo changes and the tempo words that go with them ("Allegro molto").
/// Exporters write those once, in the top part, though every part plays at
/// that tempo (#13). Marks the part already has are kept.
///
/// Throws [FormatException] on documents this subset cannot represent.
Score scoreFromMusicXml(String xml,
    {int partIndex = 0, bool inheritGlobalDirections = true}) {
  final root = _partwise(parseXml(xml));
  final parts = _partsOf(root);
  if (partIndex < 0 || partIndex >= parts.length) {
    throw FormatException('Part $partIndex not found (${parts.length} parts)');
  }
  final score = _PartReader(
    parts[partIndex],
    staff: 1,
    metadata: _metadataOf(root, parts[partIndex]),
    collapseMultiRests: true,
  ).read();
  if (!inheritGlobalDirections || partIndex == 0) return score;
  final top = _PartReader(parts.first, staff: 1);
  return _withGlobalDirections(score, top.read(), top.tempoWords);
}

/// [part] with the score-wide tempo of [top] (the first part, read with
/// every bar kept): the opening tempo, each tempo change, and each tempo
/// word in [topWords], wherever [part] has none of its own. Bars are matched
/// by bar number, so a multi-measure rest in [part] still lines up.
Score _withGlobalDirections(
    Score part, Score top, List<(int, Fraction, String)> topWords) {
  // The first bar number of each of the part's measures.
  final barOf = <int>[];
  var bar = 0;
  for (final m in part.measures) {
    barOf.add(bar);
    bar += m.multiRest ?? 1;
  }
  int? measureAtBar(int b) {
    for (var i = barOf.length - 1; i >= 0; i--) {
      if (barOf[i] <= b) {
        final span = part.measures[i].multiRest ?? 1;
        return b < barOf[i] + span ? i : null;
      }
    }
    return null;
  }

  final measures = [...part.measures];
  for (final (b, topBar) in top.measures.indexed) {
    if (topBar.tempoChange == null && topBar.inlineTempos.isEmpty) continue;
    final i = measureAtBar(b);
    if (i == null || barOf[i] != b) continue;
    final partBar = measures[i];
    final tempos = {
      for (final change in topBar.inlineTempos) change.onset: change,
      for (final change in partBar.inlineTempos) change.onset: change,
    };
    measures[i] = partBar.copyWith(
      tempoChange: partBar.tempoChange ?? topBar.tempoChange,
      inlineTempos: tempos.values.toList()
        ..sort((a, b) => a.onset.compareTo(b.onset)),
    );
  }

  final annotations = [...part.annotations];
  var anchorId = 0;
  for (final (b, onset, text) in topWords) {
    final i = measureAtBar(b);
    if (i == null) continue;
    final m = measures[i];
    final ids = {for (final e in m.elements) e.id};
    if (annotations.any(
        (a) => ids.contains(a.elementId) && a.text.trim() == text.trim())) {
      continue; // the part has it already
    }
    // The element sounding at the word's onset (the last one starting at or
    // before it); a multi-rest bar that kept no rest gets one as the anchor.
    String? id;
    var t = Fraction.zero;
    for (var k = 0; k < m.elements.length; k++) {
      if (t > onset) break;
      id = m.elements[k].id;
      t = t + m.effectiveDurationAt(k);
    }
    if (id == null) {
      id = 'tw${anchorId++}';
      measures[i] = Measure(
        [RestElement(NoteDuration.whole, id: id)],
        clefChange: m.clefChange,
        inlineClefs: m.inlineClefs,
        keyChange: m.keyChange,
        timeChange: m.timeChange,
        tempoChange: m.tempoChange,
        inlineTempos: m.inlineTempos,
        startRepeat: m.startRepeat,
        endRepeat: m.endRepeat,
        repeatTimes: m.repeatTimes,
        volta: m.volta,
        voltaNumbers: m.voltaNumbers,
        voltaText: m.voltaText,
        voltaOpenEnd: m.voltaOpenEnd,
        voltaContinued: m.voltaContinued,
        multiRest: m.multiRest,
        navigation: m.navigation,
        sectionLabel: m.sectionLabel,
        barline: m.barline,
        pickup: m.pickup,
        number: m.number,
        actualDuration: m.actualDuration,
      );
    }
    annotations.add(Annotation(id, text));
  }
  return part.copyWith(
    tempo: part.tempo ?? top.tempo,
    measures: measures,
    annotations: annotations,
  );
}

/// The default part-name the writer emits when no instrument is set; the reader
/// maps it back to a null instrument so empty metadata round-trips.
const _defaultPartName = 'Music';

/// Reads `<work>`/`<identification>` and the part's `<part-name>` into
/// [ScoreMetadata]. Some notation programs put title/composer page text only
/// in MusicXML `<credit>` blocks, so those are used as a metadata fallback.
ScoreMetadata _metadataOf(XmlNode root, XmlNode part) {
  final creditTitle = _creditText(root, justify: 'center');
  final workTitle = root.child('work')?.childText('work-title');
  final movementTitle = root.childText('movement-title');
  final title = workTitle ?? movementTitle ?? creditTitle;
  // A song within a cycle: the cycle is the title, the song the subtitle.
  final subtitle =
      workTitle != null && movementTitle != workTitle ? movementTitle : null;
  String? composer;
  String? lyricist;
  String? arranger;
  final identification = root.child('identification');
  if (identification != null) {
    for (final creator in identification.childrenNamed('creator')) {
      switch (creator.attributes['type']) {
        case 'composer':
          composer = creator.text;
        case 'lyricist' || 'poet':
          lyricist = creator.text;
        case 'arranger':
          arranger = creator.text;
      }
    }
  }
  composer ??= _creditText(root, justify: 'right');
  final copyright = identification?.childText('rights');
  // Part name + GM voice: match the score-part with this part's id. Read its
  // `<midi-instrument>` for a General-MIDI program (`<midi-program>` is 1-based
  // in MusicXML → 0-based here) and percussion (`<midi-channel>10`).
  final partId = part.attributes['id'];
  String? partName;
  int? midiProgram;
  var isPercussion = false;
  for (final sp in root.child('part-list')?.childrenNamed('score-part') ??
      const <XmlNode>[]) {
    if (sp.attributes['id'] != partId) continue;
    partName = sp.childText('part-name');
    final mi = sp.child('midi-instrument');
    if (mi != null) {
      final prog = int.tryParse(mi.childText('midi-program') ?? '');
      if (prog != null) midiProgram = (prog - 1).clamp(0, 127);
      if (int.tryParse(mi.childText('midi-channel') ?? '') == 10) {
        isPercussion = true;
      }
    }
  }
  final instrument =
      partName == _defaultPartName || partName == '' ? null : partName;
  return ScoreMetadata(
    title: title == '' ? null : title,
    subtitle: subtitle == '' ? null : subtitle,
    arranger: arranger == '' ? null : arranger,
    composer: composer == '' ? null : composer,
    lyricist: lyricist == '' ? null : lyricist,
    copyright: copyright == '' ? null : copyright,
    instrument: instrument,
    midiProgram: midiProgram,
    isPercussion: isPercussion,
    extras: _extrasOf(identification, partId),
    pageSetup: _pageSetupOf(root.child('defaults')),
  );
}

/// The page `<defaults>` sets up: `<scaling>` turns its tenths (a tenth of a
/// staff space) into millimetres, `<page-layout>` gives the paper and margins
/// (the `both` or `odd` margins), `<system-layout>` and `<staff-layout>` the
/// distances. Null without a scaling or a page size.
PageSetup? _pageSetupOf(XmlNode? defaults) {
  double? finiteValue(XmlNode? node, String name) {
    final value = double.tryParse(node?.childText(name) ?? '');
    return value != null && value.isFinite ? value : null;
  }

  final scaling = defaults?.child('scaling');
  final millimetres = finiteValue(scaling, 'millimeters');
  final tenths = finiteValue(scaling, 'tenths');
  if (millimetres == null ||
      tenths == null ||
      millimetres <= 0 ||
      tenths <= 0) {
    return null;
  }
  final mmPerTenth = millimetres / tenths;
  final staffSpace = mmPerTenth * 10;
  if (!staffSpace.isFinite || staffSpace <= 0) return null;
  double? mmValue(XmlNode? node, String name) {
    final raw = finiteValue(node, name);
    final value = raw == null ? null : raw * mmPerTenth;
    return value != null && value.isFinite ? value : null;
  }

  final page = defaults!.child('page-layout');
  final width = mmValue(page, 'page-width');
  final height = mmValue(page, 'page-height');
  if (width == null || height == null || width <= 0 || height <= 0) {
    return null;
  }
  final margins = page!.childrenNamed('page-margins').toList();
  final margin =
      margins.where((m) => m.attributes['type'] == 'both').firstOrNull ??
          margins.where((m) => m.attributes['type'] == 'odd').firstOrNull ??
          margins.firstOrNull;
  final top = mmValue(margin, 'top-margin') ?? 15;
  final bottom = mmValue(margin, 'bottom-margin') ?? 15;
  final left = mmValue(margin, 'left-margin') ?? 15;
  final right = mmValue(margin, 'right-margin') ?? 15;
  if (left + right >= width || top + bottom >= height) return null;
  double? spaces(XmlNode? node, String name) =>
      switch (finiteValue(node, name)) { final t? => t / 10, null => null };
  final system = defaults.child('system-layout');
  return PageSetup(
    width: width,
    height: height,
    staffSpace: staffSpace,
    marginTop: top,
    marginBottom: bottom,
    marginLeft: left,
    marginRight: right,
    systemDistance: spaces(system, 'system-distance'),
    topSystemDistance: spaces(system, 'top-system-distance'),
    staffDistance: spaces(defaults.child('staff-layout'), 'staff-distance'),
  );
}

/// Separator between a part id and an extras key in a multi-part document (the
/// writer's `_partScopeSeparator`).
const _partScopeSeparator = '/';

/// Reads `<miscellaneous-field>`s back into [ScoreMetadata.extras].
///
/// Extras are per-PART data but MusicXML has one `<identification>` for the
/// whole document, so the writer scopes each key under its part id. A field
/// named for ANOTHER part belongs to that part, not this one — handing it over
/// too is how every part in a multi-part score would end up holding every other
/// part's settings. An unscoped name (what a single-part document writes, and
/// what another program's file would have) belongs to whoever is reading.
Map<String, String> _extrasOf(XmlNode? identification, String? partId) {
  final fields = identification
      ?.child('miscellaneous')
      ?.childrenNamed('miscellaneous-field');
  if (fields == null) return const {};
  final extras = <String, String>{};
  for (final field in fields) {
    final name = field.attributes['name'];
    if (name == null || name.isEmpty) continue;
    final separator = name.indexOf(_partScopeSeparator);
    if (separator <= 0) {
      extras[name] = field.text;
      continue;
    }
    final scope = name.substring(0, separator);
    // A scope that names no part at all is somebody else's key that happens to
    // contain a slash, so it is left whole rather than silently truncated.
    if (scope == partId) {
      extras[name.substring(separator + 1)] = field.text;
    } else if (!_looksLikePartId(scope)) {
      extras[name] = field.text;
    }
  }
  return extras;
}

/// Whether [scope] has the shape of a written part id (`P1`, `P12`).
bool _looksLikePartId(String scope) => RegExp(r'^P\d+$').hasMatch(scope);

String? _creditText(XmlNode root, {required String justify}) {
  final lines = <String>[];
  for (final credit in root.childrenNamed('credit')) {
    final page = credit.attributes['page'];
    if (page != null && page != '1') continue;
    for (final words in credit.childrenNamed('credit-words')) {
      if (words.attributes['justify'] != justify) continue;
      final text = words.text.trim();
      if (text.isEmpty) continue;
      lines.add(text);
    }
  }
  if (lines.isEmpty) return null;
  return lines.join('\n');
}

/// Parses a `score-partwise` (or `score-timewise`) document into a
/// [GrandStaff]: either the first part's staves 1+2, or the first two parts.
GrandStaff grandStaffFromMusicXml(String xml) {
  final root = _partwise(parseXml(xml));
  final parts = _partsOf(root);
  final firstStaves = int.tryParse(
    _firstAttributes(parts.first)?.childText('staves') ?? '1',
  );
  if ((firstStaves ?? 1) >= 2) {
    final upperReader = _PartReader(
      parts.first,
      staff: 1,
      defaultClef: _defaultClefForStaff(parts.first, 1),
    );
    final lowerReader = _PartReader(
      parts.first,
      staff: 2,
      idOffset: 1000,
      defaultClef: _defaultClefForStaff(parts.first, 2),
    );
    final upper = upperReader.read();
    final lower = lowerReader.read();
    return GrandStaff(
      upper: upper,
      lower: lower,
      crossStaffChords: _crossStaffChords(upper, upperReader, lowerReader),
    );
  }
  if (parts.length < 2) {
    throw const FormatException(
      'Grand staff needs a two-staff part or two parts',
    );
  }
  return GrandStaff(
    upper: _PartReader(parts.first, staff: 1).read(),
    lower: _PartReader(parts[1], staff: 1, idOffset: 1000).read(),
  );
}

/// The chords a two-staff part writes across both staves, each half found
/// by its readers at the same bar and onset; the stem goes the way the
/// upper half's `<stem>` says (down when unstated).
List<CrossStaffChord> _crossStaffChords(
    Score upper, _PartReader upperReader, _PartReader lowerReader) {
  final stems = <String, bool?>{
    for (final m in upper.measures)
      for (final e in m.voices.expand((v) => v))
        if (e is NoteElement && e.id != null) e.id!: e.stemsDown,
  };
  final out = <CrossStaffChord>[];
  void pair(Map<(int, Fraction), String> opened,
      Map<(int, Fraction), String> continued,
      {required bool upperOpened}) {
    for (final MapEntry(:key, value: openedId) in opened.entries) {
      final continuedId = continued[key];
      if (continuedId == null) continue;
      final upperId = upperOpened ? openedId : continuedId;
      final lowerId = upperOpened ? continuedId : openedId;
      out.add(
          CrossStaffChord(upperId, lowerId, stemsDown: stems[upperId] ?? true));
    }
  }

  pair(upperReader.crossChordOpeners, lowerReader.crossChordContinuers,
      upperOpened: true);
  pair(lowerReader.crossChordOpeners, upperReader.crossChordContinuers,
      upperOpened: false);
  return out;
}

/// Parses a `score-partwise` (or `score-timewise`) document into a
/// [StaffSystem] — every part, and every staff of a multi-staff part, becomes
/// one aligned staff. Multi-staff parts (e.g. piano) are joined by a brace;
/// `<part-group>`s in the `<part-list>` (with a `bracket`/`brace`/`square`/
/// `line` group-symbol) become the corresponding [StaffBracket]s. Element ids
/// are given disjoint spaces per staff so they stay unique across the
/// system.
///
/// Throws [FormatException] on documents this subset cannot represent.
StaffSystem staffSystemFromMusicXml(String xml) {
  final root = _partwise(parseXml(xml));
  final parts = _partsOf(root);

  final staves = <Score>[];
  final brackets = <StaffBracket>[];
  // Staff index where each part starts, and how many staves it spans.
  final partStart = <int>[];
  final partSpan = <int>[];
  var idBase = 0;
  final systemBreaks = <int>{};
  final pageBreaks = <int>{};
  final partial = <int>{};
  final cue = <int>{};
  final crossStaffChords = <List<CrossStaffChord>>[];
  for (final part in parts) {
    final n =
        int.tryParse(_firstAttributes(part)?.childText('staves') ?? '1') ?? 1;
    // `<staff-type>ossia</staff-type>`: a staff drawn only where it has
    // music (see [StaffSystem.partialStaves]).
    final details = _firstAttributes(part)?.child('staff-details');
    if (n == 1 && details?.childText('staff-type') == 'ossia') {
      partial.add(staves.length);
    }
    // `<staff-size>` under 100 percent: a staff drawn at cue size.
    final size = double.tryParse(details?.childText('staff-size') ?? '');
    if (n == 1 && size != null && size < 100) cue.add(staves.length);
    partStart.add(staves.length);
    partSpan.add(n);
    final first = staves.length;
    final metadata = _metadataOf(root, part);
    systemBreaks.addAll(_printBreaksOf(part, 'new-system'));
    pageBreaks.addAll(_printBreaksOf(part, 'new-page'));
    _PartReader? above;
    for (var s = 1; s <= n; s++) {
      final reader = _PartReader(
        part,
        staff: s,
        idOffset: idBase,
        metadata: metadata,
        defaultClef: _defaultClefForStaff(part, s),
      );
      staves.add(reader.read());
      // A chord written across this staff and the one above: one stem.
      if (above != null) {
        crossStaffChords
            .add(_crossStaffChords(staves[staves.length - 2], above, reader));
      }
      above = reader;
      idBase += 1000;
    }
    if (n >= 2) {
      // A multi-staff part (piano/organ) is braced together.
      brackets.add(
        StaffBracket(first, staves.length - 1, kind: StaffBracketKind.brace),
      );
    }
  }

  brackets.addAll(_partGroupBrackets(root, partStart, partSpan));
  return StaffSystem(
    _stretchLocalMeters(staves),
    brackets: brackets,
    barlineGroups: _partGroupBarlines(root, partStart, partSpan),
    systemBreaks: systemBreaks,
    pageBreaks: pageBreaks,
    partialStaves: partial,
    cueStaves: cue,
    crossStaffChords: [for (final c in crossStaffChords) ...c],
  );
}

/// MuseScore's local time signatures: one staff in its own meter inside
/// bars the others set in theirs (a voice in 3/2 over a piano in 9/4), each
/// staff's notes filling its own meter. MuseScore stretches such a staff to
/// the bar's real length; its MusicXML keeps the notated durations, so read
/// as written the voice ran a third short of the piano every bar. A staff
/// that exactly fills a shorter meter, in a bar another staff exactly fills
/// at the longer one, is stretched to it by a hidden tuplet ratio: drawn in
/// its own meter, sounding with the others. Voices that already hold
/// tuplets are left as written (the model does not nest ratios).
List<Score> _stretchLocalMeters(List<Score> staves) {
  if (staves.length < 2) return staves;
  final count = staves.map((s) => s.measures.length).reduce(min);
  final meters = [for (final s in staves) s.timeSignature];
  final out = [
    for (final s in staves) [...s.measures]
  ];
  var changed = false;
  // A voice's written length, not counting the spacer rests the reader pads
  // a short voice with to the bar's real end (index of its last element).
  (Fraction, int) written(Measure m, int v) {
    final voice = m.voiceAt(v);
    var end = voice.length;
    while (end > 0 &&
        voice[end - 1] is RestElement &&
        (voice[end - 1] as RestElement).hidden) {
      end--;
    }
    var sum = Fraction.zero;
    for (var i = 0; i < end; i++) {
      sum = sum + m.effectiveDurationAt(i, voice: v);
    }
    return (sum, end);
  }

  Fraction content(Measure m) {
    var longest = Fraction.zero;
    for (var v = 0; v < 4; v++) {
      final (sum, _) = written(m, v);
      if (sum > longest) longest = sum;
    }
    return longest;
  }

  for (var i = 0; i < count; i++) {
    final capacities = <Fraction?>[];
    final contents = <Fraction>[];
    for (var k = 0; k < staves.length; k++) {
      final m = staves[k].measures[i];
      meters[k] = m.timeChange ?? meters[k];
      capacities.add(m.capacityGiven(meters[k]));
      contents.add(content(m));
    }
    // The bar's real length: the longest meter some staff exactly fills.
    Fraction? real;
    for (var k = 0; k < staves.length; k++) {
      final c = capacities[k];
      if (c != null && contents[k] == c && (real == null || c > real)) {
        real = c;
      }
    }
    if (real == null) continue;
    for (var k = 0; k < staves.length; k++) {
      final m = staves[k].measures[i];
      final c = capacities[k];
      if (c == null || c >= real || contents[k] != c) continue;
      if (m.tuplets.isNotEmpty || m.measureRepeat != null) continue;
      final ratio = Fraction(
          real.numerator * c.denominator, real.denominator * c.numerator);
      // The padding goes: stretched, the written notes fill the bar.
      final kept = [
        for (var v = 0; v < 4; v++) m.voiceAt(v).sublist(0, written(m, v).$2),
      ];
      out[k][i] = m.copyWith(
        elements: kept[0],
        voice2: kept[1],
        voice3: kept[2],
        voice4: kept[3],
        tuplets: [
          for (var v = 0; v < 4; v++)
            if (kept[v].isNotEmpty)
              TupletSpan(0, kept[v].length - 1,
                  actual: ratio.denominator,
                  normal: ratio.numerator,
                  voice: v,
                  hidden: true),
        ],
      );
      changed = true;
    }
  }
  if (!changed) return staves;
  return [
    for (var k = 0; k < staves.length; k++)
      staves[k].copyWith(measures: out[k]),
  ];
}

Set<int> _printBreaksOf(XmlNode part, String attribute) {
  final breaks = <int>{};
  var index = 0;
  for (final measure in part.childrenNamed('measure')) {
    if (index > 0 &&
        measure
            .childrenNamed('print')
            .any((node) => node.attributes[attribute] == 'yes')) {
      breaks.add(index);
    }
    index++;
  }
  return breaks;
}

/// Imports multi-part MusicXML straight into a paginating [MultiPartScore] —
/// the N parts line-break together into aligned systems and paginate (feed it
/// to `layoutMultiPartPages` / `MultiPartView`). Any `<part-group>` with
/// `<group-barline>yes</group-barline>` (or `Mensurstrich`) becomes a
/// custom-span barline that connects that section and breaks between sections.
MultiPartScore multiPartScoreFromMusicXml(String xml) =>
    MultiPartScore.fromStaffSystem(staffSystemFromMusicXml(xml));

/// Reads `<part-group>` start/stop pairs from the `<part-list>` and maps each
/// to a [StaffBracket] over the staff range of the `<score-part>`s it wraps.
/// `<score-part>` order matches `<part>` order in the body.
List<StaffBracket> _partGroupBrackets(
  XmlNode root,
  List<int> partStart,
  List<int> partSpan,
) {
  final list = root.child('part-list');
  if (list == null) return const [];
  final result = <StaffBracket>[];
  final openStart = <String, int>{}; // group number -> first staff index
  final openSymbol = <String, String>{};
  var ordinal = 0; // index of the next score-part to be seen
  for (final node in list.children) {
    if (node.name == 'score-part') {
      ordinal++;
    } else if (node.name == 'part-group') {
      final number = node.attributes['number'] ?? '1';
      final type = node.attributes['type'];
      if (type == 'start') {
        if (ordinal < partStart.length) {
          openStart[number] = partStart[ordinal];
          openSymbol[number] = node.childText('group-symbol') ?? 'bracket';
        }
      } else if (type == 'stop') {
        final first = openStart.remove(number);
        final symbol = openSymbol.remove(number);
        final lastPart = ordinal - 1;
        if (first == null || lastPart < 0 || lastPart >= partStart.length) {
          continue;
        }
        final last = partStart[lastPart] + partSpan[lastPart] - 1;
        if (last < first) continue;
        final kind = symbol == 'brace'
            ? StaffBracketKind.brace
            : StaffBracketKind.bracket;
        // `line`/`square`/`bracket` all render as a square bracket; a `none`
        // symbol groups without a visible sign, so we skip it.
        if (symbol == 'none') continue;
        result.add(StaffBracket(first, last, kind: kind));
      }
    }
  }
  return result;
}

/// Reads `<part-group>` pairs whose `<group-barline>` is `yes` (or
/// `Mensurstrich`) and maps each to a [BarlineGroup] over the staff range of
/// the parts it wraps — the sections whose barlines connect. A group with
/// `group-barline` absent contributes nothing (a document with no group-barlines
/// keeps its default single systemic barline). A *symbol-less* `group-barline`
/// of `no`, when no group connects, is the explicit "disconnect" marker crisp
/// writes for a fully-separated layout: each part gets its own barline (so
/// `connectBarlines: false` round-trips instead of falling back to the connected
/// default). A bracketed group with `group-barline=no` keeps the default, so its
/// own behavior is untouched. Mirrors [_partGroupBrackets]; `<score-part>` order
/// matches `<part>` order.
List<BarlineGroup> _partGroupBarlines(
  XmlNode root,
  List<int> partStart,
  List<int> partSpan,
) {
  final list = root.child('part-list');
  if (list == null) return const [];
  final result = <BarlineGroup>[];
  final openStart = <String, int>{}; // group number -> first staff index
  final openConnects = <String, bool>{};
  var sawExplicitDisconnect = false;
  var ordinal = 0; // index of the next score-part to be seen
  for (final node in list.children) {
    if (node.name == 'score-part') {
      ordinal++;
    } else if (node.name == 'part-group') {
      final number = node.attributes['number'] ?? '1';
      final type = node.attributes['type'];
      if (type == 'start') {
        if (ordinal < partStart.length) {
          final barline = node.childText('group-barline');
          final symbol = node.childText('group-symbol');
          openStart[number] = partStart[ordinal];
          openConnects[number] = barline == 'yes' || barline == 'Mensurstrich';
          // A symbol-less group-barline=no is the explicit "disconnect" marker
          // (a bracketed group with barline=no keeps the default so its own
          // documented behavior is untouched).
          if (barline == 'no' && (symbol == null || symbol == 'none')) {
            sawExplicitDisconnect = true;
          }
        }
      } else if (type == 'stop') {
        final first = openStart.remove(number);
        final connects = openConnects.remove(number) ?? false;
        final lastPart = ordinal - 1;
        if (!connects ||
            first == null ||
            lastPart < 0 ||
            lastPart >= partStart.length) {
          continue;
        }
        final last = partStart[lastPart] + partSpan[lastPart] - 1;
        if (last < first) continue;
        result.add(BarlineGroup(first, last));
      }
    }
  }
  // A deliberate full disconnect: give every part its own barline group so the
  // layout stays disconnected rather than defaulting to one systemic barline.
  if (result.isEmpty && sawExplicitDisconnect) {
    return [
      for (var i = 0; i < partStart.length; i++)
        BarlineGroup(partStart[i], partStart[i] + partSpan[i] - 1),
    ];
  }
  // A multi-staff part outside every group still joins its own staves (a
  // piano's two). With any group listed, a part outside them stands alone —
  // so a song's voice no longer shares the piano's barlines, as MusicXML
  // defines it and engravers draw it (one systemic barline ran the voice's
  // barlines down into the piano). A file with neither keeps one systemic
  // barline.
  bool covered(int part) => result.any((g) =>
      g.first <= partStart[part] &&
      partStart[part] + partSpan[part] - 1 <= g.last);
  return [
    ...result,
    for (var i = 0; i < partStart.length; i++)
      if (partSpan[i] > 1 && !covered(i))
        BarlineGroup(partStart[i], partStart[i] + partSpan[i] - 1),
  ]..sort((a, b) => a.first.compareTo(b.first));
}

/// [root] as a `score-partwise` document. A `score-timewise` one — each
/// `<measure>` holding a `<part>` per instrument — is pivoted so every part
/// holds its measures; the measure's attributes (number, implicit, width)
/// move to each part's copy. Its other children (work, part-list, credits)
/// stay as they are.
XmlNode _partwise(XmlNode root) {
  if (root.name != 'score-timewise') return root;
  final ids = <String>[];
  final measuresOf = <String, List<XmlNode>>{};
  for (final measure in root.childrenNamed('measure')) {
    for (final part in measure.childrenNamed('part')) {
      final id = part.attributes['id'] ?? '';
      if (!measuresOf.containsKey(id)) ids.add(id);
      (measuresOf[id] ??= []).add(
          XmlNode('measure', measure.attributes, part.children, part.text));
    }
  }
  return XmlNode(
      'score-partwise',
      root.attributes,
      [
        for (final node in root.children)
          if (node.name != 'measure') node,
        for (final id in ids) XmlNode('part', {'id': id}, measuresOf[id]!, ''),
      ],
      root.text);
}

List<XmlNode> _partsOf(XmlNode root) {
  if (root.name != 'score-partwise') {
    throw FormatException('Expected <score-partwise>, got <${root.name}>');
  }
  final parts = root.childrenNamed('part').toList();
  if (parts.isEmpty) throw const FormatException('No <part> in document');
  return parts;
}

XmlNode? _firstAttributes(XmlNode part) =>
    part.child('measure')?.child('attributes');

Clef _defaultClefForStaff(XmlNode part, int staff) {
  if (staff == 1) return Clef.treble;

  var measureIndex = 0;
  for (final measure in part.childrenNamed('measure')) {
    var staffOnset = 0;
    for (final node in measure.children) {
      if (node.name == 'attributes') {
        for (final clefNode in node.childrenNamed('clef')) {
          if (_clefNodeStaff(clefNode) != staff) continue;
          final clef = _PartReader._clefOf(clefNode);
          if (measureIndex == 0 && staffOnset == 0) return clef;
          return Clef.treble;
        }
      } else if (node.name == 'note') {
        if (node.child('chord') != null) continue;
        if ((int.tryParse(node.childText('staff') ?? '1') ?? 1) != staff) {
          continue;
        }
        staffOnset += int.tryParse(node.childText('duration') ?? '0') ?? 0;
      }
    }
    measureIndex++;
  }

  return Clef.bass;
}

int _clefNodeStaff(XmlNode clefNode) =>
    int.tryParse(clefNode.attributes['number'] ?? '1') ?? 1;

/// Gap rests [from]..[to] of a voice that an element starting inside them
/// replaces, with the rests left [before] and [after] it.
typedef _GapFill = ({
  int from,
  int to,
  List<RestElement> before,
  List<RestElement> after,
});

class _PartReader {
  final XmlNode part;

  /// Which staff of the part to read (1-based; grand staffs use 1 and 2).
  final int staff;

  /// Offset for generated element ids, so two staves of one document
  /// get disjoint id spaces (`e0…` and `e1000…`).
  final int idOffset;

  _PartReader(
    this.part, {
    required this.staff,
    this.idOffset = 0,
    this.metadata = const ScoreMetadata(),
    this.collapseMultiRests = false,
    Clef? defaultClef,
  }) : defaultClef = defaultClef ?? (staff == 2 ? Clef.bass : Clef.treble) {
    _clef = this.defaultClef;
    _leadingClef = this.defaultClef;
  }

  /// Conventional clef when the source omits an initial clef for this staff.
  final Clef defaultClef;

  /// Whether a `<multiple-rest>` becomes ONE [Measure.multiRest] bar standing
  /// for the bars it covers (a single part), or stays as individual rest bars
  /// (a system, whose staves must keep the same bar count).
  final bool collapseMultiRests;

  /// Document-level metadata (title/composer/…) to attach to the built score.
  final ScoreMetadata metadata;

  int _nextId = 0;
  int _divisions = 1;

  late Clef _clef;
  Clef? _leadingClef;
  KeySignature? _key; // running key; _leadingKey holds the score's initial
  KeySignature? _leadingKey;
  TimeSignature? _leadingTime;

  /// The meter in force, for bars that hold a different length.
  TimeSignature? _meter;

  /// The `<type>` of the note [_durationOf] last read, when its
  /// `<duration>` said otherwise and won; null when they agreed.
  NoteDuration? _writtenOverride;
  Transposition? _transposition;
  Tempo? _tempo;

  static const _beatUnits = {
    'maxima': DurationBase.maxima,
    'long': DurationBase.long,
    'breve': DurationBase.breve,
    'whole': DurationBase.whole,
    'half': DurationBase.half,
    'quarter': DurationBase.quarter,
    'eighth': DurationBase.eighth,
    '16th': DurationBase.sixteenth,
    '32nd': DurationBase.thirtySecond,
    '64th': DurationBase.sixtyFourth,
    '128th': DurationBase.oneHundredTwentyEighth,
    '256th': DurationBase.twoHundredFiftySixth,
    '512th': DurationBase.fiveHundredTwelfth,
    '1024th': DurationBase.oneThousandTwentyFourth,
  };

  /// A `<metronome>` (beat-unit + per-minute) into a [Tempo].
  static Tempo? _tempoOf(XmlNode metronome) {
    final base = _beatUnits[metronome.childText('beat-unit')];
    final perMinute = double.tryParse(metronome.childText('per-minute') ?? '');
    if (base == null || perMinute == null) return null;
    final dots = metronome.childrenNamed('beat-unit-dot').length.clamp(0, 2);
    return Tempo(perMinute, beatUnit: base, dots: dots);
  }

  /// The tempo from a `<direction>`'s `<sound tempo="…">` playback attribute.
  ///
  /// This is the OTHER way MusicXML states a tempo, and the two are independent:
  /// `<metronome>` is the mark the score PRINTS, `<sound tempo>` is what a player
  /// should do. A file may carry either, both, or a `<sound>` with no tempo at
  /// all (it also carries dynamics, coda jumps and so on).
  ///
  /// `<sound tempo>` is defined as quarter-notes per minute regardless of the
  /// written beat unit, so it maps to a plain quarter-note [Tempo].
  static Tempo? _soundTempoOf(XmlNode direction) {
    final sound = direction.child('sound');
    if (sound == null) return null;
    return _soundTempo(sound);
  }

  /// A `<sound tempo>`: quarter notes per minute, for playback only — the
  /// score prints no metronome mark for it.
  static Tempo? _soundTempo(XmlNode sound) {
    final bpm = double.tryParse(sound.attributes['tempo'] ?? '');
    if (bpm == null || bpm <= 0) return null;
    return Tempo(bpm, printed: false);
  }

  bool _leadingSet = false;

  final _measures = <Measure>[];
  final _slurs = <Slur>[];
  final _glissandos = <Glissando>[];
  final _trillExtensions = <TrillExtension>[];
  final _pedals = <Pedal>[];
  final _dynamics = <DynamicMarking>[];
  final _hairpins = <Hairpin>[];
  final _lyrics = <Lyric>[];
  final _annotations = <Annotation>[];
  final _chordDiagrams = <PlacedChordDiagram>[];
  final _tabStrings = <String, List<int>>{};
  final _chordSymbols = <ChordSymbol>[];
  final _jazzMarks = <JazzMark>[];
  final _figuredBass = <FiguredBass>[];
  final _breathMarks = <BreathMark>[];
  final _laissezVibrer = <LaissezVibrer>[];

  // Open spans keyed by MusicXML "number" attribute.
  /// Open slurs by `number`. A null value is a slur opened by a note this
  /// reader does not import (another staff, `print-object="no"`): its number
  /// is taken, so a later stop must not pair with an older start.
  final _openSlurs = <String, String?>{};

  /// Slur numbers started on grace notes: they start at the next principal
  /// note (a grace's slur to its own principal then collapses and is dropped).
  final _graceSlurStarts = <String>[];

  /// Dynamics waiting for a visible event in their voice, possibly next bar.
  final _pendingDynamics = <(DynamicLevel, bool, String?, String?)>[];
  static final _dynamicLevels = DynamicLevel.values.asNameMap();

  /// Stated beams (`<beam number="1">`): the groups read so far, and per voice
  /// the stretch still open — its first and latest note and their bars. A
  /// part that states any beam is beamed only where it says.
  final _beamSpans = <BeamSpan>[];
  final _crossBeams = <CrossMeasureBeam>[];
  final _openBeam = <int, (String, int, String, int)>{};
  var _statesBeams = false;

  /// Whether a D.C./D.S. said to take its repeats again ("con rip.").
  var _repeatsOnReturn = false;

  /// Feathered beams (`<beam fan="accel">` / `"rit"` on a group's first
  /// note), and per voice the fan of the stretch still open.
  final _featheredBeams = <FeatheredBeam>[];
  final _openFan = <int, String>{};

  /// Ends [voice]'s open beam stretch. One reaching back over a barline is a
  /// [CrossMeasureBeam] (voice 1 only, which is where layout draws those).
  void _closeBeam(int voice) {
    final open = _openBeam.remove(voice);
    final fan = _openFan.remove(voice);
    if (open == null) return;
    final (first, firstBar, last, lastBar) = open;
    if (first == last) return;
    if (fan != null && firstBar == lastBar) {
      // MusicXML states only the direction; the counts are the model's
      // default fan, one beam to four.
      _featheredBeams.add(fan == 'accel'
          ? FeatheredBeam(first, last)
          : FeatheredBeam(first, last, beginBeams: 4, endBeams: 1));
      return;
    }
    if (firstBar == lastBar) {
      _beamSpans.add(BeamSpan(first, last));
    } else if (voice == 0) {
      _crossBeams.add(CrossMeasureBeam(first, last));
    }
  }

  /// Follows a note's primary `<beam>`. A staff of a multi-staff part sees
  /// only its own notes, so a group that crosses to the other staff is beamed
  /// stretch by stretch: a stretch ends at `end`, at the next `begin`, or at a
  /// note of the voice that carries no beam.
  void _readBeam(XmlNode note, String id, int voice) {
    final beams = note.childrenNamed('beam');
    // The primary beam, else the first one stated: a Dolet export for
    // Sibelius can open a group with only its secondary beams.
    final primaryNode = beams
            .where((b) => (b.attributes['number'] ?? '1') == '1')
            .firstOrNull ??
        beams.firstOrNull;
    final primary = primaryNode?.text.trim();
    final bar = _measures.length;
    switch (primary) {
      case 'begin':
        _closeBeam(voice);
        _openBeam[voice] = (id, bar, id, bar);
        if (primaryNode!.attributes['fan'] case final f?
            when f == 'accel' || f == 'rit') {
          _openFan[voice] = f;
        }
      case 'continue' || 'end':
        final open = _openBeam[voice];
        _openBeam[voice] =
            open == null ? (id, bar, id, bar) : (open.$1, open.$2, id, bar);
        if (primary == 'end') _closeBeam(voice);
      default:
        // No beam (or only a hook): the voice's open stretch ends before it.
        _closeBeam(voice);
    }
    // A feathered group alone does not mean the part states its beams: an
    // exporter that leaves beaming to the reader still writes the fan.
    final inFan = _openFan.containsKey(voice) ||
        (primary == 'end' && _featheredBeams.lastOrNull?.endId == id);
    if (beams.isNotEmpty && !inFan) _statesBeams = true;
  }

  /// The ending (volta) number still open after the last bar read: an
  /// `<ending type="start">` covers every bar up to its `stop` or
  /// `discontinue`, not just the bar that opens it.
  int? _openVolta;

  /// The open ending's pass list and printed text (see [_openVolta]).
  List<int> _openVoltaNumbers = const [];
  String? _openVoltaText;
  final _openGliss = <String, String>{};
  final _openPortamento = <String, String>{};
  final _cueNoteIds = <String>[];
  final _portamentos = <Portamento>[];
  final _openTrills = <String, (String, int?)>{};

  /// Pedals and ottavas awaiting a note, then bound to one with its voice.
  /// Same story as the wedges above: predicting `e{nextId}` can land on a rest,
  /// and "the last note read" jumps voices across a `<backup>`.
  final _pendingPedals = <String, String?>{};
  final _pendingPedalChanges = <String>{};
  final _openPedals = <String, (String, int)>{};
  final _pendingOttavas = <String, (bool, String?)>{};

  /// Wedges whose start has been seen but not yet BOUND to a note.
  ///
  /// ⚠️ The start used to be bound by PREDICTING `e{nextId}` — the id the next
  /// element would take. Two ways that is wrong: the next element may be a
  /// REST (so the hairpin anchored to something the note index does not
  /// contain, and the span read back as `@-1`), and nothing recorded which
  /// VOICE it landed in.
  final _pendingWedges = <String, (HairpinType, bool, String?)>{};

  /// Wedges bound to a real note, with the voice that note is in (and
  /// whether the wedge stands above the staff).
  final _openWedges = <String, (String, int, (HairpinType, bool))>{};

  /// The voice each note id was read into, and the last note read per voice.
  ///
  /// A wedge's stop belongs to the last note IN ITS OWN VOICE. Taking "the last
  /// note read" instead makes the span jump voices in any staff with a
  /// `<backup>` — i.e. every piano score — and our own writer cannot re-emit
  /// such a span, so it is simply lost.
  final _noteVoice = <String, int>{};

  /// Chords with notes on another staff too, by (bar, onset): the element
  /// that opened the chord on this staff ([crossChordOpeners]) and the one
  /// that continues a chord begun on another staff ([crossChordContinuers]).
  /// A grand staff pairs them into one-stem cross-staff chords.
  final crossChordOpeners = <(int, Fraction), String>{};
  final crossChordContinuers = <(int, Fraction), String>{};
  String? _lastOpened;
  final _lastNoteOfVoice = <int, String>{};
  final _openOttavas = <String, (String, int, bool)>{};
  final _ottavas = <Ottava>[];

  /// MusicXML keeps every bar a `<multiple-rest>N` covers: the style sits on
  /// the first and the N-1 bars after it are still there. The model's
  /// [Measure.multiRest] bar STANDS FOR all N, so keeping both counted the
  /// silence twice (playback ran N-1 bars long, bar numbers drifted). A
  /// single part folds the covered bars into the first; marks on their rests
  /// move to its anchor rest. A staff of a system keeps them as plain bars.
  void _settleMultiRests() {
    if (!_measures.any((m) => m.multiRest != null)) return;
    if (!collapseMultiRests) {
      for (var i = 0; i < _measures.length; i++) {
        if (_measures[i].multiRest != null) {
          _measures[i] = _withMultiRest(_measures[i], null);
        }
      }
      return;
    }
    bool silent(Measure m) => [m.elements, m.voice2, m.voice3, m.voice4]
        .every((v) => v.every((e) => e is RestElement));
    // A bar that can be folded into the run before it: silent and carrying
    // nothing a reader would miss. Its own end repeat or barline may close
    // the run (it moves onto the folded bar), but nothing may open there.
    bool foldable(Measure m) =>
        silent(m) &&
        m.multiRest == null &&
        m.measureRepeat == null &&
        m.timeChange == null &&
        m.keyChange == null &&
        m.clefChange == null &&
        m.tempoChange == null &&
        m.inlineTempos.isEmpty &&
        !m.startRepeat &&
        m.volta == null &&
        m.navigation == null &&
        m.inlineClefs.isEmpty;
    final remap = <String, String>{};
    final out = <Measure>[];
    for (var i = 0; i < _measures.length; i++) {
      final m = _measures[i];
      final want = m.multiRest;
      if (want == null) {
        out.add(m);
        continue;
      }
      final absorbed = <Measure>[];
      var j = i + 1;
      while (absorbed.length < want - 1 &&
          j < _measures.length &&
          foldable(_measures[j])) {
        final next = _measures[j];
        absorbed.add(next);
        j++;
        if (next.endRepeat || next.barline != BarlineStyle.normal) break;
      }
      // No covered bars at all: an encoding that writes the multi-rest as ONE
      // bar (older crisp_notation did), so the declared count stands.
      final covered = absorbed.isEmpty ? want : 1 + absorbed.length;
      var elements = m.elements;
      final anchor = elements.whereType<RestElement>().firstOrNull?.id ??
          absorbed
              .expand((a) => a.elements)
              .whereType<RestElement>()
              .firstOrNull
              ?.id;
      if (elements.isEmpty && anchor != null) {
        elements = [
          absorbed.expand((a) => a.elements).firstWhere((e) => e.id == anchor),
        ];
      }
      for (final a in absorbed) {
        for (final e
            in [a.elements, a.voice2, a.voice3, a.voice4].expand((v) => v)) {
          final id = e.id;
          if (id != null && anchor != null && id != anchor) remap[id] = anchor;
        }
      }
      final last = absorbed.isEmpty ? m : absorbed.last;
      out.add(Measure(
        elements,
        tuplets: m.tuplets,
        clefChange: m.clefChange,
        inlineClefs: m.inlineClefs,
        keyChange: m.keyChange,
        timeChange: m.timeChange,
        tempoChange: m.tempoChange,
        inlineTempos: m.inlineTempos,
        startRepeat: m.startRepeat,
        endRepeat: last.endRepeat,
        repeatTimes: last.repeatTimes,
        volta: m.volta,
        voltaNumbers: m.voltaNumbers,
        voltaText: m.voltaText,
        voltaOpenEnd: m.voltaOpenEnd,
        voltaContinued: m.voltaContinued,
        multiRest: covered >= 2 ? covered : null,
        navigation: m.navigation,
        sectionLabel: m.sectionLabel,
        barline: last.barline,
        pickup: m.pickup,
        number: m.number,
        actualDuration: m.actualDuration,
      ));
      i = j - 1;
    }
    _measures
      ..clear()
      ..addAll(out);
    String to(String id) => remap[id] ?? id;
    for (var k = 0; k < _annotations.length; k++) {
      final a = _annotations[k];
      _annotations[k] = Annotation(to(a.elementId), a.text,
          placement: a.placement,
          italic: a.italic,
          bold: a.bold,
          rehearsal: a.rehearsal);
    }
    for (var k = 0; k < _dynamics.length; k++) {
      final d = _dynamics[k];
      _dynamics[k] = DynamicMarking(to(d.elementId), d.level,
          above: d.above, text: d.text);
    }
    for (var k = 0; k < _hairpins.length; k++) {
      final h = _hairpins[k];
      _hairpins[k] =
          Hairpin(to(h.startId), to(h.endId), h.type, above: h.above);
    }
    // A multi-rest keeps its rest only as an anchor: when no mark uses it,
    // it goes, so a plain multi-rest round-trips as the empty bar it was.
    final used = <String>{
      for (final a in _annotations) a.elementId,
      for (final d in _dynamics) d.elementId,
      for (final h in _hairpins) ...[h.startId, h.endId],
      for (final c in _chordSymbols) c.elementId,
      for (final d in _chordDiagrams) d.elementId,
    };
    for (var k = 0; k < _measures.length; k++) {
      final m = _measures[k];
      if (m.multiRest == null) continue;
      final kept = [
        for (final e in m.elements)
          if (e.id != null && used.contains(e.id)) e
      ];
      if (kept.length != m.elements.length) {
        _measures[k] = _withElements(m, kept);
      }
    }
  }

  static Measure _withElements(Measure m, List<MusicElement> elements) =>
      Measure(
        elements,
        tuplets: const [],
        clefChange: m.clefChange,
        inlineClefs: m.inlineClefs,
        keyChange: m.keyChange,
        timeChange: m.timeChange,
        tempoChange: m.tempoChange,
        inlineTempos: m.inlineTempos,
        startRepeat: m.startRepeat,
        endRepeat: m.endRepeat,
        repeatTimes: m.repeatTimes,
        volta: m.volta,
        voltaNumbers: m.voltaNumbers,
        voltaText: m.voltaText,
        voltaOpenEnd: m.voltaOpenEnd,
        voltaContinued: m.voltaContinued,
        multiRest: m.multiRest,
        navigation: m.navigation,
        sectionLabel: m.sectionLabel,
        barline: m.barline,
        pickup: m.pickup,
        number: m.number,
        actualDuration: m.actualDuration,
      );

  static Measure _withMultiRest(Measure m, int? multiRest) => Measure(
        m.elements,
        voice2: m.voice2,
        voice3: m.voice3,
        voice4: m.voice4,
        tuplets: m.tuplets,
        clefChange: m.clefChange,
        inlineClefs: m.inlineClefs,
        keyChange: m.keyChange,
        timeChange: m.timeChange,
        tempoChange: m.tempoChange,
        inlineTempos: m.inlineTempos,
        startRepeat: m.startRepeat,
        endRepeat: m.endRepeat,
        repeatTimes: m.repeatTimes,
        volta: m.volta,
        voltaNumbers: m.voltaNumbers,
        voltaText: m.voltaText,
        voltaOpenEnd: m.voltaOpenEnd,
        voltaContinued: m.voltaContinued,
        multiRest: multiRest,
        measureRepeat: m.measureRepeat,
        navigation: m.navigation,
        sectionLabel: m.sectionLabel,
        barline: m.barline,
        pickup: m.pickup,
        number: m.number,
        actualDuration: m.actualDuration,
      );

  void _openSlur(String number, String? id, [XmlNode? slur]) {
    _openSlurs[number] = id;
    _openSlurPlacement[number] =
        slur == null ? SlurPlacement.auto : _slurPlacementOf(slur);
  }

  final _openSlurPlacement = <String, SlurPlacement>{};

  /// A slur's side: `placement` above/below, else `orientation` over/under,
  /// else the sign of the start's `bezier-y` (MusicXML's y grows UP, so a
  /// positive control point bends the slur over the notes). MuseScore writes
  /// only the bezier hints (#8).
  static SlurPlacement _slurPlacementOf(XmlNode slur) {
    switch (slur.attributes['placement'] ?? slur.attributes['orientation']) {
      case 'above' || 'over':
        return SlurPlacement.above;
      case 'below' || 'under':
        return SlurPlacement.below;
    }
    final y = double.tryParse(slur.attributes['bezier-y'] ?? '');
    if (y == null || y == 0) return SlurPlacement.auto;
    return y > 0 ? SlurPlacement.above : SlurPlacement.below;
  }

  SlurPlacement _placementOf(String number) =>
      _openSlurPlacement[number] ?? SlurPlacement.auto;

  String? _closeSlur(String number) => _openSlurs.remove(number);

  Score read() {
    for (final measureNode in part.childrenNamed('measure')) {
      _readMeasure(measureNode);
    }
    _settleMultiRests();
    // After the multi-rests settle, as a folded rest counts every bar it
    // covers: a file numbered 1..n keeps no override.
    final numbered = keepBreakingBarNumbers(_measures);
    if (!identical(numbered, _measures)) {
      _measures
        ..clear()
        ..addAll(numbered);
    }
    for (final voice in [..._openBeam.keys]) {
      _closeBeam(voice);
    }
    // Tolerate a slur left open at the end (real files carry imbalances — a
    // number reused across a `type="continue"`, or a `stop` lost across a part
    // boundary): an unclosed slur simply never became a `Slur`, so drop it and
    // read the rest rather than aborting the whole document.
    return Score(
      clef: _leadingClef ?? defaultClef,
      keySignature: _leadingKey ?? const KeySignature(0),
      timeSignature: _leadingTime,
      measures: _measures,
      slurs: _slurs,
      dynamics: _dynamics,
      hairpins: _hairpins,
      lyrics: _lyrics,
      annotations: _annotations,
      chordSymbols: _chordSymbols,
      chordDiagrams: _chordDiagrams,
      tabVoicings: [
        for (final entry in _tabStrings.entries)
          TabVoicing(entry.key, entry.value),
      ],
      ottavas: _ottavas,
      glissandos: _glissandos,
      portamentos: _portamentos,
      cueNoteIds: _cueNoteIds,
      beamSpans: _beamSpans,
      crossMeasureBeams: _crossBeams,
      beamsExplicit: _statesBeams,
      repeatsOnReturn: _repeatsOnReturn,
      featheredBeams: _featheredBeams,
      trillExtensions: _trillExtensions,
      pedals: _pedals,
      jazzMarks: _jazzMarks,
      figuredBass: _figuredBass,
      breathMarks: _breathMarks,
      laissezVibrer: _laissezVibrer,
      transposition: _transposition,
      metadata: metadata,
      tempo: _tempo,
    );
  }

  /// Parses a `<transpose>` element (`<diatonic>`/`<chromatic>`/
  /// `<octave-change>`, all signed, describing written → sounding) into a
  /// [Transposition]. Returns null for a no-op transpose.
  static Transposition? _transpositionOf(XmlNode transpose) {
    final diatonic = int.tryParse(transpose.childText('diatonic') ?? '0') ?? 0;
    final chromatic =
        int.tryParse(transpose.childText('chromatic') ?? '0') ?? 0;
    final octave =
        int.tryParse(transpose.childText('octave-change') ?? '0') ?? 0;
    if (diatonic == 0 && chromatic == 0 && octave == 0) return null;
    final down = diatonic < 0 || (diatonic == 0 && chromatic < 0) || octave < 0;
    final interval = _intervalFor(diatonic.abs() + 1, chromatic.abs());
    return Transposition(interval, down: down, octaves: octave.abs());
  }

  /// The [Interval] with diatonic [number] (1..8) spanning [semitones],
  /// deriving the quality from the difference to the major/perfect reference.
  static Interval _intervalFor(int number, int semitones) {
    const majorRef = {1: 0, 2: 2, 3: 4, 4: 5, 5: 7, 6: 9, 7: 11, 8: 12};
    final delta = semitones - (majorRef[number] ?? 0);
    final perfectClass =
        number == 1 || number == 4 || number == 5 || number == 8;
    final quality = perfectClass
        ? (delta <= -1
            ? IntervalQuality.diminished
            : delta == 0
                ? IntervalQuality.perfect
                : IntervalQuality.augmented)
        : (delta <= -2
            ? IntervalQuality.diminished
            : delta == -1
                ? IntervalQuality.minor
                : delta == 0
                    ? IntervalQuality.major
                    : IntervalQuality.augmented);
    return Interval(quality, number);
  }

  /// Parses a `<time>` (or its `<interchangeable>` companion) into a
  /// [TimeSignature] — symbol (common/cut), additive `beats` like `3+2`, and,
  /// when [allowAlternate], an interchangeable [TimeSignature.alternate].
  /// Returns null for `<senza-misura/>` — unmetered music has no meter, which
  /// [Score.timeSignature] already models as null.
  TimeSignature? _parseTimeSig(XmlNode time, {bool allowAlternate = true}) {
    // `<time><senza-misura/></time>` is how MusicXML spells "no meter". It is
    // the normal encoding for Renaissance polyphony transcribed without
    // barlines, so throwing here rejected whole repertoires: 35 of the 78
    // unreadable files in a 3,791-score CPDL sweep were Byrd, Gibbons,
    // Palestrina and Padilla, all of them senza misura.
    if (time.child('senza-misura') != null) return null;
    final symbol = switch (time.attributes['symbol']) {
      'common' => TimeSymbol.common,
      'cut' => TimeSymbol.cut,
      _ => TimeSymbol.numeric,
    };
    final beatsText = time.childText('beats');
    final beatTypeText = time.childText('beat-type');
    if (beatsText == null || beatTypeText == null) {
      throw const FormatException('<time> missing <beats>/<beat-type>');
    }
    final beatUnit = int.parse(beatTypeText);
    final groups = beatsText.contains('+')
        ? beatsText.split('+').map(int.parse).toList()
        : null;
    TimeSignature? alt;
    if (allowAlternate) {
      final inter = time.child('interchangeable');
      if (inter != null) alt = _parseTimeSig(inter, allowAlternate: false);
    }
    final beats =
        groups != null ? groups.reduce((a, b) => a + b) : int.parse(beatsText);
    // A meter the model cannot hold — [TimeSignature] caps beatUnit at 16, and
    // layout keys compound-meter beaming off 8/16 — reads as UNMETERED rather
    // than throwing the score away. `3/32` and `16/32` are legal notation and
    // appear in the corpus; losing the meter costs a barline hint, losing the
    // file costs every note in it. Same trade as the duration clamp above.
    if (TimeSignature.tryParse(beats, beatUnit) == null) {
      return null;
    }
    return groups != null
        ? TimeSignature(
            beats,
            beatUnit,
            components: List.unmodifiable(groups),
            alternate: alt,
          )
        : TimeSignature(beats, beatUnit, symbol: symbol, alternate: alt);
  }

  /// Reassembles a `<figure>` element (prefix/number/suffix) into a compact
  /// figure spec string (`#6`, `6`, `4+`) matching the writer's parse.
  static String _figureText(XmlNode figure) {
    const symbol = {'sharp': '#', 'flat': 'b', 'natural': 'n'};
    final prefix = symbol[figure.childText('prefix')] ?? '';
    final number = figure.childText('figure-number') ?? '';
    final suffixRaw = figure.childText('suffix');
    final extend = figure.child('extend');
    if (number.isEmpty &&
        prefix.isEmpty &&
        suffixRaw == null &&
        extend != null) {
      return '_';
    }
    final extension =
        extend != null && extend.attributes['type'] != 'stop' ? '_' : '';
    // A slash/back-slash suffix is a slashed (raised) digit → trailing `\`.
    final slash =
        (suffixRaw == 'slash' || suffixRaw == 'back-slash') ? r'\' : '';
    final suffix = symbol[suffixRaw] ?? '';
    return '$prefix$number$suffix$slash$extension';
  }

  String _newId() => 'e${idOffset + _nextId++}';

  /// Tempo words read from this part — `<words>` in a direction that also
  /// sets a tempo (a metronome or `<sound tempo>`) — as (bar index, onset in
  /// the bar, text), so another part can inherit them.
  final tempoWords = <(int, Fraction, String)>[];

  /// Bars still covered by the current `<multiple-rest>` (this one included).
  int _multiRestLeft = 0;
  int _multiRestRestId = 0;

  /// The rests a `<multiple-rest>` covers are folded away (or kept only as an
  /// anchor), so they take ids from their own namespace: the notes after a
  /// multi-rest keep the ids they would have had without it, and a written
  /// multi-rest reads back as the same score.
  String _restIdInMultiRest() => 'mr${idOffset + _multiRestRestId++}';

  void _readMeasure(XmlNode measureNode) {
    // An implicit measure (or the conventional number="0") is a pickup.
    final pickup = measureNode.attributes['implicit'] == 'yes' ||
        measureNode.attributes['number'] == '0';
    final elements = <MusicElement>[];
    final voice2 = <MusicElement>[];
    final voice3 = <MusicElement>[];
    final voice4 = <MusicElement>[];
    final voiceLists = [elements, voice2, voice3, voice4];
    final voiceOnsets = List<Fraction>.filled(4, Fraction.zero);
    final voiceOrder = <String>[]; // distinct voice labels in first-seen order
    final tuplets = <TupletSpan>[];
    final precedingClef = _clef;
    final clefs = _measureClefs(measureNode);
    Clef clefAt(Fraction time) {
      for (final entry in clefs.reversed) {
        if (entry.key <= time) return entry.value;
      }
      return precedingClef;
    }

    final inlineClefs = <InlineClefChange>[];
    Clef? clefChange;
    for (final entry in clefs) {
      final clef = entry.value;
      if (clef == _clef) continue;
      _clef = clef;
      if (entry.key == Fraction.zero) {
        if (_leadingSet) {
          clefChange = clef;
        } else {
          _leadingClef = clef;
        }
      } else {
        inlineClefs.add(InlineClefChange(entry.key * Fraction(1, 4), clef));
      }
    }
    KeySignature? keyChange;
    TimeSignature? timeChange;
    // The written length of the bar's whole-measure rest, in divisions.
    int? barRestDivisions;
    // The written length of a plain `<type>whole</type>` rest, in divisions.
    int? wholeRestDivisions;
    // Notes whose <duration> overrode their <type>: (voice, index, type).
    final overridden = <(List<MusicElement>, int, NoteDuration)>[];
    // Notes with a <time-modification>: (voice, index, actual:normal). Those
    // no <tuplet> span claims are timed by a hidden span at the bar's end.
    final modified = <(int, int, (int, int))>[];
    Tempo? tempoChange;
    final inlineTempos = <Fraction, Tempo>{};
    var startRepeat = false;
    var endRepeat = false;
    int? repeatTimes;
    var barline = BarlineStyle.normal;
    // A bar inside an ending opened earlier carries its number too, unless
    // it opens a new repeated section.
    int? volta = measureNode.childrenNamed('barline').any((b) =>
            b.attributes['location'] == 'left' &&
            b.child('repeat')?.attributes['direction'] == 'forward')
        ? null
        : _openVolta;
    var voltaNumbers = volta == null ? const <int>[] : _openVoltaNumbers;
    var voltaText = volta == null ? null : _openVoltaText;
    var voltaCloses = false;
    var voltaOpenEnd = false;
    int? multiRest;
    int? measureRepeat;
    NavigationMark? navigation;

    var pendingGraces = <Pitch>[];
    var pendingGraceStyle = GraceStyle.acciaccatura;
    // Which of [pendingGraces] start a tie (`<tie type="start"/>`).
    var pendingGraceTies = <int>{};
    // Of those, the ones that reach the principal note: a later grace of the
    // same pitch takes the tie first.
    Set<int> graceTiesToMain() => {
          for (final i in pendingGraceTies)
            if (!pendingGraces
                .skip(i + 1)
                .any((g) => g.midiNumber == pendingGraces[i].midiNumber))
              i,
        };
    // Harmony before the next note or rest, with bar-relative onsets.
    final pendingChords = <(
      ({
        Pitch root,
        ChordSymbolKind quality,
        Pitch? bass,
        List<ChordDegree> degrees,
      })?,
      Fraction,
      ChordDiagram?
    )>[];
    void bindPendingChords((String, Fraction) Function(Fraction) anchorAt) {
      for (final (chord, onset, diagram) in pendingChords) {
        final (id, anchorOnset) = anchorAt(onset);
        if (chord != null) {
          _chordSymbols.add(ChordSymbol(
            id,
            chord.root,
            chord.quality,
            bass: chord.bass,
            offset: onset - anchorOnset,
            degrees: chord.degrees,
          ));
        }
        if (diagram != null) {
          _chordDiagrams.add(PlacedChordDiagram(id, diagram));
        }
      }
      pendingChords.clear();
    }

    // Text directions can share a note or rest and keep separate placement.
    final pendingAnnotations =
        <(String, AnnotationPlacement, bool, bool, bool, String?)>[];
    List<String>? pendingFigures;
    // The brackets open in each voice, by their `number` (nested tuplets
    // number their levels): where each starts and the ratio it draws.
    final openTuplets = List.generate(4, (_) => <String, (int, (int, int))>{});

    // Time within the bar, in quarters, as the file counts it (`<duration>`
    // over `<divisions>`): a note advances it (a chord tone shares its
    // onset), `<backup>` rewinds it, `<forward>` skips ahead. Each voice
    // remembers where its last element ended, and a note that starts later is
    // preceded by a hidden rest for the gap. `<forward>` was ignored, and in
    // 60% of the real MusicXML corpus a voice's notes after one were read too
    // early (a bass note on beat 3 landed on beat 1).
    var cursor = Fraction.zero;

    Fraction positionWithOffset(XmlNode? offset) {
      var position = cursor;
      if (offset != null && _divisions > 0) {
        final value = offset.text.trim();
        final point = value.indexOf('.');
        final numerator = int.tryParse(value.replaceFirst('.', ''));
        final denominator = point < 0
            ? 1
            : int.tryParse('1${'0' * (value.length - point - 1)}');
        if (numerator != null && denominator != null) {
          position = position +
              Fraction(numerator, denominator) * Fraction(1, _divisions);
        }
      }
      return position;
    }

    Fraction tempoOnset(XmlNode? offset) {
      final position = positionWithOffset(offset);
      return position < Fraction.zero
          ? Fraction.zero
          : position * Fraction(1, 4);
    }

    void recordTempo(Tempo tempo, Fraction onset) {
      if (onset == Fraction.zero) {
        if (_measures.isEmpty) {
          _tempo ??= tempo;
        } else {
          tempoChange ??= tempo;
        }
      } else {
        inlineTempos.putIfAbsent(onset, () => tempo);
      }
    }

    var barEnd = Fraction.zero;
    var chordStart = Fraction.zero;
    // Whether the current chord's first note was read onto this staff. A
    // chord can straddle the staves (a piano chord's lower notes on the bass
    // staff): its tones on this staff then start a chord of their own here,
    // at the chord's time, rather than joining whatever came before.
    var chordHere = false;
    final voiceEnd = List<Fraction>.filled(4, Fraction.zero);
    void advance(Fraction by) {
      cursor = cursor + by;
      if (cursor > barEnd) barEnd = cursor;
    }

    // A voice is a sequence, so its elements must stand in time order — but
    // a file need not write them so: a voice that changes staff mid-bar, or
    // a cross-staff chord whose lower half is written with its upper half,
    // reaches this staff after music of its voice that sounds later. Each
    // element's span in the bar (in the file's time) is kept beside its
    // voice, and an element starting inside the hidden rests read for a gap
    // takes their place instead of being appended after them.
    final spans = List.generate(4, (_) => <(Fraction, Fraction)>[]);
    final spacers = Set<MusicElement>.identity();
    // The element of each voice that a `<chord/>` tone joins: the last one
    // placed, wherever that went.
    final chordOf = List<int>.filled(4, -1);
    // The slot each voice label's last chord opened in (see below).
    final chordSlot = <String, int>{};

    // The run of gap rests in voice [v] covering [start] to [end], and the
    // rests left of it on each side; null when the time is not all gap.
    // `_hiddenRests` drops a remainder under a 64th, so a run may end that
    // much short of the music after it.
    _GapFill? gapFill(int v, Fraction start, Fraction end) {
      final voice = voiceLists[v], at = spans[v];
      final slack = Fraction(1, 16);
      for (var i = 0; i < voice.length; i++) {
        if (!spacers.contains(voice[i]) ||
            at[i].$1 > start ||
            at[i].$2 <= start) {
          continue;
        }
        var k = i;
        while (at[k].$2 < end - slack &&
            k + 1 < voice.length &&
            spacers.contains(voice[k + 1]) &&
            at[k + 1].$1 == at[k].$2) {
          k++;
        }
        if (at[k].$2 < end - slack) return null;
        return (
          from: i,
          to: k,
          before: _hiddenRests(start - at[i].$1),
          after: _hiddenRests(at[k].$2 - end),
        );
      }
      return null;
    }

    void addGapRests(int v, List<RestElement> rests, Fraction from) {
      for (final r in rests) {
        final to = from + r.duration.toFraction() * Fraction(4, 1);
        voiceLists[v].add(r);
        spans[v].add((from, to));
        from = to;
      }
      spacers.addAll(rests);
    }

    // Places [e] in voice [v] — appended, or into [fill] — keeping every
    // index into the voice pointing at the element it did; returns its index.
    int place(
        int v, MusicElement e, Fraction start, Fraction end, _GapFill? fill) {
      final voice = voiceLists[v];
      if (fill == null) {
        voice.add(e);
        spans[v].add((start, end));
        return chordOf[v] = voice.length - 1;
      }
      final (:from, :to, :before, :after) = fill;
      final placed = [...before, e, ...after];
      final times = <(Fraction, Fraction)>[];
      var t = spans[v][from].$1;
      for (final r in before) {
        times.add((t, t = t + r.duration.toFraction() * Fraction(4, 1)));
      }
      times.add((start, end));
      t = end;
      for (final r in after) {
        times.add((t, t = t + r.duration.toFraction() * Fraction(4, 1)));
      }
      spacers.removeAll(voice.sublist(from, to + 1));
      spacers
        ..addAll(before)
        ..addAll(after);
      voice.replaceRange(from, to + 1, placed);
      spans[v].replaceRange(from, to + 1, times);
      final delta = placed.length - (to - from + 1);
      int moved(int i) => i > to ? i + delta : i;
      for (var i = 0; i < tuplets.length; i++) {
        final span = tuplets[i];
        if (span.voice != v) continue;
        // A span over the replaced rests keeps all their replacements.
        tuplets[i] = TupletSpan(
          span.startIndex >= from && span.startIndex <= to
              ? from
              : moved(span.startIndex),
          span.endIndex >= from && span.endIndex <= to
              ? from + placed.length - 1
              : moved(span.endIndex),
          actual: span.actual,
          normal: span.normal,
          voice: v,
          hidden: span.hidden,
        );
      }
      for (var i = 0; i < overridden.length; i++) {
        final (list, index, written) = overridden[i];
        if (identical(list, voice)) {
          overridden[i] = (list, moved(index), written);
        }
      }
      for (var i = 0; i < modified.length; i++) {
        final (voiceOf, index, ratio) = modified[i];
        if (voiceOf == v) modified[i] = (v, moved(index), ratio);
      }
      openTuplets[v].updateAll((_, open) => (moved(open.$1), open.$2));
      return chordOf[v] = from + before.length;
    }

    // A voice labelled past 4 takes its slot in the order its notes come,
    // and a cross-staff chord's tones written with their upper half come
    // before all of this staff's own music: the staff's own notes claim
    // their slots first, so those tones cannot take another voice's.
    for (final node in measureNode.childrenNamed('note')) {
      if (_isForStaff(node) &&
          node.child('chord') == null &&
          node.child('grace') == null &&
          node.attributes['print-object'] != 'no') {
        _voiceIndexOf(node.childText('voice') ?? '1', voiceOrder);
      }
    }

    for (final node in measureNode.children) {
      switch (node.name) {
        case 'backup':
          cursor = cursor - _lengthOf(node, _divisions);
          if (cursor < Fraction.zero) cursor = Fraction.zero;
        case 'forward':
          advance(_lengthOf(node, _divisions));
        case 'sound':
          // A bare `<sound tempo>` in the bar (as this writer emits for an
          // unprinted tempo): playback tempo, no printed mark.
          final t = _soundTempo(node);
          if (t != null) recordTempo(t, tempoOnset(node.child('offset')));
        case 'attributes':
          final divisions = int.tryParse(node.childText('divisions') ?? '');
          if (divisions != null) _divisions = divisions;
          final keyNode = node.child('key');
          KeySignature? key;
          final keySteps =
              keyNode?.childrenNamed('key-step').toList() ?? const [];
          if (keySteps.isNotEmpty) {
            // Non-traditional key signature: key-step/key-alter pairs.
            final keyAlters = keyNode!.childrenNamed('key-alter').toList();
            final accidentals = <KeyAccidental>[];
            for (var i = 0; i < keySteps.length; i++) {
              final step =
                  Step.values.asNameMap()[keySteps[i].text.toLowerCase()];
              final alter = i < keyAlters.length
                  ? int.tryParse(keyAlters[i].text) ?? 0
                  : 0;
              if (step != null) accidentals.add(KeyAccidental(step, alter));
            }
            if (accidentals.isNotEmpty) {
              key = KeySignature.custom(accidentals);
            }
          } else {
            final fifths = int.tryParse(keyNode?.childText('fifths') ?? '');
            if (fifths != null) key = KeySignature.fromFifths(fifths);
          }
          if (key != null) {
            if (!_leadingSet) {
              _key = key;
              _leadingKey = key;
            } else if (key != (_key ?? const KeySignature(0))) {
              keyChange = key;
              _key = key; // advance the running key (mirrors _clef)
            }
          }
          final time = node.child('time');
          if (time != null) {
            final signature = _parseTimeSig(time);
            // A null signature means `<senza-misura/>`: leave the score
            // unmetered rather than inventing a meter for it.
            if (signature != null) {
              _meter = signature;
              if (!_leadingSet) {
                _leadingTime = signature;
              } else {
                // ⚠️ A RESTATED meter is recorded, not suppressed. A file that writes its
                // meter again mid-piece is saying something, and dropping it broke the
                // round trip for ~16% of kern files — the single largest remaining cause
                // in `krn -> lilypond`. The old fear was that redundant exports would draw
                // a meter at every bar; they cannot, because `layout_engine` guards
                // `timeChange != _time` before DRAWING one. Measured first: only 2 of 681
                // MusicXML files and 0 of 25 kern files restate in >50% of bars.
                timeChange = signature;
              }
            }
          }
          final multipleRest =
              node.child('measure-style')?.childText('multiple-rest');
          if (multipleRest != null) {
            multiRest = int.tryParse(multipleRest);
            if (collapseMultiRests && (multiRest ?? 0) >= 2) {
              _multiRestLeft = multiRest!;
            }
          }
          final repeatNode =
              node.child('measure-style')?.child('measure-repeat');
          if (repeatNode != null && repeatNode.attributes['type'] != 'stop') {
            // The model holds 1, 2 or 4 bars. `@slashes` states it; the element
            // text repeats it, and either may be absent.
            measureRepeat = int.tryParse(repeatNode.attributes['slashes'] ??
                    repeatNode.text.trim()) ??
                1;
          }
          final transpose = node.child('transpose');
          if (transpose != null) {
            _transposition = _transpositionOf(transpose) ?? _transposition;
          }
        case 'barline':
          final repeat = node.child('repeat');
          if (repeat != null) {
            if (repeat.attributes['direction'] == 'forward') {
              startRepeat = true;
            } else if (repeat.attributes['direction'] == 'backward') {
              endRepeat = true;
              // `times` counts every play of the section; 2 is the default.
              final times = int.tryParse(repeat.attributes['times'] ?? '');
              if (times != null && times > 2) repeatTimes = times;
            }
          }
          final ending = node.child('ending');
          switch (ending?.attributes['type']) {
            case 'start':
              // `number` lists every pass the ending is taken on ("1, 2");
              // its text content, when present, is the printed label.
              final numbers = [
                for (final n in (ending!.attributes['number'] ?? '1')
                    .split(RegExp(r'[,\s]+')))
                  if (int.tryParse(n) case final v? when v >= 1) v,
              ];
              volta = numbers.isEmpty ? null : numbers.first;
              voltaNumbers = numbers.length > 1 ? numbers : const [];
              // Exporters routinely restate the number ("1."); only a label
              // that says more is kept.
              voltaText =
                  volta == null ? null : voltaTextOf(ending.text, numbers);
              voltaCloses = false;
              voltaOpenEnd = false;
            case 'stop' || 'discontinue':
              // A stop on a LEFT barline ends the ending before this bar.
              if (node.attributes['location'] == 'left') {
                volta = null;
                voltaNumbers = const [];
                voltaText = null;
              } else {
                voltaCloses = true;
                // A discontinue leaves the bracket open: no closing hook.
                voltaOpenEnd = ending!.attributes['type'] == 'discontinue';
              }
          }
          // A styled right barline (double, final, dashed…). Repeat barlines
          // are handled above and take precedence.
          if (repeat == null && node.attributes['location'] != 'left') {
            barline = switch (node.childText('bar-style')) {
              'light-light' => BarlineStyle.doubleBar,
              'light-heavy' => BarlineStyle.finalBar,
              'heavy' => BarlineStyle.heavy,
              'dashed' => BarlineStyle.dashed,
              'dotted' => BarlineStyle.dotted,
              'tick' => BarlineStyle.tick,
              'short' => BarlineStyle.short,
              'heavy-light' => BarlineStyle.reverseFinal,
              'none' => BarlineStyle.none,
              _ => barline,
            };
          }
        case 'direction':
          if (!_isForStaff(node)) break;
          final dynamics = node
              .childrenNamed('direction-type')
              .expand((type) => type.childrenNamed('dynamics'))
              .toList();
          final voiceText = node.childText('voice')?.trim();
          final directionVoice = voiceText == '' ? null : voiceText;
          for (final group in dynamics) {
            final placement =
                group.attributes['placement'] ?? node.attributes['placement'];
            for (final mark in group.children) {
              if (_dynamicLevels[mark.name] case final level?) {
                _pendingDynamics.add((
                  level,
                  placement == 'above',
                  directionVoice,
                  null,
                ));
              } else if (mark.name == 'other-dynamics') {
                // "poco f", "sfzp": printed as written, played at the level
                // its words name. Words that name none are not a dynamic.
                final text = mark.text.trim();
                if (DynamicMarking.levelIn(text) case final level?) {
                  _pendingDynamics.add((
                    level,
                    placement == 'above',
                    directionVoice,
                    text,
                  ));
                }
              }
            }
          }
          final wedge = _directionChild(node, 'wedge');
          if (wedge != null) {
            _handleWedge(wedge,
                voice: directionVoice,
                above: node.attributes['placement'] == 'above');
          }
          final shift = _directionChild(node, 'octave-shift');
          if (shift != null) _handleOctaveShift(shift, directionVoice);
          final pedal = _directionChild(node, 'pedal');
          if (pedal != null) _handlePedal(pedal, directionVoice);
          final metronome = _directionChild(node, 'metronome');
          // A printed <metronome> wins; <sound tempo="..."> is the fallback.
          // That order matters: when a file carries both they can disagree (a
          // "swing" mark printed as quarter=120 while playback says 96), and the
          // score should read as what it PRINTS. But when there is no printed
          // mark, <sound tempo> is the only tempo in the file — ignoring it, as
          // this did, silently imported those scores with no tempo at all.
          final t =
              metronome != null ? _tempoOf(metronome) : _soundTempoOf(node);
          final words =
              _directionWords(node, aroundMetronome: metronome != null);
          if (t != null) {
            final sound = node.child('sound');
            final offset = node.child('offset');
            final affectsTempo = offset?.attributes['sound'] == 'yes' ||
                (sound?.attributes['tempo'] == null &&
                    offset?.attributes['sound'] != 'no');
            final onset = tempoOnset(
                sound?.child('offset') ?? (affectsTempo ? offset : null));
            recordTempo(t, onset);
            if (words.isNotEmpty && dynamics.isEmpty) {
              tempoWords.add((_measures.length, onset, words));
            }
          }
          navigation ??= _navigationOf(node);
          if (_navigationOf(node) case final mark? when _isReturn(mark)) {
            final text = _directionChild(node, 'words')?.text.trim() ?? '';
            if (_withRepeats.hasMatch(text)) _repeatsOnReturn = true;
          }
          final placement = node.attributes['placement'] == 'below'
              ? AnnotationPlacement.below
              : AnnotationPlacement.above;
          // Plain <words> that are not a navigation label are a text
          // annotation — ALL of the direction's runs, not just the first.
          if (words.isNotEmpty &&
              _navigationOf(node) == null &&
              dynamics.isEmpty) {
            final wordsNode = _directionChild(node, 'words');
            pendingAnnotations.add((
              words,
              placement,
              wordsNode?.attributes['font-style'] == 'italic',
              wordsNode?.attributes['font-weight'] == 'bold',
              false,
              directionVoice,
            ));
          }
          for (final type in node.childrenNamed('direction-type')) {
            for (final rehearsal in type.childrenNamed('rehearsal')) {
              final label = rehearsal.text.trim();
              if (label.isEmpty) continue;
              pendingAnnotations.add((
                label,
                placement,
                rehearsal.attributes['font-style'] == 'italic',
                rehearsal.attributes['font-weight'] == 'bold',
                true,
                directionVoice,
              ));
            }
          }
        case 'harmony':
          if (!_isForStaff(node)) break;
          final chord = _chordSymbolOf(node);
          final frame = node.child('frame');
          final diagram = frame == null
              ? null
              : _readChordFrame(frame,
                  name: chord == null
                      ? node.child('kind')?.attributes['text']
                      : null);
          if (chord != null || diagram != null) {
            final onset = positionWithOffset(node.child('offset'));
            pendingChords.add((chord, onset * Fraction(1, 4), diagram));
          }
        case 'figured-bass':
          pendingFigures = [
            for (final fig in node.childrenNamed('figure')) _figureText(fig),
          ];
        case 'note':
          // Every note takes its time, imported or not (another staff's, a
          // hidden one): the next note of a voice starts after it.
          final timed = _advancesCursor(node);
          final noteStart = timed ? cursor : chordStart;
          if (timed) {
            chordStart = cursor;
            advance(_lengthOf(node, _divisions));
          }
          // Every note's slur marks count, imported or not: a stop that was
          // skipped left its start open, and the next stop with that number
          // paired with it, a slur many bars long. ~30% of the quartet
          // corpus's slurs stacked up past the staff (y -65) this way.
          // A hidden note or rest draws nothing, but in a voice the bar draws
          // it keeps its time, as a spacer: as a gap before the next note a
          // hidden note lost a bar's last beat, a tuplet it opened, or a
          // length no rest can spell. A voice only hidden notes play stays out
          // of the model, unless the bar draws nothing at all, and so does one
          // only hidden rests play when it is labelled past 4: it took a slot
          // a drawn voice needed (a piano staff's fifth voice was put after
          // the fourth's notes, and the bar ran long). Voices 1-4 own their
          // slots, so their rests stay.
          final hidden = node.attributes['print-object'] == 'no';
          final label = node.childText('voice') ?? '1';
          final number = int.tryParse(label.trim());
          final ownSlot = number != null && number >= 1 && number <= 4;
          final spacer = hidden &&
              timed &&
              (voiceOrder.contains(label) ||
                  ownSlot &&
                      (node.child('rest') != null || voiceOrder.isEmpty));
          if (!_isForStaff(node) || hidden && !spacer) {
            if (timed) chordHere = false;
            // A tone of the chord just opened here, written on another staff.
            if (!timed &&
                !hidden &&
                chordHere &&
                node.child('grace') == null &&
                node.child('pitch') != null &&
                _lastOpened != null) {
              crossChordOpeners[(_measures.length, noteStart)] = _lastOpened!;
            }
            _skipSlurMarks(node);
            break;
          }
          final grace = node.child('grace');
          if (grace != null) {
            for (final (type, number) in _slurMarks(node)) {
              if (type == 'start') {
                _graceSlurStarts.add(number);
              } else {
                // A slur INTO a grace note ends at the note before it.
                final start = _closeSlur(number);
                final end = _lastNoteOfVoice[
                    _voiceIndexOf(node.childText('voice') ?? '1', voiceOrder)];
                if (start != null && end != null && start != end) {
                  _slurs.add(Slur(start, end));
                }
              }
            }
            final pitch =
                _pitchOf(node.child('pitch'), node.child('accidental'));
            if (pitch != null) {
              // A grace tied into the principal note: the principal does
              // not strike that pitch again (see
              // NoteElement.graceTiesToMain).
              if (_startsTie(node)) pendingGraceTies.add(pendingGraces.length);
              pendingGraces.add(pitch);
            }
            if (grace.attributes['slash'] == 'no') {
              pendingGraceStyle = GraceStyle.appoggiatura;
            }
            break;
          }
          final voiceLabel = node.childText('voice') ?? '1';
          // A chord tone whose chord began on another staff starts the
          // chord on this one.
          final opensChord = timed || !chordHere;
          var voiceIndex = opensChord
              ? _voiceIndexOf(voiceLabel, voiceOrder, claim: timed)
              : chordSlot[voiceLabel] ?? _voiceIndexOf(voiceLabel, voiceOrder);
          final noteEnd = noteStart + _lengthOf(node, _divisions);
          _GapFill? fill;
          if (opensChord) {
            var gap = noteStart - voiceEnd[voiceIndex];
            if (gap < Fraction.zero) {
              fill = gapFill(voiceIndex, noteStart, noteEnd);
            }
            // A staff can hold more voices than the model's four: a voice
            // labelled past 4 then shares a slot, and a note that slot is
            // still sounding at went after its notes, lengthening the bar.
            // It goes to a slot that is free at its onset instead.
            final number = int.tryParse(voiceLabel.trim());
            if (gap < Fraction.zero &&
                fill == null &&
                (number == null || number < 1 || number > 4)) {
              for (var v = 0; v < 4; v++) {
                if (v == voiceIndex) continue;
                if (noteStart >= voiceEnd[v]) {
                  voiceIndex = v;
                  gap = noteStart - voiceEnd[v];
                  break;
                }
                if (gapFill(v, noteStart, noteEnd) case final free?) {
                  voiceIndex = v;
                  fill = free;
                  break;
                }
              }
              // No slot is free at its onset (a fifth voice sounding with
              // all four): it joins, as chord tones, a note that starts
              // with it. Appended after a slot's notes it ran past the bar,
              // and the bar came back longer from a round trip.
              final pitch = _soundingPitchOf(node, clefAt(noteStart));
              if (gap < Fraction.zero &&
                  fill == null &&
                  pitch != null &&
                  node.child('rest') == null) {
                var joined = false;
                for (var v = 0; v < 4 && !joined; v++) {
                  final list = voiceLists[v];
                  var t = Fraction.zero;
                  for (var k = 0; k < list.length && t <= noteStart; k++) {
                    final e = list[k];
                    if (t == noteStart && e is NoteElement) {
                      list[k] = _addChordPitch(e, pitch, node,
                          notehead: _noteheadOf(node), deduplicate: true);
                      chordSlot[voiceLabel] = v;
                      chordOf[v] = k;
                      joined = true;
                      break;
                    }
                    t = t + e.duration.toFraction();
                  }
                }
                if (joined) {
                  chordHere = true;
                  break;
                }
              }
            }
            chordSlot[voiceLabel] = voiceIndex;
            if (fill == null) {
              if (gap > Fraction.zero) {
                final rests = _hiddenRests(gap);
                addGapRests(voiceIndex, rests, voiceEnd[voiceIndex]);
                for (final r in rests) {
                  voiceOnsets[voiceIndex] =
                      voiceOnsets[voiceIndex] + r.duration.toFraction();
                }
              }
              voiceEnd[voiceIndex] = noteEnd;
            }
            chordHere = true;
          }
          final target = voiceLists[voiceIndex];

          if (!opensChord && chordOf[voiceIndex] >= 0) {
            final at = chordOf[voiceIndex];
            final last = target[at];
            if (last is NoteElement) {
              // An unpitched chord tone (a snare struck with the hi-hat) is
              // a tone of the chord too.
              final pitch = _soundingPitchOf(node, clefAt(noteStart));
              final notehead = _noteheadOf(node);
              if (pitch != null &&
                  (node.child('unpitched') == null ||
                      _matchingChordTone(last, pitch, notehead) == -1)) {
                target[at] =
                    _addChordPitch(last, pitch, node, notehead: notehead);
                // A chord tone's marks belong to the chord: a slur stop on
                // the second note of a double stop was dropped.
                _readSpans(node, last.id!);
              }
              break;
            }
          }

          // Lazy: a spacer never takes an id, so the ids of the notes after
          // it are the ones they had before spacers were read.
          late final id = _multiRestLeft > 0 && node.child('rest') != null
              ? _restIdInMultiRest()
              : _newId();
          final duration = _durationOf(node);
          // Percussion notes carry <unpitched> (display-step/octave for the
          // staff line) instead of <pitch>. A note that is neither pitched,
          // unpitched, nor a rest keeps its timing as a rest rather than
          // aborting the whole import.
          final pitch = _soundingPitchOf(node, clefAt(noteStart));
          int at;
          if (hidden) {
            // A spacer: no id to hang marks on, so text or a dynamic waiting
            // for the next note keeps waiting.
            at = place(voiceIndex, RestElement(duration, hidden: true),
                noteStart, noteEnd, fill);
          } else if (node.child('rest') != null || pitch == null) {
            if (node.child('rest')?.attributes['measure'] == 'yes') {
              barRestDivisions = int.tryParse(node.childText('duration') ?? '');
            } else if (node.childText('type') == 'whole') {
              wholeRestDivisions =
                  int.tryParse(node.childText('duration') ?? '');
            }
            at = place(voiceIndex, RestElement(duration, id: id), noteStart,
                noteEnd, fill);
            if (_writtenOverride case final written?) {
              overridden.add((target, at, written));
            }
          } else {
            at = place(
              voiceIndex,
              NoteElement(
                pitches: [pitch],
                duration: duration,
                // A SMuFL sign of its own always shows (Pitch.accidentalGlyph).
                showAccidental: node.child('accidental') != null &&
                        node.child('accidental')!.attributes['smufl'] == null
                    ? true
                    : null,
                tieToNext: _startsTie(node),
                articulations: _articulationsOf(node),
                graceNotes: pendingGraces.isEmpty ? const [] : pendingGraces,
                graceStyle: pendingGraceStyle,
                graceTiesToMain:
                    pendingGraceTies.isEmpty ? const {} : graceTiesToMain(),
                ornament: _ornamentOf(node),
                fingerings: _fingeringsOf(node),
                arpeggio: _arpeggioOf(node),
                tremolo: _tremoloOf(node),
                flutterTongue: _flutterOf(node),
                notehead: _noteheadOf(node),
                stemsDown: switch (node.childText('stem')) {
                  'down' => true,
                  'up' => false,
                  _ => null, // none, double, or unstated
                },
                id: id,
              ),
              noteStart,
              noteEnd,
              fill,
            );
            if (_writtenOverride case final written?) {
              overridden.add((target, at, written));
            }
            _noteVoice[id] = voiceIndex;
            _readTabString(node, id, 1, 0);
            if (opensChord) {
              _lastOpened = id;
              // The chord began on another staff: this half continues it.
              if (!timed) {
                crossChordContinuers[(_measures.length, noteStart)] = id;
              }
            }
            // A note placed before music already read is not the voice's
            // last.
            if (fill == null) _lastNoteOfVoice[voiceIndex] = id;
            _bindPendingSpans(id, voiceIndex, label.trim());
            pendingGraces = <Pitch>[];
            pendingGraceStyle = GraceStyle.acciaccatura;
            pendingGraceTies = <int>{};
            if (pendingFigures != null) {
              if (pendingFigures.isNotEmpty) {
                _figuredBass.add(FiguredBass(id, pendingFigures));
              }
              pendingFigures = null;
            }
            // `<cue/>` marks a small-print reference to another part. Without
            // it the note reads as one the player is meant to play.
            if (node.child('cue') != null) _cueNoteIds.add(id);
            _readSpans(node, id);
            _readLyric(node, id);
            _readBeam(node, id, voiceIndex);
            final jazz = _jazzOf(node);
            if (jazz != null) _jazzMarks.add(JazzMark(id, jazz));
            final breath = _breathOf(node);
            if (breath != null) _breathMarks.add(BreathMark(id, breath));
            final lv = _laissezVibrerOf(node, id);
            if (lv != null) _laissezVibrer.add(lv);
          }
          if (!hidden) {
            final writtenVoice = label.trim();
            pendingAnnotations.removeWhere((pending) {
              final (text, placement, italic, bold, rehearsal, voice) = pending;
              if (voice != null && voice != writtenVoice) return false;
              _annotations.add(Annotation(id, text,
                  placement: placement,
                  italic: italic,
                  bold: bold,
                  rehearsal: rehearsal));
              return true;
            });
            _pendingDynamics.removeWhere((pending) {
              final (level, above, voice, text) = pending;
              if (voice != null && voice != writtenVoice) return false;
              _dynamics
                  .add(DynamicMarking(id, level, above: above, text: text));
              return true;
            });
            if (pendingChords.isNotEmpty) {
              final onset = noteStart * Fraction(1, 4);
              bindPendingChords((_) => (id, onset));
            }
          }
          // Placed into gap rests, it takes their time rather than adding.
          if (fill == null) {
            voiceOnsets[voiceIndex] =
                voiceOnsets[voiceIndex] + duration.toFraction();
          }

          // ALL the marks, not just the first: a one-note group carries its
          // start AND its stop on the same note, and taking only the first left
          // the span open forever, so it was dropped. Those groups are ordinary
          // — a single note bracketed 6:4 is how a corpus ABC file writes a
          // quarter that sounds where a dotted quarter is written.
          final tupletMarks = _notations(node)
              .expand((n) => n.childrenNamed('tuplet'))
              .toList();
          final modification = node.child('time-modification');
          if (modification != null) {
            final actual =
                int.tryParse(modification.childText('actual-notes') ?? '');
            final normal =
                int.tryParse(modification.childText('normal-notes') ?? '');
            if (actual != null && normal != null) {
              modified.add((voiceIndex, at, (actual, normal)));
            }
          }
          final actualNotes =
              int.tryParse(modification?.childText('actual-notes') ?? '');
          final normalNotes =
              int.tryParse(modification?.childText('normal-notes') ?? '');
          // The brackets open in this voice, by number: nested tuplets number
          // their levels. Starts first, then stops, so a one-note group (its
          // start and stop on one note) spans that note.
          final open = openTuplets[voiceIndex];
          if (actualNotes != null && normalNotes != null) {
            for (final mark in tupletMarks) {
              if (mark.attributes['type'] != 'start') continue;
              // A nested bracket states its own ratio in <tuplet-actual> and
              // <tuplet-normal>; the note's <time-modification> is then the
              // product of all the levels. Without them the bracket's ratio
              // is the note's. Whatever the brackets leave of the
              // time-modification is timed by a hidden span (see
              // [_timeUnmarkedModifications]), so the note always sounds
              // exactly its <time-modification>.
              int? digit(String child) => int.tryParse(
                  mark.child(child)?.childText('tuplet-number') ?? '');
              final ownActual = digit('tuplet-actual');
              final ownNormal = digit('tuplet-normal');
              final ratio = ownActual != null && ownNormal != null
                  ? (ownActual, ownNormal)
                  : (actualNotes, normalNotes);
              open[mark.attributes['number'] ?? '1'] = (at, ratio);
            }
          }
          for (final mark in tupletMarks) {
            if (mark.attributes['type'] != 'stop') continue;
            final opened = open.remove(mark.attributes['number'] ?? '1');
            // A stop placed before its start (a group read out of order)
            // spans nothing.
            if (opened == null || opened.$1 > at) continue;
            final (from, ratio) = opened;
            final to = at;
            if (ratio.$1 >= 2) {
              // Not over the hidden rests that stand for another staff's
              // notes in the group (a group crossing staves): they hold real
              // time already, and a span over them stretched or squeezed it
              // twice. The bracket is cut into the runs of this staff's own.
              var runStart = -1;
              for (var k = from; k <= to + 1; k++) {
                final member = k <= to && !spacers.contains(target[k]);
                if (member && runStart < 0) runStart = k;
                if (!member && runStart >= 0) {
                  addClosedTuplet(
                      tuplets,
                      TupletSpan(runStart, k - 1,
                          actual: ratio.$1,
                          normal: ratio.$2,
                          voice: voiceIndex));
                  runStart = -1;
                }
              }
            } else {
              // `<actual-notes>1</actual-notes>` — one note in the time of N.
              // A legal time-modification (a corpus Mass uses 1:4) but NOT a
              // tuplet: `TupletSpan` asserts `actual >= 2`, so building one here
              // makes a Measure the model forbids, and it only survived because
              // `dart run` has assertions off. It is a display device for a
              // LONGER note, so fold the ratio into the written value instead —
              // which is lossless when the result is a real note value, and
              // every 1:N is (1/16 x 4 = a quarter).
              _absorbRatio(target, from, to, ratio.$2, ratio.$1);
            }
          }
        default:
          break; // print/sound…: ignored
      }
    }

    _timeUnmarkedModifications(modified, tuplets);

    // A measure-repeat bar (`<measure-repeat>`) stands for the bar before
    // it; the notes a file writes into it are a playback copy, and the model
    // holds none there.
    if (const [1, 2, 4].contains(measureRepeat)) {
      for (final v in voiceLists) {
        v.clear();
      }
      tuplets.clear();
    }

    // A bar with nothing imported in it (a `print-object="no"` whole-bar
    // rest, or only another staff's notes) keeps its length as a spacer, so
    // it is still a bar wide.
    if (voiceLists.every((v) => v.isEmpty) &&
        barEnd > Fraction.zero &&
        measureRepeat == null &&
        multiRest == null) {
      elements.addAll(_hiddenRests(barEnd));
    }

    _leadingSet = true;
    if (_multiRestLeft > 0) _multiRestLeft--;
    // `<measure-style><multiple-rest>` is a DISPLAY instruction, and a file can
    // contradict itself: this corpus has a MuseScore export whose measure 52
    // declares a 2-bar multi-rest and then carries two half notes. A bar with
    // music in it is not a multi-measure rest, whatever the markup says, and
    // storing that contradiction makes every consumer defend against it — the
    // ABC writer dropped the notes outright and the layout engine drew a
    // multi-rest instead of them. Normalise here, at the boundary.
    final hasNotes = [elements, voice2, voice3, voice4]
        .any((v) => v.any((e) => e is NoteElement));
    if (multiRest != null && hasNotes) {
      multiRest = null;
    }
    // The bar's whole-measure rest stays: it anchors any text, tempo or
    // dynamic set on the silent stretch (#11 — "Adagio" over bar 1 of a part
    // that opens with eight bars' rest). Dropping it crashed layout.
    // A `:|` closes an ending even when the file forgets its stop.
    _openVolta = voltaCloses || endRepeat ? null : volta;
    _openVoltaNumbers = _openVolta == null ? const [] : voltaNumbers;
    _openVoltaText = _openVolta == null ? null : voltaText;
    _trustTypesIfTheyFit(elements, overridden,
        pickup: pickup,
        plain: voice2.isEmpty &&
            voice3.isEmpty &&
            voice4.isEmpty &&
            tuplets.isEmpty);
    // A bar rest written longer or shorter than the meter — a pickup, the
    // bar before a repeat that a pickup completes — keeps its written length,
    // as does one in an unmetered (senza-misura) bar, which has no other;
    // a whole rest otherwise fills the meter's bar.
    Fraction? actualDuration;
    final restAlone = elements.length == 1 &&
        voice2.isEmpty &&
        voice3.isEmpty &&
        voice4.isEmpty;
    // So it does beside another voice, when the bar's music ends with it:
    // a piano's quarter-note bar before a repeat, its second voice resting.
    if (barRestDivisions != null &&
        (restAlone || barEnd == Fraction(barRestDivisions, _divisions))) {
      final written = Fraction(barRestDivisions, _divisions * 4);
      if (written != _meter?.toFraction()) actualDuration = written;
    } else if (wholeRestDivisions != null &&
        _meter != null &&
        restAlone &&
        elements.single is RestElement) {
      // A whole rest that says it lasts a whole note, alone in a longer bar
      // (a half bar of 4/2 before a double bar), rests that whole note: it is
      // not the bar rest a whole rest stands for in a shorter meter.
      final written = Fraction(wholeRestDivisions, _divisions * 4);
      if (written == Fraction(1, 1) &&
          written.compareTo(_meter!.toFraction()) < 0) {
        actualDuration = written;
      }
    }
    _measures.add(
      Measure(
        elements,
        actualDuration: actualDuration,
        voice2: voice2,
        voice3: voice3,
        voice4: voice4,
        tuplets: tuplets,
        clefChange: clefChange,
        inlineClefs: inlineClefs,
        keyChange: keyChange,
        timeChange: timeChange,
        tempoChange: tempoChange,
        inlineTempos: [
          for (final entry
              in inlineTempos.entries.toList()
                ..sort((a, b) => a.key.compareTo(b.key)))
            InlineTempoChange(entry.key, entry.value),
        ],
        startRepeat: startRepeat,
        endRepeat: endRepeat,
        repeatTimes: repeatTimes,
        volta: volta,
        voltaNumbers: volta == null ? const [] : voltaNumbers,
        voltaText: volta == null ? null : voltaText,
        voltaOpenEnd: volta != null && voltaOpenEnd,
        multiRest: multiRest != null && multiRest >= 2 ? multiRest : null,
        // The model allows 1, 2 or 4 bars and asserts it, so anything else
        // from a third-party file is dropped rather than crashing the import.
        measureRepeat:
            const [1, 2, 4].contains(measureRepeat) ? measureRepeat : null,
        navigation: navigation,
        barline: barline,
        pickup: pickup,
        // Every stated number for now; `read` keeps only those that break
        // the running count.
        number:
            pickup ? null : statedBarNumber(measureNode.attributes['number']),
      ),
    );
    if (pendingChords.isNotEmpty) {
      // Some files put harmony after the notes and use offsets to point back
      // into the bar. Find an anchor in the first voice with written events.
      final measure = _measures.last;
      for (final (voice, events) in voiceLists.indexed) {
        var onset = Fraction.zero;
        final anchors = <(String, Fraction)>[];
        for (final (index, event) in events.indexed) {
          if (event.id case final id?) anchors.add((id, onset));
          onset += measure.effectiveDurationAt(index, voice: voice);
        }
        if (anchors.isEmpty) continue;
        bindPendingChords((time) => anchors.lastWhere(
              (anchor) => anchor.$2 <= time,
              orElse: () => anchors.first,
            ));
        break;
      }
    }
  }

  /// Adds a hidden [TupletSpan] over each run of notes whose
  /// `<time-modification>` no `<tuplet>` span covers.
  ///
  /// The ratio is what times a note; `<tuplet>` only draws the bracket. A file
  /// may state the ratio alone — the two halves of a half-note tremolo, each
  /// sounding a quarter (2:1), are written so — and reading only bracketed
  /// groups played those notes at their written length: a bar of tremolos
  /// ran twice as long as its meter.
  static void _timeUnmarkedModifications(
      List<(int, int, (int, int))> modified, List<TupletSpan> tuplets) {
    // Per voice and note: the ratio the brackets leave over, and which
    // brackets cover the note (a run of hidden timing never crosses a
    // bracket's edge, so the spans stay nested).
    final byVoice = <int, Map<int, ((int, int), List<TupletSpan>)>>{};
    for (final (v, index, ratio) in modified) {
      final (actual, normal) = ratio;
      if (actual < 1 || normal < 1) continue;
      final covering = [
        for (final t in tuplets)
          if (t.voice == v && t.contains(index)) t
      ];
      // What the note's time-modification says it sounds, over what the
      // brackets covering it already make it sound.
      var left = Fraction(normal, actual);
      for (final t in covering) {
        left = left * Fraction(t.actual, t.normal);
      }
      if (left == Fraction(1, 1)) continue;
      // As a span: actual:normal sounding normal/actual, with actual >= 2.
      var a = left.denominator, n = left.numerator;
      if (a < 2) {
        a *= 2;
        n *= 2;
      }
      // A bare 1:N that no bracket claims is left as it was read.
      if (covering.isEmpty && actual < 2) continue;
      (byVoice[v] ??= {})[index] = ((a, n), covering);
    }
    bool sameBrackets(List<TupletSpan> x, List<TupletSpan> y) =>
        x.length == y.length && x.every((t) => y.any((u) => identical(t, u)));
    for (final MapEntry(key: v, value: ratios) in byVoice.entries) {
      final indices = ratios.keys.toList()..sort();
      var start = indices.first;
      for (var k = 0; k < indices.length; k++) {
        final index = indices[k];
        final (ratio, covering) = ratios[index]!;
        final last = k + 1 == indices.length ||
            indices[k + 1] != index + 1 ||
            ratios[indices[k + 1]]!.$1 != ratio ||
            !sameBrackets(ratios[indices[k + 1]]!.$2, covering);
        if (!last) continue;
        final (actual, normal) = ratio;
        tuplets.add(TupletSpan(start, index,
            actual: actual, normal: normal, voice: v, hidden: true));
        if (k + 1 < indices.length) start = indices[k + 1];
      }
    }
  }

  /// Where `<duration>` and `<type>` disagree, the duration usually wins —
  /// it is what plays. But when the durations overfill or underfill a
  /// one-voice bar and the written types fill it exactly, the durations are
  /// the slip (a half-note rest encoded as three quarters): the types win,
  /// as Verovio reads them.
  void _trustTypesIfTheyFit(List<MusicElement> elements,
      List<(List<MusicElement>, int, NoteDuration)> overridden,
      {required bool pickup, required bool plain}) {
    if (overridden.isEmpty || !plain || pickup || _meter == null) return;
    Fraction sum(List<MusicElement> voice) => voice.fold(
        Fraction.zero, (total, e) => total + e.duration.toFraction());
    final bar = _meter!.toFraction();
    if (sum(elements) == bar) return;
    final typed = [...elements];
    for (final (voice, i, written) in overridden) {
      if (!identical(voice, elements)) continue;
      typed[i] = switch (typed[i]) {
        final NoteElement n => n.copyWith(duration: written),
        final RestElement r => RestElement(written, id: r.id, hidden: r.hidden),
      };
    }
    if (sum(typed) == bar) elements.setAll(0, typed);
  }

  /// The first [childName] element under ANY of a `<direction>`'s
  /// `<direction-type>` children, or null.
  ///
  /// One direction routinely splits its content across sibling
  /// `<direction-type>` blocks — tempo text in one, its `<metronome>` in the
  /// next — in whatever order the exporting tool chose. Looking only inside
  /// the first block silently dropped whichever half came second.
  static XmlNode? _directionChild(XmlNode direction, String childName) {
    for (final type in direction.childrenNamed('direction-type')) {
      final match = type.child(childName);
      if (match != null) return match;
    }
    return null;
  }

  /// The text of every `<words>` run in a `<direction>`, in document order,
  /// joined. Exporters split one marking into runs — Finale writes each style
  /// change as its own `<words>` ("Allegro" + italic " con brio"), sometimes
  /// across `<direction-type>` blocks — and reading only the first run kept
  /// half the marking.
  ///
  /// Around a printed metronome ([aroundMetronome]) the runs often only
  /// bracket it — "Andante (" ♩=63 ")" — and the metronome is read as the
  /// tempo, so a dangling bracket and punctuation-only runs are dropped.
  static String _directionWords(XmlNode direction,
      {required bool aroundMetronome}) {
    final runs = <String>[];
    for (final type in direction.childrenNamed('direction-type')) {
      for (final words in type.childrenNamed('words')) {
        var text = words.text.trim();
        if (aroundMetronome) {
          text = text
              .replaceFirst(RegExp(r'\s*[(\[]\s*$'), '')
              .replaceFirst(RegExp(r'^\s*[)\]]\s*'), '');
          if (RegExp(r'^[\s\p{P}]*$', unicode: true).hasMatch(text)) continue;
        }
        if (text.isNotEmpty) runs.add(text);
      }
    }
    final out = StringBuffer();
    for (final run in runs) {
      // No space before a run that starts with closing punctuation.
      if (out.isNotEmpty && !RegExp(r'^[.,;:!?)\]]').hasMatch(run)) {
        out.write(' ');
      }
      out.write(run);
    }
    return out.toString();
  }

  /// A navigation mark from a `<direction>`: a `<segno>`/`<coda>` target, or
  /// an instruction whose `<words>` match a [SmuflGlyph.navigationLabel]
  /// (`D.C.`, `D.S. al Coda`, `Fine`, …). Returns null for other directions.
  static NavigationMark? _navigationOf(XmlNode node) {
    if (_directionChild(node, 'segno') != null) return NavigationMark.segno;
    if (_directionChild(node, 'coda') != null) return NavigationMark.coda;
    final words = _directionChild(node, 'words')?.text.trim();
    if (words == null) return null;
    final bare = words.replaceFirst(_withRepeats, '');
    for (final mark in NavigationMark.values) {
      if (SmuflGlyph.navigationLabel(mark) != bare) continue;
      // Only a return (D.C./D.S.) can take its repeats again.
      if (bare == words || _isReturn(mark)) return mark;
    }
    return null;
  }

  /// "con rip." / "con ripetizione" / "with repeats" after a D.C. or D.S.
  static final _withRepeats = RegExp(
      r'\s+(con\s+rip(etizione|\.)?|with\s+repeats)\s*$',
      caseSensitive: false);

  static bool _isReturn(NavigationMark mark) =>
      mark.name.startsWith('daCapo') || mark.name.startsWith('dalSegno');

  bool _isForStaff(XmlNode node) =>
      (int.tryParse(node.childText('staff') ?? '1') ?? 1) == staff;

  static Clef _clefOf(XmlNode clefNode) {
    final sign = clefNode.childText('sign');
    final line = int.tryParse(clefNode.childText('line') ?? '');
    final octave =
        int.tryParse(clefNode.childText('clef-octave-change') ?? '0') ?? 0;
    return switch ((sign, line, octave)) {
      ('G', _, 1) => Clef.treble8va,
      ('G', _, -1) => Clef.treble8vb,
      ('G', 1, _) => Clef.frenchViolin,
      ('G', _, _) => Clef.treble,
      ('F', 5, _) => Clef.subbass,
      ('F', 3, _) => Clef.baritone,
      ('F', _, -1) => Clef.bass8vb,
      ('F', _, _) => Clef.bass,
      ('C', 1, _) => Clef.soprano,
      ('C', 2, _) => Clef.mezzoSoprano,
      ('C', 4, _) => Clef.tenor,
      ('C', 5, _) => Clef.baritone,
      ('C', _, _) => Clef.alto, // line 3
      ('percussion', _, _) => Clef.percussion,
      ('TAB', _, _) => Clef.treble8vb, // guitar tab staff: read its pitches on
      // the conventional guitar clef (sounds an octave below written).
      // Any other / malformed sign: default to treble rather than abort the
      // whole import — a renderer must never crash on real input.
      _ => Clef.treble,
    };
  }

  static Fraction _lengthOf(XmlNode node, int divisions) {
    final duration = int.tryParse(node.childText('duration') ?? '');
    return duration == null || duration <= 0
        ? Fraction.zero
        : Fraction(duration, divisions);
  }

  static bool _advancesCursor(XmlNode note) =>
      note.child('grace') == null && note.child('chord') == null;

  /// Collect clefs by score time before reading notes. A backup can put a
  /// clef earlier than one already encountered in the document.
  List<MapEntry<Fraction, Clef>> _measureClefs(XmlNode measure) {
    if (!measure
        .childrenNamed('attributes')
        .any((node) => node.child('clef') != null)) {
      return const [];
    }
    final clefs = <Fraction, Clef>{};
    var cursor = Fraction.zero;
    var divisions = _divisions;
    for (final node in measure.children) {
      switch (node.name) {
        case 'attributes':
          divisions =
              int.tryParse(node.childText('divisions') ?? '') ?? divisions;
          for (final clef in node.childrenNamed('clef')) {
            final number = int.tryParse(clef.attributes['number'] ?? '') ?? 1;
            if (number == staff) clefs[cursor] = _clefOf(clef);
          }
        case 'backup':
          cursor -= _lengthOf(node, divisions);
          if (cursor < Fraction.zero) cursor = Fraction.zero;
        case 'forward':
          cursor += _lengthOf(node, divisions);
        case 'note' when _advancesCursor(node):
          cursor += _lengthOf(node, divisions);
      }
    }
    return clefs.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
  }

  /// A note's `<pitch>`, or its `<unpitched>` staff position: the
  /// `<display-step>`/`<display-octave>` it states, else the middle line.
  Pitch? _soundingPitchOf(XmlNode note, Clef clef) =>
      _pitchOf(note.child('pitch'), note.child('accidental')) ??
      _unpitchedOf(note.child('unpitched')) ??
      (note.child('unpitched') == null ? null : clef.pitchAt(4));

  // A percussion `<unpitched>` mapped to the staff line it displays on
  // (`display-step` / `display-octave`), so it renders as a normal notehead.
  static Pitch? _unpitchedOf(XmlNode? node) {
    if (node == null) return null;
    final stepText = node.childText('display-step');
    final octText = node.childText('display-octave');
    if (stepText == null || octText == null) return null;
    final step = Step.values.asNameMap()[stepText.toLowerCase()];
    final oct = int.tryParse(octText);
    if (step == null || oct == null) return null;
    return Pitch(step, octave: oct);
  }

  /// Rewrites elements [from]..[to] so each sounds [num]/[den] of its written
  /// value, when that lands on a real note value. Used for a time-modification
  /// that is not a tuplet, where there is no span to carry the ratio.
  static void _absorbRatio(
      List<MusicElement> target, int from, int to, int num, int den) {
    for (var i = from; i <= to && i < target.length; i++) {
      final e = target[i];
      if (e is! NoteElement) continue;
      final want = e.duration.toFraction() * Fraction(num, den);
      NoteDuration? match;
      for (var dots = 0; dots <= 2 && match == null; dots++) {
        for (final base in DurationBase.values) {
          if (NoteDuration(base, dots: dots).toFraction().compareTo(want) ==
              0) {
            match = NoteDuration(base, dots: dots);
            break;
          }
        }
      }
      if (match != null) target[i] = e.copyWith(duration: match);
    }
  }

  /// The model voice slot (0-3) for a `<voice>` label.
  ///
  /// A label of `1`-`4` maps straight to its own slot. First-seen order alone
  /// is not stable across bars: [voiceOrder] is rebuilt per measure, so in a bar
  /// where voice 1 happens to be silent the first label seen is `2`, and its
  /// notes land in voice 1 — the inner part jumps to the outer one for that bar
  /// and back afterwards.
  ///
  /// Labels outside that range (a piano part's second staff conventionally uses
  /// `5` and `6`) keep the first-seen fallback, taking the lowest slot no label
  /// in this measure has already claimed.
  /// Hidden rests filling [quarters] of time, largest first (dotted values
  /// included). A remainder shorter than a 64th — an exporter's rounding of
  /// tuplet durations to coarse divisions — is not a gap and is dropped.
  static List<RestElement> _hiddenRests(Fraction quarters) {
    var left = quarters * Fraction(1, 4); // in whole notes
    const bases = [
      DurationBase.whole,
      DurationBase.half,
      DurationBase.quarter,
      DurationBase.eighth,
      DurationBase.sixteenth,
      DurationBase.thirtySecond,
      DurationBase.sixtyFourth,
    ];
    final out = <RestElement>[];
    final floor = Fraction(1, 64);
    while (left >= floor) {
      NoteDuration? pick;
      for (final base in bases) {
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
      out.add(RestElement(pick, hidden: true));
      left = left - pick.toFraction();
    }
    return out;
  }

  static int _voiceIndexOf(String label, List<String> voiceOrder,
      {bool claim = true}) {
    // Every label is recorded, `1`-`4` too: they claim their slots, and a
    // label past 4 must not take one of them. Returning before recording
    // them left every slot free, so a piano's voice 5 crossing to the upper
    // staff landed in voice 1's slot, after its notes, and lengthened the bar.
    // A tone of a chord begun on another staff carries that staff's voice
    // label: it takes the slot without claiming it ([claim] false), or the
    // staff's own voice 5 moved to slot 2 and was written back as voice 6.
    final n = int.tryParse(label.trim());
    if (n != null && n >= 1 && n <= 4) {
      if (claim && !voiceOrder.contains(label)) voiceOrder.add(label);
      return n - 1;
    }
    if (!voiceOrder.contains(label)) voiceOrder.add(label);
    final taken = <int>{
      for (final v in voiceOrder)
        if (int.tryParse(v.trim()) case final k?)
          if (k >= 1 && k <= 4) k - 1,
    };
    var slot = 0;
    for (final v in voiceOrder) {
      final k = int.tryParse(v.trim());
      if (k != null && k >= 1 && k <= 4) continue;
      while (taken.contains(slot)) {
        slot++;
      }
      if (v == label) return slot.clamp(0, 3);
      taken.add(slot);
    }
    return 0;
  }

  /// A `<pitch>` as a [Pitch]; [accidental], the note's `<accidental>`, gives
  /// a SMuFL glyph of its own (`smufl="accSagittal…"`).
  static Pitch? _pitchOf(XmlNode? pitchNode, [XmlNode? accidental]) {
    if (pitchNode == null) return null;
    final glyph = accidental?.attributes['smufl'];
    final stepText = pitchNode.childText('step');
    final step = stepText == null
        ? null
        : Step.values.asNameMap()[stepText.toLowerCase()];
    final octave = int.tryParse(pitchNode.childText('octave') ?? '');
    if (step == null || octave == null) return null; // malformed <pitch>
    final semitones = double.tryParse(pitchNode.childText('alter') ?? '0') ?? 0;
    // A quarter-tone alter is a microtonal accidental: rounded to a
    // semitone, a half-flat D read as D-flat.
    final microtone = switch (semitones) {
      -0.5 => MicrotonalAccidental.halfFlat,
      0.5 => MicrotonalAccidental.halfSharp,
      -1.5 => MicrotonalAccidental.sesquiFlat,
      1.5 => MicrotonalAccidental.sesquiSharp,
      _ => null,
    };
    if (microtone != null) {
      return Pitch(step,
          octave: octave, microtone: microtone, accidentalGlyph: glyph);
    }
    // Any other fraction is a semitone alteration and a fine offset in cents
    // (a decimal `<alter>` such as -0.14 for a comma flat).
    final alter = semitones.round().clamp(-2, 2);
    return Pitch(step,
        alter: alter,
        octave: octave,
        cents: ((semitones - alter) * 100).round().clamp(-100, 100),
        accidentalGlyph: glyph);
  }

  NoteDuration _durationOf(XmlNode note) {
    _writtenOverride = null;
    const types = {
      'maxima': DurationBase.maxima,
      'long': DurationBase.long,
      'breve': DurationBase.breve,
      'whole': DurationBase.whole,
      'half': DurationBase.half,
      'quarter': DurationBase.quarter,
      'eighth': DurationBase.eighth,
      '16th': DurationBase.sixteenth,
      '32nd': DurationBase.thirtySecond,
      '64th': DurationBase.sixtyFourth,
      '128th': DurationBase.oneHundredTwentyEighth,
      '256th': DurationBase.twoHundredFiftySixth,
      '512th': DurationBase.fiveHundredTwelfth,
      '1024th': DurationBase.oneThousandTwentyFourth,
    };
    // A whole-bar rest is a whole rest whatever the meter or its <type>: it
    // fills the bar (6/8 and 9/8 included), as the playback timeline and the
    // layout read it, rather than a dotted half that draws off-centre.
    // A hidden one keeps its exact length: it draws nothing to centre.
    if (note.child('rest')?.attributes['measure'] == 'yes' &&
        note.attributes['print-object'] != 'no') {
      return const NoteDuration(DurationBase.whole);
    }
    final type = note.childText('type');
    final encoded = int.tryParse(note.childText('duration') ?? '');
    // A rest with no <type> that lasts the whole bar is the bar's rest, as a
    // whole rest is: its length (five 16ths, a bar of 15/8) may be one no
    // single rest can spell, and the nearest value lost or added time. A
    // hidden one keeps its exact length, as a hidden bar rest does.
    if (type == null &&
        note.child('rest') != null &&
        note.attributes['print-object'] != 'no' &&
        encoded != null &&
        _meter != null &&
        Fraction(encoded, _divisions * 4) == _meter!.toFraction()) {
      return const NoteDuration(DurationBase.whole);
    }
    if (type != null) {
      var base = types[type];
      // Durations outside DurationBase's range are CLAMPED rather than thrown,
      // mirroring what the MuseScore reader already does for sub-64ths
      // (`1b8efd2`). Rejecting them threw away whole scores over one ornament
      // or one mensural note: a CPDL sweep lost 24 files this way, all early
      // music or fast tremolos.
      //
      // The clamp is lossy in a KNOWN direction, which is why it is safe to
      // ship: a 128th and below reads LONG. Neither loses the note. (The
      // maxima and longa have their own values now; `longa` is not a
      // MusicXML type name but some exporters write it.)
      base ??= switch (type) {
        'longa' => DurationBase.long,
        '128th' || '256th' || '512th' || '1024th' => DurationBase.sixtyFourth,
        _ => null,
      };
      if (base == null) {
        throw FormatException('Unsupported note type: "$type"');
      }
      final dots = note.childrenNamed('dot').length.clamp(0, 2);
      final written = NoteDuration(base, dots: dots);
      if (encoded != null &&
          dots == 0 &&
          note.child('time-modification') == null) {
        final byDuration = _durationFromQuarters(
          encoded / _divisions,
          types,
          snapToNearest: false,
        );
        if (byDuration != null && byDuration != written) {
          _writtenOverride = written;
          return byDuration;
        }
      }
      return written;
    }
    // No <type>: derive from duration/divisions.
    if (encoded == null) {
      throw const FormatException('<note> without <type> or <duration>');
    }
    return _durationFromQuarters(encoded / _divisions, types) ??
        NoteDuration.quarter;
  }

  NoteDuration? _durationFromQuarters(
    double quarters,
    Map<String, DurationBase> types, {
    bool snapToNearest = true,
  }) {
    for (final entry in types.entries) {
      final (bn, bd) = entry.value.wholeValue;
      final value = 4.0 * bn / bd;
      if ((quarters - value).abs() < 1e-6) {
        return NoteDuration(entry.value);
      }
      if ((quarters - value * 1.5).abs() < 1e-6) {
        return NoteDuration(entry.value, dots: 1);
      }
      if ((quarters - value * 1.75).abs() < 1e-6) {
        return NoteDuration(entry.value, dots: 2);
      }
    }
    if (!snapToNearest) return null;
    // No exact match: snap to the nearest representable note value instead of
    // aborting the whole import — real orchestral scores carry odd encoded
    // durations (cue / grace notes at fine divisions, e.g. 85/1024).
    NoteDuration? best;
    var bestErr = double.infinity;
    for (final base in types.values) {
      final (bn, bd) = base.wholeValue;
      final value = 4.0 * bn / bd; // a long is 16 quarters, not 4
      for (var dots = 0; dots <= 2; dots++) {
        final mult = switch (dots) {
          1 => 1.5,
          2 => 1.75,
          _ => 1.0,
        };
        final err = (quarters - value * mult).abs();
        if (err < bestErr) {
          bestErr = err;
          best = NoteDuration(base, dots: dots);
        }
      }
    }
    return best ?? NoteDuration.quarter;
  }

  NoteElement _addChordPitch(NoteElement chord, Pitch pitch, XmlNode node,
      {required NoteheadShape notehead, bool deduplicate = false}) {
    final duplicate =
        deduplicate ? _matchingChordTone(chord, pitch, notehead) : -1;
    final pitchIndex = duplicate < 0 ? chord.pitches.length : duplicate;
    var updated = chord.copyWith(
      pitches: [
        ...chord.pitches,
        if (duplicate < 0) pitch,
      ],
      noteheadsByPitch: duplicate < 0 && notehead != chord.notehead
          ? {...chord.noteheadsByPitch, pitchIndex: notehead}
          : null,
    ).withTiedPitches([
      ...chord.pitches.where(chord.tiesPitchToNext),
      if (_startsTie(node)) pitch,
    ]);
    _readTabString(node, chord.id!, updated.pitches.length, pitchIndex);
    final fingerings = _fingeringsOf(node);
    // Older files put complete fingering stacks on the first notehead.
    // Preserve those stacks unless a later notehead has an explicit marking.
    if (fingerings.isNotEmpty ||
        (updated.pitches.length > 1 && chord.fingerings.length == 1)) {
      updated = updated.copyWith(
        fingerings: [...chord.fingerings, ...fingerings],
        fingeringPitchIndices: [
          if (chord.fingeringPitchIndices.isEmpty)
            for (final _ in chord.fingerings) 0
          else
            ...chord.fingeringPitchIndices,
          for (final _ in fingerings) pitchIndex,
        ],
      );
    }
    return updated;
  }

  static int _matchingChordTone(
      NoteElement chord, Pitch pitch, NoteheadShape notehead) {
    for (final (index, tone) in chord.pitches.indexed) {
      if (tone == pitch && chord.noteheadForPitch(index) == notehead) {
        return index;
      }
    }
    return -1;
  }

  static bool _startsTie(XmlNode note) =>
      note
          .childrenNamed('tie')
          .any((tie) => tie.attributes['type'] == 'start') ||
      note.childrenNamed('notations').any((notations) => notations
          .childrenNamed('tied')
          .any((tie) =>
              tie.attributes['type'] == 'start' ||
              tie.attributes['type'] == 'continue'));

  Iterable<XmlNode> _notations(XmlNode note) => note.childrenNamed('notations');

  void _readTabString(XmlNode note, String id, int pitchCount, int pitchIndex) {
    final strings = _notations(note)
        .expand((n) => n.childrenNamed('technical'))
        .expand((n) => n.childrenNamed('string'));
    var positions = _tabStrings[id];
    for (final mark in strings) {
      final string = int.tryParse(mark.text.trim());
      if (string == null || string < 1) continue;
      positions ??= _tabStrings[id] = [];
      while (positions.length < pitchCount) {
        positions.add(-1);
      }
      if (positions[pitchIndex] == -1) positions[pitchIndex] = string - 1;
      return;
    }
    if (positions != null && positions.length < pitchCount) positions.add(-1);
  }

  JazzArticulation? _jazzOf(XmlNode note) {
    for (final notations in _notations(note)) {
      final articulations = notations.child('articulations');
      if (articulations == null) continue;
      for (final mark in articulations.children) {
        final jazz = switch (mark.name) {
          'scoop' => JazzArticulation.scoop,
          'plop' => JazzArticulation.plop,
          'doit' => JazzArticulation.doit,
          'falloff' => JazzArticulation.fall,
          _ => null,
        };
        if (jazz != null) return jazz;
      }
    }
    return null;
  }

  BreathSymbol? _breathOf(XmlNode note) {
    for (final notations in _notations(note)) {
      final articulations = notations.child('articulations');
      if (articulations == null) continue;
      for (final mark in articulations.children) {
        if (mark.name == 'breath-mark') return BreathSymbol.comma;
        if (mark.name == 'caesura') return BreathSymbol.caesura;
      }
    }
    return null;
  }

  /// A `<tied type="let-ring"/>` in the note's notations is a laissez-vibrer
  /// tie; its optional `orientation` (under/over) maps to [LaissezVibrer.down].
  LaissezVibrer? _laissezVibrerOf(XmlNode note, String id) {
    for (final notations in _notations(note)) {
      for (final tied in notations.childrenNamed('tied')) {
        if (tied.attributes['type'] == 'let-ring') {
          final o = tied.attributes['orientation'];
          return LaissezVibrer(
            id,
            down: o == 'under'
                ? true
                : o == 'over'
                    ? false
                    : null,
          );
        }
      }
    }
    return null;
  }

  Set<Articulation> _articulationsOf(XmlNode note) {
    final result = <Articulation>{};
    for (final notations in _notations(note)) {
      if (notations.child('fermata') != null) {
        result.add(Articulation.fermata);
      }
      // Up-/down-bow are string techniques, under <technical>.
      final technical = notations.child('technical');
      if (technical != null) {
        if (technical.child('up-bow') != null) result.add(Articulation.upBow);
        if (technical.child('down-bow') != null) {
          result.add(Articulation.downBow);
        }
        for (final mark in technical.children) {
          final articulation = switch (mark.name) {
            'snap-pizzicato' => Articulation.snapPizzicato,
            'stopped' => Articulation.stopped,
            'open' => Articulation.open,
            'harmonic' => Articulation.harmonic,
            'double-tongue' => Articulation.doubleTongue,
            'triple-tongue' => Articulation.tripleTongue,
            _ => null,
          };
          if (articulation != null) result.add(articulation);
        }
      }
      final articulations = notations.child('articulations');
      if (articulations == null) continue;
      for (final mark in articulations.children) {
        final articulation = switch (mark.name) {
          'staccato' => Articulation.staccato,
          'tenuto' => Articulation.tenuto,
          'accent' => Articulation.accent,
          'strong-accent' => Articulation.marcato,
          'staccatissimo' => Articulation.staccatissimo,
          'breath-mark' => Articulation.breath,
          'spiccato' => Articulation.spiccato,
          'stress' => Articulation.stress,
          'unstress' => Articulation.unstress,
          'soft-accent' => Articulation.softAccent,
          _ => null,
        };
        if (articulation != null) result.add(articulation);
      }
    }
    return result.isEmpty ? const {} : result;
  }

  NoteheadShape _noteheadOf(XmlNode note) =>
      switch (note.childText('notehead')) {
        'x' => NoteheadShape.x,
        'diamond' => NoteheadShape.diamond,
        'triangle' => NoteheadShape.triangleUp,
        'slash' => NoteheadShape.slash,
        'circle-x' => NoteheadShape.circleX,
        _ => NoteheadShape.normal,
      };

  /// Flutter-tonguing: `<other-technical>` naming it (`flz.`, `flatt.`,
  /// `flutter`, `Flatterzunge`).
  bool _flutterOf(XmlNode note) {
    for (final notations in _notations(note)) {
      for (final t in notations.childrenNamed('technical')) {
        for (final other in t.childrenNamed('other-technical')) {
          if (RegExp(r'^\s*(flz|flatt|flutter)', caseSensitive: false)
              .hasMatch(other.text)) {
            return true;
          }
        }
      }
    }
    return false;
  }

  int? _tremoloOf(XmlNode note) {
    for (final notations in _notations(note)) {
      final tremolo = notations.child('ornaments')?.child('tremolo');
      if (tremolo != null &&
          (tremolo.attributes['type'] ?? 'single') == 'single') {
        return int.tryParse(tremolo.text.trim());
      }
    }
    return null;
  }

  Arpeggio? _arpeggioOf(XmlNode note) {
    for (final notations in _notations(note)) {
      final arp = notations.child('arpeggiate');
      if (arp != null) {
        return arp.attributes['direction'] == 'down'
            ? Arpeggio.down
            : Arpeggio.up;
      }
    }
    return null;
  }

  List<int> _fingeringsOf(XmlNode note) {
    final result = <int>[];
    for (final notations in _notations(note)) {
      final technical = notations.child('technical');
      if (technical == null) continue;
      for (final mark in technical.childrenNamed('fingering')) {
        final text = mark.text.trim();
        // Editions print the string player's thumb as `T` (or `t`), which is
        // not a digit — <fingering> is free text, so map it to the model's
        // thumb slot rather than dropping the mark.
        if (text == 'T' || text == 't') {
          result.add(kFingeringThumb);
          continue;
        }
        final value = int.tryParse(text);
        if (value != null) result.add(value);
      }
    }
    return result.isEmpty ? const [] : result;
  }

  Ornament? _ornamentOf(XmlNode note) {
    for (final notations in _notations(note)) {
      final ornaments = notations.child('ornaments');
      if (ornaments == null) continue;
      // A trill-mark paired with a wavy-line is an extended trill (handled as a
      // TrillExtension span), so it is not also a single-note trill ornament.
      final hasWavy = ornaments.childrenNamed('wavy-line').isNotEmpty;
      // A trill-mark + accidental-mark is a baroque trill-with-accidental.
      final accMarks = ornaments.childrenNamed('accidental-mark');
      if (!hasWavy &&
          ornaments.childrenNamed('trill-mark').isNotEmpty &&
          accMarks.isNotEmpty) {
        return switch (accMarks.first.text.trim()) {
          'sharp' => Ornament.trillSharp,
          'flat' => Ornament.trillFlat,
          'natural' => Ornament.trillNatural,
          _ => Ornament.trill,
        };
      }
      for (final mark in ornaments.children) {
        final ornament = switch (mark.name) {
          'trill-mark' => hasWavy ? null : Ornament.trill,
          'inverted-mordent' => Ornament.shortTrill,
          'mordent' => Ornament.mordent,
          'turn' => Ornament.turn,
          'inverted-turn' => Ornament.invertedTurn,
          'schleifer' => Ornament.schleifer,
          'haydn' => Ornament.haydn,
          'vertical-turn' => Ornament.verticalTurn,
          _ => null,
        };
        if (ornament != null) return ornament;
      }
    }
    return null;
  }

  int? _trillAuxiliaryAlter(XmlNode ornaments, XmlNode start) {
    final marks = ornaments.children;
    final index = marks.indexOf(start);
    var before = index - 1;
    while (before >= 0 && marks[before].name == 'accidental-mark') {
      before--;
    }
    // The accidental can belong to the wavy-line start or to the
    // immediately preceding trill-mark.
    final attachedToLine = marks
        .skip(index + 1)
        .takeWhile((mark) => mark.name == 'accidental-mark');
    final attachedToTrill = before >= 0 && marks[before].name == 'trill-mark'
        ? marks.getRange(before + 1, index)
        : const <XmlNode>[];
    for (final mark in [...attachedToLine, ...attachedToTrill]) {
      if (mark.attributes['placement'] == 'below') continue;
      final alter = switch (mark.text.trim()) {
        'double-sharp' || 'sharp-sharp' => 2,
        'sharp' => 1,
        'natural' => 0,
        'flat' => -1,
        'flat-flat' => -2,
        _ => null,
      };
      if (alter != null) return alter;
    }
    return null;
  }

  /// The note's `<slur>` marks as `(type, number)`, in document order.
  List<(String, String)> _slurMarks(XmlNode note) => [
        for (final notations in _notations(note))
          for (final slur in notations.childrenNamed('slur'))
            if (slur.attributes['type'] case final type?)
              (type, slur.attributes['number'] ?? '1'),
      ];

  /// Slur bookkeeping for a note that is not imported: its starts take their
  /// numbers, its stops release them.
  void _skipSlurMarks(XmlNode note) {
    for (final (type, number) in _slurMarks(note)) {
      if (type == 'start') {
        _openSlur(number, null);
      } else if (type == 'stop') {
        _closeSlur(number);
      }
    }
  }

  void _readSpans(XmlNode note, String id) {
    for (final number in _graceSlurStarts) {
      _openSlur(number, id);
    }
    _graceSlurStarts.clear();
    for (final notations in _notations(note)) {
      for (final slur in notations.childrenNamed('slur')) {
        final number = slur.attributes['number'] ?? '1';
        switch (slur.attributes['type']) {
          case 'start':
            _openSlur(number, id, slur);
          case 'stop':
            final placement = _placementOf(number);
            final start = _closeSlur(number);
            // A slur that starts and ends on one note (a grace's slur to its
            // own principal) draws nothing.
            // The same slur written more than once over the same notes (an
            // export stacks copies under new numbers: #14 had four) is one
            // slur. Kept, each copy drew as another arc around the first.
            final slur = Slur(start ?? '', id, placement: placement);
            if (start != null && start != id && !_slurs.contains(slur)) {
              _slurs.add(slur);
            }
        }
      }
      // ⚠️ `<glissando>` and `<slide>` are DIFFERENT elements — a glissando
      // steps, a slide is continuous — and the model has both. Only `<slide>`
      // was read, and it was read as a Glissando, so every real `<glissando>`
      // in a third-party file was dropped silently.
      for (final gliss in notations.childrenNamed('glissando')) {
        final number = gliss.attributes['number'] ?? '1';
        switch (gliss.attributes['type']) {
          case 'start':
            _openGliss[number] = id;
          case 'stop':
            final start = _openGliss.remove(number);
            if (start != null) _glissandos.add(Glissando(start, id));
        }
      }
      for (final slide in notations.childrenNamed('slide')) {
        final number = slide.attributes['number'] ?? '1';
        switch (slide.attributes['type']) {
          case 'start':
            _openPortamento[number] = id;
          case 'stop':
            final start = _openPortamento.remove(number);
            if (start != null) _portamentos.add(Portamento(start, id));
        }
      }
      // Extended-trill wavy lines live inside <ornaments>.
      for (final ornaments in notations.childrenNamed('ornaments')) {
        for (final wavy in ornaments.childrenNamed('wavy-line')) {
          final number = wavy.attributes['number'] ?? '1';
          switch (wavy.attributes['type']) {
            case 'start':
              _openTrills[number] = (id, _trillAuxiliaryAlter(ornaments, wavy));
            case 'stop':
              final start = _openTrills.remove(number);
              if (start != null) {
                _trillExtensions.add(
                    TrillExtension(start.$1, id, auxiliaryAlter: start.$2));
              }
          }
        }
      }
    }
  }

  void _handlePedal(XmlNode pedal, String? voice) {
    final number = pedal.attributes['number'] ?? '1';
    switch (pedal.attributes['type']) {
      case 'start':
        _pendingPedals[number] = voice;
      case 'change':
        if (_openPedals.containsKey(number)) _pendingPedalChanges.add(number);
      case 'stop':
        _pendingPedals.remove(number);
        _pendingPedalChanges.remove(number);
        final start = _openPedals.remove(number);
        if (start != null) {
          _pedals.add(Pedal(start.$1, _lastNoteOfVoice[start.$2] ?? start.$1));
        }
    }
  }

  /// Binds every span still awaiting a note to [id] in [voice].
  void _bindPendingSpans(String id, int voice, String writtenVoice) {
    _pendingWedges.removeWhere((number, pending) {
      final (kind, above, label) = pending;
      if (label != null && label != writtenVoice) return false;
      _openWedges[number] = (id, voice, (kind, above));
      return true;
    });
    _pendingPedals.removeWhere((number, label) {
      if (label != null && label != writtenVoice) return false;
      _openPedals[number] = (id, voice);
      return true;
    });
    // A lift and retake closes and reopens the span on the same note, in
    // the voice where the pedal started, even across a measure or backup.
    _pendingPedalChanges.removeWhere((number) {
      final open = _openPedals[number];
      if (open == null) return true;
      final (start, startVoice) = open;
      if (startVoice != voice) return false;
      _pedals.add(Pedal(start, id));
      _openPedals[number] = (id, voice);
      return true;
    });
    _pendingOttavas.removeWhere((number, pending) {
      final (down, label) = pending;
      if (label != null && label != writtenVoice) return false;
      _openOttavas[number] = (id, voice, down);
      return true;
    });
  }

  void _handleWedge(
    XmlNode wedge, {
    String? voice,
    bool above = false,
  }) {
    final number = wedge.attributes['number'] ?? '1';
    final type = wedge.attributes['type'];
    if (type == 'crescendo' || type == 'diminuendo') {
      // Bind when the next note in the requested voice arrives.
      _pendingWedges[number] = (
        type == 'crescendo' ? HairpinType.crescendo : HairpinType.diminuendo,
        above,
        voice,
      );
    } else if (type == 'stop') {
      _pendingWedges.remove(number); // opened and closed with no note between
      final open = _openWedges.remove(number);
      if (open != null) {
        // The last note read IN THE START'S OWN VOICE. That is also what keeps
        // the span from running backwards: the start note is itself in that
        // voice, so the answer can never precede it.
        final endId = _lastNoteOfVoice[open.$2] ?? open.$1;
        final (kind, isAbove) = open.$3;
        _hairpins.add(Hairpin(open.$1, endId, kind, above: isAbove));
      }
    }
  }

  void _handleOctaveShift(XmlNode shift, String? voice) {
    final number = shift.attributes['number'] ?? '1';
    switch (shift.attributes['type']) {
      // MusicXML "down" writes the notes lower → 8va bracket above.
      case 'down':
        _pendingOttavas[number] = (false, voice);
      case 'up':
        _pendingOttavas[number] = (true, voice);
      case 'stop':
        _pendingOttavas.remove(number);
        final open = _openOttavas.remove(number);
        if (open != null) {
          _ottavas.add(Ottava(
            open.$1,
            _lastNoteOfVoice[open.$2] ?? open.$1,
            down: open.$3,
          ));
        }
    }
  }

  void _readLyric(XmlNode note, String id) {
    // A note may carry several <lyric> elements — one per verse.
    for (final lyric in note.childrenNamed('lyric')) {
      // Multiple <text> runs separated by <elision> are syllables elided onto
      // this one note; each becomes its own Lyric, joined by elidesToNext.
      final texts = [
        for (final t in lyric.childrenNamed('text'))
          if (t.text.isNotEmpty) t.text,
      ];
      if (texts.isEmpty) continue;
      final syllabic = lyric.childText('syllabic');
      final verse = int.tryParse(lyric.attributes['number'] ?? '1') ?? 1;
      final hasExtend = lyric.child('extend') != null;
      for (var i = 0; i < texts.length; i++) {
        final isLast = i == texts.length - 1;
        _lyrics.add(
          Lyric(
            id,
            texts[i],
            hyphenToNext:
                isLast && (syllabic == 'begin' || syllabic == 'middle'),
            extender: isLast && hasExtend,
            elidesToNext: !isLast,
            verse: verse < 1 ? 1 : verse,
          ),
        );
      }
    }
  }

  static ChordDiagram? _readChordFrame(XmlNode frame, {String? name}) {
    final strings = int.tryParse(frame.childText('frame-strings') ?? '');
    final rows = int.tryParse(frame.childText('frame-frets') ?? '');
    final first = int.tryParse(frame.childText('first-fret') ?? '') ?? 1;
    if (strings == null ||
        strings < 1 ||
        strings > 32 ||
        rows == null ||
        rows < 1 ||
        rows > 36 ||
        first < 1) {
      return null;
    }
    final frets = List<int>.filled(strings, -1);
    final fingers = List<int?>.filled(strings, null);
    final starts = <int, int>{};
    final stops = <int, int>{};
    for (final note in frame.childrenNamed('frame-note')) {
      final string = int.tryParse(note.childText('string') ?? '');
      final fret = int.tryParse(note.childText('fret') ?? '');
      if (string == null ||
          string < 1 ||
          string > strings ||
          fret == null ||
          (fret != 0 && (fret < first || fret - first >= rows))) {
        return null;
      }
      final index = string - 1;
      frets[index] = fret;
      fingers[index] = int.tryParse(note.childText('fingering') ?? '');
      switch (note.child('barre')?.attributes['type']) {
        case 'start':
          starts[fret] = index;
        case 'stop':
          stops[fret] = index;
      }
    }
    if (frets.every((fret) => fret < 0)) return null;
    int? barreFret;
    (int, int)? barreStrings;
    for (final entry in starts.entries) {
      final end = stops[entry.key];
      if (entry.key == 0 || end == null || entry.value == end) continue;
      barreFret = entry.key;
      final range = entry.value < end ? (entry.value, end) : (end, entry.value);
      if (range != (0, strings - 1)) barreStrings = range;
      break;
    }
    return ChordDiagram(frets,
        name: name == '' ? null : name,
        fingers: fingers.any((finger) => finger != null) ? fingers : null,
        baseFret: first,
        fretSpan: rows,
        barreFret: barreFret,
        barreStrings: barreStrings);
  }

  /// Parses a `<harmony>` into a structured chord (root/quality/bass); null if
  /// it has no readable root.
  static ({
    Pitch root,
    ChordSymbolKind quality,
    Pitch? bass,
    List<ChordDegree> degrees,
  })? _chordSymbolOf(
    XmlNode harmony,
  ) {
    final root = _harmonyPitch(
      harmony.child('root'),
      'root-step',
      'root-alter',
    );
    if (root == null) return null;
    final kind = harmony.child('kind')?.text.trim();
    final quality = ChordSymbolKind.values.firstWhere(
      (q) => q.musicXmlKind == kind,
      orElse: () => ChordSymbolKind.major,
    );
    final bass = _harmonyPitch(
      harmony.child('bass'),
      'bass-step',
      'bass-alter',
    );
    return (
      root: root,
      quality: quality,
      bass: bass,
      degrees: [
        for (final d in harmony.childrenNamed('degree'))
          if (_chordDegreeOf(d) case final degree?) degree,
      ],
    );
  }

  /// A `<degree>` (value, alter, type) as a [ChordDegree], or null when its
  /// value or type is unreadable. The alter is a number of semitones, which
  /// MusicXML allows to be written as a decimal (`-1.0`).
  static ChordDegree? _chordDegreeOf(XmlNode degree) {
    final value = int.tryParse(degree.childText('degree-value')?.trim() ?? '');
    if (value == null || value < 1) return null;
    final alter =
        (double.tryParse(degree.childText('degree-alter')?.trim() ?? '') ?? 0)
            .round();
    final type = ChordDegreeType.values
        .asNameMap()[degree.childText('degree-type')?.trim()];
    if (type == null) return null;
    return ChordDegree(value, alter: alter, type: type);
  }

  /// A `<root>`/`<bass>` step+alter into a [Pitch] (octave is nominal — chord
  /// roots are pitch classes).
  static Pitch? _harmonyPitch(XmlNode? node, String stepTag, String alterTag) {
    if (node == null) return null;
    final step =
        Step.values.asNameMap()[node.childText(stepTag)?.toLowerCase()];
    if (step == null) return null;
    final alter = (int.tryParse(node.childText(alterTag) ?? '0') ?? 0).clamp(
      -2,
      2,
    );
    return Pitch(step, alter: alter);
  }
}
