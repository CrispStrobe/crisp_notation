/// The diatonic (church) modes and scale brightness. Pure theory.
library;

/// The seven diatonic modes, brightest first: each is the one before it with
/// one degree lowered by a semitone (Lydian's ♯4 lowered gives Ionian, its 7th
/// lowered Mixolydian, and so on down to Locrian).
enum DiatonicMode {
  /// Lydian: major with a raised 4th.
  lydian([0, 2, 4, 6, 7, 9, 11]),

  /// Ionian: the major scale.
  ionian([0, 2, 4, 5, 7, 9, 11]),

  /// Mixolydian: major with a lowered 7th.
  mixolydian([0, 2, 4, 5, 7, 9, 10]),

  /// Dorian: minor with a raised 6th.
  dorian([0, 2, 3, 5, 7, 9, 10]),

  /// Aeolian: the natural minor scale.
  aeolian([0, 2, 3, 5, 7, 8, 10]),

  /// Phrygian: minor with a lowered 2nd.
  phrygian([0, 1, 3, 5, 7, 8, 10]),

  /// Locrian: Phrygian with a lowered 5th.
  locrian([0, 1, 3, 5, 6, 8, 10]);

  const DiatonicMode(this.semitoneOffsets);

  /// The degrees' semitones above the tonic, ascending.
  final List<int> semitoneOffsets;

  /// [scaleBrightness] of the mode: 39 for Lydian down to 33 for Locrian, one
  /// step per lowered degree.
  int get brightness => scaleBrightness(semitoneOffsets);

  /// The mode whose degrees are [offsets] (semitones above the tonic, in any
  /// order, octaves folded), or null when they are not a diatonic mode.
  static DiatonicMode? of(Iterable<int> offsets) {
    final set = {for (final o in offsets) o % 12};
    for (final mode in DiatonicMode.values) {
      if (set.length == 7 && mode.semitoneOffsets.every(set.contains)) {
        return mode;
      }
    }
    return null;
  }
}

/// How bright a scale is: the sum of its degrees' semitones above the tonic
/// (octaves folded, each degree once). Raising a degree brightens it by one,
/// so it orders scales of the same size from bright to dark — the diatonic
/// modes from Lydian (39) to Locrian (33), with harmonic minor (36) level
/// with Dorian and melodic minor (37) with Mixolydian.
int scaleBrightness(Iterable<int> semitoneOffsets) =>
    {for (final o in semitoneOffsets) o % 12}.fold(0, (sum, o) => sum + o);
