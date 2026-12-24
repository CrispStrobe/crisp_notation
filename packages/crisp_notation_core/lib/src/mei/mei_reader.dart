/// MEI (Music Encoding Initiative) import (subset): an `<mei>` document →
/// [Score]. Reads the subset the writer emits — clef (with mid-score changes
/// as inline `<clef>`/`<keySig>`/`<meterSig>`), key/time signatures, measures,
/// notes/chords, rests, durations (breve…64th with dots), two voices (layers),
/// ties, pickup measures, articulations (`@artic`/`@fermata`) and ornaments
/// (`<trill>`/`<mordent>`/`<turn>` control events). Pitch spelling is recovered
/// from `@accid.ges`
/// (falling back to written `@accid`). Unsupported markup is ignored. Pure
/// Dart (web-safe).
library;

import '../internal/bar_numbers.dart';
import '../internal/staff_tempos.dart';
import '../internal/tuplets.dart';
import '../internal/util.dart';
import '../internal/volta.dart';
import '../layout/grand_staff.dart' show CrossStaffChord;
import '../layout/multi_part.dart';
import '../layout/staff_system.dart';
import '../model/element.dart';
import '../model/measure.dart';
import '../model/page_setup.dart';
import '../model/score.dart';
import '../musicxml/xml_reader.dart';
import '../smufl/glyph_names.dart';
import '../smufl/smufl_codepoints.dart';
import '../theory/chord_analysis.dart';
import '../theory/chord_name.dart';
import '../theory/clef.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';
import '../theory/interval.dart';
import '../theory/key_signature.dart';
import '../theory/pitch.dart';
import '../theory/tempo.dart';
import '../theory/time_signature.dart';
import '../theory/tuning.dart';
import 'mei_timing.dart';

const _durBases = {
  'maxima': DurationBase.maxima,
  'long': DurationBase.long,
  'breve': DurationBase.breve,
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

/// Quarter-tone `@accid`/`@accid.ges` values: a natural, sharp or flat raised
/// (`u`) or lowered (`d`) by a quarter tone, and the Stein-Zimmermann signs.
const _accidMicrotones = {
  'nu': MicrotonalAccidental.halfSharp,
  'sd': MicrotonalAccidental.halfSharp,
  '1qs': MicrotonalAccidental.halfSharp,
  'nd': MicrotonalAccidental.halfFlat,
  'fu': MicrotonalAccidental.halfFlat,
  '1qf': MicrotonalAccidental.halfFlat,
  'su': MicrotonalAccidental.sesquiSharp,
  '3qs': MicrotonalAccidental.sesquiSharp,
  'fd': MicrotonalAccidental.sesquiFlat,
  '3qf': MicrotonalAccidental.sesquiFlat,
};

const _accidAlters = {
  'x': 2,
  'ss': 2,
  's': 1,
  'n': 0,
  'f': -1,
  'ff': -2,
  'fff': -2,
};

/// MEI `<dynam>` text → the model level (the inverse of `DynamicLevel.name`,
/// which the writer emits as the element's text).
final _dynamicLevels = {for (final l in DynamicLevel.values) l.name: l};

/// MEI `<repeatMark func="…">` value → the model navigation mark (the inverse
/// of `NavigationMark.name`, which the writer emits as `@func`).
final _navMarks = {for (final n in NavigationMark.values) n.name: n};

/// The first `<score>` anywhere in the document.
///
/// MEI does not put it at one fixed depth. `<mdiv>` nests for multi-movement
/// works, a document may hold several `<mdiv>` siblings where only a later one
/// carries music, and part-based encodings wrap it as `<parts><part><score>`.
/// The roots vary too: `<meiCorpus>` holds whole `<mei>` documents, and a
/// fragment may be rooted at `<music>`.
///
/// Walking the single path `music > body > mdiv > score` missed all of those:
/// 42 files in the MEI sample corpus contain notes and reported no score at
/// all, including ones with EIGHT `score` elements in them.
///
/// MEI's PART-BASED encoding replaces `score` with `parts > part` outright, so
/// a `part` is accepted as a score-equivalent — it carries the same `section`
/// children, with its `staffDef` sitting directly inside instead of under a
/// `scoreDef > staffGrp`.
XmlNode? _findScore(XmlNode node) {
  // Prefer a score that actually holds music. A large MEI document opens with
  // front matter — title pages, cast lists — encoded as their own `mdiv`s with
  // empty scores, so taking the first one found returns nothing: `opera.mei`
  // has 18 `mdiv`s and all 402 notes live in the fifth score.
  final all = <XmlNode>[];
  void collect(XmlNode n) {
    // The header's incipits (`meiHead > … > incip > score`) quote the opening
    // bars; read as the music, a whole hymn came back as its first phrase.
    if (n.name == 'meiHead') return;
    if (n.name == 'score') all.add(n);
    for (final c in n.children) {
      collect(c);
    }
  }

  collect(node);
  for (final s in all) {
    if (_hasNote(s)) return s;
  }
  if (all.isNotEmpty) return all.first;
  // Only once the whole tree has been searched for a real `score`: a
  // score-based document must never be read through this fallback.
  return _findPart(node);
}

bool _hasNote(XmlNode node) {
  if (node.name == 'note') return true;
  for (final c in node.children) {
    if (_hasNote(c)) return true;
  }
  return false;
}

XmlNode? _findPart(XmlNode node) {
  if (node.name == 'part') return node;
  for (final c in node.children) {
    final found = _findPart(c);
    if (found != null) return found;
  }
  return null;
}

/// Parses an MEI document into a single-staff [Score].
///
/// Throws [FormatException] on documents this subset cannot represent.
Score scoreFromMei(String mei) {
  final root = parseXml(mei);
  final score = _findScore(root);
  if (score == null) {
    throw FormatException('No <score> in MEI document (root <${root.name}>)');
  }
  final meta = _headMetadata(root);
  final reader = _MeiReader(score, meta);
  final top = reader.read();
  final staffDefs = _staffDefs(score.child('scoreDef') ?? score);
  if (staffDefs.length < 2) return top;
  final missingAnchor =
      score.descendants.where((node) => node.name == 'tempo').any((node) {
    final id = node.attributes['startid']?.replaceFirst('#', '');
    return id != null && !reader._xmlIdToId.containsKey(id);
  });
  if (!missingAnchor) return top;
  final staves = [top];
  for (final (index, staff) in staffDefs.indexed) {
    final n = int.tryParse(staff.attributes['n'] ?? '') ?? (index + 1);
    if (n != 1) staves.add(_MeiReader(score, meta, staffN: n).read());
  }
  return shareStaffTempoChanges(staves).first;
}

/// Parses a multi-staff MEI document into a [StaffSystem] — every `<staffDef>`
/// in the `<scoreDef>` (descending through nested `<staffGrp>`s) becomes one
/// aligned staff, read from the matching `<staff n="…">` of each `<measure>`.
/// A `<staffGrp>` with a `@symbol` (`brace`/`bracket`/`line`) becomes the
/// corresponding [StaffBracket]. A single-staff document yields a one-staff
/// system. Element ids are given disjoint spaces per staff.
///
/// A piano chord written across two staves on one stem is MEI's `<chord>`
/// (or a lone `<note>`) carrying `@staff` on the notes/note that actually
/// sound on the OTHER staff — see [_rewriteCrossStaffChords]. Those become
/// [StaffSystem.crossStaffChords], by element id, between adjacent staves.
///
/// Throws [FormatException] on documents this subset cannot represent.
StaffSystem staffSystemFromMei(String mei) {
  final root = parseXml(mei);
  final score = _findScore(root);
  if (score == null) {
    throw FormatException('No <score> in MEI document (root <${root.name}>)');
  }
  final meta = _headMetadata(root);
  // A part-based encoding has no `scoreDef`; its `staffDef` is a direct child.
  // `_staffDefs` only descends through `staffGrp`, so pointing it at the score
  // itself cannot pick up mid-score staff changes inside a `section`.
  final scoreDef = score.child('scoreDef');
  final staffDefs = _staffDefs(scoreDef ?? score);
  final count = staffDefs.isEmpty ? 1 : staffDefs.length;
  // Cross-staff chords only make sense with a real staff to cross TO, so the
  // rewrite only runs for an actually multi-staff document — a single-staff
  // one that happens to carry a stray `@staff` is read unchanged.
  final (rewritten, pendingLinks) = count >= 2
      ? _rewriteCrossStaffChords(score)
      : (score, const <_PendingCrossLink>[]);
  final readers = <_MeiReader>[
    for (var i = 0; i < count; i++)
      _MeiReader(
        rewritten,
        meta,
        staffN: staffDefs.isEmpty
            ? 1
            : int.tryParse(staffDefs[i].attributes['n'] ?? '') ?? (i + 1),
        idOffset: i * 1000,
      ),
  ];
  final staves = shareStaffTempoChanges([for (final r in readers) r.read()]);
  final readerOfStaffN = <int, int>{
    for (var i = 0; i < readers.length; i++) readers[i].staffN: i,
  };
  final crossStaffChords = <CrossStaffChord>[];
  for (final link in pendingLinks) {
    final ui = readerOfStaffN[link.upperStaffN];
    final li = readerOfStaffN[link.lowerStaffN];
    // The layout only understands a cross-staff chord between NEIGHBOURING
    // staves (see `StaffSystem.crossStaffChords`); a link to a staff that
    // isn't the very next one is dropped rather than drawn wrong.
    if (ui == null || li == null || li - ui != 1) continue;
    final upperId = readers[ui]._xmlIdToId[link.upperXmlId] ?? link.upperXmlId;
    final lowerId = readers[li]._xmlIdToId[link.lowerXmlId] ?? link.lowerXmlId;
    crossStaffChords
        .add(CrossStaffChord(upperId, lowerId, stemsDown: link.stemsDown));
  }
  return StaffSystem(staves,
      brackets: _staffGrpBrackets(scoreDef, staffDefs),
      crossStaffChords: crossStaffChords);
}

/// Imports multi-staff MEI straight into a paginating [MultiPartScore] — its
/// staves line-break together into aligned systems and paginate (feed it to
/// `layoutMultiPartPages` / `MultiPartView`).
MultiPartScore multiPartScoreFromMei(String mei) =>
    MultiPartScore.fromStaffSystem(staffSystemFromMei(mei));

/// Every `<staffDef>` under [scoreDef], in document order, descending through
/// nested `<staffGrp>`s.
List<XmlNode> _staffDefs(XmlNode scoreDef) {
  final out = <XmlNode>[];
  void walk(XmlNode node) {
    for (final child in node.children) {
      if (child.name == 'staffDef') {
        out.add(child);
      } else if (child.name == 'staffGrp') {
        walk(child);
      }
    }
  }

  walk(scoreDef);
  return out;
}

/// Brackets from each `<staffGrp @symbol>`: a group is drawn over the staff-
/// index range (positions in [staffDefs]) of the staffDefs it contains. `brace`
/// maps to a brace; `bracket`/`line`/other visible symbols to a square bracket;
/// `none` (or an absent symbol) draws nothing.
List<StaffBracket> _staffGrpBrackets(
    XmlNode? scoreDef, List<XmlNode> staffDefs) {
  if (scoreDef == null) return const [];
  final result = <StaffBracket>[];
  void walk(XmlNode node) {
    for (final child in node.children) {
      if (child.name == 'staffGrp') {
        final symbol = child.attributes['symbol'];
        final inner = _staffDefs(child);
        if (inner.isNotEmpty && symbol != null && symbol != 'none') {
          final first = staffDefs.indexOf(inner.first);
          final last = staffDefs.indexOf(inner.last);
          if (first >= 0 && last >= first) {
            result.add(StaffBracket(first, last,
                kind: symbol == 'brace'
                    ? StaffBracketKind.brace
                    : StaffBracketKind.bracket));
          }
        }
        walk(child);
      }
    }
  }

  walk(scoreDef);
  return result;
}

/// A cross-staff link discovered while [_rewriteCrossStaffChords] splits a
/// measure, named by the xml:id its two halves end up carrying (resolved to
/// model ids once both staves have been read).
class _PendingCrossLink {
  final int upperStaffN;
  final int lowerStaffN;
  final String upperXmlId;
  final String lowerXmlId;
  final bool stemsDown;
  const _PendingCrossLink(this.upperStaffN, this.lowerStaffN, this.upperXmlId,
      this.lowerXmlId, this.stemsDown);
}

/// MEI writes a chord across two staves on one stem as a `<chord>` (or a lone
/// `<note>`) whose note(s) carry `@staff` pointing at the OTHER staff — see the
/// real encodings in the MEI sample corpus (e.g. `attribute_copyof.mei`'s
/// `<chord>` in staff 2 with three of its four notes `@staff="3"`, and
/// `Brahms_WieMelodienZiehtEsMir.mei`'s chords written whole on one staff's
/// layer but entirely `@staff`-flagged onto its neighbour).
///
/// This rewrites [score] so each such chord/note splits into: the notes that
/// stay (if any — becoming the HOME half, unchanged in place) and the notes
/// that cross (a synthetic `<chord>`/`<note>`, appended as a new `<layer>` on
/// the TARGET staff, preceded by a `<space>` that pads it to the right onset).
/// A chord with notes left on NEITHER staff just moves wholesale (no link —
/// there is nothing left on the home staff to join with a stem); the returned
/// [_PendingCrossLink]s cover only the genuine two-halves-on-one-stem case.
///
/// Limitations (left unsplit, matching the pre-existing behaviour of reading
/// the chord whole on its home staff): a chord/note inside a `<tuplet>`
/// (ratio-aware onset tracking would be needed to place its target-staff
/// half correctly); `<chord copyof="#…">` (no notes of its own to inspect);
/// more than one foreign staff on the same chord.
(XmlNode, List<_PendingCrossLink>) _rewriteCrossStaffChords(XmlNode score) {
  if (!_hasAnyStaffAttr(score)) return (score, const []);
  final links = <_PendingCrossLink>[];
  XmlNode rebuild(XmlNode node) {
    if (node.name == 'measure') return _rewriteCrossStaffMeasure(node, links);
    if (node.children.isEmpty) return node;
    return XmlNode(node.name, node.attributes,
        [for (final c in node.children) rebuild(c)], node.text);
  }

  return (rebuild(score), links);
}

/// Whether any `<note>` (bare, or inside a `<chord>`) anywhere under [node]
/// carries `@staff` — a quick whole-document check so the vast majority of
/// files (no cross-staff notation at all) skip the rewrite entirely.
bool _hasAnyStaffAttr(XmlNode node) {
  if (node.name == 'note' && node.attributes.containsKey('staff')) {
    return true;
  }
  for (final child in node.children) {
    if (_hasAnyStaffAttr(child)) return true;
  }
  return false;
}

/// One note/chord event found while walking a `<layer>`, with its nominal
/// onset (duration summed over earlier siblings, ignoring tuplet ratio — see
/// [_rewriteCrossStaffChords]'s limitations) and whether a `<tuplet>` wraps it.
class _TimedNote {
  final XmlNode node;
  final Fraction onset;
  final bool insideTuplet;
  const _TimedNote(this.node, this.onset, this.insideTuplet);
}

/// Every non-grace `<note>`/`<chord>` directly or beam-nested in [layer], in
/// document order, with its nominal onset. `<tupletSpan>`-style precision is
/// not needed here — this onset only positions a SYNTHETIC cross-staff
/// insertion, not the model's own layout.
List<_TimedNote> _timedNotesOf(XmlNode layer) {
  final out = <_TimedNote>[];
  var cursor = Fraction.zero;
  void walk(Iterable<XmlNode> nodes, bool insideTuplet) {
    for (final node in nodes) {
      switch (node.name) {
        case 'beam':
          walk(node.children, insideTuplet);
        case 'tuplet':
          walk(node.children, true);
        case 'note':
          if (node.attributes.containsKey('grace')) continue;
          out.add(_TimedNote(node, cursor, insideTuplet));
          cursor += _nominalDuration(node) ?? Fraction.zero;
        case 'chord':
          if (node.attributes.containsKey('grace')) continue;
          if (node.attributes.containsKey('copyof')) {
            cursor += _nominalDuration(node) ?? Fraction.zero;
            continue;
          }
          out.add(_TimedNote(node, cursor, insideTuplet));
          cursor += _nominalDuration(node) ?? Fraction.zero;
        case 'tabGrp':
          if (node.attributes.containsKey('grace')) continue;
          cursor += _nominalDuration(node) ?? Fraction.zero;
        case 'rest':
        case 'mRest':
        case 'space':
          cursor += _nominalDuration(node) ?? Fraction.zero;
      }
    }
  }

  walk(layer.children, false);
  return out;
}

/// [node]'s `@dur`/`@dots` as a whole-note [Fraction], or null when `@dur` is
/// absent (a full-measure rest) — too imprecise to place a cross-staff
/// insertion against, so callers treat it as zero duration.
Fraction? _nominalDuration(XmlNode node) {
  final base = _durBases[node.attributes['dur']];
  if (base == null) return null;
  final dots = (int.tryParse(node.attributes['dots'] ?? '0') ?? 0).clamp(0, 2);
  return NoteDuration(base, dots: dots).toFraction();
}

/// A chord's notes split by effective staff (`@staff`, defaulting to [homeN]):
/// [localNotes] stay home, [foreignNotes] cross to [foreignStaffN]. Null when
/// every note is local (nothing to split) or the notes name more than one
/// foreign staff (unsupported).
class _CrossSplit {
  final List<XmlNode> localNotes;
  final int foreignStaffN;
  final List<XmlNode> foreignNotes;
  const _CrossSplit(this.localNotes, this.foreignStaffN, this.foreignNotes);
}

_CrossSplit? _crossSplitOf(XmlNode chordNode, int homeN) {
  final members = chordNode.childrenNamed('note').toList();
  int effectiveStaff(XmlNode n) =>
      int.tryParse(n.attributes['staff'] ?? '') ?? homeN;
  final local = [
    for (final n in members)
      if (effectiveStaff(n) == homeN) n
  ];
  final foreignByStaff = <int, List<XmlNode>>{};
  for (final n in members) {
    final s = effectiveStaff(n);
    if (s != homeN) (foreignByStaff[s] ??= []).add(n);
  }
  if (foreignByStaff.length != 1) return null;
  final entry = foreignByStaff.entries.single;
  return _CrossSplit(local, entry.key, entry.value);
}

/// [original] with `@staff` removed — it is meaningless (and redundant) once
/// the note has actually been moved onto that staff.
XmlNode _withoutStaffAttr(XmlNode n) {
  if (!n.attributes.containsKey('staff')) return n;
  return XmlNode(
      n.name, {...n.attributes}..remove('staff'), n.children, n.text);
}

/// A same-duration invisible rest standing in for a note/chord that moved
/// entirely off its home staff — keeps every later sibling in [original]'s
/// layer at its original onset.
XmlNode _spaceLike(XmlNode original) {
  final attrs = <String, String>{};
  if (original.attributes['dur'] case final dur?) attrs['dur'] = dur;
  if (original.attributes['dots'] case final dots?) attrs['dots'] = dots;
  return XmlNode('space', attrs, const [], '');
}

/// Undotted `@dur` bases in descending length, for padding a target layer up
/// to a cross-staff insertion's onset.
const _spaceBases = [
  DurationBase.maxima,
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

/// The inverse of [_durBases] for the bases [_spaceBases] covers.
const _durBaseNames = {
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
};

/// `<space>` elements (MEI's invisible rest) summing to [gap] — greedy
/// largest-duration-first, like the MusicXML reader's `_hiddenRests`.
List<XmlNode> _spaceFor(Fraction gap) {
  var left = gap;
  final out = <XmlNode>[];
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
    out.add(XmlNode(
        'space',
        {
          'dur': _durBaseNames[pick.base]!,
          if (pick.dots > 0) 'dots': '${pick.dots}',
        },
        const [],
        ''));
    left -= pick.toFraction();
  }
  return out;
}

/// [node] (and recursively its children) with every key of [replacements]
/// swapped for its value — identity-keyed, since [XmlNode] has no structural
/// equality and every node from one parse is already unique by reference. A
/// subtree with no replacement anywhere inside it comes back as the SAME
/// object rather than a rebuilt copy, so identity survives for anything this
/// pass leaves untouched.
XmlNode _applyReplacements(XmlNode node, Map<XmlNode, XmlNode> replacements) {
  if (replacements[node] case final replacement?) return replacement;
  if (node.children.isEmpty) return node;
  var changed = false;
  final newChildren = <XmlNode>[];
  for (final c in node.children) {
    final r = _applyReplacements(c, replacements);
    if (!identical(r, c)) changed = true;
    newChildren.add(r);
  }
  return changed
      ? XmlNode(node.name, node.attributes, newChildren, node.text)
      : node;
}

/// Splits every cross-staff chord/note found directly in [measureNode]'s
/// `<staff>`s (see [_rewriteCrossStaffChords]), returning the rewritten
/// measure and recording each genuine two-halves link into [links].
XmlNode _rewriteCrossStaffMeasure(
    XmlNode measureNode, List<_PendingCrossLink> links) {
  final staves = measureNode.childrenNamed('staff').toList();
  if (staves.isEmpty) return measureNode;
  final homeReplacements = <XmlNode, XmlNode>{};
  final insertionsByTarget = <int, List<(Fraction, Fraction, XmlNode)>>{};

  void processChord(XmlNode node, int homeN, Fraction onset) {
    if (node.attributes.containsKey('copyof')) return;
    final split = _crossSplitOf(node, homeN);
    if (split == null) return;
    final duration = _nominalDuration(node) ?? Fraction.zero;
    if (split.localNotes.isEmpty) {
      // Nothing stays home: the whole chord moves, with no stem to join.
      homeReplacements[node] = _spaceLike(node);
      final moved = XmlNode(
          'chord',
          node.attributes,
          [for (final n in split.foreignNotes) _withoutStaffAttr(n)],
          node.text);
      (insertionsByTarget[split.foreignStaffN] ??= [])
          .add((onset, duration, moved));
      return;
    }
    // A genuine split: both halves exist, joined by one stem.
    var homeAttrs = node.attributes;
    var homeId = node.attributes['xml:id'];
    if (homeId == null) {
      homeId = 'xs${identityHashCode(node)}h';
      homeAttrs = {...node.attributes, 'xml:id': homeId};
    }
    homeReplacements[node] =
        XmlNode('chord', homeAttrs, split.localNotes, node.text);
    final foreignId = 'xs${identityHashCode(node)}f';
    final foreignNode = XmlNode(
        'chord',
        {...node.attributes, 'xml:id': foreignId},
        [for (final n in split.foreignNotes) _withoutStaffAttr(n)],
        node.text);
    (insertionsByTarget[split.foreignStaffN] ??= [])
        .add((onset, duration, foreignNode));
    final stemsDown = node.attributes['stem.dir'] != 'up';
    final upperIsHome = homeN < split.foreignStaffN;
    links.add(_PendingCrossLink(
      upperIsHome ? homeN : split.foreignStaffN,
      upperIsHome ? split.foreignStaffN : homeN,
      upperIsHome ? homeId : foreignId,
      upperIsHome ? foreignId : homeId,
      stemsDown,
    ));
  }

  void processNote(XmlNode node, int homeN, Fraction onset) {
    final target = int.tryParse(node.attributes['staff'] ?? '');
    if (target == null || target == homeN) return;
    final duration = _nominalDuration(node) ?? Fraction.zero;
    // A lone note has nothing else to keep home with, so it always moves
    // wholesale — never a two-halves link.
    homeReplacements[node] = _spaceLike(node);
    (insertionsByTarget[target] ??= [])
        .add((onset, duration, _withoutStaffAttr(node)));
  }

  for (final staff in staves) {
    final homeN = int.tryParse(staff.attributes['n'] ?? '') ?? 1;
    for (final layer in staff.childrenNamed('layer')) {
      for (final timed in _timedNotesOf(layer)) {
        if (timed.insideTuplet) continue;
        if (timed.node.name == 'chord') {
          processChord(timed.node, homeN, timed.onset);
        } else {
          processNote(timed.node, homeN, timed.onset);
        }
      }
    }
  }

  if (homeReplacements.isEmpty && insertionsByTarget.isEmpty) {
    return measureNode;
  }

  final byN = <int, XmlNode>{};
  final order = <int>[];
  for (final staff in staves) {
    final n = int.tryParse(staff.attributes['n'] ?? '') ?? 1;
    byN[n] = _applyReplacements(staff, homeReplacements);
    order.add(n);
  }
  for (final target in insertionsByTarget.keys) {
    final events = insertionsByTarget[target]!
      ..sort((a, b) => a.$1.compareTo(b.$1));
    final existing = byN[target];
    final usedLayerNs = {
      for (final l in existing?.childrenNamed('layer') ?? const <XmlNode>[])
        int.tryParse(l.attributes['n'] ?? '') ?? 0,
    };
    var newLayerN = 1;
    while (usedLayerNs.contains(newLayerN)) {
      newLayerN++;
    }
    // The model caps a measure at 4 voices; a staff that already uses all of
    // them has no room left for the crossing content, which is dropped
    // rather than overwriting one of the real voices.
    if (newLayerN > 4) continue;
    final content = <XmlNode>[];
    var cursor = Fraction.zero;
    for (final (onset, duration, node) in events) {
      final gap = onset - cursor;
      if (gap > Fraction.zero) content.addAll(_spaceFor(gap));
      content.add(node);
      cursor = onset + duration;
    }
    final newLayer = XmlNode('layer', {'n': '$newLayerN'}, content, '');
    if (existing == null) {
      byN[target] = XmlNode('staff', {'n': '$target'}, [newLayer], '');
      order.add(target);
    } else {
      byN[target] = XmlNode('staff', existing.attributes,
          [...existing.children, newLayer], existing.text);
    }
  }
  order.sort();
  final newStaves = [for (final n in order) byN[n]!];
  final children = measureNode.children;
  final firstStaffIdx = children.indexWhere((c) => c.name == 'staff');
  final lastStaffIdx = children.lastIndexWhere((c) => c.name == 'staff');
  final before = children.sublist(0, firstStaffIdx);
  final after = children.sublist(lastStaffIdx + 1);
  return XmlNode(measureNode.name, measureNode.attributes,
      [...before, ...newStaves, ...after], measureNode.text);
}

/// The default title the writer emits when none is set; nulled on read so
/// empty metadata round-trips.
const _defaultTitle = 'Music';

/// Reads `<meiHead>` title / composer / lyricist / copyright (instrument comes
/// from the staffDef label, added in [_MeiReader.read]).
ScoreMetadata _headMetadata(XmlNode root) {
  final fileDesc = root.child('meiHead')?.child('fileDesc');
  final titleStmt = fileDesc?.child('titleStmt');
  final title = titleStmt?.childText('title');
  String? composer;
  String? lyricist;
  for (final p in titleStmt?.child('respStmt')?.childrenNamed('persName') ??
      const <XmlNode>[]) {
    if (p.attributes['role'] == 'composer') composer = p.text;
    if (p.attributes['role'] == 'lyricist') lyricist = p.text;
  }
  final copyright = fileDesc?.child('pubStmt')?.child('availability')?.text;
  return ScoreMetadata(
    title: (title == '' || title == _defaultTitle) ? null : title,
    composer: composer == '' ? null : composer,
    lyricist: lyricist == '' ? null : lyricist,
    copyright: copyright == '' ? null : copyright,
  );
}

/// The page a `<scoreDef>` sets: `page.width`/`page.height`, the margins
/// (`page.topmar`, `page.botmar`, `page.leftmar`, `page.rightmar`) and the
/// staff size from `vu.height` (a virtual unit is half a staff space). A
/// measurement takes an absolute unit (`mm`, `cm`, `in`, `pt`, `pc`) or,
/// written bare or as `vu`, virtual units, which need `vu.height`. Null when
/// the paper or the staff size cannot be read.
PageSetup? _meiPageSetup(XmlNode scoreDef) {
  final a = scoreDef.attributes;
  const perUnit = {'mm': 1.0, 'cm': 10.0, 'in': 25.4, 'pt': 25.4 / 72};
  double? absolute(String? text) {
    final m = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*(mm|cm|in|pt|pc)?\s*$')
        .firstMatch(text ?? '');
    if (m == null || m[2] == null) return null;
    final value = double.parse(m[1]!);
    return m[2] == 'pc' ? value * 12 * 25.4 / 72 : value * perUnit[m[2]]!;
  }

  final vu = absolute(a['vu.height']);
  double? mm(String? text) {
    if (absolute(text) case final v?) return v;
    final m = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*(vu)?\s*$').firstMatch(text ?? '');
    return m == null || vu == null ? null : double.parse(m[1]!) * vu;
  }

  final width = mm(a['page.width']);
  final height = mm(a['page.height']);
  if (width == null || height == null || vu == null) return null;
  if (width <= 0 || height <= 0 || vu <= 0) return null;
  return PageSetup(
    width: width,
    height: height,
    staffSpace: vu * 2,
    marginTop: mm(a['page.topmar']) ?? 15,
    marginBottom: mm(a['page.botmar']) ?? 15,
    marginLeft: mm(a['page.leftmar']) ?? 15,
    marginRight: mm(a['page.rightmar']) ?? 15,
  );
}

class _MeiReader {
  final XmlNode score;
  final ScoreMetadata headMeta;

  /// Which staff of a multi-staff document to read (1-based) — the `@n` on the
  /// `<staffDef>` and the `<staff>` elements. A single-staff document uses 1.
  final int staffN;

  _MeiReader(this.score, this.headMeta, {this.staffN = 1, int idOffset = 0})
      : _nextId = idOffset;

  int _nextId;
  Clef _clef = Clef.treble;
  KeySignature _key = const KeySignature(0);
  TimeSignature? _time;
  Map<int, Pitch> _openCourses = const {};

  String _newId() => 'e${_nextId++}';

  Score read() {
    final scoreDef = score.child('scoreDef');
    // The staffDef for this staff: match `@n`, falling back to the Nth in
    // document order (and to the sole staffDef for a single-staff document).
    final staffDefs = _staffDefs(scoreDef ?? score);
    final XmlNode? staffDef = staffDefs.isEmpty
        ? null
        : staffDefs.firstWhere((d) => d.attributes['n'] == '$staffN',
            orElse: () => staffN <= staffDefs.length
                ? staffDefs[staffN - 1]
                : staffDefs.first);
    if (staffDef != null) {
      _updateCourseTuning(staffDef);
      _clef = _clefFrom(staffDef, 'clef.shape', 'clef.line', 'clef.dis',
              'clef.dis.place') ??
          _clef;
    }
    if (scoreDef != null) {
      _key = _keyFrom(scoreDef.attributes['keysig']) ?? _key;
      _time = _meterFrom(scoreDef, 'meter.count', 'meter.unit', 'meter.sym') ??
          _time;
    }
    final leadingClef = _clef;
    final leadingKey = _key;
    final leadingTime = _time;

    // Gather measures from *every* <section> (a score commonly has several —
    // one per verse / strophe), descending through nested sections and repeat
    // <ending>s in document order. Reading only the first section dropped every
    // later verse (e.g. a 4-section chorale kept only 4 of 18 measures).
    final measures = <Measure>[];
    // `<expansion plist>`: a repeated section listed N times in a row is a
    // repeat played N times, the one count MEI's repeat barlines cannot give.
    final sectionEnds = <String, int>{};
    List<String>? plist;
    // An <ending n="…"> wrapping measures marks them as that volta; carry it
    // down to the measures it contains. `@n` names the passes ("1", "1-3"),
    // `@label` the printed label (its numbers stand in for a missing `@n`),
    // and `@lendsym="none"` leaves the ending's last bar open.
    void collect(XmlNode node, Measure Function(Measure)? ending) {
      for (final child in node.children) {
        switch (child.name) {
          case 'scoreDef':
            if (identical(child, scoreDef)) continue;
            final changes = _staffDefs(child);
            final update = changes
                    .where(
                        (definition) => definition.attributes['n'] == '$staffN')
                    .firstOrNull ??
                (staffDefs.length <= 1 &&
                        changes.length == 1 &&
                        !changes.single.attributes.containsKey('n')
                    ? changes.single
                    : null);
            if (update != null) _updateCourseTuning(update);
          case 'measure':
            final m = _readMeasure(child, measures.length);
            measures.add(ending == null ? m : ending(m));
          case 'section':
            final from = measures.length;
            collect(child, ending);
            if (child.attributes['xml:id'] case final id?
                when measures.length > from) {
              sectionEnds[id] = measures.length - 1;
            }
          case 'expansion':
            plist ??= child.attributes['plist']
                ?.split(RegExp(r'\s+'))
                .where((ref) => ref.isNotEmpty)
                .map((ref) => ref.replaceFirst('#', ''))
                .toList();
          case 'ending':
            final label = child.attributes['label'];
            var passes = voltaNumbersIn(child.attributes['n'] ?? '');
            if (passes.isEmpty) passes = voltaNumbersIn(label ?? '');
            if (passes.isEmpty) passes = [nextVoltaPass(measures)];
            final text = voltaTextOf(label, passes);
            final from = measures.length;
            collect(
                child,
                (m) => m.copyWith(
                      volta: passes.first,
                      voltaNumbers: passes.length > 1 ? passes : const [],
                      voltaText: text,
                    ));
            if (child.attributes['lendsym'] == 'none' &&
                measures.length > from) {
              measures.last = measures.last.copyWith(voltaOpenEnd: true);
            }
        }
      }
    }

    collect(score, null);
    if (plist case final order?) {
      for (final MapEntry(key: id, value: last) in sectionEnds.entries) {
        var best = 0, run = 0;
        for (final ref in order) {
          run = ref == id ? run + 1 : 0;
          if (run > best) best = run;
        }
        if (best > 2 && measures[last].endRepeat) {
          measures[last] = measures[last].copyWith(repeatTimes: best);
        }
      }
    }
    for (final (control, resolvedId) in _expressionControls) {
      final sourceId = control.attributes['startid']?.replaceFirst('#', '');
      final id = resolvedId ?? _xmlIdToId[sourceId];
      if (id != null) _bindExpression(control, id);
    }

    final slurs = <Slur>[];
    final hairpins = <Hairpin>[];
    final glissandos = <Glissando>[];
    final portamentos = <Portamento>[];
    final ottavas = <Ottava>[];
    final trillExtensions = <TrillExtension>[];
    for (final (control, start, end) in _spanAnchors(measures, leadingTime)) {
      switch (control.name) {
        case 'slur':
          slurs.add(Slur(start, end,
              placement: switch (control.attributes['curvedir']) {
                'above' => SlurPlacement.above,
                'below' => SlurPlacement.below,
                _ => SlurPlacement.auto,
              }));
        case 'hairpin':
          final type = control.attributes['form'] == 'dim'
              ? HairpinType.diminuendo
              : HairpinType.crescendo;
          hairpins.add(Hairpin(start, end, type,
              above: control.attributes['place'] == 'above'));
        case 'gliss' when control.attributes['lform'] == 'solid':
          portamentos.add(Portamento(start, end));
        case 'gliss':
          glissandos.add(Glissando(start, end));
        case 'octave':
          ottavas.add(Ottava(start, end,
              down: control.attributes['dis.place'] == 'below'));
        case 'trill':
          trillExtensions.add(TrillExtension(start, end,
              auxiliaryAlter: _accidAlters[control.attributes['accidupper']]));
      }
    }
    final crossMeasureBeams = _resolveBeamSpans(measures);
    final instrument = staffDef?.attributes['label'];
    return Score(
      featheredBeams: _featheredBeams,
      beamSlants: _beamSlants,
      beamSpans: _beamSpans,
      beamsExplicit: _statesBeams,
      crossMeasureBeams: crossMeasureBeams,
      clef: leadingClef,
      keySignature: leadingKey,
      timeSignature: leadingTime,
      // `@n` is set on every bar as read; keep only the breaks in the count.
      measures: keepBreakingBarNumbers(measures),
      slurs: slurs,
      dynamics: _dynamics,
      annotations: _annotations,
      trillExtensions: trillExtensions,
      ottavas: ottavas,
      pedals: [
        for (final p in _pedals)
          if (_xmlIdToId[p.startId] case final start?)
            if (_xmlIdToId[p.endId] case final end?) Pedal(start, end),
        ..._pedalsFromControls(measures),
      ],
      laissezVibrer: [
        for (final l in _laissezVibrer)
          LaissezVibrer(_xmlIdToId[l.noteId] ?? l.noteId, down: l.down),
      ],
      portamentos: portamentos,
      figuredBass: [
        for (final (figure, resolved) in _figuredBass)
          if ((resolved ? figure.noteId : _xmlIdToId[figure.noteId])
              case final id?)
            FiguredBass(id, figure.figures),
      ],
      cueNoteIds: [
        for (final c in _cueNoteIds) _xmlIdToId[c] ?? c,
      ],
      chordDiagrams: [
        for (final (diagram, resolved) in _chordDiagrams)
          if ((resolved ? diagram.elementId : _xmlIdToId[diagram.elementId])
              case final id?)
            PlacedChordDiagram(id, diagram.diagram),
      ],
      tabVoicings: _tabVoicings,
      glissandos: glissandos,
      chordSymbols: _resolvedHarmony(measures, leadingTime),
      hairpins: hairpins,
      lyrics: _lyrics,
      tempo: scoreDef == null ? null : _tempoOf(scoreDef),
      metadata: ScoreMetadata(
        title: headMeta.title,
        composer: headMeta.composer,
        lyricist: headMeta.lyricist,
        copyright: headMeta.copyright,
        instrument: instrument == '' ? null : instrument,
        pageSetup: scoreDef == null ? null : _meiPageSetup(scoreDef),
      ),
    );
  }

  /// Beam groups read so far. A plain `<beam>` (or `<beamSpan>`) states the
  /// beaming, and a document that states any is beamed only where it says
  /// ([Score.beamsExplicit]), as a MusicXML part with `<beam>` elements is.
  /// A feathered or slanted beam is a shape of its own and does not.
  final _beamSpans = <BeamSpan>[];
  final _featheredBeams = <FeatheredBeam>[];
  final _beamSlants = <BeamSlant>[];
  var _statesBeams = false;

  /// `<beamSpan>` control events, resolved once every note has its id.
  final _beamSpanControls = <XmlNode>[];

  /// Records the group a `<beam>` (or a `<beamSpan>`) puts over [startId]
  /// … [endId]: `@form="acc"`/`"rit"` is a [FeatheredBeam] (MEI keeps only
  /// the direction, so the counts are the model's default fan, one beam to
  /// four), `@slope` a [BeamSlant] (see the writer's `_slopeOf`: the rise in
  /// staff spaces, positive upward), anything else a stated [BeamSpan].
  void _addBeam(XmlNode beam, String startId, String endId) {
    final form = beam.attributes['form'];
    final slope = double.tryParse(beam.attributes['slope']?.trim() ?? '');
    if (form == 'acc') {
      _featheredBeams.add(FeatheredBeam(startId, endId));
    } else if (form == 'rit') {
      _featheredBeams
          .add(FeatheredBeam(startId, endId, beginBeams: 4, endBeams: 1));
    }
    if (slope != null && slope.isFinite) {
      _beamSlants
          .add(BeamSlant(startId, endId, slant: slope == 0 ? 0.0 : -slope));
    }
    if (form != 'acc' && form != 'rit' && slope == null) {
      _beamSpans.add(BeamSpan(startId, endId));
      _statesBeams = true;
    }
  }

  /// The group of a `<beam>` whose contents read as [members]: its first
  /// and last note or chord, in document order through nested tuplets. A
  /// beam over fewer than two of them groups nothing.
  void _readBeam(XmlNode beam, List<MusicElement> members) {
    final notes = members.whereType<NoteElement>().where((e) => e.id != null);
    if (notes.length < 2) return;
    _addBeam(beam, notes.first.id!, notes.last.id!);
  }

  /// Resolves the `<beamSpan>`s against the bars read: one within a bar and
  /// a voice is a group like a `<beam>`; one over a barline is a
  /// [CrossMeasureBeam] in voice 1 (the only voice layout draws those in).
  List<CrossMeasureBeam> _resolveBeamSpans(List<Measure> measures) {
    if (_beamSpanControls.isEmpty) return const [];
    final where = <String, (int, int, int)>{}; // id → (bar, voice, index)
    for (final (bar, measure) in measures.indexed) {
      for (var v = 0; v < 4; v++) {
        for (final (i, e) in measure.voiceAt(v).indexed) {
          if (e is NoteElement && e.id != null) where[e.id!] = (bar, v, i);
        }
      }
    }
    final crossing = <CrossMeasureBeam>[];
    for (final control in _beamSpanControls) {
      final start =
          _xmlIdToId[control.attributes['startid']?.replaceFirst('#', '')];
      final end =
          _xmlIdToId[control.attributes['endid']?.replaceFirst('#', '')];
      if (start == null || end == null || start == end) continue;
      final a = where[start], b = where[end];
      if (a == null || b == null || a.$2 != b.$2) continue;
      if (a.$1 == b.$1) {
        if (a.$3 < b.$3) _addBeam(control, start, end);
      } else if (a.$1 < b.$1 && a.$2 == 0) {
        crossing.add(CrossMeasureBeam(start, end));
        _statesBeams = true;
      }
    }
    return crossing;
  }

  // Ornament control events for the current measure, keyed by note xml:id.
  var _ornaments = <String, Ornament>{};

  /// The `@startid`s of this measure's `<tie>` control events (see
  /// `_readMeasure`).
  var _tieStartIds = <String>{};
  // Slur control events (by source xml:id) accumulated across the document.
  final _spanControls = <(int, XmlNode)>[];
  final _annotations = <Annotation>[];
  final _chordSymbols = <(ChordSymbol, bool resolved, (int, Fraction)? end)>[];
  late final _chordDefinitionNodes = {
    for (final node in score.descendants)
      if ((node.name == 'chordDef' || node.name == 'chordMember') &&
          node.attributes['xml:id'] != null)
        node.attributes['xml:id']!: node,
  };
  final _parsedChordDefinitions = <String, ParsedChordName?>{};
  final _laissezVibrer = <LaissezVibrer>[];
  final _fingerings = <String, List<int>>{};
  final _arpeggios = <String, Arpeggio>{};
  final _cueNoteIds = <String>[];
  final _tabVoicings = <TabVoicing>[];
  final _chordDiagrams = <(PlacedChordDiagram, bool resolved)>[];
  final _figuredBass = <(FiguredBass, bool resolved)>[];

  /// MEI's `@head.shape` back to the model's shape.
  static NoteheadShape _headOf(XmlNode n) =>
      switch (n.attributes['head.shape']) {
        'x' => NoteheadShape.x,
        'diamond' => NoteheadShape.diamond,
        'isotriangle' => NoteheadShape.triangleUp,
        'slash' => NoteheadShape.slash,
        'circle' => NoteheadShape.circleX,
        _ => NoteheadShape.normal,
      };

  /// Let-ring is `@lv` on the note/chord itself, not a control event.
  void _noteLv(XmlNode node, MusicElement element) {
    if (node.attributes['lv'] != 'true') return;
    final id = element.id;
    if (id != null) _laissezVibrer.add(LaissezVibrer(id));
  }

  /// MEI's `@right` back to a barline style. A repeat end occupies the same
  /// attribute and is already read as `endRepeat`, so it leaves the style
  /// normal rather than being mistaken for one.
  static BarlineStyle _barlineOf(String? right) => switch (right) {
        'dbl' => BarlineStyle.doubleBar,
        'end' => BarlineStyle.finalBar,
        'heavy' => BarlineStyle.heavy,
        'dashed' => BarlineStyle.dashed,
        'dotted' => BarlineStyle.dotted,
        'invis' => BarlineStyle.none,
        _ => BarlineStyle.normal,
      };

  final _pedals = <Pedal>[];
  final _pedalControls =
      <(String, String?, ({int bar, int layer, Fraction onset})?)>[];

  List<Pedal> _pedalsFromControls(List<Measure> measures) {
    if (_pedalControls.isEmpty) return const [];
    final notes = List.generate(
        4, (_) => <({int bar, Fraction start, Fraction end, String id})>[]);
    if (_pedalControls.any((control) => control.$3 != null)) {
      for (final (bar, measure) in measures.indexed) {
        for (var voice = 0; voice < 4; voice++) {
          var start = Fraction.zero;
          for (final (index, event) in measure.voiceAt(voice).indexed) {
            final end =
                start + measure.effectiveDurationAt(index, voice: voice);
            if (event is NoteElement && event.id != null) {
              notes[voice]
                  .add((bar: bar, start: start, end: end, id: event.id!));
            }
            start = end;
          }
        }
      }
    }
    String? anchorAt(int bar, int layer, Fraction onset,
        {required bool release}) {
      final voice = notes[layer];
      var first = 0;
      var last = voice.length;
      while (first < last) {
        final middle = (first + last) ~/ 2;
        final note = voice[middle];
        final before = note.bar < bar ||
            (note.bar == bar &&
                (release ? note.start < onset : note.end <= onset));
        if (before) {
          first = middle + 1;
        } else {
          last = middle;
        }
      }
      final index = release ? first - 1 : first;
      return index >= 0 && index < voice.length ? voice[index].id : null;
    }

    final controlsById = <String, List<String>>{};
    for (final (dir, sourceId, stamp) in _pedalControls) {
      final id = stamp == null
          ? _xmlIdToId[sourceId]
          : anchorAt(stamp.bar, stamp.layer, stamp.onset, release: dir == 'up');
      if (id != null) (controlsById[id] ??= []).add(dir);
    }
    final active = <int, String>{};
    final spans = <Pedal>[];
    for (final measure in measures) {
      for (var voice = 0; voice < 4; voice++) {
        for (final event in measure.voiceAt(voice)) {
          final id = event.id;
          final controls = controlsById[id];
          if (id == null || controls == null) continue;
          for (final dir in controls) {
            if (dir == 'up' || dir == 'bounce') {
              if (active.remove(voice) case final start?) {
                spans.add(Pedal(start, id));
              }
            }
            if (dir == 'down' || dir == 'bounce') {
              active.putIfAbsent(voice, () => id);
            }
          }
        }
      }
    }
    return spans;
  }

  /// Note ids carrying a `<breath>` control event.
  ///
  /// MEI has no `@artic` value for a breath — it is a control event — so it is
  /// merged back onto the note here rather than going through the @artic table.
  final _breathIds = <String>{};

  /// This element's `@artic` set, plus a breath if a `<breath>` points at it.
  Set<Articulation> _articsWithBreath(XmlNode node) {
    final base = _articOf(node);
    final id = node.attributes['xml:id'];
    if (id == null || !_breathIds.contains(id)) return base;
    return {...base, Articulation.breath};
  }

  final _expressionControls = <(XmlNode, String?)>[];
  final _dynamics = <DynamicMarking>[];
  // `<verse>/<syl>` lyrics, keyed by the note's regenerated id (collected while
  // the note is read, so no id remap is needed).
  final _lyrics = <Lyric>[];
  // Source xml:id → the regenerated element id, so slurs can be re-anchored.
  final _xmlIdToId = <String, String>{};

  /// A fresh element id, recording the source [xmlId] → new-id mapping so slur
  /// control events (which reference the source ids) can be re-anchored.
  String _idFor(String? xmlId) {
    final id = _newId();
    if (xmlId != null) _xmlIdToId[xmlId] = id;
    return id;
  }

  Measure _readMeasure(XmlNode measureNode, int bar) {
    // An opening bar numbered 0 is an upbeat even without `@metcon` (as
    // MusicXML's number="0"): numbering it would push every bar after it.
    final pickup = measureNode.attributes['metcon'] == 'false' ||
        (bar == 0 && measureNode.attributes['n']?.trim() == '0');
    _ornaments = {};
    NavigationMark? navigation;
    // <tupletSpan startid endid num numbase> — a tuplet expressed as a control
    // event (referencing its first/last note by id) rather than a wrapping
    // <tuplet>. Professionally-encoded MEI uses these heavily; without them the
    // tuplet notes keep their nominal (unscaled) duration.
    final tupletSpans =
        <({String startid, String endid, int num, int numbase, bool hidden})>[];
    _tieStartIds = {};
    for (final node in measureNode.children) {
      // `<tie startid endid>`: only a tie that STARTS ON A GRACE note is
      // read from it (into NoteElement.graceTiesToMain); the reader takes
      // ordinary ties from `@tie`.
      if (node.name == 'tie') {
        final sid = node.attributes['startid']?.replaceFirst('#', '');
        if (sid != null) _tieStartIds.add(sid);
      }
      if (node.name == 'tupletSpan') {
        final sid = node.attributes['startid']?.replaceFirst('#', '');
        final eid = node.attributes['endid']?.replaceFirst('#', '');
        final num = int.tryParse(node.attributes['num'] ?? '');
        final numbase = int.tryParse(node.attributes['numbase'] ?? '');
        // Don't filter by the span's `@staff` — that's a *draw* hint; the
        // referenced notes can be on another staff. Resolution below only
        // succeeds for spans whose notes this reader actually built, so each
        // span lands on exactly the staff that holds it.
        if (sid != null && eid != null && num != null && numbase != null) {
          tupletSpans.add((
            startid: sid,
            endid: eid,
            num: num,
            numbase: numbase,
            hidden: node.attributes['bracket.visible'] == 'false' &&
                node.attributes['num.visible'] == 'false',
          ));
        }
      }
      final extendedTrill = node.name == 'trill' &&
          (node.attributes.containsKey('endid') ||
              node.attributes.containsKey('tstamp2'));
      final ornament = switch (node.name) {
        'trill' when !extendedTrill => switch (
              _accidAlters[node.attributes['accidupper']]) {
            1 => Ornament.trillSharp,
            -1 => Ornament.trillFlat,
            0 => Ornament.trillNatural,
            _ => Ornament.trill,
          },
        'mordent' => node.attributes['form'] == 'upper'
            ? Ornament.shortTrill
            : Ornament.mordent,
        'turn' => node.attributes['form'] == 'lower'
            ? Ornament.invertedTurn
            : Ornament.turn,
        // The generic ornament, identified by its SMuFL glyph.
        'ornam' => switch (node.attributes['glyph.name']) {
            SmuflGlyph.ornamentSchleifer => Ornament.schleifer,
            SmuflGlyph.ornamentHaydn => Ornament.haydn,
            SmuflGlyph.ornamentTurnUp => Ornament.verticalTurn,
            _ => null,
          },
        _ => null,
      };
      final startid = node.attributes['startid'];
      if (ornament != null && startid != null) {
        _ornaments[startid.replaceFirst('#', '')] = ornament;
      }
      switch (node.name) {
        case 'slur' || 'hairpin' || 'gliss' || 'octave':
        case 'trill' when extendedTrill:
          _spanControls.add((bar, node));
      }
      if (node.name == 'arpeg' && startid != null) {
        _arpeggios[startid.replaceFirst('#', '')] =
            node.attributes['order'] == 'down' ? Arpeggio.down : Arpeggio.up;
      }
      if (node.name == 'fing' && startid != null) {
        // `T`: the string player's thumb.
        final text = node.text.trim();
        final n =
            text.toUpperCase() == 'T' ? kFingeringThumb : int.tryParse(text);
        if (n != null) {
          (_fingerings[startid.replaceFirst('#', '')] ??= []).add(n);
        }
      }
      if (node.name == 'pedal' && startid != null) {
        final start = startid.replaceFirst('#', '');
        final end = node.attributes['endid'];
        if (end != null) {
          _pedals.add(Pedal(start, end.replaceFirst('#', '')));
        }
      }
      if (node.name == 'beamSpan' &&
          startid != null &&
          node.attributes.containsKey('endid')) {
        _beamSpanControls.add(node);
      }
      if (node.name == 'breath' && startid != null) {
        _breathIds.add(startid.replaceFirst('#', ''));
      }
      if (node.name == 'repeatMark') {
        navigation = _navMarks[node.attributes['func'] ?? ''] ?? navigation;
      }
    }
    // The `<staff>` for this reader's staff. When the `<staff>`s are `@n`-
    // labelled, match `@n` exactly — if this staff is *absent* from the measure,
    // read nothing (an empty bar), rather than falling back to another staff's
    // content (which duplicated it — a chord staff reading the melody, G19).
    // Only unlabelled `<staff>`s (single-staff docs) match by position.
    final staves = measureNode.childrenNamed('staff').toList();
    final XmlNode? staff;
    if (staves.isEmpty) {
      staff = null;
    } else if (staves.any((s) => s.attributes.containsKey('n'))) {
      final matches = staves.where((s) => s.attributes['n'] == '$staffN');
      staff = matches.isEmpty ? null : matches.first;
    } else {
      staff = staffN <= staves.length ? staves[staffN - 1] : staves.first;
    }
    final layers = staff?.childrenNamed('layer').toList() ?? const <XmlNode>[];

    Clef? clefChange;
    KeySignature? keyChange;
    TimeSignature? timeChange;
    final inlineClefs = <InlineClefChange>[];
    final byLayer = <List<MusicElement>>[];

    final tuplets = <TupletSpan>[];
    for (var li = 0; li < layers.length; li++) {
      // `<layer n="N">` names the voice, so a staff whose voice 3 is empty
      // still puts its voice 4 in slot 4. Reading by POSITION compacts the gap
      // and moves that part up a voice. Anything without a usable @n keeps its
      // position, which is what a file that omits the attribute means.
      final declared = int.tryParse(layers[li].attributes['n']?.trim() ?? '');
      final l = (declared != null && declared >= 1 && declared <= 4)
          ? declared - 1
          : li;
      final elements = <MusicElement>[];
      // Grace notes (`<note grace="acc|unacc">`) are not full elements — they
      // ornament the following principal note. Accumulate them and attach to the
      // next real note/chord (matching the MusicXML reader), instead of emitting
      // them as full-duration notes that over-fill the measure.
      var pendingGraces = <Pitch>[];
      var pendingGraceStyle = GraceStyle.acciaccatura;
      // Which of [pendingGraces] carry a tie into the principal: `@tie` on the
      // grace note (or its grace chord, or a note of it), or a `<tie>` control
      // event starting on it.
      var pendingGraceTies = <int>{};
      bool tiesOn(XmlNode n) =>
          _isTieStart(n.attributes['tie']) ||
          _tieStartIds.contains(n.attributes['xml:id']);
      void addGrace(XmlNode node) {
        final grouped = node.name == 'chord' || node.name == 'tabGrp';
        final notes = grouped ? node.childrenNamed('note') : [node];
        for (final note in notes) {
          final pitch = _eventPitch(note, tablature: node.name == 'tabGrp');
          if (pitch == null) continue;
          if (tiesOn(node) || tiesOn(note)) {
            pendingGraceTies.add(pendingGraces.length);
          }
          pendingGraces.add(pitch);
        }
        // MEI grace="acc" = accented (appoggiatura); "unacc" = acciaccatura.
        if (node.attributes['grace'] == 'acc') {
          pendingGraceStyle = GraceStyle.appoggiatura;
        }
      }

      void addPrincipal(XmlNode node) {
        elements.add(node.name == 'chord' || node.name == 'tabGrp'
            ? _chordFrom(node,
                graceNotes: pendingGraces,
                graceStyle: pendingGraceStyle,
                graceTies: pendingGraceTies)
            : _noteFrom(node,
                graceNotes: pendingGraces,
                graceStyle: pendingGraceStyle,
                graceTies: pendingGraceTies));
        _noteLv(node, elements.last);
        if (node.attributes['cue'] == 'true' && elements.last.id != null) {
          _cueNoteIds.add(elements.last.id!);
        }
        pendingGraces = <Pitch>[];
        pendingGraceStyle = GraceStyle.acciaccatura;
        pendingGraceTies = <int>{};
      }

      // ⚠️ RECURSIVE: a `<tuplet>` may hold another `<tuplet>` (a triplet
      // inside a quintuplet). The walk used to read one level only, and the
      // notes of an inner tuplet were silently dropped from the bar.
      var beamDepth = 0;
      // A beam stated on its notes (`@beam="i"` … `"m"` … `"t"`) rather than
      // by a `<beam>` element: the outermost level (`i1`, or a bare `i`)
      // opens and closes the group.
      String? attributeBeam;
      void beamMark(XmlNode node) {
        final marks =
            node.attributes['beam']?.trim().split(RegExp(r'\s+')) ?? const [];
        final mark = marks.firstWhere((m) => RegExp(r'^[imt]1?$').hasMatch(m),
            orElse: () => '');
        if (mark.isEmpty || beamDepth > 0 || elements.isEmpty) return;
        final id = elements.last.id;
        if (id == null || elements.last is! NoteElement) return;
        if (mark[0] == 'i') {
          attributeBeam = id;
        } else if (mark[0] == 't') {
          if (attributeBeam case final start? when start != id) {
            _addBeam(node, start, id);
          }
          attributeBeam = null;
        }
      }

      // The `<tuplet>`s being walked, outermost first: (first element, num,
      // numbase).
      final openTuplets = <(int, int?, int?)>[];
      void walk(Iterable<XmlNode> nodes) {
        for (final node in _unwrapEditorial(nodes)) {
          switch (node.name) {
            case 'beam':
              // A beam groups the notes inside it, through any tuplets; a
              // beam nested in another adds no group of its own.
              final start = elements.length;
              beamDepth++;
              walk(node.children);
              beamDepth--;
              if (beamDepth == 0) {
                _readBeam(node, elements.sublist(start));
              }
            case 'clef':
              final clef = _clefFrom(node, 'shape', 'line', 'dis', 'dis.place');
              if (clef != null && clef != _clef) {
                // ⚠️ POSITION decides. A `<clef>` after elements have been
                // read is a MID-BAR change at that onset; the measure-level
                // ones open the layer, so they arrive here with nothing
                // before them.
                // Each element at the time it sounds, inside the tuplets
                // closed or still open around it.
                var at = Fraction.zero;
                for (var j = 0; j < elements.length; j++) {
                  var length = elements[j].duration.toFraction();
                  for (final t in tuplets) {
                    if (t.voice == l && t.contains(j)) {
                      length = length * Fraction(t.normal, t.actual);
                    }
                  }
                  for (final (start, actual, normal) in openTuplets) {
                    if (start <= j && actual != null && normal != null) {
                      length = length * Fraction(normal, actual);
                    }
                  }
                  at = at + length;
                }
                if (at > Fraction.zero) {
                  inlineClefs.add(InlineClefChange(at, clef));
                } else {
                  clefChange = clef;
                }
                _clef = clef;
              }
            case 'keySig':
              final key = _keyFrom(node.attributes['sig']);
              if (key != null && key != _key) {
                keyChange = key;
                _key = key;
              }
            case 'meterSig':
              final time = _meterFrom(node, 'count', 'unit', 'sym');
              if (time != null) {
                // ⚠️ A RESTATED meter is recorded, not suppressed. A file that
                // writes its meter again mid-piece is saying something, and
                // dropping it broke the round trip for ~16% of kern files —
                // the single largest remaining cause in `krn -> lilypond`.
                // The old fear was that redundant exports would draw a meter
                // at every bar; they cannot, because `layout_engine` guards
                // `timeChange != _time` before DRAWING one. Measured first:
                // only 2 of 681 MusicXML files and 0 of 25 kern files
                // restate in >50% of bars.
                timeChange = time;
                _time = time;
              }
            // Graces occur INSIDE tuplets too, and are never real notes: one
            // read as a note was an extra note, at the grace's own short
            // duration, inserted into the middle of the tuplet.
            case 'note' when node.attributes.containsKey('grace'):
              addGrace(node);
            case 'chord' when node.attributes.containsKey('grace'):
            case 'tabGrp' when node.attributes.containsKey('grace'):
              addGrace(node);
            case 'note':
            case 'chord':
            case 'tabGrp':
              addPrincipal(node);
              beamMark(node);
            case 'rest':
            case 'mRest':
            case 'space': // MEI's invisible rest
              elements.add(RestElement(_durationFrom(node),
                  id: _idFor(node.attributes['xml:id']),
                  hidden: node.name == 'space'));
            case 'tuplet':
              final start = elements.length;
              final actual = int.tryParse(node.attributes['num'] ?? '');
              final normal = int.tryParse(node.attributes['numbase'] ?? '');
              openTuplets.add((start, actual, normal));
              walk(node.children);
              openTuplets.removeLast();
              if (actual != null &&
                  actual >= 2 &&
                  normal != null &&
                  normal >= 1 &&
                  elements.length - 1 >= start) {
                final span = TupletSpan(start, elements.length - 1,
                    actual: actual,
                    normal: normal,
                    voice: l,
                    // Neither bracket nor number drawn: a span that only
                    // times its notes (what the writer makes of a hidden
                    // span, LilyPond's `\scaleDurations`).
                    hidden: node.attributes['bracket.visible'] == 'false' &&
                        node.attributes['num.visible'] == 'false');
                addClosedTuplet(tuplets, span);
              }
            default:
              break; // dynam, slur, …: ignored
          }
        }
      }

      walk(layers[li].children);
      while (byLayer.length <= l) {
        byLayer.add(<MusicElement>[]);
      }
      byLayer[l] = elements;
    }

    // Resolve <tupletSpan> control events (by note id) to a voice + index range,
    // searching whichever voice holds the referenced notes.
    for (final ts in tupletSpans) {
      final startId = _xmlIdToId[ts.startid];
      final endId = _xmlIdToId[ts.endid];
      if (startId == null || endId == null || ts.num < 2) continue;
      for (var v = 0; v < byLayer.length; v++) {
        final si = byLayer[v].indexWhere((e) => e.id == startId);
        final ei = byLayer[v].indexWhere((e) => e.id == endId);
        if (si >= 0 && ei >= si) {
          // Encoders often state a tuplet twice — a <tuplet> element around
          // the notes AND a <tupletSpan> over the same notes (the MEI
          // sample encodings' Schubert "Lindenbaum" does). Crossing spans
          // are invalid in the model and failed layout, so a span that
          // crosses a tuplet already read for this voice, covers the same
          // notes, or nests with one of the same ratio, is that tuplet.
          // ⚠️ One that NESTS with a different ratio is a real second level
          // (a triplet inside a quintuplet) and is kept.
          final duplicate = tuplets.any((t) {
            if (t.voice != v || t.endIndex < si || ei < t.startIndex) {
              return false;
            }
            final nests = (t.startIndex <= si && ei <= t.endIndex) ||
                (si <= t.startIndex && t.endIndex <= ei);
            final sameRange = t.startIndex == si && t.endIndex == ei;
            return !nests ||
                sameRange ||
                (t.actual * ts.numbase == ts.num * t.normal);
          });
          if (!duplicate) {
            tuplets.add(TupletSpan(si, ei,
                actual: ts.num,
                normal: ts.numbase,
                voice: v,
                hidden: ts.hidden));
          }
          break;
        }
      }
    }

    final measure = Measure(
      byLayer.isEmpty ? const [] : byLayer[0],
      voice2: byLayer.length > 1 ? byLayer[1] : const [],
      voice3: byLayer.length > 2 ? byLayer[2] : const [],
      voice4: byLayer.length > 3 ? byLayer[3] : const [],
      clefChange: clefChange,
      keyChange: keyChange,
      timeChange: timeChange,
      inlineClefs: inlineClefs,
      tuplets: tuplets,
      pickup: pickup,
      number: pickup ? null : statedBarNumber(measureNode.attributes['n']),
      startRepeat: measureNode.attributes['left'] == 'rptstart',
      endRepeat: measureNode.attributes['right'] == 'rptend',
      barline: _barlineOf(measureNode.attributes['right']),
      navigation: navigation,
    );
    _readHarmonyControls(measureNode, measure);
    _readPedalControls(measureNode, measure, bar);
    _readExpressionControls(measureNode, measure);
    return _readMeasureTempos(measureNode, measure);
  }

  void _readHarmonyControls(XmlNode node, Measure measure) {
    for (final control in node.childrenNamed('harm')) {
      final sourceId = control.attributes['startid']?.replaceFirst('#', '');
      if (control.child('fb') case final figuredBass?) {
        final figures = [
          for (final figure in figuredBass.childrenNamed('f'))
            if (_figureText(figure) case final String text when text.isNotEmpty)
              text,
        ];
        final anchor = sourceId ?? _figuredBassAnchor(control, measure);
        if (anchor != null && figures.isNotEmpty) {
          _figuredBass.add((FiguredBass(anchor, figures), sourceId == null));
        }
        continue;
      }

      final mode = control.attributes['rendgrid'];
      final id = _localChordId(control.attributes['chordref']);
      final label = _chordLabel(control);
      final parsed = _parseHarmonyLabel(label, id);
      final diagram = id != null &&
              (mode == 'grid' ||
                  mode == 'gridtext' ||
                  (mode == null && (label?.trim().isEmpty ?? false)))
          ? _readChordDiagram(id,
              name: mode == 'grid' ? control.attributes['label'] : null)
          : null;
      if (parsed == null && diagram == null) continue;
      var anchorId = sourceId;
      var offset = Fraction.zero;
      if (_timedControlPosition(control, measure, allowGestural: true)
          case final position? when sourceId == null) {
        final anchor = _eventAt(measure, position.layer, position.onset,
            includeHidden: true, includeTrailing: true);
        if (anchor != null &&
            (position.onset < anchor.end ||
                _withinHarmonyMeasure(measure, position.onset))) {
          anchorId = anchor.id;
          offset = position.onset - anchor.onset;
        }
      }
      if (anchorId != null && diagram != null) {
        _chordDiagrams.add((
          PlacedChordDiagram(anchorId, diagram),
          sourceId == null,
        ));
      }
      if (anchorId != null && parsed != null) {
        final duration = _harmonyDuration(control);
        final end = duration == null
            ? _endBeat(control.attributes['tstamp2']) ??
                _endBeat(control.attributes['tstamp2.ges'])
            : null;
        _chordSymbols.add((
          ChordSymbol(anchorId, parsed.root, parsed.kind,
              bass: parsed.bass,
              degrees: parsed.degrees,
              offset: offset,
              duration: duration),
          sourceId == null,
          end,
        ));
      }
    }
  }

  ParsedChordName? _parseHarmonyLabel(String? label, String? id) {
    if (label == null) return null;
    final spelling = label
        .replaceAll(_chordLabelLineBreak, '')
        .replaceAllMapped(
            _majorSeventhExtension, (match) => 'maj${match[1] ?? '7'}')
        .trim();
    if (spelling.isNotEmpty) return parseChordName(spelling);

    if (id == null) return null;
    return _parsedChordDefinitions.putIfAbsent(id, () {
      final definition = _referencedChordDefinition(id);
      return definition == null ? null : _parseChordDefinition(definition);
    });
  }

  XmlNode? _referencedChordDefinition(String id) {
    final node = _chordDefinitionNodes[id];
    return node != null && node.name == 'chordDef'
        ? _resolveChordCopy(node)
        : null;
  }

  static const _maxDiagramCourses = 32;

  ChordDiagram? _readChordDiagram(String id, {String? name}) {
    final definition = _referencedChordDefinition(id);
    if (definition == null) return null;
    final legacy = _legacyTuningOf(definition);
    final tuning = legacy == null ? _openCourses : _readLegacyCourses(legacy);
    var count = tuning.keys.fold(0, (a, b) => a > b ? a : b);
    final frets = <int, int>{};
    final fingers = <int, int>{};
    final members = _chordMembers(definition);
    if (members == null) return null;
    for (final (_, member) in members) {
      final course = _tabCourse(member);
      final value = _memberFret(member);
      if (value == null) continue;
      final fret = value == 'x' ? -1 : _tabFret(value);
      if (course == null || fret == null || frets.containsKey(course)) {
        return null;
      }
      frets[course] = fret;
      if (course > count) count = course;
      final finger = int.tryParse(member.attributes['tab.fing'] ?? '');
      if (fret > 0 && finger != null && finger >= 1 && finger <= 4) {
        fingers[course] = finger;
      }
    }
    final barre = _readDiagramBarre(definition, members);
    if (barre != null) {
      if (barre.lastCourse > count) count = barre.lastCourse;
      if (count > _maxDiagramCourses) return null;
      for (var course = barre.firstCourse;
          course <= barre.lastCourse;
          course++) {
        frets.putIfAbsent(course, () => barre.fret);
      }
    }
    // A grid allocates one column per course, including omitted courses.
    if (frets.isEmpty || count > _maxDiagramCourses) return null;
    final stopped = [
      ...frets.values.where((fret) => fret > 0),
      if (barre != null) barre.fret,
    ]..sort();
    final position = int.tryParse(definition.attributes['tab.pos'] ?? '');
    final first = stopped.firstOrNull ?? 1;
    final last = stopped.lastOrNull ?? 1;
    final baseFret = position != null &&
            position > 0 &&
            (stopped.isEmpty || position <= first)
        ? position
        : last <= 4
            ? 1
            : first;
    final rows = last - baseFret + 1;
    if (rows > 36) return null;
    return ChordDiagram(
      List.generate(count, (i) => frets[i + 1] ?? -1),
      name: name,
      baseFret: baseFret,
      fretSpan: rows > 4 ? rows : 4,
      barreFret: barre?.fret,
      barreStrings:
          barre == null || (barre.firstCourse == 1 && barre.lastCourse == count)
              ? null
              : (barre.firstCourse - 1, barre.lastCourse - 1),
      fingers:
          fingers.isEmpty ? null : List.generate(count, (i) => fingers[i + 1]),
    );
  }

  List<(XmlNode, XmlNode)>? _chordMembers(XmlNode definition) {
    final members = <(XmlNode, XmlNode)>[];
    for (final node in definition.childrenNamed('chordMember')) {
      final member = _resolveChordCopy(node);
      if (member == null) return null;
      members.add((node, member));
    }
    return members;
  }

  static ({int fret, int firstCourse, int lastCourse})? _readDiagramBarre(
      XmlNode definition, List<(XmlNode, XmlNode)> members) {
    final barres = definition.childrenNamed('barre');
    if (barres.isEmpty) return null;
    final memberCourses = {
      for (final (node, member) in members)
        if ((node.attributes['xml:id'], _tabCourse(member))
            case (final id?, final course?))
          id: course,
    };
    for (final barre in barres) {
      final first = memberCourses[_localChordId(barre.attributes['startid'])];
      final last = memberCourses[_localChordId(barre.attributes['endid'])];
      final fret =
          _tabFret(barre.attributes['tab.fret'] ?? barre.attributes['fret']);
      if (first == null ||
          last == null ||
          first == last ||
          first > _maxDiagramCourses ||
          last > _maxDiagramCourses ||
          fret == null ||
          fret == 0) {
        continue;
      }
      return first < last
          ? (fret: fret, firstCourse: first, lastCourse: last)
          : (fret: fret, firstCourse: last, lastCourse: first);
    }
    return null;
  }

  static String? _localChordId(String? reference) {
    final trimmed = reference?.trim();
    return trimmed != null && trimmed.startsWith('#')
        ? trimmed.substring(1)
        : null;
  }

  XmlNode? _resolveChordCopy(XmlNode node) {
    final visited = <XmlNode>{};
    var source = node;
    while (true) {
      final reference = source.attributes['copyof'];
      if (reference == null) return source;
      if (!visited.add(source)) return null;
      final copy = _chordDefinitionNodes[_localChordId(reference)];
      if (copy == null || copy.name != node.name) return null;
      source = copy;
    }
  }

  ParsedChordName? _parseChordDefinition(XmlNode definition) {
    final label = definition.attributes['label'];
    if (parseChordName(label ?? '') case final chord?) return chord;
    final localTuning = _legacyTuningOf(definition);
    final openCourses =
        localTuning == null ? _openCourses : _readLegacyCourses(localTuning);
    final members = _chordMembers(definition);
    if (members == null) return null;
    final barre = _readDiagramBarre(definition, members);
    final remainingBarreCourses = <int>{
      if (barre != null)
        for (var course = barre.firstCourse;
            course <= barre.lastCourse;
            course++)
          course,
    };
    final pitches = <Pitch>[];
    final intervals = <String>[];
    for (final (_, member) in members) {
      final course = _tabCourse(member);
      final covered = remainingBarreCourses.remove(course);
      if (_memberFret(member) == 'x') continue;
      if (member.attributes['inth'] case final interval?
          when member.attributes['pname'] == null &&
              member.attributes['oct'] == null) {
        intervals.add(interval);
        continue;
      }
      final pitch =
          member.attributes['pname'] != null || member.attributes['oct'] != null
              ? _namedChordPitch(member, 'accid.ges')
              : _frettedPitch(member, openCourses,
                  fallbackFret: covered ? barre!.fret : null);
      if (pitch == null) return null;
      pitches.add(pitch);
    }
    for (final course in remainingBarreCourses) {
      final pitch = _pitchAtFret(openCourses[course], barre!.fret);
      if (pitch == null) return null;
      pitches.add(pitch);
    }
    if (pitches.isEmpty) return null;
    if (intervals.isNotEmpty) {
      final bass =
          pitches.reduce((a, b) => a.midiNumber <= b.midiNumber ? a : b);
      for (final interval in intervals) {
        final pitch = _chordMemberAbove(bass, interval);
        if (pitch == null) return null;
        pitches.add(pitch);
      }
    }
    final name = chordSymbolFor(pitches);
    return name == null ? null : parseChordName(name);
  }

  void _updateCourseTuning(XmlNode staffDef) {
    final courses = _readOpenCourses(staffDef);
    if (identical(courses, _openCourses)) return;
    _openCourses = courses;
    _parsedChordDefinitions.clear();
  }

  // MEI course numbers start at 1. The lists follow that course order.
  static final _coursePresets = <String, List<Pitch>>{
    'guitar.standard': Tuning.standardGuitar.strings,
    'guitar.drop.D': Tuning.dropDGuitar.strings,
    'guitar.open.G': Tuning.openGGuitar.strings,
    'guitar.open.D': const [
      Pitch(Step.d, octave: 4),
      Pitch(Step.a, octave: 3),
      Pitch(Step.f, octave: 3, alter: 1),
      Pitch(Step.d, octave: 3),
      Pitch(Step.a, octave: 2),
      Pitch(Step.d, octave: 2),
    ],
    'guitar.open.A': const [
      Pitch(Step.e, octave: 4),
      Pitch(Step.c, octave: 4, alter: 1),
      Pitch(Step.a, octave: 3),
      Pitch(Step.e, octave: 3),
      Pitch(Step.a, octave: 2),
      Pitch(Step.e, octave: 2),
    ],
    'lute.renaissance.6': const [
      Pitch(Step.g, octave: 4),
      Pitch(Step.d, octave: 4),
      Pitch(Step.a, octave: 3),
      Pitch(Step.f, octave: 3),
      Pitch(Step.c, octave: 3),
      Pitch(Step.g, octave: 2),
    ],
    // Additional bass courses depend on the instrument and can be declared
    // individually in the tuning.
    'lute.baroque.d.major': const [
      Pitch(Step.f, octave: 4, alter: 1),
      Pitch(Step.d, octave: 4),
      Pitch(Step.a, octave: 3),
      Pitch(Step.f, octave: 3, alter: 1),
      Pitch(Step.d, octave: 3),
      Pitch(Step.a, octave: 2),
    ],
    'lute.baroque.d.minor': const [
      Pitch(Step.f, octave: 4),
      Pitch(Step.d, octave: 4),
      Pitch(Step.a, octave: 3),
      Pitch(Step.f, octave: 3),
      Pitch(Step.d, octave: 3),
      Pitch(Step.a, octave: 2),
    ],
  };

  Map<int, Pitch> _readOpenCourses(XmlNode staffDef) {
    final tuning = staffDef.child('tuning');
    if (tuning == null) {
      final legacy = _legacyTuningOf(staffDef);
      return legacy == null ? _openCourses : _readLegacyCourses(legacy);
    }
    final standard = tuning.attributes['tuning.standard'];
    final courses = standard == null ? {..._openCourses} : <int, Pitch>{};
    if (_coursePresets[standard] case final preset?) {
      for (final (index, pitch) in preset.indexed) {
        courses[index + 1] = pitch;
      }
    }
    for (final course in tuning.childrenNamed('course')) {
      final number = int.tryParse(course.attributes['n'] ?? '');
      if (number == null || number < 1) continue;
      final pitch = _namedChordPitch(course, 'accid');
      if (pitch == null) {
        courses.remove(number);
      } else {
        courses[number] = pitch;
      }
    }
    return courses;
  }

  static String? _legacyTuningOf(XmlNode node) =>
      node.attributes['tab.courses'] ?? node.attributes['tab.strings'];

  // In a compact list, an "f" before an octave digit is the next pitch,
  // while an "f" after an octave can be the preceding pitch's accidental.
  static final _legacyCourse =
      RegExp(r'([a-g])([sf#-]?)([0-9])(ss|ff|[sfnx])?(?=$|[a-g][sf#-]?[0-9])');

  static Map<int, Pitch> _readLegacyCourses(String text) {
    final pitches = text.replaceAll(RegExp(r'\s+'), '');
    final courses = <int, Pitch>{};
    var offset = 0;
    while (offset < pitches.length) {
      final match = _legacyCourse.matchAsPrefix(pitches, offset);
      if (match == null) return const {};
      final prefix = match[2]!;
      final suffix = match[4];
      if (prefix.isNotEmpty && suffix != null) return const {};
      final alter = switch (prefix) {
        '#' => 1,
        '-' => -1,
        '' => _accidAlters[suffix] ?? 0,
        _ => _accidAlters[prefix]!,
      };
      courses[courses.length + 1] = Pitch(Step.values.byName(match[1]!),
          octave: int.parse(match[3]!), alter: alter);
      offset = match.end;
    }
    return courses;
  }

  static Pitch? _namedChordPitch(XmlNode node, String accidentalAttribute) {
    final step = Step.values.asNameMap()[node.attributes['pname']];
    final octave = int.tryParse(node.attributes['oct'] ?? '');
    final accidental = node.attributes[accidentalAttribute];
    final alter = accidental == null ? 0 : _accidAlters[accidental];
    if (step == null ||
        octave == null ||
        octave < 0 ||
        octave > 9 ||
        alter == null ||
        accidental == 'fff') {
      return null;
    }
    return Pitch(step, octave: octave, alter: alter);
  }

  static int? _tabCourse(XmlNode note) {
    final course =
        note.attributes['tab.course'] ?? note.attributes['tab.string'];
    final number = int.tryParse(course ?? '');
    return number != null && number > 0 ? number : null;
  }

  static int _tabStringIndex(XmlNode note) =>
      _memberFret(note) == 'x' ? -1 : (_tabCourse(note) ?? 0) - 1;

  static Pitch? _frettedPitch(XmlNode member, Map<int, Pitch> tuning,
      {int? fallbackFret}) {
    final value = _memberFret(member);
    return _pitchAtFret(tuning[_tabCourse(member)],
        value == null ? fallbackFret : _tabFret(value));
  }

  static Pitch? _pitchAtFret(Pitch? open, int? fret) {
    if (open == null || fret == null) return null;
    if (fret == 0) return open;
    final highestMidi = const Pitch(Step.b, octave: 9).midiNumber;
    if (fret > highestMidi - open.midiNumber) return null;
    return Pitch.fromMidi(open.midiNumber + fret);
  }

  static String? _memberFret(XmlNode member) =>
      member.attributes['tab.fret'] ??
      switch (member.attributes['tab.fing']) {
        final String mark when mark == 'x' || mark == 'o' => mark,
        _ => null,
      };

  static int? _tabFret(String? value) {
    final fret = value == 'o' ? 0 : int.tryParse(value ?? '');
    return fret != null && fret >= 0 ? fret : null;
  }

  static final _chordMemberInterval = RegExp(r'^([AdMmP])([1-9][0-9]*)$');

  static Pitch? _chordMemberAbove(Pitch bass, String text) {
    final match = _chordMemberInterval.firstMatch(text.trim());
    if (match == null) return null;
    final size = int.tryParse(match[2]!);
    if (size == null) return null;
    final octave = bass.octave + (size - 1) ~/ 7;
    if (octave > 9) return null;

    final number = (size - 1) % 7 + 1;
    final quality = switch (match[1]) {
      'A' => IntervalQuality.augmented,
      'd' => IntervalQuality.diminished,
      'M' => IntervalQuality.major,
      'm' => IntervalQuality.minor,
      _ => IntervalQuality.perfect,
    };
    final perfectClass = number == 1 || number == 4 || number == 5;
    if (perfectClass
        ? quality == IntervalQuality.major || quality == IntervalQuality.minor
        : quality == IntervalQuality.perfect) {
      return null;
    }

    final origin = Pitch(bass.step, octave: octave, alter: bass.alter);
    try {
      final pitch = origin.transposeBy(Interval(quality, number));
      return pitch.octave <= 9 && pitch.midiNumber >= bass.midiNumber
          ? pitch
          : null;
    } on ArgumentError {
      return null;
    }
  }

  static final _chordLabelLineBreak = RegExp(r'[ \t]*[\r\n][ \t]*');

  static String? _chordLabel(XmlNode node) {
    final label = StringBuffer();
    for (final part in node.content) {
      switch (part) {
        case String():
          label.write(part);
        case XmlNode(name: 'rend' || 'seg'):
          final text = _chordLabel(part);
          if (text == null) return null;
          label.write(text);
        case XmlNode(name: 'symbol'):
          final text = _chordGlyph(part);
          if (text == null) return null;
          label.write(text);
      }
    }
    return label.toString();
  }

  static final _majorSeventhGlyph = smuflCodepoints['csymMajorSeventh']!;
  // A triangle without a number means maj7. A written extension supplies
  // its own number, so both a triangle alone and triangle-7 mean maj7.
  static final _majorSeventhExtension =
      RegExp('$_majorSeventhGlyph(?:[ \t]*(7|9|11|13)(?![0-9]))?');

  static final _chordGlyphs = {
    SmuflGlyph.accidentalDoubleFlat: 'bb',
    SmuflGlyph.accidentalFlat: 'b',
    SmuflGlyph.accidentalNatural: '♮',
    SmuflGlyph.accidentalSharp: '#',
    SmuflGlyph.accidentalDoubleSharp: '##',
    'csymAccidentalDoubleFlat': 'bb',
    'csymAccidentalFlat': 'b',
    'csymAccidentalNatural': '♮',
    'csymAccidentalSharp': '#',
    'csymAccidentalDoubleSharp': '##',
    'csymDiminished': '°',
    'csymHalfDiminished': 'ø',
    'csymAugmented': '+',
    'csymMajorSeventh': _majorSeventhGlyph,
    'csymMinor': 'm',
    'csymParensLeftTall': '(',
    'csymParensRightTall': ')',
    'csymParensLeftVeryTall': '(',
    'csymParensRightVeryTall': ')',
    'csymBracketLeftTall': '(',
    'csymBracketRightTall': ')',
    'csymAlteredBassSlash': '/',
  };
  static final _chordGlyphsByCodepoint = {
    for (final MapEntry(key: name, value: text) in _chordGlyphs.entries)
      smuflCodepoints[name]!.codeUnitAt(0): text,
  };
  static final _hexGlyph =
      RegExp(r'^(?:#x|u\+)([0-9a-f]+)$', caseSensitive: false);

  static String? _chordGlyph(XmlNode symbol) {
    final authority = symbol.attributes['glyph.auth']?.trim().toLowerCase();
    if (authority != null && authority != 'smufl') return null;
    final byName = _chordGlyphs[symbol.attributes['glyph.name']?.trim()];
    if (byName != null) return byName;
    final number = symbol.attributes['glyph.num']?.trim();
    final hex = number == null ? null : _hexGlyph.firstMatch(number)?[1];
    return hex == null
        ? null
        : _chordGlyphsByCodepoint[int.tryParse(hex, radix: 16)];
  }

  static String _figureText(XmlNode figure) {
    // A standalone repetition slash and slash-separated digits stay literal.
    final text = _renderedFigureText(figure).trim().replaceAllMapped(
        RegExp(r'(\d)\\?/(?=_?$)'), (match) => match[1]! + r'\');
    final extender = figure.attributes['extender'];
    return (extender == 'true' || extender == '1') && !text.endsWith('_')
        ? '${text}_'
        : text;
  }

  static String _renderedFigureText(XmlNode node, {bool slashed = false}) {
    final rendition = node.name == 'rend'
        ? node.attributes['rend']?.trim().split(RegExp(r'\s+'))
        : null;
    final raise = slashed ||
        (rendition?.contains('bslash') ?? false) ||
        (rendition?.contains('fslash') ?? false);
    return [
      for (final part in node.content)
        switch (part) {
          XmlNode() => _renderedFigureText(part, slashed: raise),
          String() when raise => part.replaceAllMapped(
              RegExp(r'\d(?![\\/])'), (match) => match[0]! + r'\'),
          String() => part,
          _ => '',
        },
    ].join();
  }

  String? _figuredBassAnchor(XmlNode control, Measure measure) {
    final position =
        _timedControlPosition(control, measure, allowGestural: true);
    if (position == null) return null;
    return _eventAt(measure, position.layer, position.onset, notesOnly: true)
        ?.id;
  }

  List<ChordSymbol> _resolvedHarmony(
      List<Measure> measures, TimeSignature? meter) {
    final chords = [
      for (final (chord, resolved, end) in _chordSymbols)
        if ((resolved ? chord.elementId : _xmlIdToId[chord.elementId])
            case final id?)
          (chord.copyWith(elementId: id), end),
    ];
    final timedAnchors = {
      for (final (chord, end) in chords)
        if (end != null) chord.elementId,
    };
    if (timedAnchors.isEmpty) return [for (final (chord, _) in chords) chord];

    final measuresAt = <({Fraction start, Fraction length, int beatUnit})>[];
    final eventsAt = <String, (int, Fraction)>{};
    var start = Fraction.zero;
    for (final (bar, measure) in measures.indexed) {
      meter = measure.timeChange ?? meter;
      final capacity = measure.capacityGiven(meter);
      var length = measure.pickup && measure.actualDuration == null
          ? Fraction.zero
          : capacity ?? Fraction.zero;
      for (var voice = 0; voice < 4; voice++) {
        var onset = Fraction.zero;
        for (final (index, event) in measure.voiceAt(voice).indexed) {
          final id = event.id;
          if (id != null && timedAnchors.contains(id)) {
            eventsAt[id] = (bar, start + onset);
          }
          onset += meiEventDuration(measure, voice, index, capacity);
        }
        if (onset > length) length = onset;
      }
      measuresAt
          .add((start: start, length: length, beatUnit: meter?.beatUnit ?? 4));
      start += length;
    }

    return [
      for (final (chord, end) in chords)
        if (end != null && eventsAt.containsKey(chord.elementId))
          _harmonyWithEnd(chord, end, eventsAt[chord.elementId]!, measuresAt)
        else
          chord,
    ];
  }

  ChordSymbol _harmonyWithEnd(
      ChordSymbol chord,
      (int, Fraction) end,
      (int, Fraction) anchor,
      List<({Fraction start, Fraction length, int beatUnit})> measures) {
    final (bar, onset) = anchor;
    final (bars, beat) = end;
    if (bars >= measures.length - bar) return chord;
    final target = measures[bar + bars];
    final release = _beatOffset(beat, beatUnit: target.beatUnit);
    final duration = target.start + release - onset - chord.offset;
    return release <= target.length && duration >= Fraction.zero
        ? chord.copyWith(duration: duration)
        : chord;
  }

  bool _withinHarmonyMeasure(Measure measure, Fraction onset) {
    final capacity = measure.pickup ? null : measure.capacityGiven(_time);
    return (capacity != null && onset < capacity) ||
        [0, 1, 2, 3].any((layer) =>
            _eventAt(measure, layer, onset, includeHidden: true) != null);
  }

  Fraction? _harmonyDuration(XmlNode control) {
    if (_decimalFraction(control.attributes['dur.metrical'])
        case final beats?) {
      return beats * Fraction(1, _time?.beatUnit ?? 4);
    }
    final written = control.attributes['dur']?.trim();
    if (written == null || written.isEmpty) return null;
    var duration = Fraction.zero;
    for (final token in written.split(RegExp(r'\s+'))) {
      final base = _durBases[token];
      if (base == null) return null;
      duration += NoteDuration(base).toFraction();
    }
    return duration;
  }

  void _readExpressionControls(XmlNode node, Measure measure) {
    for (final control in node.children) {
      if (control.name != 'dynam' &&
          control.name != 'dir' &&
          control.name != 'reh') {
        continue;
      }
      if (control.attributes.containsKey('startid')) {
        _expressionControls.add((control, null));
        continue;
      }
      if (_timedControlPosition(control, measure) case final position?) {
        if (_anchorAt(measure, position.layer, position.onset) case final id?) {
          _expressionControls.add((control, id));
        }
      }
    }
  }

  void _bindExpression(XmlNode control, String id) {
    if (control.name == 'dynam') {
      final above = control.attributes['place'] == 'above';
      final text = control.deepText.trim();
      if (_dynamicLevels[text] case final level?) {
        _dynamics.add(DynamicMarking(id, level, above: above));
      } else if (DynamicMarking.levelIn(text) case final level?) {
        // "poco f", "sfzp": kept as written, played at the level it names.
        _dynamics.add(DynamicMarking(id, level, above: above, text: text));
      }
      return;
    }
    final text = control.deepText;
    if (text.isEmpty) return;
    final rends = [
      control,
      ...control.descendants.where((n) => n.name == 'rend')
    ];
    _annotations.add(Annotation(
      id,
      text,
      placement: control.attributes['place'] == 'below'
          ? AnnotationPlacement.below
          : AnnotationPlacement.above,
      italic: rends.any((n) => n.attributes['fontstyle'] == 'italic'),
      bold: rends.any((n) => n.attributes['fontweight'] == 'bold'),
      rehearsal: control.name == 'reh',
    ));
  }

  Iterable<(XmlNode, String, String)> _spanAnchors(
      List<Measure> measures, TimeSignature? initialMeter) sync* {
    if (_spanControls.isEmpty) return;
    final beatUnits = <int>[];
    final positions = <String, (int, int, int)>{};
    var meter = initialMeter;
    for (final (bar, measure) in measures.indexed) {
      meter = measure.timeChange ?? meter;
      beatUnits.add(meter?.beatUnit ?? 4);
      for (var layer = 0; layer < 4; layer++) {
        for (final (index, event) in measure.voiceAt(layer).indexed) {
          if (event.id case final id?) positions[id] = (bar, layer, index);
        }
      }
    }

    for (final (bar, control) in _spanControls) {
      final sourceId = control.attributes['startid']?.replaceFirst('#', '');
      String? start = _xmlIdToId[sourceId];
      if (sourceId == null) {
        if (_timedControlPosition(control, measures[bar],
                beatUnit: beatUnits[bar])
            case final position?) {
          start = _anchorAt(measures[bar], position.layer, position.onset);
        }
      }
      final first = positions[start];
      if (start == null || first == null) continue;

      final destinationId = control.attributes['endid']?.replaceFirst('#', '');
      String? end = _xmlIdToId[destinationId];
      if (destinationId == null) {
        final stamp = _endBeat(control.attributes['tstamp2']);
        if (stamp == null || stamp.$1 >= measures.length - bar) continue;
        final endBar = bar + stamp.$1;
        end = _anchorAt(measures[endBar], first.$2,
            _beatOffset(stamp.$2, beatUnit: beatUnits[endBar]),
            includeMeasureEnd: true);
      }
      final last = positions[end];
      if (end == null || last == null || last.$1 < first.$1) continue;
      if (last.$1 == first.$1 && last.$2 == first.$2 && last.$3 < first.$3) {
        continue;
      }
      yield (control, start, end);
    }
  }

  static (int, Fraction)? _endBeat(String? text) {
    final match =
        RegExp(r'^(?:(\d+)m\s*\+\s*)?(.+)$').firstMatch(text?.trim() ?? '');
    if (match == null) return null;
    final bars = int.tryParse(match[1] ?? '0');
    final beat = _decimalFraction(match[2]);
    return bars == null || beat == null ? null : (bars, beat);
  }

  String? _anchorAt(Measure measure, int layer, Fraction onset,
          {bool includeMeasureEnd = false}) =>
      _eventAt(measure, layer, onset, includeMeasureEnd: includeMeasureEnd)?.id;

  ({String? id, Fraction onset, Fraction end})? _eventAt(
    Measure measure,
    int layer,
    Fraction onset, {
    bool includeMeasureEnd = false,
    bool includeHidden = false,
    bool includeTrailing = false,
    bool notesOnly = false,
  }) {
    var end = Fraction.zero;
    ({String? id, Fraction onset, Fraction end})? last;
    for (final (index, event) in measure.voiceAt(layer).indexed) {
      final start = end;
      end += measure.effectiveDurationAt(index, voice: layer);
      if (event is RestElement &&
          (notesOnly || (!includeHidden && event.hidden))) {
        continue;
      }
      last = (id: event.id, onset: start, end: end);
      if (end > onset) return last;
    }
    return includeTrailing || (includeMeasureEnd && end == onset) ? last : null;
  }

  ({int layer, Fraction onset})? _timedControlPosition(
      XmlNode control, Measure measure,
      {int? beatUnit, bool allowGestural = false}) {
    final staves = control.attributes['staff']?.trim().split(RegExp(r'\s+'));
    if (staves == null ? staffN != 1 : !staves.contains('$staffN')) return null;
    final beat = _decimalFraction(control.attributes['tstamp']) ??
        (allowGestural
            ? _decimalFraction(control.attributes['tstamp.ges'])
            : null);
    if (beat == null) return null;
    final declared = int.tryParse(control.attributes['layer'] ?? '');
    final layer = declared == null
        ? [0, 1, 2, 3].firstWhere((voice) => measure.voiceAt(voice).isNotEmpty,
            orElse: () => 0)
        : declared - 1;
    if (layer < 0 || layer >= 4) return null;
    return (layer: layer, onset: _beatOffset(beat, beatUnit: beatUnit));
  }

  void _readPedalControls(XmlNode node, Measure measure, int bar) {
    for (final control in node.childrenNamed('pedal')) {
      final dir = control.attributes['dir'];
      if (dir != 'down' && dir != 'up' && dir != 'bounce') continue;
      if (control.attributes.containsKey('endid')) continue;
      if (control.attributes['startid'] case final source?) {
        _pedalControls.add((dir!, source.replaceFirst('#', ''), null));
        continue;
      }
      if (_timedControlPosition(control, measure) case final position?) {
        _pedalControls.add((
          dir!,
          null,
          (bar: bar, layer: position.layer, onset: position.onset),
        ));
      }
    }
  }

  Measure _readMeasureTempos(XmlNode node, Measure measure) {
    final controls = node.childrenNamed('tempo').toList();
    if (controls.isEmpty) return measure;
    final anchors = <String, Fraction>{};
    if (controls.any((control) => control.attributes.containsKey('startid'))) {
      for (var voice = 0; voice < 4; voice++) {
        var onset = Fraction.zero;
        for (final (index, element) in measure.voiceAt(voice).indexed) {
          if (element.id case final id?) anchors[id] = onset;
          onset += measure.effectiveDurationAt(index, voice: voice);
        }
      }
    }
    final tempos = <Fraction, Tempo>{};
    for (final control in controls) {
      final tempo = _tempoOf(control);
      if (tempo == null) continue;
      final start = control.attributes['startid']?.replaceFirst('#', '');
      final gestural = control.attributes['tstamp.ges'];
      final written = control.attributes['tstamp'];
      final stamp = _decimalFraction(gestural);
      final beat = _decimalFraction(written);
      final onset = (stamp == null ? null : _beatOffset(stamp)) ??
          anchors[_xmlIdToId[start]] ??
          (beat == null ? null : _beatOffset(beat));
      if (onset != null) {
        tempos[onset] = tempo;
      } else if (start == null &&
          gestural == null &&
          written == null &&
          !control.attributes.containsKey('tstamp.real')) {
        tempos[Fraction.zero] = tempo;
      }
    }
    return tempos.isEmpty ? measure : withMeasureTempoChanges(measure, tempos);
  }

  Fraction _beatOffset(Fraction beat, {int? beatUnit}) => beat <= Fraction(1, 1)
      ? Fraction.zero
      : (beat - Fraction(1, 1)) * Fraction(1, beatUnit ?? _time?.beatUnit ?? 4);

  /// Parse MEI beat positions and lengths without floating-point rounding.
  static Fraction? _decimalFraction(String? text) {
    if (text == null) return null;
    final match = RegExp(r'^\+?(\d*)(?:\.(\d*))?$').firstMatch(text.trim());
    if (match == null) return null;
    final integer = match[1]!;
    final decimal = match[2] ?? '';
    if (integer.isEmpty && decimal.isEmpty) return null;
    final digits = decimal.length > 8 ? decimal.substring(0, 8) : decimal;
    final numerator = int.tryParse('$integer$digits');
    final denominator = int.parse('1${'0' * digits.length}');
    return numerator == null ? null : Fraction(numerator, denominator);
  }

  static Tempo? _tempoOf(XmlNode node) {
    double? positive(String key) {
      final value = double.tryParse(node.attributes[key] ?? '');
      return value != null && value.isFinite && value > 0 ? value : null;
    }

    if (positive('mm') case final bpm?) {
      return Tempo(bpm,
          beatUnit: _durBases[node.attributes['mm.unit'] ?? '4'] ??
              DurationBase.quarter,
          dots: (int.tryParse(node.attributes['mm.dots'] ?? '0') ?? 0)
              .clamp(0, 2));
    }
    if (positive('midi.bpm') case final bpm?) return Tempo(bpm, printed: false);
    if (positive('midi.mspb') case final micros?) {
      return Tempo(60000000 / micros, printed: false);
    }
    return null;
  }

  MusicElement _noteFrom(XmlNode note,
      {List<Pitch> graceNotes = const [],
      GraceStyle graceStyle = GraceStyle.acciaccatura,
      Set<int> graceTies = const {}}) {
    final id = _idFor(note.attributes['xml:id']);
    final duration = _durationFrom(note);
    final pitch = _eventPitch(note);
    if (pitch == null) return RestElement(duration, id: id);
    final string = _tabStringIndex(note);
    if (string >= 0) _tabVoicings.add(TabVoicing(id, [string]));
    _collectVerses(note, id);
    return NoteElement(
      pitches: [pitch],
      duration: duration,
      // A quarter tone's sign always shows; only an ordinary one is forced.
      showAccidental: note.attributes.containsKey('accid') &&
              !_accidMicrotones.containsKey(note.attributes['accid'])
          ? true
          : null,
      tieToNext: _isTieStart(note.attributes['tie']),
      articulations: _articsWithBreath(note),
      ornament: _ornaments[note.attributes['xml:id']],
      fingerings: _fingerings[note.attributes['xml:id']] ?? const [],
      arpeggio: _arpeggios[note.attributes['xml:id']],
      notehead: _headOf(note),
      tremolo: _tremoloOf(note),
      flutterTongue: note.attributes['stem.mod'] == 'z',
      graceNotes: graceNotes,
      graceStyle: graceStyle,
      graceTiesToMain: graceTies,
      stemsDown: _stemDownOf(note),
      id: id,
    );
  }

  /// The stated stem direction (`@stem.dir`): true down, false up, null when
  /// the file leaves it to the engraver.
  static bool? _stemDownOf(XmlNode node) =>
      switch (node.attributes['stem.dir']) {
        'down' => true,
        'up' => false,
        _ => null,
      };

  /// The tremolo slash count from `@stem.mod="Nslash"`, or null.
  static int? _tremoloOf(XmlNode node) {
    final mod = node.attributes['stem.mod'];
    if (mod == null || !mod.endsWith('slash')) return null;
    return int.tryParse(mod.substring(0, mod.length - 'slash'.length));
  }

  /// Reads `<verse n="…"><syl con="…">text</syl></verse>` children of a note or
  /// chord into [_lyrics], anchored to the note's regenerated [id]. `@con`
  /// carries the continuation: `d`=hyphen to next, `u`=melisma extender,
  /// `b`=elision into the next syllable.
  void _collectVerses(XmlNode noteOrChord, String id) {
    for (final verse in noteOrChord.childrenNamed('verse')) {
      final n = int.tryParse(verse.attributes['n'] ?? '1') ?? 1;
      for (final syl in verse.childrenNamed('syl')) {
        final con = syl.attributes['con'];
        _lyrics.add(Lyric(
          id,
          syl.text.trim(),
          verse: n < 1 ? 1 : n,
          hyphenToNext: con == 'd',
          extender: con == 'u',
          elidesToNext: con == 'b',
        ));
      }
    }
  }

  MusicElement _chordFrom(XmlNode chord,
      {List<Pitch> graceNotes = const [],
      GraceStyle graceStyle = GraceStyle.acciaccatura,
      Set<int> graceTies = const {}}) {
    final notes = chord.childrenNamed('note').toList();
    final id = _idFor(chord.attributes['xml:id']);
    _collectVerses(chord, id);
    // Map each chord-member note's xml:id to the chord element too, so a control
    // event (tupletSpan, slur, …) anchored to a chord's inner note resolves.
    for (final n in notes) {
      final nid = n.attributes['xml:id'];
      if (nid != null) _xmlIdToId[nid] = id;
    }
    final sounding = [
      for (final note in notes)
        if (_eventPitch(note, tablature: chord.name == 'tabGrp')
            case final pitch?)
          (note, pitch),
    ];
    final duration = _durationFrom(chord);
    if (sounding.isEmpty) {
      return RestElement(duration, id: id);
    }
    final strings = [for (final (note, _) in sounding) _tabStringIndex(note)];
    if (strings.any((string) => string >= 0)) {
      _tabVoicings.add(TabVoicing(id, strings));
    }
    final element = NoteElement(
      pitches: [for (final (_, pitch) in sounding) pitch],
      duration: duration,
      showAccidental:
          notes.any((n) => n.attributes.containsKey('accid')) ? true : null,
      tieToNext: _isTieStart(chord.attributes['tie']),
      articulations: _articsWithBreath(chord),
      ornament: _ornaments[chord.attributes['xml:id']],
      fingerings: _fingerings[chord.attributes['xml:id']] ?? const [],
      arpeggio: _arpeggios[chord.attributes['xml:id']],
      notehead: _headOf(chord),
      tremolo: _tremoloOf(chord),
      flutterTongue: chord.attributes['stem.mod'] == 'z',
      graceNotes: graceNotes,
      graceStyle: graceStyle,
      graceTiesToMain: graceTies,
      stemsDown: _stemDownOf(chord),
      id: id,
    );
    if (element.tieToNext) return element;
    return element.withTiedPitches([
      for (final (note, pitch) in sounding)
        if (_isTieStart(note.attributes['tie'])) pitch,
    ]);
  }

  static const _articMap = {
    'stacc': Articulation.staccato,
    'ten': Articulation.tenuto,
    'acc': Articulation.accent,
    'marc': Articulation.marcato,
    'upbow': Articulation.upBow,
    'dnbow': Articulation.downBow,
    'stacciss': Articulation.staccatissimo,
    'spicc': Articulation.spiccato,
    'stress': Articulation.stress,
    'unstress': Articulation.unstress,
    'acc-soft': Articulation.softAccent,
    'snap': Articulation.snapPizzicato,
    'stop': Articulation.stopped,
    'open': Articulation.open,
    'harm': Articulation.harmonic,
    'dbltongue': Articulation.doubleTongue,
    'trpltongue': Articulation.tripleTongue,
  };

  static Set<Articulation> _articOf(XmlNode node) {
    final result = <Articulation>{};
    final artic = node.attributes['artic'];
    if (artic != null) {
      for (final token in artic.split(RegExp(r'\s+'))) {
        final a = _articMap[token];
        if (a != null) result.add(a);
      }
    }
    if (node.attributes.containsKey('fermata')) {
      result.add(Articulation.fermata);
    }
    return result;
  }

  static bool _isTieStart(String? tie) => tie == 'i' || tie == 'm';

  Pitch? _eventPitch(XmlNode note, {bool tablature = false}) {
    if (note.attributes['pname'] != null) return _pitchFrom(note);
    if (tablature ||
        note.attributes.containsKey('tab.course') ||
        note.attributes.containsKey('tab.string') ||
        note.attributes.containsKey('tab.fret')) {
      return _frettedPitch(note, _openCourses);
    }
    return _pitchFrom(note);
  }

  static Pitch _pitchFrom(XmlNode note) {
    final step = Step.values.asNameMap()[note.attributes['pname']] ?? Step.c;
    final oct = int.tryParse(note.attributes['oct'] ?? '4') ?? 4;
    // The accidental may be an `<accid>` child instead of attributes, and a
    // child can name the SMuFL sign drawn (`glyph.name`).
    final child = note.children.where((c) => c.name == 'accid').firstOrNull;
    final accid = note.attributes['accid.ges'] ??
        note.attributes['accid'] ??
        child?.attributes['accid.ges'] ??
        child?.attributes['accid'];
    final auth = child?.attributes['glyph.auth'];
    final glyph = auth == null || auth.toLowerCase() == 'smufl'
        ? child?.attributes['glyph.name']
        : null;
    // A fine offset, which MEI has no attribute for: a `cents:N` type.
    final cents = RegExp(r'(?:^|\s)cents:(-?\d+)(?:\s|$)')
        .firstMatch(note.attributes['type'] ?? '')?[1];
    final offset = (int.tryParse(cents ?? '') ?? 0).clamp(-100, 100);
    if (_accidMicrotones[accid] case final microtone?) {
      return Pitch(step,
          octave: oct,
          microtone: microtone,
          cents: offset,
          accidentalGlyph: glyph);
    }
    final alter = accid == null ? 0 : (_accidAlters[accid] ?? 0);
    return Pitch(step,
        alter: alter, octave: oct, cents: offset, accidentalGlyph: glyph);
  }

  NoteDuration _durationFrom(XmlNode node) {
    final base = _durBases[node.attributes['dur']];
    if (base == null) {
      // A full-measure rest (@dur absent) falls back to the running meter.
      final f = (_time ?? TimeSignature.fourFour).toFraction();
      return _durationForFraction(f.numerator, f.denominator) ??
          NoteDuration.whole;
    }
    final dots =
        (int.tryParse(node.attributes['dots'] ?? '0') ?? 0).clamp(0, 2);
    return NoteDuration(base, dots: dots);
  }

  static NoteDuration? _durationForFraction(int n, int d) {
    for (final base in DurationBase.values) {
      final (bn, bd) = base.wholeValue;
      for (var dots = 0; dots <= 2; dots++) {
        final mulN = (1 << (dots + 1)) - 1;
        final mulD = 1 << dots;
        if (bn * mulN * d == n * bd * mulD) {
          return NoteDuration(base, dots: dots);
        }
      }
    }
    return null;
  }

  static Clef? _clefFrom(XmlNode node, String shapeAttr, String lineAttr,
      String disAttr, String disPlaceAttr) {
    final shape = node.attributes[shapeAttr];
    if (shape == null) return null;
    if (shape == 'perc') return Clef.percussion;
    final line = int.tryParse(node.attributes[lineAttr] ?? '');
    final dis = node.attributes[disAttr];
    final place = node.attributes[disPlaceAttr];
    return switch (shape) {
      'G' when line == 1 => Clef.frenchViolin,
      'G' when dis == '8' && place == 'above' => Clef.treble8va,
      'G' when dis == '8' && place == 'below' => Clef.treble8vb,
      'G' => Clef.treble,
      'F' when line == 5 => Clef.subbass,
      'F' when line == 3 => Clef.baritone,
      'F' when dis == '8' && place == 'below' => Clef.bass8vb,
      'F' => Clef.bass,
      'C' when line == 1 => Clef.soprano,
      'C' when line == 2 => Clef.mezzoSoprano,
      'C' when line == 4 => Clef.tenor,
      'C' => Clef.alto,
      _ => Clef.treble,
    };
  }

  static KeySignature? _keyFrom(String? sig) {
    if (sig == null) return null;
    if (sig == '0') return const KeySignature(0);
    final match = RegExp(r'^(\d+)([sf])$').firstMatch(sig);
    if (match == null) return null;
    final n = int.parse(match[1]!);
    final fifths = match[2] == 's' ? n : -n;
    if (fifths < -7 || fifths > 7) return null;
    return KeySignature(fifths);
  }

  static TimeSignature? _meterFrom(
      XmlNode node, String countAttr, String unitAttr, String symAttr) {
    final count = node.attributes[countAttr];
    final unit = int.tryParse(node.attributes[unitAttr] ?? '');
    if (count == null || unit == null) return null;
    final symbol = switch (node.attributes[symAttr]) {
      'common' => TimeSymbol.common,
      'cut' => TimeSymbol.cut,
      _ => TimeSymbol.numeric,
    };
    if (count.contains('+')) {
      return TimeSignature.additive(
          count.split('+').map(int.parse).toList(), unit);
    }
    return TimeSignature.tryParse(int.parse(count), unit, symbol: symbol) ??
        (throw const FormatException('Invalid MEI time signature'));
  }
}

/// Unwraps MEI's EDITORIAL containers, which nest music one level deeper than
/// a naive walk expects, so the music inside joins the sequence in order. A
/// `<beam>` is yielded as itself: the walker reads its notes (every beamed
/// note was once dropped this way — Baroque scores are almost entirely
/// beamed) and keeps the group. Grace groups and tremolos are intentionally
/// *not* unwrapped here.
Iterable<XmlNode> _unwrapEditorial(Iterable<XmlNode> nodes) sync* {
  for (final node in nodes) {
    switch (node.name) {
      // Critical apparatus: `app` offers ALTERNATIVE readings of the same
      // passage, so exactly one must be taken — they are variants, not
      // successive music. Prefer the editor's lemma, else the first reading.
      // Without this the notes are invisible: they are nested one level deeper
      // than the walker looked.
      case 'app':
        final lem = node.child('lem');
        final rdg = node.childrenNamed('rdg');
        final chosen = lem ?? (rdg.isEmpty ? null : rdg.first);
        if (chosen != null) yield* _unwrapEditorial(chosen.children);

      // Editorial choice: prefer the corrected/regularised reading over the
      // source's own error or original spelling.
      case 'choice':
        final chosen = node.child('corr') ??
            node.child('reg') ??
            (node.children.isEmpty ? null : node.children.first);
        if (chosen != null) yield* _unwrapEditorial(chosen.children);

      // Substitution: the added text replaces the deleted one.
      case 'subst':
        final add = node.child('add');
        if (add != null) yield* _unwrapEditorial(add.children);

      // Deleted material does not sound.
      case 'del':
        break;

      // Transparent editorial wrappers — the music inside them is the music.
      case 'supplied':
      case 'unclear':
      case 'add':
      case 'corr':
      case 'reg':
      case 'orig':
      case 'sic':
      case 'lem':
      case 'rdg':
        yield* _unwrapEditorial(node.children);

      default:
        yield node;
    }
  }
}
