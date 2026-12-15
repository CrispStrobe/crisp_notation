import '../theory/fraction.dart';

/// Whether a spine uses kern or the extended kern encoding.
bool isKernSpine(String token) =>
    token == '**kern' || token.startsWith('**ekern');

/// Tracks the time of each Humdrum record, including notes in other spines.
class KernRhythm {
  var _time = Fraction.zero;

  /// The current position, in whole notes.
  Fraction get time => _time;
  var _spines = <({String type, Fraction end})>[];

  /// Whether this column on the current record belongs to a kern spine.
  bool isKernAt(int column) =>
      column < _spines.length && isKernSpine(_spines[column].type);

  /// The writer can align a record using the end of the preceding note in
  /// each participating voice. Voices without another note may end early.
  bool alignWrittenRow(List<String> cells) {
    final before = time;
    final closesBar = cells.first.startsWith('=');
    for (var c = 0; c < cells.length && c < _spines.length; c++) {
      if (!isKernAt(c) || (!closesBar && cells[c].startsWith('.'))) continue;
      if (time < _spines[c].end) _time = _spines[c].end;
    }
    return time != before;
  }

  /// Returns whether this record advanced the clock.
  bool advance(List<String> cells) {
    final first = cells.first;
    if (first.isEmpty || first.startsWith('!') || first.startsWith('=')) {
      return false;
    }
    if (first.startsWith('*')) {
      if (cells.every((cell) => cell.startsWith('**'))) {
        _spines = [for (final cell in cells) (type: cell, end: time)];
      } else if (cells.length == _spines.length) {
        _manipulate(cells);
      }
      return false;
    }

    final before = time;
    if (_spines.firstOrNull?.type == '**recip') {
      _time += _kernDuration(first) ?? Fraction.zero;
      return time != before;
    }

    var hasTimedToken = false;
    for (var c = 0; c < cells.length && c < _spines.length; c++) {
      final spine = _spines[c];
      if (!isKernAt(c) && spine.type != '**recip') continue;
      final duration = _kernDuration(cells[c]);
      if (duration == null) continue;
      _spines[c] = (type: spine.type, end: time + duration);
      hasTimedToken = true;
    }
    if (hasTimedToken) {
      Fraction? next;
      for (final spine in _spines) {
        if (time < spine.end && (next == null || spine.end < next)) {
          next = spine.end;
        }
      }
      _time = next ?? time;
    }
    return time != before;
  }

  void _manipulate(List<String> cells) {
    if (!cells.any((cell) => cell == '*^' || cell == '*v' || cell == '*-')) {
      return;
    }
    final next = <({String type, Fraction end})>[];
    for (var c = 0; c < cells.length; c++) {
      final spine = _spines[c];
      switch (cells[c]) {
        case '*^':
          next.addAll([spine, spine]);
        case '*v':
          var end = spine.end;
          while (c + 1 < cells.length && cells[c + 1] == '*v') {
            c++;
            if (end < _spines[c].end) end = _spines[c].end;
          }
          next.add((type: spine.type, end: end));
        case '*-':
          break;
        default:
          next.add(spine);
      }
    }
    _spines = next;
  }
}

final _reciprocal = RegExp(r'(\d+)(?:%(\d+))?(\.*)');

Fraction? _kernDuration(String cell) {
  if (cell.startsWith('.') || cell.contains('q')) return null;
  final match = _reciprocal.firstMatch(cell.split(' ').first);
  if (match == null) return null;
  final digits = match[1]!;
  final denominator = int.tryParse(digits);
  final numerator = int.tryParse(match[2] ?? '1');
  if (denominator == null || numerator == null || numerator <= 0) return null;
  var duration = denominator == 0
      ? Fraction(1 << digits.length.clamp(1, 3), 1)
      : Fraction(numerator, denominator);
  var dot = duration;
  for (var i = 0; i < match[3]!.length; i++) {
    dot *= Fraction(1, 2);
    duration += dot;
  }
  return duration;
}
