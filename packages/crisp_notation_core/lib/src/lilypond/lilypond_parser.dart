library;

import 'lilypond_ast.dart';
import 'lilypond_lexer.dart';

/// Duration values LilyPond spells as commands rather than numbers
/// (`c\\breve`, `c\\longa`) — they never matched the numeric duration test.
const _longDurations = {'breve', 'brevis', 'longa', 'maxima'};

/// Builds a LilyPond AST ([LyNode]s) from the [Token]s a [LilyPondLexer]
/// produced. Unknown tokens are skipped, so a partially-understood file still
/// yields the structure the importer can read.
class LilyPondParser {
  /// The token stream being parsed (must end with a [TokenKind.eof]).
  final List<Token> tokens;
  int _pos = 0;

  /// Creates a parser over [tokens]; call [parse] to run it.
  LilyPondParser(this.tokens);

  /// Parses [tokens] into the top-level list of AST nodes.
  List<LyNode> parse() {
    final nodes = <LyNode>[];
    while (_pos < tokens.length) {
      if (_peek().kind == TokenKind.eof) break;
      final node = _parseNode();
      if (node != null) {
        nodes.add(node);
      } else {
        _advance(); // skip unknown
      }
    }
    return nodes;
  }

  LyNode? _parseNode() {
    final token = _peek();

    if (_readAccidentalTweak()) return _parseNode();

    if (token.kind == TokenKind.command) {
      _advance();
      if (token.value == 'score') {
        final block = _parseNextExpression();
        return LyScore([block].whereType<LyNode>().toList());
      }
      if (token.value == 'markup' || token.value == 'markuplist') {
        return LyCommand(token.value, _parseMarkupArgs());
      }
      // Old spellings of `<< … >>` and `{ … }`, still in many Mutopia files.
      if ((token.value == 'simultaneous' || token.value == 'sequential') &&
          _peek().kind == TokenKind.symbol &&
          _peek().value == '{') {
        _advance();
        final children = _parseListUntil('}');
        return token.value == 'simultaneous'
            ? LySimultaneous(children)
            : LyBlock(children);
      }

      // Known commands and their arg counts
      int argsCount = 0;
      switch (token.value) {
        case 'new':
        case 'context':
          // `\context` takes its type word exactly like `\new`. With no
          // args, `\context Staff \new Voice { … }` lost even its type.
          argsCount = 1;
          break; // e.g. \new Staff
        case 'with':
          argsCount = 1;
          break;
        case 'relative':
          argsCount = 1;
          break; // e.g. \relative c'
        case 'time':
          argsCount = 1;
          break; // e.g. \time 4/4
        case 'clef':
          argsCount = 1;
          break; // e.g. \clef treble
        case 'key':
          argsCount = 2;
          break; // e.g. \key c \major
        case 'skip':
          // `\skip <dur>`: without its argument the duration was a sibling
          // word and the time was lost, so every later bar shifted.
          argsCount = 1;
          break; // e.g. \skip 1, \skip 2*8
        case 'repeat':
          argsCount = 2;
          break; // \repeat <type> <count> { ... }
        case 'partial':
          argsCount = 1;
          break;
        case 'tempo':
          argsCount = 1;
          break; // \tempo 4 = 120 (simplified)
        case 'omit':
          argsCount = 1;
          break; // \omit Score.MetronomeMark
        case 'after':
          argsCount = 3;
          break; // \after 8 { event } { music }
        case 'tuplet':
          argsCount = 1;
          break; // \tuplet 3/2 { ... }
        case 'times':
          argsCount = 1;
          break; // \times 2/3 { ... }
        case 'scaleDurations':
        case 'compressMusic':
          argsCount = 1;
          break; // \scaleDurations 3/2 { ... }, \compressMusic #'(3 . 2) { ... }
        case 'lyricsto':
          argsCount = 1;
          break; // \lyricsto "voice" { ... }
        case 'addlyrics':
          argsCount = 0;
          break; // \addlyrics { ... }
        case 'lyricmode':
          argsCount = 0;
          break; // \lyricmode { ... }
        case 'transpose':
          // \transpose <from> <to> { music } — TWO pitch arguments, then the
          // body. Without this the command took no args at all, so the pitches
          // and the music block were left as SIBLINGS and the music became
          // unreachable once the reader started collecting staves properly.
          // Cost: a whole Lotti motet and a KWS song read as empty.
          argsCount = 2;
          break;
        case 'transposition':
          // `\transposition bes` — a pitch argument, which as a sibling read
          // as a stray NOTE.
          argsCount = 1;
          break;
        case 'partcombine':
        case 'partCombine':
          // `\partcombine { upper } { lower }` — two parts sharing a staff.
          // With no args the two bodies became siblings and read one AFTER the
          // other: every SATB hymn ran twice as long with the alto tacked on.
          argsCount = 2;
          break;
        // Many commands like \major, \minor take 0 args.
      }

      final lyrics =
          const {'addlyrics', 'lyricsto', 'lyricmode'}.contains(token.value);
      if (lyrics) _lyricDepth++;
      final args = <LyNode>[];
      for (int i = 0; i < argsCount; i++) {
        final arg = _parseNextExpression();
        if (arg != null) args.add(arg);
      }
      // `\repeat "tremolo" 16 { … }`: the type may be quoted, as older
      // sources write it. Unrecognised, the repeat count was lost: a tremolo
      // took a sixteenth of its time and an unfold sounded once.
      if (token.value == 'repeat' && args.firstOrNull is LyString) {
        args[0] = LyWord((args[0] as LyString).value);
      }
      // `\tuplet 6/4 2 { … }`: an optional span duration (how the brackets
      // group) between the fraction and the music. Taken for the music, it
      // left the real music outside the tuplet, at full value.
      if (token.value == 'tuplet' &&
          _peek().kind == TokenKind.word &&
          RegExp(r'^\d+\.*$').hasMatch(_peek().value)) {
        args.add(LyWord(_peek().value));
        _advance();
      }

      // If the command is naturally followed by a block (like \new Staff { ... }),
      // we don't automatically consume it unless we hardcode it, but in AST,
      // it's fine if the block is a sibling, OR we can peek if there is a { next.
      // For a generalized AST, we can let `{` be an expression of its own,
      // but Lilypond evaluates commands like functions. Let's just consume one more if it's `{` or `<<`
      // for specific commands that act as wrappers: `\new`, `\relative`, `\score`, `\tuplet`, `\times`, `\with`, `\addlyrics`, `\lyricsto`, `\lyricmode`.
      if ([
        'new',
        'context',
        'with',
        'relative',
        'tuplet',
        'times',
        'scaleDurations',
        'compressMusic',
        'addlyrics',
        'lyricsto',
        'lyricmode',
        'chordmode',
        'chords',
        'figuremode',
        'drummode',
        'repeat',
        'alternative',
        'transpose',
        // `\midi { … }` / `\layout { … }` — without this the block was a
        // SIBLING, so a score-level `\transposition` inside `\midi` was
        // unreachable from the score (a guitar read an octave high).
        'midi',
        'layout',
      ].contains(token.value)) {
        final next = _peek();
        if (next.kind == TokenKind.symbol &&
            (next.value == '{' || next.value == '<<')) {
          final body = _parseNode();
          if (body != null) args.add(body);
        } else if ([
              'addlyrics',
              'lyricsto',
              'lyricmode',
              'transpose',
              'scaleDurations',
              'compressMusic',
              // `chant = \relative do' \context Voice = "chant" { … }`: a
              // relative body that is a command left the music outside the
              // variable, so the part read as silence.
              'relative',
            ].contains(token.value) &&
            next.kind == TokenKind.command &&
            !_topLevelCommands.contains(next.value)) {
          // `\transpose f g \relative c'' { … }` and `\transpose f g \melody`
          // are as ordinary as the braced form: the body of a music function is
          // any music expression, not just a block. Accepting only `{`/`<<` left
          // the body a SIBLING of the command. In a single-staff document that
          // was invisible — the sibling still got read — but a variable
          // assignment stops at one expression, so `top = \transpose f g
          // \relative …` bound `top` to a transpose with no music and stranded
          // the notes outside every staff. Two-staff scores read as silence.
          final body = _parseNode();
          if (body != null) args.add(body);
        } else if ((token.value == 'new' || token.value == 'context') &&
            next.kind == TokenKind.command &&
            !_topLevelCommands.contains(next.value) &&
            _canBeContextBody()) {
          // A context's body is any music expression: `\new Staff \relative
          // c' { … }`, `\new Lyrics \lyricsto …`, `\new Dynamics \dyn`,
          // `\context Staff \new Voice { … }`. Accepting only `{`/`<<` left
          // the body a SIBLING, and in a variable assignment (which stops at
          // one expression) the music was stranded outside every staff.
          final body = _parseNode();
          if (body != null) args.add(body);
        }
      }
      if (lyrics) _lyricDepth--;
      return LyCommand(token.value, args);
    }

    if (token.kind == TokenKind.symbol) {
      if (token.value == '{') {
        _advance();
        return LyBlock(_parseListUntil('}'));
      }
      if (token.value == '<<') {
        _advance();
        return LySimultaneous(_parseListUntil('>>'));
      }
      if (token.value == '<') {
        _advance();
        return _parseChord();
      }

      // standalone scripts like ( ) ~ [ ]
      if (['(', ')', '~', '[', ']', '|'].contains(token.value)) {
        _advance();
        return LyWord(token.value);
      }

      // -., ->, etc are parsed as words or attached to previous note?
      // The lexer yields them as standalone symbols if they follow space.
      // But if attached, they're separate tokens anyway.
      // For now, return as LyWord.
      _advance();
      return LyWord(token.value);
    }

    if (token.kind == TokenKind.word) {
      // Check for assignment: word = value
      final next = _peek(1);
      if (next.kind == TokenKind.symbol && next.value == '=') {
        _advance(2);
        // `#"Guitar I"` is a Scheme string: the value is the string, not `#`.
        if (_peek(0).value == '#' && _peek(1).kind == TokenKind.string) {
          _advance();
        }
        final val = _parseNextExpression();
        return LyAssignment(token.value, val ?? LyWord(''));
      }

      if (_schemePitch(token.value) case final pitch?) {
        _advance();
        return _schemeNote(pitch);
      }

      // `d8cis`: a duration ends a note, so LilyPond reads the letters after
      // it as the next note. Kept as one word it matched no note at all and
      // both notes vanished, with every bar after them a beat short.
      if (_gluedAt(token.value) case final m?
          when _isNoteOrRest(m[1]!) && _startsNote(m[2]!)) {
        tokens[_pos] = Token(TokenKind.word, m[1]!, token.line, token.column);
        tokens.insert(
          _pos + 1,
          Token(TokenKind.word, m[2]!, token.line, token.column + m[1]!.length),
        );
        _advance();
        return _parseWord(m[1]!);
      }
      _advance();
      // `R2. * 7`: LilyPond lets a duration's multiplier stand apart from
      // it. Left as stray words, the multiplier was lost and seven bars of
      // rest became one, putting the voice six bars early.
      var word = token.value;
      if (RegExp(r'\d\.*$').hasMatch(word) && _isNoteOrRest(word)) {
        final a = _peek();
        final b = _peek(1);
        final factor = RegExp(r'^\d+(?:/\d+)?$');
        if (a.kind == TokenKind.word &&
            RegExp(r'^\*\d+(?:/\d+)?$').hasMatch(a.value)) {
          word += a.value;
          _advance();
        } else if (a.kind == TokenKind.word &&
            a.value == '*' &&
            b.kind == TokenKind.word &&
            factor.hasMatch(b.value)) {
          word += '*${b.value}';
          _advance(2);
        }
      }
      // Parse as note, rest, or word
      return _parseWord(word);
    }

    if (token.kind == TokenKind.string) {
      _advance();
      return LyString(token.value);
    }

    _advance();
    return null;
  }

  /// Context types that can be the BODY of another context: a voice inside a
  /// staff (`\context Staff \new Voice { … }`). A Staff or Lyrics never is:
  /// `\new Lyrics = "verse2"` (no music of its own) followed by `\new Staff`
  /// is two siblings, and nesting them swallowed the staff into the lyrics.
  static const _voiceLevelTypes = {
    'Voice',
    'CueVoice',
    'NullVoice',
    'TabVoice',
    'DrumVoice',
    'VaticanaVoice',
    'MensuralVoice',
  };

  /// Whether the command under the cursor may be a context's body: anything
  /// but another `\new`/`\context`, unless that one is voice-level.
  bool _canBeContextBody() {
    final next = _peek();
    if (next.value != 'new' && next.value != 'context') return true;
    final type = _peek(1);
    return type.kind == TokenKind.word && _voiceLevelTypes.contains(type.value);
  }

  /// Commands that open a new top-level construct, never a context's body.
  static const _topLevelCommands = {
    'score',
    'book',
    'bookpart',
    'header',
    'paper',
    'layout',
    'midi',
    'version',
    'include',
    'language',
  };

  List<LyNode> _parseListUntil(String endSymbol) {
    final list = <LyNode>[];
    while (_pos < tokens.length) {
      final t = _peek();
      if (t.kind == TokenKind.eof) break;
      if (t.kind == TokenKind.symbol && t.value == endSymbol) {
        _advance();
        break;
      }
      // LilyPond has `\\` to separate voices in `<< { } \\ { } >>`
      if (t.kind == TokenKind.symbol && t.value == '\\\\') {
        _advance();
        list.add(LyWord('\\\\'));
        continue;
      }
      // A numbered slur after a command (`e4\fermata\=1)`) is the note's,
      // reassembled from its four tokens as the note's own scripts do.
      if (t.value == r'\' &&
          _peek(1).value == '=' &&
          RegExp(r'^\d+$').hasMatch(_peek(2).value) &&
          (_peek(3).value == '(' || _peek(3).value == ')') &&
          _scriptBack(list, '\\=${_peek(2).value}${_peek(3).value}')) {
        _advance(4);
        continue;
      }
      final node = _parseNode();
      if (node case LyWord(value: '~') when _scriptBack(list, '~')) continue;
      // A slur after a command (`e4\fermata)`, `c4\trill(`) is the note's
      // too — but not the bracket of a phrasing slur, `\(`.
      if (node case LyWord(value: final v && ('(' || ')'))
          when list.lastOrNull is! LyWord ||
              (list.last as LyWord).value != r'\') {
        if (_scriptBack(list, v)) continue;
      }
      // So is a fingering after one (`d4\thumb-2`, `f4\fermata-3`).
      if (node case LyWord(value: final v)
          when _lyricDepth == 0 &&
              RegExp(r'^-\d$').hasMatch(v) &&
              list.lastOrNull is LyCommand &&
              _scriptBack(list, v)) {
        continue;
      }
      if (node != null) list.add(node);
    }
    return list;
  }

  /// The text of a `\markup`: its commands (`\italic`, `\fontsize #-2`) up to
  /// the braced block, string or word they apply to.
  ///
  /// Left to the music, `c4^\markup { \dynamic f }` read the `f` as a NOTE
  /// (and `\italic { a b }` two more), each sounding and taking its time.
  /// Inside, every word is just a word.
  List<LyNode> _parseMarkupArgs() {
    final args = <LyNode>[];
    _markupDepth++;
    while (_pos < tokens.length) {
      final next = _peek();
      if (next.kind == TokenKind.symbol && next.value == '{') {
        args.add(_parseNode()!);
        break;
      }
      if (next.kind == TokenKind.string) {
        args.add(LyString(next.value));
        _advance();
        break;
      }
      if (next.kind == TokenKind.word) {
        args.add(LyWord(next.value));
        _advance();
        // A Scheme argument (`#-2`, `#'(0 . 1)`) leads to the text.
        if (next.value.startsWith('#')) continue;
        break;
      }
      if (next.kind == TokenKind.symbol && next.value == '#') {
        _advance();
        continue;
      }
      if (next.kind == TokenKind.command &&
          !_topLevelCommands.contains(next.value) &&
          next.value != 'new' &&
          next.value != 'context') {
        args.add(LyCommand(next.value, const []));
        _advance();
        continue;
      }
      break;
    }
    _markupDepth--;
    return args;
  }

  /// Inside a `\markup`, where words are text, never notes.
  int _markupDepth = 0;

  /// Ties the note or chord a `~` follows when post-events stand between
  /// them: `e2\p ~ e2`, `la2-4\cresc~la8`, `c1^"dolce" ~ c`.
  ///
  /// A command ends a note's own scripts, so the `~` after `\p` was left a
  /// word of its own that nothing read: the tie was lost and the held note
  /// struck again. Whether it ties is decided by the note, so the `~` goes
  /// back onto it. False when no note is there to take it. A slur's `(` or
  /// `)` after a command goes back the same way.
  bool _scriptBack(List<LyNode> list, String script) {
    for (var j = list.length - 1; j >= 0; j--) {
      switch (list[j]) {
        case LyNote(:final pitch, :final duration, :final scripts):
          list[j] = LyNote(pitch, duration, [...scripts, script]);
          return true;
        case final LyChord chord:
          list[j] = LyChord(
              chord.pitches, chord.duration, [...chord.scripts, script],
              tiedPitchIndices: chord.tiedPitchIndices);
          return true;
        // Dynamics, `\fermata`, `\(`, a direction's text or markup.
        case LyCommand(:final args) when args.isEmpty:
        case LyCommand(name: 'markup'):
        case LyString():
        case LyWord(:final value) when RegExp(r'^[-_^]').hasMatch(value):
        // Hairpins, and the `\` of a phrasing slur `\(` `\)`.
        case LyWord(value: '(' || ')' || '[' || ']' || r'\' || r'\<'):
        case LyWord(value: r'\>' || r'\!'):
          continue;
        default:
          return false;
      }
    }
    return false;
  }

  LyNode? _parseNextExpression() {
    return _parseNode();
  }

  /// The SMuFL code point (hex) a `\tweak Accidental.text \markup …
  /// \char ##xE262` draws the next pitch's accidental with, waiting for that
  /// pitch.
  String? _pendingSign;

  /// Takes a `\tweak Accidental.stencil …` or `\tweak Accidental.text …`
  /// at the cursor, keeping the sign the text draws in [_pendingSign]. False,
  /// and nothing taken, for any other token.
  bool _readAccidentalTweak() {
    final t = _peek();
    if (t.kind != TokenKind.command || t.value != 'tweak') return false;
    final property = _peek(1).value;
    if (property == 'Accidental.stencil') {
      _advance(3);
      return true;
    }
    if (property != 'Accidental.text') return false;
    for (var k = 2; k < 10 && _peek(k).kind != TokenKind.eof; k++) {
      final sign = RegExp(r'^##x([0-9A-Fa-f]+)$').firstMatch(_peek(k).value);
      if (sign != null) {
        _pendingSign = sign[1]!.toUpperCase();
        _advance(k + 1);
        return true;
      }
    }
    return false;
  }

  /// [pitch] carrying the [_pendingSign] as `#E262`, which is then used up.
  String _signed(String pitch) {
    final sign = _pendingSign;
    _pendingSign = null;
    return sign == null ? pitch : '$pitch#$sign';
  }

  static const _schemeAlterations = {
    'NATURAL': 0,
    'SHARP': 100,
    'FLAT': -100,
    'DOUBLE-SHARP': 200,
    'DOUBLE-FLAT': -200,
    'SEMI-SHARP': 50,
    'SEMI-FLAT': -50,
    'THREE-Q-SHARP': 150,
    'THREE-Q-FLAT': -150,
  };

  /// A Scheme pitch, `$(ly:make-pitch 0 0 7/100)` (octave, step, alteration
  /// in whole tones), as `c'@14`: its note name and octave marks, then its
  /// whole alteration in cents. Null for any other word.
  static String? _schemePitch(String word) {
    final m = RegExp(r'^[#$]\(ly:make-pitch\s+(-?\d+)\s+([0-6])'
            r'(?:\s+(-?\d+)(?:/(\d+))?|\s+([A-Z-]+))?\s*\)$')
        .firstMatch(word);
    if (m == null) return null;
    final octave = int.parse(m[1]!);
    final int cents;
    if (m[5] case final name?) {
      cents = _schemeAlterations[name] ?? 0;
    } else {
      final den = int.parse(m[4] ?? '1');
      cents = den == 0 ? 0 : (int.parse(m[3] ?? '0') * 200 / den).round();
    }
    final marks = octave >= 0 ? "'" * (octave + 1) : ',' * (-1 - octave);
    return '${'cdefgab'[int.parse(m[2]!)]}$marks@$cents';
  }

  /// A note on a Scheme [pitch], with what follows it: `!8.`.
  LyNode _schemeNote(String pitch) {
    final scripts = <String>[];
    String? duration;
    final next = _peek();
    final m =
        RegExp(r'^([!?]?)(\d+\.*(?:\*\d+(?:/\d+)?)?)?$').firstMatch(next.value);
    if (next.kind == TokenKind.word && next.value.isNotEmpty && m != null) {
      if (m[1]!.isNotEmpty) scripts.add(m[1]!);
      duration = m[2];
      _advance();
    }
    _parseDurationAndScripts((dur) {
      duration ??= dur;
    }, scripts);
    return LyNote(_signed(pitch), duration, scripts);
  }

  /// Between two pitches written together in a chord: after an octave mark
  /// or a forced/cautionary accidental, before the next note name.
  static final _pitchJoin = RegExp(r"(?<=[,'!?])(?=[a-z])");

  LyNode _parseChord() {
    final pitches = <String>[];
    final tiedPitchIndices = <int>{};
    while (_pos < tokens.length) {
      final t = _peek();
      if (t.kind == TokenKind.eof) break;
      if (t.kind == TokenKind.symbol && t.value == '>') {
        _advance();
        break;
      }
      // `<g\3 b\2>`: a string number belongs to the pitch before it. Taken
      // as a pitch of its own, each one added a spurious C to the chord.
      if (t.kind == TokenKind.symbol &&
          t.value == r'\' &&
          _peek(1).kind == TokenKind.word &&
          RegExp(r'^\d+$').hasMatch(_peek(1).value)) {
        _advance(2);
        continue;
      }
      // `<gis b^1^0>`, `<e_1_2 gis>`: a fingering on a chord tone, the digits
      // glued to their direction mark. (A figure stands apart: `<_ 6>`.)
      if (t.kind == TokenKind.symbol &&
          (t.value == '^' || t.value == '_') &&
          _peek(1).kind == TokenKind.word &&
          _peek(1).line == t.line &&
          _peek(1).column == t.column + 1 &&
          RegExp(r'^\d+$').hasMatch(_peek(1).value)) {
        _advance(2);
        continue;
      }
      if (_readAccidentalTweak()) continue;
      // Any other `\tweak Grob.property #value`: neither is a pitch.
      if (t.kind == TokenKind.command &&
          t.value == 'tweak' &&
          _peek(1).value.contains('.')) {
        _advance(_peek(2).value.startsWith('#') ? 3 : 2);
        continue;
      }
      if (t.kind == TokenKind.symbol && t.value == '~' && pitches.isNotEmpty) {
        tiedPitchIndices.add(pitches.length - 1);
      } else if (t.kind == TokenKind.word && _schemePitch(t.value) != null) {
        pitches.add(_signed(_schemePitch(t.value)!));
      } else if (t.kind == TokenKind.word &&
          (t.value == '!' || t.value == '?') &&
          pitches.isNotEmpty) {
        // `<$(ly:make-pitch 0 0 7/100)! e'>`: a forced accidental after a
        // Scheme pitch stands apart from it.
        pitches.last += t.value;
      } else if (t.kind == TokenKind.word) {
        // `<b,g>`: LilyPond needs no space after an octave mark or a forced
        // accidental, so one word can hold two pitches. Read as one, `b,g`
        // was no pitch at all and threw `\relative` two octaves off.
        //
        // A Scheme value is no pitch: the argument of a music function on a
        // chord tone (`<a\RH #1>`, a right-hand finger) is a word too, and
        // read as a pitch it added a C to the chord. (Other words stay: a
        // figured-bass `<6 4>` is read from them.)
        final named = t.value.startsWith('#')
            ? const <String>[]
            : t.value.split(_pitchJoin);
        if (named.isNotEmpty) {
          pitches
            ..add(_signed(named.first))
            ..addAll(named.skip(1));
        }
      }
      _advance();
    }

    // Duration and scripts follow the `>`
    String? duration;
    final scripts = <String>[];
    // ⚠️ A forced/cautionary accidental sits on the PITCH inside the chord —
    // `<f'! d'! g!>` — and the pitch texts are stored verbatim, so `_parsePitch`
    // saw `f'!`, failed, and the whole chord collapsed to middle C. Strip the
    // mark and carry it as a chord-level script, the way a single note carries
    // its own.
    for (var i = 0; i < pitches.length; i++) {
      // Only on a note name: a figure (`6!`, `_!`) keeps its natural. A
      // sign the pitch is drawn with (`#E262`) stays at the end.
      final m =
          RegExp(r'^([a-zé].*?)([!?])(#[0-9A-F]+)?$').firstMatch(pitches[i]);
      if (m != null) {
        pitches[i] = '${m[1]}${m[3] ?? ''}';
        scripts.add(m[2]!);
      }
    }
    _parseDurationAndScripts((dur) {
      duration = dur;
    }, scripts);

    return LyChord(pitches, duration, scripts,
        tiedPitchIndices: Set.unmodifiable(tiedPitchIndices));
  }

  /// A note or rest with its duration, run straight into the next word.
  static final _glued = RegExp(r"^([a-zé]+[',]*[!?]?\d+\.*)([a-zé].*)$");

  /// A note ended by an octave mark or a forced accidental, run straight
  /// into the next: `e'd`. Never in lyrics, where `d'a` is an elision.
  static final _gluedPitch =
      RegExp(r"^([a-zé]+(?:[',]+[!?]?|[!?]))([a-zé].*)$");

  /// Inside `\lyricmode`, `\addlyrics` or `\lyricsto`.
  int _lyricDepth = 0;

  RegExpMatch? _gluedAt(String word) =>
      _glued.firstMatch(word) ??
      (_lyricDepth == 0 ? _gluedPitch.firstMatch(word) : null);

  /// Whether [word] alone reads as a note or a rest.
  static bool _isNoteOrRest(String word) =>
      _restRe.hasMatch(word) || _noteRe.hasMatch(word);

  /// Whether [word] is a note or rest, or one glued to the next.
  bool _startsNote(String word) {
    if (_isNoteOrRest(word)) return true;
    final m = _gluedAt(word);
    return m != null && _isNoteOrRest(m[1]!);
  }

  static final _restRe = RegExp(r'^[rRs](\d+)?(\.*)(\*\d+(?:/\d+)?)?$');

  static final _noteRe = RegExp(
    r'^([a-h]|do|ré|re|mi|fa|sol|la|si)'
    r'(ississ|essess|isis|eses|isih|eseh|sharp|flat|ses|sas|iss|ess|tqs|tqf|'
    r'is|es|ih|eh|qs|qf|dd|bb|ss|ff|kk|'
    r"x|d|b|s|f|k)?([',]*)"
    r'([!?]?)(\d+)?(\.*)(\*\d+(?:/\d+)?)?(:(?:8|16|32|64|128))?$',
  );

  LyNode _parseWord(String word) {
    if (_markupDepth > 0) return LyWord(word);
    // Is it a rest? r, r4, r4. — and the two other rest kinds, which were
    // dropped silently (time and all, so every later barline shifted):
    //   * `R` — a full-measure rest (`R1*4`), in 96 of 442 Mutopia files;
    //   * `s` — a spacer, silent and invisible (`s2`, `s1*4`), in 230 —
    //     including every `\new Dynamics` line, which is nothing but spacers.
    // A spacer reads as a hidden rest: right in time, and not printed.
    if (_restRe.hasMatch(word)) {
      final m = _restRe.firstMatch(word)!;
      final durStr = (m[1] ?? '') + (m[2] ?? '') + (m[3] ?? '');
      String? duration = durStr.isEmpty ? null : durStr;
      final scripts = <String>[];
      _parseDurationAndScripts((dur) {
        duration ??= dur;
      }, scripts);
      return LyRest(duration, spacer: word.startsWith('s'));
    }

    // Is it a note?
    //
    // This gate decides what is a NOTE at all, so anything it rejects is
    // dropped silently rather than mis-read. It therefore has to admit every
    // note-name language the reader can be asked to interpret, and let the
    // reader (which knows the `\language`) decide what each token MEANS:
    //   * `h` — B natural in German.
    //   * `es`/`as` and `eses`/`ases`/`asas` — the Dutch/German contractions of
    //     `ees`/`aes`/`eeses`/`aeses`, and the NORMAL spelling in real scores.
    //   * `-s`/`-f`/`-ss`/`-ff`/`-sharp`/`-flat` — English accidentals.
    // Longest alternatives first, or `es` would swallow the `e` of `eses`.
    //
    // The trailing `*N` / `*N/M` is LilyPond's duration MULTIPLIER (`c1*3/4`,
    // `s1*4`). `*` and `/` are not symbol prefixes, so the lexer hands the whole
    // thing over as ONE word — and because this regex is `$`-anchored, rejecting
    // it did not mis-read the note, it made the note vanish: `c1*3/4 d1` read as
    // a single note. Admit the multiplier here and let the reader scale it.
    //
    // `!` (forced) and `?` (cautionary) sit between the octave marks and the
    // duration, and rejecting them cost the whole note for the same reason the
    // multiplier did: `c'4 d'!4 e'!4 f'?4` read as ONE note, not four. Both are
    // ordinary in engraved music, so this was silent loss across the corpus.
    if (_noteRe.hasMatch(word)) {
      final m = _noteRe.firstMatch(word)!;
      final pitch = '${m[1]}${m[2] ?? ''}${m[3] ?? ''}';
      // A multiplier only travels with an explicit base (`c1*3/4`). Bare
      // `c*3/4` scales the INHERITED duration, which this string cannot carry —
      // so the note keeps the inherited value rather than being dropped.
      final durStr =
          (m[5] ?? '') + (m[6] ?? '') + (m[5] == null ? '' : (m[7] ?? ''));
      String? duration = durStr.isEmpty ? null : durStr;

      final scripts = <String>[];
      // Carried as a script so it rides with the note the way `~` does.
      if ((m[4] ?? '').isNotEmpty) scripts.add(m[4]!);
      // `c4:32` is a TREMOLO — the subdivision it is beamed at.
      //
      // ⚠️ Only the POWERS OF TWO from 8 up. A bare `:N` also spells a CHORD
      // in `\chordmode` (`c:7` is a dominant seventh, `c:9` a ninth), and
      // matching those turned every chord in a chord track into a note with a
      // tremolo. Chord modifiers are 5, 6, 7, 9, 11, 13 — none of which is a
      // tremolo subdivision, so the two sets do not overlap.
      if ((m[8] ?? '').isNotEmpty) scripts.add(m[8]!);
      _parseDurationAndScripts((dur) {
        duration ??= dur;
      }, scripts);

      return LyNote(_signed(pitch), duration, scripts);
    }

    return LyWord(word);
  }

  void _parseDurationAndScripts(
      void Function(String) setDuration, List<String> scripts) {
    // Look ahead for standalone duration or scripts
    while (_pos < tokens.length) {
      final t = _peek();
      if (t.kind == TokenKind.word) {
        // Is it purely a duration?
        if (RegExp(r'^\d+\.*$').hasMatch(t.value)) {
          setDuration(t.value);
          _advance();
          continue;
        }
        // `re 4sol,`: a duration set apart from its note, run straight into
        // the next. LilyPond reads the duration and then the note; kept as
        // one word, the g was lost and every later \relative octave with it.
        final glued = RegExp(r'^(\d+\.*)([a-zé].*)$').firstMatch(t.value);
        if (glued != null && _lyricDepth == 0 && _startsNote(glued[2]!)) {
          setDuration(glued[1]!);
          tokens[_pos] = Token(
              TokenKind.word, glued[2]!, t.line, t.column + glued[1]!.length);
          break;
        }
      } else if (t.kind == TokenKind.command &&
          _longDurations.contains(t.value)) {
        // A word duration can still be dotted (`c\breve.`), and the dots lex
        // as their own token — dropping them shortened a dotted breve by a
        // third.
        var value = t.value;
        _advance();
        while (
            _pos < tokens.length && RegExp(r'^\.+$').hasMatch(_peek().value)) {
          value += _peek().value;
          _advance();
        }
        // `R\breve*4`: four bars of rest. The multiplier lexes as a word of
        // its own; dropped, three of the four bars were lost.
        if (_peek().kind == TokenKind.word &&
            RegExp(r'^\*\d+(?:/\d+)?$').hasMatch(_peek().value)) {
          value += _peek().value;
          _advance();
        }
        setDuration(value);
        continue;
      } else if (t.kind == TokenKind.symbol) {
        // `\=1(` — a NUMBERED slur, which is how LilyPond distinguishes two
        // slurs that are open at once. The lexer splits it into four tokens
        // (`\`, `=`, the number, the bracket), so it is reassembled here and
        // carried as ONE script, exactly like the plain `(`.
        if (t.value == r'\' &&
            _peek(1).value == '=' &&
            RegExp(r'^\d+$').hasMatch(_peek(2).value) &&
            (_peek(3).value == '(' || _peek(3).value == ')')) {
          scripts.add('\\=${_peek(2).value}${_peek(3).value}');
          _advance(4);
          continue;
        }
        if (['(', ')', '~', '[', ']', '-.', '->', '--', '-^', '-|', '^|', '_|']
                .contains(t.value) ||
            RegExp(r'^-[0-9]$').hasMatch(t.value)) {
          scripts.add(t.value);
          _advance();
          continue;
        }
      }
      break;
    }
  }

  Token _peek([int offset = 0]) {
    if (_pos + offset < tokens.length) {
      return tokens[_pos + offset];
    }
    return Token(TokenKind.eof, '', 0, 0);
  }

  void _advance([int count = 1]) {
    _pos += count;
  }
}
