/// The score document model and the `Score.simple` string DSL.
library;

import '../internal/bar_numbers.dart';
import '../internal/util.dart';
import '../theory/clef.dart';
import '../theory/duration.dart';
import '../theory/interval.dart';
import '../theory/key_signature.dart';
import '../theory/pitch.dart';
import '../theory/tempo.dart';
import '../theory/time_signature.dart';
import '../theory/transposition.dart';
import 'element.dart';
import 'measure.dart';
import 'page_setup.dart';

/// A single-staff score: clef, signatures and measures.
class Score {
  /// The staff's clef.
  final Clef clef;

  /// The key signature (default: no sharps or flats).
  final KeySignature keySignature;

  /// The time signature; null renders an unmetered snippet (no time
  /// signature drawn, measure lengths unchecked).
  final TimeSignature? timeSignature;

  /// The measures in order.
  final List<Measure> measures;

  /// Slurs between note elements, referenced by element ids.
  final List<Slur> slurs;

  /// Dynamic markings attached to note elements (model-only; the DSL has
  /// no shorthand for them).
  final List<DynamicMarking> dynamics;

  /// Crescendo/diminuendo wedges between note elements (model-only).
  final List<Hairpin> hairpins;

  /// Lyric syllables attached to note elements (see `Score.simple`'s
  /// `lyrics` parameter for the string shorthand).
  final List<Lyric> lyrics;

  /// Free-text annotations above the staff — rehearsal marks, tempo/expression
  /// text (see `Score.simple`'s `annotations` parameter). Structured chord
  /// symbols live in [chordSymbols].
  final List<Annotation> annotations;

  /// Structured chord symbols (lead-sheet harmony) above note elements. Unlike
  /// text [annotations], their roots are real pitches, so they transpose.
  final List<ChordSymbol> chordSymbols;

  /// Ottava brackets (model-only; the DSL has no shorthand). Spanned
  /// notes draw an octave off their sounding pitch.
  final List<Ottava> ottavas;

  /// Extended trills — a `tr` + wavy line spanning a note (or run of notes).
  final List<TrillExtension> trillExtensions;

  /// Ids of note elements drawn small (cue / ossia notes) — head, stem, flag
  /// and dots at a reduced scale.
  final List<String> cueNoteIds;

  /// Glissando/slide lines between note elements (model-only).
  final List<Glissando> glissandos;

  /// Portamento (curved slide) lines between note elements (model-only).
  final List<Portamento> portamentos;

  /// Sustain-pedal spans between note elements (model-only).
  final List<Pedal> pedals;

  /// Feathered (fanned) beams over note runs (model-only).
  final List<FeatheredBeam> featheredBeams;

  /// Forced beam slants over note runs (model-only).
  final List<BeamSlant> beamSlants;

  /// Beam groups the source states (MusicXML `<beam>`), each over the notes
  /// of one voice in one bar. Applied only with [beamsExplicit].
  final List<BeamSpan> beamSpans;

  /// Whether the source states its beaming: then only [beamSpans] (and
  /// [crossMeasureBeams], [featheredBeams], [beamSlants]) are beamed, and
  /// every other note keeps its flag, as in vocal music that flags each
  /// syllable. Otherwise beams are grouped by the meter.
  final bool beamsExplicit;

  /// The order the score's sections are played in, by their
  /// [Measure.sectionLabel] — ABC's `P:AABB` header — or empty to play the
  /// bars as written. A label may repeat; one no bar carries is skipped.
  final List<String> sectionOrder;

  /// Whether a D.C. or D.S. return takes its repeats and endings again ("D.C.
  /// con ripetizione") rather than playing straight through to the last
  /// ending. `playbackTimeline` uses it unless told otherwise.
  final bool repeatsOnReturn;

  /// Beams that continue across barlines (model-only).
  final List<CrossMeasureBeam> crossMeasureBeams;

  /// String bends on tab notes (rendered by the tab engine only).
  final List<Bend> bends;

  /// Vibratos on tab notes (rendered by the tab engine only).
  final List<Vibrato> vibratos;

  /// Palm-mute spans on tab notes (rendered by the tab engine only).
  final List<PalmMute> palmMutes;

  /// Let-ring spans on tab notes (rendered by the tab engine only).
  final List<LetRing> letRings;

  /// Dead ("x") and ghost (parenthesized) tab notes (rendered by the tab
  /// engine only).
  final List<TabNoteMark> tabNoteMarks;

  /// Per-note string assignments pinning tab placement (rendered by the tab
  /// engine only; overrides default lowest-fret placement).
  final List<TabVoicing> tabVoicings;

  /// Barres — one finger across several strings — anchored to a note element.
  /// Additive: a score without any is byte-identical to one built before this
  /// existed.
  final List<TabBarre> tabBarres;

  /// Tapped tab notes (rendered by the tab engine only).
  final List<Tap> taps;

  /// Tremolo-bar (whammy) dips on tab notes (rendered by the tab engine only).
  final List<TremoloBar> tremoloBars;

  /// Right-hand p-i-m-a fingerings on tab notes (tab engine only).
  final List<TabFingering> tabFingerings;

  /// Slap/pop attacks on tab notes (tab engine only).
  final List<SlapPop> slapPops;

  /// Tremolo-picked tab notes (tab engine only).
  final List<TremoloPicking> tremoloPickings;

  /// Rasgueado (strum) marks on tab notes (tab engine only).
  final List<Rasgueado> rasgueados;

  /// Slide-into / slide-out-of marks on single tab notes (tab engine only).
  final List<TabSlide> slideInOuts;

  /// Pick-stroke (down/up) direction marks on tab notes (tab engine only).
  final List<PickStroke> pickStrokes;

  /// Golpe (body-tap) marks on tab notes (tab engine only).
  final List<Golpe> golpes;

  /// Wah-pedal open/close marks on tab notes (tab engine only).
  final List<Wah> wahs;

  /// Volume-fade (swell) spans over tab notes (tab engine only).
  final List<Fade> fades;

  /// Chord/fretboard diagrams placed above note elements (drawn on both the
  /// notation and tab staves).
  final List<PlacedChordDiagram> chordDiagrams;

  /// Jazz / brass articulations (scoop, doit, fall, plop) on note elements.
  final List<JazzMark> jazzMarks;

  /// Figured-bass (continuo) figures stacked under bass notes.
  final List<FiguredBass> figuredBass;

  /// Breath marks / caesuras drawn after note elements.
  final List<BreathMark> breathMarks;

  /// Laissez-vibrer ("let ring") ties trailing off note elements.
  final List<LaissezVibrer> laissezVibrer;

  /// For a transposing instrument, how the written pitch (what this score
  /// holds) relates to the sounding/concert pitch; null for a concert-pitch
  /// part. See [atConcertPitch].
  final Transposition? transposition;

  /// Bibliographic and part metadata — title, composer, instrument name, …
  /// (empty by default). Carried through interchange headers; the layout
  /// engine ignores it.
  final ScoreMetadata metadata;

  /// The initial tempo (metronome mark), or null if unspecified. Carried
  /// through interchange and available to playback; the layout engine does not
  /// yet draw it.
  final Tempo? tempo;

  /// Creates a score (treat the lists as immutable).
  const Score({
    required this.clef,
    this.keySignature = const KeySignature(0),
    this.timeSignature,
    required this.measures,
    this.slurs = const [],
    this.dynamics = const [],
    this.hairpins = const [],
    this.lyrics = const [],
    this.annotations = const [],
    this.chordSymbols = const [],
    this.ottavas = const [],
    this.trillExtensions = const [],
    this.cueNoteIds = const [],
    this.glissandos = const [],
    this.portamentos = const [],
    this.pedals = const [],
    this.featheredBeams = const [],
    this.beamSlants = const [],
    this.beamSpans = const [],
    this.beamsExplicit = false,
    this.sectionOrder = const [],
    this.repeatsOnReturn = false,
    this.crossMeasureBeams = const [],
    this.bends = const [],
    this.vibratos = const [],
    this.palmMutes = const [],
    this.letRings = const [],
    this.tabNoteMarks = const [],
    this.tabVoicings = const [],
    this.tabBarres = const [],
    this.taps = const [],
    this.tremoloBars = const [],
    this.tabFingerings = const [],
    this.slapPops = const [],
    this.tremoloPickings = const [],
    this.rasgueados = const [],
    this.slideInOuts = const [],
    this.pickStrokes = const [],
    this.golpes = const [],
    this.wahs = const [],
    this.fades = const [],
    this.chordDiagrams = const [],
    this.jazzMarks = const [],
    this.figuredBass = const [],
    this.breathMarks = const [],
    this.laissezVibrer = const [],
    this.transposition,
    this.metadata = const ScoreMetadata(),
    this.tempo,
  });

  /// Builds a score from a terse note string, for tests and games.
  ///
  /// Grammar (whitespace-separated tokens, measures separated by `|`,
  /// voices within a measure separated by `;`):
  ///
  /// ```text
  /// notes    := measure ('|' measure)*
  /// token    := rest | chord
  /// rest     := 'r' (':' duration)?
  /// chord    := tone ('+' tone)* (':' duration)? '~'?
  /// tone     := pitch '~'?
  /// pitch    := stepLetter accidental? octaveDigit(s)     // see Pitch.parse
  /// duration := ('w'|'h'|'q'|'e'|'s'|'t'|'x'|'b') ('.' | '..')?
  /// ```
  ///
  /// - Durations are sticky: a token without `:duration` reuses the previous
  ///   token's duration (initially quarter). `w h q e s t x` are whole
  ///   down to sixty-fourth and `b` is a breve; dots follow the letter
  ///   (`q.` = dotted quarter).
  /// - A trailing `~` ties all matching pitches to the next note element
  ///   in the same voice, including across barlines (`c4:q~ c4:q`).
  ///   Write `~` immediately after an individual pitch to tie just that pitch
  ///   (`c4+e4~:h c4+e4:h`). If the last pitch is the one tied, include
  ///   the duration so its marker is inside the chord token.
  /// - A trailing `(` opens a slur on this note and a trailing `)` closes
  ///   it (`c4:q( d4 e4)`); slurs may cross barlines but not nest.
  /// - A `{pitch,pitch}` prefix attaches grace notes (acciaccatura),
  ///   e.g. `{g4}a4:q` or `{f4,g4}a4:q`.
  /// - Articulation markers at the end of a note token: `'` staccato,
  ///   `_` tenuto, `>` accent, `^` marcato, `@` fermata (combinable, e.g.
  ///   `c4:q>'`).
  /// - Ornament markers (one per note, drawn above): `%` trill, `\$`
  ///   short trill (upper mordent), `&` mordent, `?` turn.
  /// - Fingering: an `=` suffix with one digit (`c4:q=3`) or a
  ///   comma-separated list for a chord (`c4+e4+g4:h=1,3,5`); may sit
  ///   before other trailing markers (`c4:q=2~`).
  /// - Measure directives (tokens starting with `!`, conventionally first
  ///   in the measure): `!clef=bass`, `!key=-2`, `!time=3/4`, `!repeat`
  ///   (start repeat), `!endrepeat`, `!volta=1`, `!mrest=4` (a
  ///   multi-measure rest standing for 4 silent measures; no notes),
  ///   `!nav=<mark>` (navigation mark: `segno`, `coda`, `toCoda`,
  ///   `daCapo`, `daCapoAlFine`, `daCapoAlCoda`, `dalSegno`,
  ///   `dalSegnoAlFine`, `dalSegnoAlCoda`, `fine`),
  ///   `!barline=<style>` (closing barline: `doubleBar`, `finalBar`,
  ///   `heavy`, `dashed`, `dotted`, `none`).
  /// - Each `;` starts another voice, up to four (`c5:q d5 ; a4:h ; f4:h`):
  ///   odd voices (1, 3) stem up, even voices (2, 4) stem down. Directives and
  ///   tuplets belong to voice 1; ids keep counting across voices.
  /// - `3[c4:e d4 e4]` groups a tuplet: `actual[`…`]` or `actual:normal[`
  ///   (default `normal` = the largest power of two below `actual`, and 3
  ///   for duplets). Tuplets cannot cross barlines or nest.
  /// - The accidental `n` parses as an explicit natural and forces the
  ///   accidental to be drawn (`showAccidental: true`).
  /// - Every element is auto-assigned the id `e0`, `e1`, … in reading order,
  ///   so games can address them immediately.
  /// - The optional [lyrics] string attaches syllables to the voice-1
  ///   **note** elements in reading order (rests are skipped):
  ///   whitespace-separated tokens, `*` skips a note, a trailing `-`
  ///   hyphenates to the next syllable, a trailing `_` draws a melisma
  ///   extender (`lyrics: 'Twin- kle * star_'`).
  /// - The optional [annotations] string works the same way but places
  ///   text **above** the staff (chord symbols, tempo/rehearsal text):
  ///   `*` skips a note (`annotations: 'C * G7 *'`).
  ///
  /// Examples: `Score.simple(notes: 'c4:q d4 e4:h')`,
  /// `Score.simple(notes: 'c4+e4+g4:h r:h | g4:w')`.
  ///
  /// Throws a [FormatException] on malformed input.
  factory Score.simple({
    Clef clef = Clef.treble,
    KeySignature keySignature = const KeySignature(0),
    TimeSignature? timeSignature,
    required String notes,
    String? lyrics,
    String? annotations,
    ScoreMetadata metadata = const ScoreMetadata(),
    Tempo? tempo,
  }) {
    var duration = NoteDuration.quarter;
    var nextId = 0;
    final measures = <Measure>[];
    final slurs = <Slur>[];
    String? openSlurStart;
    for (final measureSource in notes.split('|')) {
      final voiceSources = measureSource.split(';');
      if (voiceSources.length > 4) {
        throw const FormatException('At most four voices per measure');
      }
      final voiceLists = [
        for (var v = 0; v < voiceSources.length; v++) <MusicElement>[],
      ];
      final elements = voiceLists[0];
      final tuplets = <TupletSpan>[];
      (int start, int actual, int normal)? openTuplet;
      Clef? clefChange;
      KeySignature? keyChange;
      TimeSignature? timeChange;
      var startRepeat = false;
      var endRepeat = false;
      int? volta;
      int? multiRest;
      NavigationMark? navigation;
      var barline = BarlineStyle.normal;
      var voiceIndex = 0;
      for (final voiceSource in voiceSources) {
        final target = voiceLists[voiceIndex];
        for (var token in voiceSource.trim().split(RegExp(r'\s+'))) {
          if (token.isEmpty) continue;
          if (voiceIndex > 0 &&
              (token.startsWith('!') || RegExp(r'^\d').hasMatch(token))) {
            throw FormatException(
              'Directives and tuplets are voice-1 only: "$token"',
            );
          }
          if (token.startsWith('!')) {
            final directive = token.substring(1);
            if (directive == 'repeat') {
              startRepeat = true;
            } else if (directive == 'endrepeat') {
              endRepeat = true;
            } else if (directive.startsWith('clef=')) {
              final name = directive.substring(5);
              clefChange = Clef.values.asNameMap()[name];
              if (clefChange == null) {
                throw FormatException('Unknown clef: "$token"');
              }
            } else if (directive.startsWith('key=')) {
              final fifths = int.tryParse(directive.substring(4));
              if (fifths == null || fifths < -7 || fifths > 7) {
                throw FormatException('Invalid key directive: "$token"');
              }
              keyChange = KeySignature(fifths);
            } else if (directive.startsWith('time=')) {
              final match = RegExp(
                r'^(\d+)/(\d+)$',
              ).firstMatch(directive.substring(5));
              if (match == null) {
                throw FormatException('Invalid time directive: "$token"');
              }
              timeChange = TimeSignature(
                int.parse(match[1]!),
                int.parse(match[2]!),
              );
            } else if (directive.startsWith('volta=')) {
              volta = int.tryParse(directive.substring(6));
              if (volta == null || volta < 1) {
                throw FormatException('Invalid volta directive: "$token"');
              }
            } else if (directive.startsWith('mrest=')) {
              multiRest = int.tryParse(directive.substring(6));
              if (multiRest == null || multiRest < 2) {
                throw FormatException('Invalid mrest directive: "$token"');
              }
            } else if (directive.startsWith('nav=')) {
              navigation =
                  NavigationMark.values.asNameMap()[directive.substring(4)];
              if (navigation == null) {
                throw FormatException('Unknown navigation mark: "$token"');
              }
            } else if (directive.startsWith('barline=')) {
              barline =
                  BarlineStyle.values.asNameMap()[directive.substring(8)] ??
                      (throw FormatException('Unknown barline: "$token"'));
            } else {
              throw FormatException('Unknown directive: "$token"');
            }
            continue;
          }
          final tupletMatch = RegExp(r'^(\d+)(?::(\d+))?\[').firstMatch(token);
          if (tupletMatch != null) {
            if (openTuplet != null) {
              throw const FormatException('Tuplets cannot nest');
            }
            final actual = int.parse(tupletMatch[1]!);
            if (actual < 2) {
              throw FormatException('Invalid tuplet ratio: "$token"');
            }
            var normal =
                tupletMatch[2] == null ? 0 : int.parse(tupletMatch[2]!);
            if (normal == 0) {
              if (actual == 2) {
                normal = 3; // duplet convention
              } else {
                normal = 1;
                while (normal * 2 < actual) {
                  normal *= 2;
                }
              }
            }
            openTuplet = (elements.length, actual, normal);
            token = token.substring(tupletMatch[0]!.length);
          }
          // Fingering `=N` (single digit) or `=1,3,5` for a chord. Anchored
          // to the `=` (unique in a note token), so it may sit before other
          // trailing markers (`c4:q=2~`, `c4:q>=3`).
          var fingerings = const <int>[];
          final fingerMatch = RegExp(r'=([0-9](?:,[0-9])*)').firstMatch(token);
          if (fingerMatch != null) {
            fingerings = [
              for (final d in fingerMatch[1]!.split(',')) int.parse(d),
            ];
            token = token.substring(0, fingerMatch.start) +
                token.substring(fingerMatch.end);
          }
          var tied = false;
          var opensSlur = false;
          var closesSlur = false;
          var closesTuplet = false;
          Ornament? ornament;
          final articulations = <Articulation>{};
          var stripping = true;
          while (stripping && token.isNotEmpty) {
            switch (token[token.length - 1]) {
              case '~':
                tied = true;
                token = token.substring(0, token.length - 1);
              case '(':
                opensSlur = true;
                token = token.substring(0, token.length - 1);
              case ')':
                closesSlur = true;
                token = token.substring(0, token.length - 1);
              case ']':
                closesTuplet = true;
                token = token.substring(0, token.length - 1);
              case "'":
                articulations.add(Articulation.staccato);
                token = token.substring(0, token.length - 1);
              case '_':
                articulations.add(Articulation.tenuto);
                token = token.substring(0, token.length - 1);
              case '>':
                articulations.add(Articulation.accent);
                token = token.substring(0, token.length - 1);
              case '^':
                articulations.add(Articulation.marcato);
                token = token.substring(0, token.length - 1);
              case '@':
                articulations.add(Articulation.fermata);
                token = token.substring(0, token.length - 1);
              case '%':
                ornament = Ornament.trill;
                token = token.substring(0, token.length - 1);
              case r'$':
                ornament = Ornament.shortTrill;
                token = token.substring(0, token.length - 1);
              case '&':
                ornament = Ornament.mordent;
                token = token.substring(0, token.length - 1);
              case '?':
                ornament = Ornament.turn;
                token = token.substring(0, token.length - 1);
              default:
                stripping = false;
            }
          }
          var graceNotes = const <Pitch>[];
          final graceMatch = RegExp(r'^\{([^}]*)\}').firstMatch(token);
          if (graceMatch != null) {
            final inner = graceMatch[1]!.trim();
            if (inner.isEmpty) {
              throw FormatException('Empty grace group: "$token"');
            }
            graceNotes = [
              for (final source in inner.split(',')) Pitch.parse(source.trim()),
            ];
            token = token.substring(graceMatch[0]!.length);
          }
          final parts = token.split(':');
          if (parts.length > 2) {
            throw FormatException('Invalid token: "$token"');
          }
          if (parts.length == 2) {
            duration = _parseDuration(parts[1], token);
          }
          final id = 'e${nextId++}';
          if (parts[0] == 'r') {
            if (tied) {
              throw FormatException('A rest cannot be tied: "$token~"');
            }
            if (opensSlur || closesSlur) {
              throw FormatException('A rest cannot carry a slur: "$token"');
            }
            if (articulations.isNotEmpty) {
              throw FormatException(
                'A rest cannot carry articulations: "$token"',
              );
            }
            if (graceNotes.isNotEmpty) {
              throw FormatException(
                'A rest cannot carry grace notes: "$token"',
              );
            }
            if (fingerings.isNotEmpty) {
              throw FormatException('A rest cannot carry fingerings: "$token"');
            }
            target.add(RestElement(duration, id: id));
          } else {
            final sources = parts[0].split('+');
            final pitches = <Pitch>[];
            final tiedPitches = <Pitch>{};
            for (final source in sources) {
              final tiesPitch = source.endsWith('~');
              final pitch = Pitch.parse(
                tiesPitch ? source.substring(0, source.length - 1) : source,
              );
              pitches.add(pitch);
              if (tiesPitch) tiedPitches.add(pitch);
            }
            final note = NoteElement(
              pitches: pitches,
              duration: duration,
              showAccidental: sources.any(_hasExplicitNatural) ? true : null,
              tieToNext: tied,
              articulations: articulations,
              graceNotes: graceNotes,
              ornament: ornament,
              fingerings: fingerings,
              id: id,
            );
            target.add(tied || tiedPitches.isEmpty
                ? note
                : note.withTiedPitches(tiedPitches));
            if (closesSlur) {
              if (openSlurStart == null) {
                throw FormatException('")" without an open slur: "$token)"');
              }
              slurs.add(Slur(openSlurStart, id));
              openSlurStart = null;
            }
            if (opensSlur) {
              if (openSlurStart != null) {
                throw const FormatException('Slurs cannot nest');
              }
              openSlurStart = id;
            }
          }
          if (closesTuplet) {
            final open = openTuplet;
            if (open == null) {
              throw FormatException('"]" without an open tuplet: "$token]"');
            }
            tuplets.add(
              TupletSpan(
                open.$1,
                elements.length - 1,
                actual: open.$2,
                normal: open.$3,
              ),
            );
            openTuplet = null;
          }
        }
        voiceIndex++;
      }
      if (openTuplet != null) {
        throw const FormatException('Unclosed tuplet "["');
      }
      if (multiRest != null && elements.isNotEmpty) {
        throw const FormatException('!mrest measures cannot hold notes');
      }
      measures.add(
        Measure(
          elements,
          voice2: voiceLists.length > 1 ? voiceLists[1] : const [],
          voice3: voiceLists.length > 2 ? voiceLists[2] : const [],
          voice4: voiceLists.length > 3 ? voiceLists[3] : const [],
          tuplets: tuplets,
          clefChange: clefChange,
          keyChange: keyChange,
          timeChange: timeChange,
          startRepeat: startRepeat,
          endRepeat: endRepeat,
          volta: volta,
          multiRest: multiRest,
          navigation: navigation,
          barline: barline,
        ),
      );
    }
    if (openSlurStart != null) {
      throw const FormatException('Unclosed slur "("');
    }
    return Score(
      clef: clef,
      keySignature: keySignature,
      timeSignature: timeSignature,
      // A short opening bar under a known meter is an anacrusis (uncounted).
      measures: withDetectedPickup(measures, timeSignature),
      slurs: slurs,
      lyrics: lyrics == null ? const [] : _parseLyrics(lyrics, measures),
      annotations: annotations == null
          ? const []
          : _parseAnnotations(annotations, measures),
      metadata: metadata,
      tempo: tempo,
    );
  }

  /// Maps [source]'s tokens onto the voice-1 note elements of [measures]
  /// in reading order (`*` skips a note).
  static List<Annotation> _parseAnnotations(
    String source,
    List<Measure> measures,
  ) {
    final noteIds = <String>[
      for (final measure in measures)
        for (final element in measure.elements)
          if (element is NoteElement && element.id != null) element.id!,
    ];
    final result = <Annotation>[];
    var index = 0;
    for (final token in source.trim().split(RegExp(r'\s+'))) {
      if (token.isEmpty) continue;
      if (index >= noteIds.length) {
        throw FormatException('More annotation tokens than notes: "$token"');
      }
      if (token != '*') result.add(Annotation(noteIds[index], token));
      index++;
    }
    return result;
  }

  /// Maps [source]'s syllable tokens onto the voice-1 note elements of
  /// [measures] in reading order.
  static List<Lyric> _parseLyrics(String source, List<Measure> measures) {
    final noteIds = <String>[
      for (final measure in measures)
        for (final element in measure.elements)
          if (element is NoteElement && element.id != null) element.id!,
    ];
    final result = <Lyric>[];
    var index = 0;
    for (final token in source.trim().split(RegExp(r'\s+'))) {
      if (token.isEmpty) continue;
      if (index >= noteIds.length) {
        throw FormatException('More lyric tokens than notes: "$token"');
      }
      if (token == '*') {
        index++;
        continue;
      }
      final hyphen = token.endsWith('-') && token.length > 1;
      final extender = token.endsWith('_') && token.length > 1;
      final text =
          hyphen || extender ? token.substring(0, token.length - 1) : token;
      result.add(
        Lyric(noteIds[index], text, hyphenToNext: hyphen, extender: extender),
      );
      index++;
    }
    return result;
  }

  static bool _hasExplicitNatural(String pitchSource) =>
      RegExp(r'^[a-gA-G]n').hasMatch(pitchSource.trim());

  static const Map<String, DurationBase> _durationLetters = {
    'w': DurationBase.whole,
    'h': DurationBase.half,
    'q': DurationBase.quarter,
    'e': DurationBase.eighth,
    's': DurationBase.sixteenth,
    't': DurationBase.thirtySecond,
    'x': DurationBase.sixtyFourth,
    'b': DurationBase.breve,
  };

  static NoteDuration _parseDuration(String source, String token) {
    final match = RegExp(r'^([whqestxb])(\.{0,2})$').firstMatch(source);
    if (match == null) {
      throw FormatException('Invalid duration in token: "$token"');
    }
    return NoteDuration(_durationLetters[match[1]]!, dots: match[2]!.length);
  }

  /// The displayed bar number of the measure at [index], with any pickup
  /// (anacrusis) **uncounted** — 1-based, counting only non-pickup measures, so
  /// the first full bar reads 1. Returns null for a pickup measure itself, which
  /// is conventionally unnumbered. A multi-measure rest counts every bar it
  /// stands for, and a bar that states its own [Measure.number] takes that
  /// number, the bars after it counting on from there. This is the number the
  /// measure-number overlay and the MusicXML and MEI writers use; exposed for
  /// app-side bar labels / navigation.
  int? barNumberAt(int index) => barNumberIn(measures, index);

  /// This score transposed by [interval] (ascending unless
  /// [descending]): every pitch — chords, both voices, grace notes —
  /// plus the key signature and any mid-score key changes move
  /// together. Out-of-range keys wrap enharmonically (e.g. G♯ major
  /// becomes A♭ major). Ids, rhythm, spans and lyrics are unchanged.
  /// Structured [chordSymbols] move with the music (their roots/basses are
  /// transposed); free-text [annotations] are left as written.
  Score transposedBy(
    Interval interval, {
    bool descending = false,
    bool keepTransposition = true,
  }) {
    Pitch move(Pitch pitch) =>
        pitch.transposeBy(interval, descending: descending);
    ChordSymbol moveChord(ChordSymbol c) {
      final root = move(c.root);
      return c.copyWith(
        root: root,
        bass: c.bass == null ? null : move(c.bass!),
        // A stated voicing octave moves with its root: up a step from B is up
        // into the next octave.
        voicingOctave: c.voicingOctave == null
            ? null
            : c.voicingOctave! + root.octave - c.root.octave,
      );
    }

    MusicElement moveElement(MusicElement element) => switch (element) {
          NoteElement() => element.copyWith(
              pitches: element.pitches.map(move).toList(),
              tiedPitches: element.tiedPitches.map(move).toSet(),
              graceNotes: element.graceNotes.map(move).toList(),
            ),
          RestElement() => element,
        };
    return Score(
      clef: clef,
      keySignature: _transposedKey(
        keySignature,
        interval,
        descending: descending,
      ),
      timeSignature: timeSignature,
      measures: [
        for (final measure in measures)
          Measure(
            measure.elements.map(moveElement).toList(),
            voice2: measure.voice2.map(moveElement).toList(),
            voice3: measure.voice3.map(moveElement).toList(),
            voice4: measure.voice4.map(moveElement).toList(),
            tuplets: measure.tuplets,
            clefChange: measure.clefChange,
            inlineClefs: measure.inlineClefs,
            keyChange: measure.keyChange == null
                ? null
                : _transposedKey(
                    measure.keyChange!,
                    interval,
                    descending: descending,
                  ),
            timeChange: measure.timeChange,
            // ⚠️ Every per-bar field must be carried: a mid-score tempo
            // change, an inline clef, a simile sign or an irregular bar
            // length used to vanish from every concert-pitch view.
            tempoChange: measure.tempoChange,
            inlineTempos: measure.inlineTempos,
            startRepeat: measure.startRepeat,
            endRepeat: measure.endRepeat,
            repeatTimes: measure.repeatTimes,
            volta: measure.volta,
            voltaNumbers: measure.voltaNumbers,
            voltaText: measure.voltaText,
            voltaOpenEnd: measure.voltaOpenEnd,
            voltaContinued: measure.voltaContinued,
            multiRest: measure.multiRest,
            measureRepeat: measure.measureRepeat,
            navigation: measure.navigation,
            sectionLabel: measure.sectionLabel,
            barline: measure.barline,
            pickup: measure.pickup,
            actualDuration: measure.actualDuration,
            number: measure.number,
          ),
      ],
      slurs: slurs,
      dynamics: dynamics,
      hairpins: hairpins,
      lyrics: lyrics,
      annotations: annotations,
      chordSymbols: [
        for (final c in chordSymbols) moveChord(c),
      ],
      ottavas: ottavas,
      trillExtensions: trillExtensions,
      cueNoteIds: cueNoteIds,
      glissandos: glissandos,
      portamentos: portamentos,
      pedals: pedals,
      featheredBeams: featheredBeams,
      beamSlants: beamSlants,
      beamSpans: beamSpans,
      beamsExplicit: beamsExplicit,
      sectionOrder: sectionOrder,
      repeatsOnReturn: repeatsOnReturn,
      crossMeasureBeams: crossMeasureBeams,
      bends: bends,
      vibratos: vibratos,
      palmMutes: palmMutes,
      letRings: letRings,
      tabNoteMarks: tabNoteMarks,
      tabVoicings: tabVoicings,
      tabBarres: tabBarres,
      taps: taps,
      tremoloBars: tremoloBars,
      tabFingerings: tabFingerings,
      slapPops: slapPops,
      tremoloPickings: tremoloPickings,
      rasgueados: rasgueados,
      slideInOuts: slideInOuts,
      pickStrokes: pickStrokes,
      golpes: golpes,
      wahs: wahs,
      fades: fades,
      chordDiagrams: chordDiagrams,
      jazzMarks: jazzMarks,
      figuredBass: figuredBass,
      breathMarks: breathMarks,
      laissezVibrer: laissezVibrer,
      transposition: keepTransposition ? transposition : null,
      metadata: metadata,
      tempo: tempo,
    );
  }

  /// The concert-pitch (sounding) score for a transposing instrument: the
  /// written pitches and key are moved by [transposition] so they sound as
  /// heard, and the transposition tag is cleared. A concert-pitch part (no
  /// [transposition]) is returned unchanged. The inverse — a written part for a
  /// given instrument — is produced by tagging a concert score and reading it
  /// back through the same instrument, or simply by transposing the other way.
  Score atConcertPitch() {
    final t = transposition;
    if (t == null) return this;
    var sounding = transposedBy(
      t.interval,
      descending: t.down,
      keepTransposition: false,
    );
    for (var i = 0; i < t.octaves; i++) {
      sounding = sounding.transposedBy(
        Interval.perfectOctave,
        descending: t.down,
        keepTransposition: false,
      );
    }
    return sounding;
  }

  static KeySignature _transposedKey(
    KeySignature key,
    Interval interval, {
    required bool descending,
  }) =>
      key.transposedBy(interval, descending: descending);

  /// The written part for an instrument with transposition [t], from this
  /// CONCERT-pitch score: the inverse of [atConcertPitch]. The result carries
  /// [t] as its [transposition], so `atWrittenPitch(t).atConcertPitch()` gives
  /// this score back.
  Score atWrittenPitch(Transposition t) {
    var written =
        transposedBy(t.interval, descending: !t.down, keepTransposition: false);
    for (var i = 0; i < t.octaves; i++) {
      written = written.transposedBy(Interval.perfectOctave,
          descending: !t.down, keepTransposition: false);
    }
    return written.copyWith(transposition: t);
  }

  /// This Score with the given fields replaced.
  ///
  /// A null argument means "leave this field alone", so a nullable field cannot
  /// be CLEARED through [copyWith] — construct one directly for that. Every
  /// constructor parameter has a counterpart here, and a test reads this file to
  /// prove it stays that way when fields are added.
  Score copyWith({
    Clef? clef,
    KeySignature? keySignature,
    TimeSignature? timeSignature,
    List<Measure>? measures,
    List<Slur>? slurs,
    List<DynamicMarking>? dynamics,
    List<Hairpin>? hairpins,
    List<Lyric>? lyrics,
    List<Annotation>? annotations,
    List<ChordSymbol>? chordSymbols,
    List<Ottava>? ottavas,
    List<TrillExtension>? trillExtensions,
    List<String>? cueNoteIds,
    List<Glissando>? glissandos,
    List<Portamento>? portamentos,
    List<Pedal>? pedals,
    List<FeatheredBeam>? featheredBeams,
    List<BeamSlant>? beamSlants,
    List<BeamSpan>? beamSpans,
    bool? beamsExplicit,
    List<String>? sectionOrder,
    bool? repeatsOnReturn,
    List<CrossMeasureBeam>? crossMeasureBeams,
    List<Bend>? bends,
    List<Vibrato>? vibratos,
    List<PalmMute>? palmMutes,
    List<LetRing>? letRings,
    List<TabNoteMark>? tabNoteMarks,
    List<TabVoicing>? tabVoicings,
    List<TabBarre>? tabBarres,
    List<Tap>? taps,
    List<TremoloBar>? tremoloBars,
    List<TabFingering>? tabFingerings,
    List<SlapPop>? slapPops,
    List<TremoloPicking>? tremoloPickings,
    List<Rasgueado>? rasgueados,
    List<TabSlide>? slideInOuts,
    List<PickStroke>? pickStrokes,
    List<Golpe>? golpes,
    List<Wah>? wahs,
    List<Fade>? fades,
    List<PlacedChordDiagram>? chordDiagrams,
    List<JazzMark>? jazzMarks,
    List<FiguredBass>? figuredBass,
    List<BreathMark>? breathMarks,
    List<LaissezVibrer>? laissezVibrer,
    Transposition? transposition,
    ScoreMetadata? metadata,
    Tempo? tempo,
  }) =>
      Score(
        clef: clef ?? this.clef,
        keySignature: keySignature ?? this.keySignature,
        timeSignature: timeSignature ?? this.timeSignature,
        measures: measures ?? this.measures,
        slurs: slurs ?? this.slurs,
        dynamics: dynamics ?? this.dynamics,
        hairpins: hairpins ?? this.hairpins,
        lyrics: lyrics ?? this.lyrics,
        annotations: annotations ?? this.annotations,
        chordSymbols: chordSymbols ?? this.chordSymbols,
        ottavas: ottavas ?? this.ottavas,
        trillExtensions: trillExtensions ?? this.trillExtensions,
        cueNoteIds: cueNoteIds ?? this.cueNoteIds,
        glissandos: glissandos ?? this.glissandos,
        portamentos: portamentos ?? this.portamentos,
        pedals: pedals ?? this.pedals,
        featheredBeams: featheredBeams ?? this.featheredBeams,
        beamSlants: beamSlants ?? this.beamSlants,
        beamSpans: beamSpans ?? this.beamSpans,
        beamsExplicit: beamsExplicit ?? this.beamsExplicit,
        sectionOrder: sectionOrder ?? this.sectionOrder,
        repeatsOnReturn: repeatsOnReturn ?? this.repeatsOnReturn,
        crossMeasureBeams: crossMeasureBeams ?? this.crossMeasureBeams,
        bends: bends ?? this.bends,
        vibratos: vibratos ?? this.vibratos,
        palmMutes: palmMutes ?? this.palmMutes,
        letRings: letRings ?? this.letRings,
        tabNoteMarks: tabNoteMarks ?? this.tabNoteMarks,
        tabVoicings: tabVoicings ?? this.tabVoicings,
        tabBarres: tabBarres ?? this.tabBarres,
        taps: taps ?? this.taps,
        tremoloBars: tremoloBars ?? this.tremoloBars,
        tabFingerings: tabFingerings ?? this.tabFingerings,
        slapPops: slapPops ?? this.slapPops,
        tremoloPickings: tremoloPickings ?? this.tremoloPickings,
        rasgueados: rasgueados ?? this.rasgueados,
        slideInOuts: slideInOuts ?? this.slideInOuts,
        pickStrokes: pickStrokes ?? this.pickStrokes,
        golpes: golpes ?? this.golpes,
        wahs: wahs ?? this.wahs,
        fades: fades ?? this.fades,
        chordDiagrams: chordDiagrams ?? this.chordDiagrams,
        jazzMarks: jazzMarks ?? this.jazzMarks,
        figuredBass: figuredBass ?? this.figuredBass,
        breathMarks: breathMarks ?? this.breathMarks,
        laissezVibrer: laissezVibrer ?? this.laissezVibrer,
        transposition: transposition ?? this.transposition,
        metadata: metadata ?? this.metadata,
        tempo: tempo ?? this.tempo,
      );

  @override
  bool operator ==(Object other) =>
      other is Score &&
      other.clef == clef &&
      other.keySignature == keySignature &&
      other.timeSignature == timeSignature &&
      listEquals(other.measures, measures) &&
      listEquals(other.slurs, slurs) &&
      listEquals(other.dynamics, dynamics) &&
      listEquals(other.hairpins, hairpins) &&
      listEquals(other.lyrics, lyrics) &&
      listEquals(other.annotations, annotations) &&
      listEquals(other.chordSymbols, chordSymbols) &&
      listEquals(other.ottavas, ottavas) &&
      listEquals(other.trillExtensions, trillExtensions) &&
      listEquals(other.cueNoteIds, cueNoteIds) &&
      listEquals(other.glissandos, glissandos) &&
      listEquals(other.portamentos, portamentos) &&
      listEquals(other.pedals, pedals) &&
      listEquals(other.featheredBeams, featheredBeams) &&
      listEquals(other.beamSlants, beamSlants) &&
      listEquals(other.beamSpans, beamSpans) &&
      other.beamsExplicit == beamsExplicit &&
      listEquals(other.sectionOrder, sectionOrder) &&
      other.repeatsOnReturn == repeatsOnReturn &&
      listEquals(other.crossMeasureBeams, crossMeasureBeams) &&
      listEquals(other.bends, bends) &&
      listEquals(other.vibratos, vibratos) &&
      listEquals(other.palmMutes, palmMutes) &&
      listEquals(other.letRings, letRings) &&
      listEquals(other.tabNoteMarks, tabNoteMarks) &&
      listEquals(other.tabVoicings, tabVoicings) &&
      listEquals(other.taps, taps) &&
      listEquals(other.tremoloBars, tremoloBars) &&
      listEquals(other.tabFingerings, tabFingerings) &&
      listEquals(other.slapPops, slapPops) &&
      listEquals(other.tremoloPickings, tremoloPickings) &&
      listEquals(other.rasgueados, rasgueados) &&
      listEquals(other.slideInOuts, slideInOuts) &&
      listEquals(other.pickStrokes, pickStrokes) &&
      listEquals(other.golpes, golpes) &&
      listEquals(other.wahs, wahs) &&
      listEquals(other.fades, fades) &&
      listEquals(other.chordDiagrams, chordDiagrams) &&
      listEquals(other.jazzMarks, jazzMarks) &&
      listEquals(other.figuredBass, figuredBass) &&
      listEquals(other.breathMarks, breathMarks) &&
      listEquals(other.laissezVibrer, laissezVibrer) &&
      other.transposition == transposition &&
      other.metadata == metadata &&
      other.tempo == tempo;

  @override
  int get hashCode => Object.hash(
        clef,
        keySignature,
        timeSignature,
        Object.hashAll(measures),
        Object.hashAll(slurs),
        Object.hashAll(dynamics),
        Object.hashAll(hairpins),
        Object.hashAll(lyrics),
        Object.hashAll(annotations),
        Object.hashAll(chordSymbols),
        Object.hashAll(ottavas),
        Object.hashAll(glissandos),
        Object.hashAll(pedals),
        Object.hashAll(featheredBeams),
        Object.hash(Object.hashAll(beamSlants), Object.hashAll(beamSpans),
            beamsExplicit, Object.hashAll(sectionOrder), repeatsOnReturn),
        Object.hashAll(crossMeasureBeams),
        Object.hashAll(bends),
        Object.hashAll(vibratos),
        Object.hashAll(palmMutes),
        // Grouped to stay within Object.hash's 20-argument ceiling as tab
        // marks keep growing.
        Object.hash(
          Object.hashAll(letRings),
          Object.hashAll(tabNoteMarks),
          Object.hashAll(tabVoicings),
          Object.hashAll(taps),
          Object.hashAll(tremoloBars),
          Object.hashAll(tabFingerings),
          Object.hashAll(slapPops),
          Object.hashAll(tremoloPickings),
          Object.hashAll(rasgueados),
          // Grouped to stay within Object.hash's 20-argument ceiling.
          Object.hash(
            Object.hashAll(slideInOuts),
            Object.hashAll(pickStrokes),
            Object.hashAll(portamentos),
            Object.hashAll(golpes),
            Object.hashAll(wahs),
            Object.hashAll(fades),
          ),
          Object.hashAll(chordDiagrams),
          Object.hashAll(jazzMarks),
          Object.hashAll(figuredBass),
          Object.hashAll(breathMarks),
          Object.hashAll(laissezVibrer),
          Object.hashAll(trillExtensions),
          Object.hashAll(cueNoteIds),
          transposition,
          metadata,
          tempo,
        ),
      );

  @override
  String toString() =>
      'Score(${clef.name}, $keySignature, ${timeSignature ?? 'unmetered'}, '
      '${measures.length} measures)';
}

/// Bibliographic and part metadata for a [Score]: the title/composer/etc. that
/// interchange formats carry in a header (MusicXML `<work>`/`<identification>`,
/// MEI `<meiHead>`, MuseScore `<metaTag>`, Humdrum `!!!` reference records,
/// LilyPond `\header`, ABC `T:`/`C:`), plus [extras] for per-part data this
/// model does not name. All fields are optional; a fully-empty value
/// ([isEmpty]) is the default and round-trips as "no header".
class ScoreMetadata {
  /// The work / movement title.
  final String? title;

  /// A second title line under [title]: the movement or song within a work
  /// (MusicXML `<movement-title>` beside a `<work-title>`).
  final String? subtitle;

  /// Arranger or transcriber.
  final String? arranger;

  /// Composer (music).
  final String? composer;

  /// Lyricist / librettist (words).
  final String? lyricist;

  /// Copyright / rights statement.
  final String? copyright;

  /// The part's instrument or voice name (e.g. `Piano`, `Flute`).
  final String? instrument;

  /// The part's General-MIDI program (0..127, 0 = Acoustic Grand Piano), when
  /// the source declares one (e.g. MusicXML `<midi-program>`). Null if unknown.
  /// Lets a renderer voice each part with its own GM instrument.
  final int? midiProgram;

  /// Whether the part is on the GM percussion channel (channel 10) — its notes
  /// are drum keys, not pitches, so a renderer should use a drum kit.
  final bool isPercussion;

  /// Free-form key/value data that travels WITH the part, for information this
  /// model does not name.
  ///
  /// It exists because applications keep per-part settings that are real and
  /// worth saving but are not notation — an effect chain, a mix level, a
  /// playback preference. Without a slot for them, such a setting either lives
  /// beside the score (and is lost the moment the part is copied or exported)
  /// or gets smuggled into a field that means something else, most often
  /// [copyright], which then lies about the rights of the work.
  ///
  /// Deliberately **untyped and uninterpreted**: this library never reads a key
  /// or acts on a value. Namespace your keys (`myapp.fx`) so two applications
  /// writing to the same score cannot collide.
  ///
  /// Carried by **MusicXML**, which defines `<miscellaneous-field>` for exactly
  /// this. Every other format here drops it, like any other unrepresentable
  /// detail — deliberately, because inventing a key convention in a format that
  /// does not offer a slot (Humdrum's reference records take short standard
  /// codes; MuseScore's `metaTag` names are its own) would put private data
  /// where another tool reads something else. `score_metadata_extras_test.dart`
  /// states per format which way it goes.
  final Map<String, String> extras;

  /// Verse text printed AFTER the tune rather than aligned under the notes —
  /// ABC's `W:` field (uppercase), one entry per line.
  ///
  /// Deliberately NOT [Score.lyrics]: those attach a syllable to a specific
  /// note, and `W:` carries no such alignment. A four-verse song has four `W:`
  /// lines and nothing that says which note each word falls on, so aligning
  /// them would invent information the file does not contain.
  ///
  /// It sits in metadata rather than in the music because that is what it is —
  /// document text, like [lyricist] beside it. ABC round-trips it; other
  /// formats drop it, since none of them has an unaligned verse block (checked
  /// across the corpus, not assumed).
  final List<String> words;

  /// The page the source sets the music on — paper, staff size, margins and
  /// system/staff distances (MusicXML `<defaults>`), or null. Not part of
  /// [isEmpty]: it is layout, not a header.
  final PageSetup? pageSetup;

  /// Creates score metadata; every field defaults to null/false/empty (absent).
  const ScoreMetadata({
    this.title,
    this.subtitle,
    this.arranger,
    this.composer,
    this.lyricist,
    this.copyright,
    this.instrument,
    this.midiProgram,
    this.isPercussion = false,
    this.extras = const {},
    this.words = const [],
    this.pageSetup,
  });

  /// This metadata with the given fields replaced.
  ///
  /// Note the asymmetry with the nullable fields: passing null keeps the
  /// existing value rather than clearing it, so construct a [ScoreMetadata]
  /// directly to remove one — the same rule [Score.copyWith] follows.
  ScoreMetadata copyWith({
    String? title,
    String? subtitle,
    String? arranger,
    String? composer,
    String? lyricist,
    String? copyright,
    String? instrument,
    int? midiProgram,
    bool? isPercussion,
    Map<String, String>? extras,
    List<String>? words,
    PageSetup? pageSetup,
  }) =>
      ScoreMetadata(
        title: title ?? this.title,
        subtitle: subtitle ?? this.subtitle,
        arranger: arranger ?? this.arranger,
        composer: composer ?? this.composer,
        lyricist: lyricist ?? this.lyricist,
        copyright: copyright ?? this.copyright,
        instrument: instrument ?? this.instrument,
        midiProgram: midiProgram ?? this.midiProgram,
        isPercussion: isPercussion ?? this.isPercussion,
        extras: extras ?? this.extras,
        words: words ?? this.words,
        pageSetup: pageSetup ?? this.pageSetup,
      );

  /// Whether every field is absent (the default) — no header to emit.
  bool get isEmpty =>
      title == null &&
      subtitle == null &&
      arranger == null &&
      composer == null &&
      lyricist == null &&
      copyright == null &&
      instrument == null &&
      midiProgram == null &&
      !isPercussion &&
      extras.isEmpty &&
      words.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is ScoreMetadata &&
      other.title == title &&
      other.subtitle == subtitle &&
      other.arranger == arranger &&
      other.composer == composer &&
      other.lyricist == lyricist &&
      other.copyright == copyright &&
      other.instrument == instrument &&
      other.midiProgram == midiProgram &&
      other.isPercussion == isPercussion &&
      other.pageSetup == pageSetup &&
      _sameExtras(other.extras, extras);

  static bool _sameExtras(Map<String, String> a, Map<String, String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        title,
        subtitle,
        arranger,
        composer,
        lyricist,
        copyright,
        instrument,
        midiProgram,
        isPercussion,
        pageSetup,
        // Unordered: two maps with the same pairs are equal above, so they must
        // hash alike or a Set/Map of metadata would hold both.
        Object.hashAllUnordered([
          for (final entry in extras.entries)
            Object.hash(entry.key, entry.value),
        ]),
      );

  @override
  String toString() {
    final parts = [
      if (title != null) 'title: "$title"',
      if (composer != null) 'composer: "$composer"',
      if (lyricist != null) 'lyricist: "$lyricist"',
      if (copyright != null) 'copyright: "$copyright"',
      if (instrument != null) 'instrument: "$instrument"',
      if (midiProgram != null) 'midiProgram: $midiProgram',
      if (isPercussion) 'isPercussion: true',
      if (extras.isNotEmpty) 'extras: $extras',
    ];
    return 'ScoreMetadata(${parts.join(', ')})';
  }
}
