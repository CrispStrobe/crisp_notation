// Seeded round trips through every text codec, one feature family at a time.
// Each family names the codecs that must carry it; what a codec leaves out is
// listed beside it with the reason, so a format limit is stated here rather
// than silently skipped. Seeds are fixed, so a failure reproduces exactly.
//
// The families (and the gaps no format can close):
// - spans: slurs, hairpins, ottavas, pedals, glissandos, trill lines.
//   Humdrum has no trill-line sign.
// - keys, clefs, tempo changes, lyrics and pitches in every codec.
// - lyric verses in every codec.
// - barline styles and navigation marks. MEI has no heavy-light, short or tick
//   bar; MuseScore has no short or tick bar; Humdrum has no dashed bar; ABC
//   has no heavy, dashed, short or tick bar.
// - dynamics with words and placement, and quarter-tone accidentals: MusicXML,
//   MEI, MuseScore and LilyPond. Fine cents only in MusicXML and MuseScore.
// - chord symbols in every codec, except the kinds LilyPond's chord mode has
//   no spelling for; figured bass everywhere except ABC, which has no standard
//   for it.

import 'dart:math';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

typedef _Codec = (String Function(Score), Score Function(String));

final _codecs = <String, _Codec>{
  'MusicXML': (scoreToMusicXml, (x) => scoreFromMusicXml(x)),
  'MEI': (scoreToMei, (x) => scoreFromMei(x)),
  'kern': (scoreToKern, (x) => scoreFromKern(x)),
  'ABC': (scoreToAbc, (x) => scoreFromAbc(x)),
  'MuseScore': (scoreToMscx, (x) => scoreFromMscx(x)),
  'LilyPond': (scoreToLilyPond, (x) => scoreFromLilyPond(x)),
};

const _seeds = 120;

Score _bars(int n, [String bar = 'c5:q d5 e5 f5']) => Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: [for (var i = 0; i < n; i++) bar].join(' | '),
    );

/// Element ids in reading order, so a signature can name elements by position
/// (a codec need not keep the ids themselves).
Map<String, int> _positions(Score s) {
  final idx = <String, int>{};
  var k = 0;
  for (final m in s.measures) {
    for (final e in m.elements) {
      idx[e.id!] = k++;
    }
  }
  return idx;
}

/// Runs [generate] over the seeds for each codec in [carriers] and expects
/// [signature] to survive the round trip.
void _family(
  String name,
  Set<String> carriers,
  Score Function(Random r, String codec) generate,
  String Function(Score) signature,
) {
  group(name, () {
    for (final codec in carriers) {
      final (write, read) = _codecs[codec]!;
      test(codec, () {
        for (var seed = 0; seed < _seeds; seed++) {
          final score = generate(Random(seed), codec);
          expect(signature(read(write(score))), signature(score),
              reason: 'seed $seed');
        }
      });
    }
  });
}

Score _spans(Random r, String codec) {
  final base = _bars(2 + r.nextInt(3));
  final ids = [
    for (final m in base.measures)
      for (final e in m.elements) e.id!,
  ];
  (String, String) span() {
    final a = r.nextInt(ids.length - 1);
    return (ids[a], ids[a + 1 + r.nextInt(min(6, ids.length - a - 1))]);
  }

  final slurs = <Slur>[];
  final hairpins = <Hairpin>[];
  final ottavas = <Ottava>[];
  final pedals = <Pedal>[];
  final glissandos = <Glissando>[];
  final trills = <TrillExtension>[];
  if (r.nextBool()) {
    final (a, b) = span();
    slurs.add(Slur(a, b));
  }
  if (r.nextBool()) {
    final (a, b) = span();
    hairpins.add(Hairpin(
        a, b, r.nextBool() ? HairpinType.crescendo : HairpinType.diminuendo));
  }
  if (r.nextInt(3) == 0) {
    final (a, b) = span();
    ottavas.add(Ottava(a, b));
  }
  if (r.nextInt(3) == 0) {
    final (a, b) = span();
    pedals.add(Pedal(a, b));
  }
  if (r.nextInt(3) == 0) {
    final a = r.nextInt(ids.length - 1);
    glissandos.add(Glissando(ids[a], ids[a + 1]));
  }
  if (r.nextInt(3) == 0 && codec != 'kern') {
    final (a, b) = span();
    trills.add(TrillExtension(a, b));
  }
  return base.copyWith(
    slurs: slurs,
    hairpins: hairpins,
    ottavas: ottavas,
    pedals: pedals,
    glissandos: glissandos,
    trillExtensions: trills,
  );
}

String _spanSignature(Score s) {
  final idx = _positions(s);
  String p(String a, String b) => '${idx[a]}-${idx[b]}';
  return [
    's:${s.slurs.map((x) => p(x.startId, x.endId)).join(',')}',
    'h:${s.hairpins.map((x) => '${p(x.startId, x.endId)}${x.type.name}').join(',')}',
    'o:${s.ottavas.map((x) => p(x.startId, x.endId)).join(',')}',
    'p:${s.pedals.map((x) => p(x.startId, x.endId)).join(',')}',
    'g:${s.glissandos.map((x) => p(x.startId, x.endId)).join(',')}',
    't:${s.trillExtensions.map((x) => p(x.startId, x.endId)).join(',')}',
  ].join(' ');
}

const _clefs = [Clef.treble, Clef.bass, Clef.alto, Clef.tenor];

Score _structure(Random r, String codec) {
  final bars = 3 + r.nextInt(4);
  final base = _bars(bars);
  final ms = <Measure>[];
  for (var i = 0; i < bars; i++) {
    var m = base.measures[i];
    if (i > 0 && r.nextInt(3) == 0) {
      m = m.copyWith(keyChange: KeySignature(r.nextInt(9) - 4));
    }
    if (i > 0 && r.nextInt(4) == 0) {
      m = m.copyWith(clefChange: _clefs[r.nextInt(_clefs.length)]);
    }
    if (i > 0 && r.nextInt(4) == 0) {
      m = m.copyWith(tempoChange: Tempo(60.0 + r.nextInt(120)));
    }
    ms.add(m);
  }
  final lyrics = <Lyric>[
    for (final m in ms)
      for (final e in m.elements)
        if (r.nextInt(3) > 0)
          Lyric(e.id!, 'la${r.nextInt(9)}', hyphenToNext: r.nextInt(3) == 0),
  ];
  return base.copyWith(measures: ms, lyrics: lyrics, tempo: Tempo(100));
}

String _structureSignature(Score s) {
  final b = StringBuffer();
  var key = s.keySignature;
  var clef = s.clef;
  for (final m in s.measures) {
    key = m.keyChange ?? key;
    clef = m.clefChange ?? clef;
    b.write('[${key.fifths} ${clef.name} '
        '${m.tempoChange?.quarterBpm.round() ?? '-'}');
    for (final n in m.elements.whereType<NoteElement>()) {
      b.write(' ${n.pitches.first.midiNumber}');
    }
    b.write(']');
  }
  final idx = _positions(s);
  final lyrics = [
    for (final l in s.lyrics)
      '${idx[l.elementId]}:${l.text}${l.hyphenToNext ? '-' : ''}',
  ]..sort();
  return '$b ${lyrics.join(' ')}';
}

const _syllables = ['la', 'Ky', 'ri', 'e', 'é', 'son', "ma'", 'Dó', 'mi'];

Score _verses(Random r, String codec) {
  final base = _bars(2, 'c5:q d5 e5 f5');
  final ids = [
    for (final m in base.measures)
      for (final e in m.elements) e.id!,
  ];
  final verses = 1 + r.nextInt(3);
  return base.copyWith(lyrics: [
    for (var v = 1; v <= verses; v++)
      for (final id in ids)
        if (r.nextInt(4) > 0)
          Lyric(id, _syllables[r.nextInt(_syllables.length)],
              verse: v, hyphenToNext: r.nextInt(3) == 0),
  ]);
}

String _verseSignature(Score s) {
  final idx = _positions(s);
  return ([
    for (final l in s.lyrics)
      '${l.verse}.${idx[l.elementId]}:${l.text}${l.hyphenToNext ? '-' : ''}',
  ]..sort())
      .join(' ');
}

/// The barline styles each codec can write, beyond the plain bar.
const _missingBarlines = <String, Set<BarlineStyle>>{
  'MusicXML': {},
  'MEI': {BarlineStyle.reverseFinal, BarlineStyle.short, BarlineStyle.tick},
  'kern': {BarlineStyle.dashed},
  'ABC': {
    BarlineStyle.heavy,
    BarlineStyle.dashed,
    BarlineStyle.short,
    BarlineStyle.tick,
  },
  'MuseScore': {BarlineStyle.short, BarlineStyle.tick},
  'LilyPond': {},
};

Score _barlines(Random r, String codec) {
  final styles = [
    for (final b in BarlineStyle.values)
      if (!_missingBarlines[codec]!.contains(b)) b,
  ];
  const navs = NavigationMark.values;
  final base = _bars(4, 'c5:w');
  return base.copyWith(measures: [
    for (var i = 0; i < 4; i++)
      base.measures[i].copyWith(
        barline: i < 3 && r.nextInt(3) == 0
            ? styles[r.nextInt(styles.length)]
            : null,
        navigation: r.nextInt(3) == 0 ? navs[r.nextInt(navs.length)] : null,
      ),
  ]);
}

String _barlineSignature(Score s) => [
      for (final (i, m) in s.measures.indexed)
        '${i < 3 ? m.barline.name : ''}/${m.navigation?.name}',
    ].join(' ');

const _dynamicWords = ['poco', 'sub.', 'più', 'meno', 'espress.', 'dolce'];
const _dynamicLevels = ['p', 'pp', 'f', 'ff', 'mf', 'mp', 'sfz', 'fp'];
const _centsCarriers = {'MusicXML', 'MuseScore'};

Score _dynamicsAndPitch(Random r, String codec) {
  final base = _bars(1, 'c5:q d5 e5 f5 | g5:q a5 b5 c6');
  final dynamics = <DynamicMarking>[];
  for (final id in ['e0', 'e3', 'e5']) {
    if (r.nextBool()) continue;
    final level = _dynamicLevels[r.nextInt(_dynamicLevels.length)];
    final word = _dynamicWords[r.nextInt(_dynamicWords.length)];
    dynamics.add(DynamicMarking(
      id,
      DynamicLevel.values.byName(level),
      above: r.nextInt(4) == 0,
      text: switch (r.nextInt(3)) {
        0 => '$word $level',
        1 => '$level $word',
        _ => null,
      },
    ));
  }
  final cents = _centsCarriers.contains(codec);
  return base.copyWith(dynamics: dynamics, measures: [
    for (final m in base.measures)
      m.copyWith(elements: [
        for (final e in m.elements)
          if (e is NoteElement && r.nextInt(3) == 0)
            NoteElement(
              pitches: [
                Pitch(
                  e.pitches.first.step,
                  octave: e.pitches.first.octave,
                  microtone: r.nextBool()
                      ? MicrotonalAccidental.values[r.nextInt(4)]
                      : null,
                  cents: cents && r.nextBool() ? r.nextInt(81) - 40 : 0,
                ),
              ],
              duration: e.duration,
              id: e.id,
            )
          else
            e,
      ]),
  ]);
}

/// Dynamics by position, and each note's sounding pitch in cents: a codec may
/// respell a large offset onto the neighbouring key as long as it sounds the
/// same.
String _dynamicsAndPitchSignature(Score s) {
  final idx = _positions(s);
  final dynamics = [
    for (final d in s.dynamics)
      '${idx[d.elementId]}:${d.level.name}:${d.text}:${d.above}',
  ]..sort();
  final pitches = [
    for (final m in s.measures)
      for (final n in m.elements.whereType<NoteElement>())
        (n.pitches.first.midiNumber * 100 + n.pitches.first.centsOffset)
            .round(),
  ];
  return '${dynamics.join(',')} $pitches';
}

/// Chord kinds LilyPond's chord mode cannot spell, so they do not come back.
const _lilyPondUnspelled = {
  ChordSymbolKind.neapolitan,
  ChordSymbolKind.italian,
  ChordSymbolKind.french,
  ChordSymbolKind.german,
  ChordSymbolKind.tristan,
  ChordSymbolKind.pedal,
  ChordSymbolKind.other,
  ChordSymbolKind.none,
};

const _figures = ['6', '6 4', '7', '#', '4 2', '6 5', 'b7', '5'];

Score _harmony(Random r, String codec) {
  final base = _bars(1, 'c4:q d4 e4 f4 | g4:q a4 b4 c5');
  final kinds = [
    for (final k in ChordSymbolKind.values)
      if (codec != 'LilyPond' || !_lilyPondUnspelled.contains(k)) k,
  ];
  final chords = <ChordSymbol>[];
  final figures = <FiguredBass>[];
  for (final m in base.measures) {
    for (final e in m.elements) {
      if (r.nextInt(3) == 0) {
        Pitch note() =>
            Pitch(Step.values[r.nextInt(7)], alter: r.nextInt(3) - 1);
        chords.add(ChordSymbol(e.id!, note(), kinds[r.nextInt(kinds.length)],
            bass: r.nextInt(4) == 0 ? note() : null));
      }
      if (codec != 'ABC' && r.nextInt(4) == 0) {
        figures.add(FiguredBass(
            e.id!, _figures[r.nextInt(_figures.length)].split(' ')));
      }
    }
  }
  return base.copyWith(chordSymbols: chords, figuredBass: figures);
}

String _harmonySignature(Score s) {
  final idx = _positions(s);
  final chords = [
    for (final c in s.chordSymbols) '${idx[c.elementId]}:${chordName(c)}',
  ]..sort();
  final figures = [
    for (final f in s.figuredBass) '${idx[f.noteId]}:${f.figures.join('/')}',
  ]..sort();
  return 'C[${chords.join(' ')}] F[${figures.join(' ')}]';
}

void main() {
  final all = _codecs.keys.toSet();
  _family('spans', all, _spans, _spanSignature);
  _family('keys, clefs, tempo, lyrics and pitches', all, _structure,
      _structureSignature);
  _family('lyric verses', all, _verses, _verseSignature);
  _family('barlines and navigation', all, _barlines, _barlineSignature);
  _family(
      'worded dynamics, placement and microtones',
      {'MusicXML', 'MEI', 'MuseScore', 'LilyPond'},
      _dynamicsAndPitch,
      _dynamicsAndPitchSignature);
  _family('chord symbols and figured bass', all, _harmony, _harmonySignature);
}
