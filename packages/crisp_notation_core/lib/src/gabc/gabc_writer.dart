/// GABC (Gregorian chant) notation export — the inverse of [scoreFromGabc].
library;

import '../model/element.dart';
import '../model/score.dart';
import '../theory/duration.dart';
import 'gabc_reader.dart' show scoreFromGabc;

/// Writes [score] as a GABC document: a `name:` header (from [name], else the
/// score's title), then `syllable(neumes)` groups.
///
/// The clef is the first of `c4 c3 c2 c1 f4 f3 f2 f1` whose letters `a`–`m`
/// hold the whole melody; when none does, each bar takes the first that
/// holds it, with a clef change where it differs. Every note's letter follows
/// from its staff position; an alteration the bar has not stated yet is
/// written before it (`ix` flat, `iy` natural, `i#` sharp) and holds to the
/// next division bar, as GABC reads it. A note of a quarter or longer carries
/// a mora dot. Each lyric syllable opens a group with its note; notes without
/// one join the group before, and a syllable that does not hyphenate on ends
/// its word. Bars are divided by `(:)`, the last closed by `(::)`.
///
/// GABC has no rests or chords: rests are left out, and a chord keeps its
/// first pitch. Throws a [FormatException] when a bar does not fit the
/// thirteen letters of any clef: wider than a 13th, or below A3 (the c4
/// clef's `a`) or above A6 (the f1 clef's `m`).
String scoreToGabc(Score score, {String? name}) {
  final lyricOf = {for (final lyric in score.lyrics) lyric.elementId: lyric};
  final bars = [
    for (final measure in score.measures)
      [
        for (final element in measure.elements)
          if (element is NoteElement && element.pitches.isNotEmpty) element,
      ],
  ];

  int diatonicOf(NoteElement note) => note.pitches.first.diatonicIndex;
  bool fits(_Clef clef, Iterable<NoteElement> notes) => notes.every((n) {
        final letter = diatonicOf(n) - clef.base;
        return letter >= 0 && letter <= 12;
      });
  _Clef clefFor(Iterable<NoteElement> notes) =>
      _clefs.firstWhere((clef) => fits(clef, notes),
          orElse: () => throw const FormatException(
              'GABC: a bar does not fit the letters a–m of any clef '
              '(the range is A3–A6, at most a 13th within a bar)'));

  final whole = _clefs.where((c) => fits(c, bars.expand((b) => b)));
  final out = StringBuffer()
    ..writeln('name:${_headerValue(name ?? score.metadata.title ?? '')};')
    ..writeln('%%');
  _Clef? clef;
  var groupOpen = false; // a `text(` group awaiting its `)`
  // Whether the last syllable ended its word: the reader starts a new word
  // only where a space comes before the syllable.
  var wordEnded = true;
  void closeGroup() {
    if (groupOpen) out.write(')');
    groupOpen = false;
  }

  void separate() {
    if (wordEnded) out.write(' ');
  }

  for (var b = 0; b < bars.length; b++) {
    final bar = bars[b];
    final barClef = whole.isNotEmpty
        ? whole.first
        : bar.isEmpty
            ? (clef ?? _clefs.first)
            : clefFor(bar);
    if (barClef != clef) {
      closeGroup();
      out.write('(${barClef.name})');
      clef = barClef;
    }
    final stated = <int, int>{}; // diatonic index → alter, per bar
    for (final note in bar) {
      final pitch = note.pitches.first;
      final diatonic = pitch.diatonicIndex;
      final letter = String.fromCharCode(0x61 + diatonic - barClef.base);
      final lyric = lyricOf[note.id];
      if (lyric != null || !groupOpen) {
        closeGroup();
        if (lyric != null) {
          separate();
          out.write(_lyricText(lyric.text));
          wordEnded = !lyric.hyphenToNext;
        }
        out.write('(');
        groupOpen = true;
      }
      if ((stated[diatonic] ?? 0) != pitch.alter) {
        out.write(
            letter + switch (pitch.alter) { -1 => 'x', 1 => '#', _ => 'y' });
        stated[diatonic] = pitch.alter;
      }
      out.write(letter);
      if (note.duration.toFraction() >= NoteDuration.quarter.toFraction()) {
        out.write('.');
      }
    }
    closeGroup();
    out.write(b == bars.length - 1 ? '(::)' : '(:)');
  }
  return '${out.toString().trimRight()}\n';
}

/// A GABC clef: its name and the diatonic index of its letter `a` (see the
/// reader's `_baseIndexFor`).
class _Clef {
  final String name;
  final int base;
  const _Clef(this.name, this.base);
}

const _clefs = [
  _Clef('c4', 26),
  _Clef('c3', 28),
  _Clef('c2', 30),
  _Clef('c1', 32),
  _Clef('f4', 29),
  _Clef('f3', 31),
  _Clef('f2', 33),
  _Clef('f1', 35),
];

/// A header value without the `;` that would end it.
String _headerValue(String value) => value.replaceAll(';', ',').trim();

/// Lyric text without the characters GABC reads as syntax.
String _lyricText(String text) =>
    text.replaceAll(RegExp(r'[(){}<>*+]'), '').trim();
