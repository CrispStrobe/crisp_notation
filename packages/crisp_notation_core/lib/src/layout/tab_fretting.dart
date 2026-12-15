part of 'tab_layout.dart';

typedef _TabEvent = ({int voice, MusicElement element, Fraction end});
typedef _TabTone = ({int voice, int pitchIndex, Pitch pitch});
typedef _TabTieStart = ({int string, double right, double y});

/// Assigns the tones of each rhythmic column together and tracks occupied
/// strings until their notes end.
class _TabFretting {
  final Map<String, List<int>> _pins;
  final List<int> _openStrings;
  final List<int> _stringOrder;
  final List<Fraction> _occupiedUntil;

  _TabFretting(Tuning tuning, this._pins)
      : _openStrings = [for (final pitch in tuning.strings) pitch.midiNumber],
        _stringOrder = List.generate(tuning.stringCount, (index) => index)
          ..sort((a, b) {
            final byPitch = tuning.strings[b].midiNumber
                .compareTo(tuning.strings[a].midiNumber);
            return byPitch == 0 ? a.compareTo(b) : byPitch;
          }),
        _occupiedUntil = List.filled(tuning.stringCount, Fraction.zero);

  bool _isPlayable(int string, int midi) {
    if (string < 0 || string >= _openStrings.length) return false;
    final fret = midi - _openStrings[string];
    return 0 <= fret && fret <= 24;
  }

  void startMeasure() =>
      _occupiedUntil.fillRange(0, _occupiedUntil.length, Fraction.zero);

  Map<int, List<(int, int)?>> place(
    List<_TabEvent> column,
    Fraction onset,
    List<Map<Pitch, _TabTieStart>> pendingTies,
  ) {
    final placements = <int, List<(int, int)?>>{};
    final reserved = [
      for (final end in _occupiedUntil) onset < end,
    ];
    final unassigned = <_TabTone>[];

    // Reserve all explicit strings before placing any unpinned tones,
    // including the pins on voices encountered later in the column.
    for (final (:voice, :element, end: _) in column) {
      if (element is! NoteElement) continue;
      final pins = _pins[element.id];
      final positions = List<(int, int)?>.filled(element.pitches.length, null);
      final pinnedStrings = <int>{};
      placements[voice] = positions;
      for (final (i, pitch) in element.pitches.indexed) {
        final midi = pitch.midiNumber;
        final pinned = pins != null && i < pins.length ? pins[i] : -1;
        if (_isPlayable(pinned, midi) && pinnedStrings.add(pinned)) {
          positions[i] = (pinned, midi - _openStrings[pinned]);
          reserved[pinned] = true;
        } else {
          unassigned.add((voice: voice, pitchIndex: i, pitch: pitch));
        }
      }
    }

    // A tied pitch keeps its earlier string unless the destination already
    // has an explicit assignment or another tone of that chord uses it.
    final automatic = <_TabTone>[];
    for (final tone in unassigned) {
      final tie = pendingTies[tone.voice][tone.pitch];
      final positions = placements[tone.voice]!;
      if (tie == null || positions.nonNulls.any((p) => p.$1 == tie.string)) {
        automatic.add(tone);
        continue;
      }
      positions[tone.pitchIndex] =
          (tie.string, tone.pitch.midiNumber - _openStrings[tie.string]);
      reserved[tie.string] = true;
    }

    // Place higher tones first on the highest reachable open string. With
    // the same fret range on every string, that leaves lower strings available
    // for tones that cannot reach the higher ones.
    automatic.sort((a, b) {
      final byPitch = b.pitch.midiNumber.compareTo(a.pitch.midiNumber);
      if (byPitch != 0) return byPitch;
      final byVoice = a.voice.compareTo(b.voice);
      return byVoice != 0 ? byVoice : a.pitchIndex.compareTo(b.pitchIndex);
    });
    final remaining = <_TabTone>[];
    for (final tone in automatic) {
      final string = _stringOrder
          .where((string) =>
              !reserved[string] && _isPlayable(string, tone.pitch.midiNumber))
          .firstOrNull;
      if (string == null) {
        remaining.add(tone);
        continue;
      }
      placements[tone.voice]![tone.pitchIndex] =
          (string, tone.pitch.midiNumber - _openStrings[string]);
      reserved[string] = true;
    }

    // Keep independently playable voices visible when they must share a
    // string. The renderer gives those fret digits separate positions.
    for (final tone in remaining) {
      final positions = placements[tone.voice]!;
      final used = {for (final (string, _) in positions.nonNulls) string};
      final string = _stringOrder
          .where((string) =>
              !used.contains(string) &&
              _isPlayable(string, tone.pitch.midiNumber))
          .firstOrNull;
      if (string != null) {
        positions[tone.pitchIndex] =
            (string, tone.pitch.midiNumber - _openStrings[string]);
      }
    }
    for (final (:voice, element: _, :end) in column) {
      final positions = placements[voice];
      if (positions == null) continue;
      for (final (string, _) in positions.nonNulls) {
        if (_occupiedUntil[string] < end) _occupiedUntil[string] = end;
      }
    }
    return placements;
  }
}
