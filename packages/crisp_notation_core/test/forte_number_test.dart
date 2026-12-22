import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  test('famous set classes (anchors)', () {
    expect(forteNumber({0, 3, 7}), '3-11'); // minor triad
    expect(forteNumber({0, 4, 7}), '3-11'); // major triad = same class
    expect(forteNumber({0, 4, 8}), '3-12'); // augmented triad
    expect(forteNumber({0, 3, 6}), '3-10'); // diminished triad
    expect(forteNumber({0, 4, 7, 10}), '4-27'); // dominant seventh
    expect(forteNumber({0, 3, 6, 9}), '4-28'); // fully-diminished seventh
    expect(forteNumber({0, 1, 4, 6}), '4-Z15');
    expect(forteNumber({0, 1, 3, 7}), '4-Z29');
    expect(forteNumber({0, 2, 4, 7, 9}), '5-35'); // pentatonic
    expect(forteNumber({0, 2, 4, 6, 8}), '5-33'); // whole-tone pentad
    // Derived from complements (Forte's shared-ordinal convention):
    expect(forteNumber({0, 2, 4, 5, 7, 9, 11}), '7-35'); // major scale
    expect(forteNumber({0, 1, 3, 4, 6, 7, 9, 10}), '8-28'); // octatonic
    expect(forteNumber({0, 2, 4, 6, 8, 10}), '6-35'); // whole-tone scale
    expect(forteNumber({0, 6}), '2-6'); // tritone
    expect(forteNumber({0}), '1-1');
    expect(forteNumber(const <int>{}), isNull);
  });

  test('completeness: every catalogued set class has a number; counts match',
      () {
    final byCard = <int, Set<String>>{};
    for (var mask = 1; mask < (1 << 12); mask++) {
      final pcs = {
        for (var i = 0; i < 12; i++)
          if (mask & (1 << i) != 0) i,
      };
      final card = pcs.length;
      final number = forteNumber(pcs);
      expect(number, isNotNull,
          reason: 'no Forte number for prime ${primeForm(pcs)} (card $card)');
      (byCard[card] ??= <String>{}).add(number!);
    }
    // Forte's count of distinct set classes per cardinality.
    const counts = {
      1: 1,
      2: 6,
      3: 12,
      4: 29,
      5: 38,
      6: 50,
      7: 38,
      8: 29,
      9: 12,
      10: 6,
      11: 1,
      12: 1,
    };
    counts.forEach((card, n) {
      expect(byCard[card]!.length, n, reason: 'cardinality $card class count');
    });
  });

  test('hexachords (anchors)', () {
    expect(forteNumber({0, 1, 2, 3, 4, 5}), '6-1'); // chromatic hexachord
    expect(forteNumber({0, 1, 4, 5, 8, 9}), '6-20'); // hexatonic
    expect(forteNumber({0, 2, 4, 5, 7, 9}), '6-32'); // diatonic hexachord
    expect(forteNumber({0, 1, 4, 6, 7, 10}), '6-30'); // Petrushka chord
    expect(forteNumber({0, 2, 4, 6, 9, 10}), '6-34'); // mystic chord
    expect(forteNumber({0, 1, 2, 4, 7, 8}), '6-Z17'); // all-trichord
    expect(forteNumber({0, 1, 2, 5, 6, 9}), '6-Z44'); // Schoenberg hexachord
    // Written in Forte's table as 013689 and 013589.
    expect(forteNumber({0, 1, 3, 6, 8, 9}), '6-Z29');
    expect(forteNumber({0, 1, 3, 5, 8, 9}), '6-31');
  });

  test('hexachord Z-pairs share a vector and complement each other', () {
    final full = {for (var i = 0; i < 12; i++) i};
    final byNumber = <String, Set<int>>{};
    for (var mask = 1; mask < (1 << 12); mask++) {
      final pcs = {
        for (var i = 0; i < 12; i++)
          if (mask & (1 << i) != 0) i,
      };
      if (pcs.length == 6) byNumber.putIfAbsent(forteNumber(pcs)!, () => pcs);
    }
    for (final MapEntry(key: number, value: pcs) in byNumber.entries) {
      final complement = forteNumber(full.difference(pcs))!;
      final vector = intervalClassVector(pcs);
      if (number.contains('Z')) {
        // 6-Z3/6-Z36 … 6-Z29/6-Z50: the complement is the Z partner.
        expect(complement, isNot(number));
        expect(complement, contains('Z'));
        expect(intervalClassVector(byNumber[complement]!), vector);
        expect(zRelated(pcs, byNumber[complement]!), isTrue);
      } else {
        // A non-Z hexachord's complement is in its own class, and no other
        // hexachord class has its vector.
        expect(complement, number);
        for (final MapEntry(key: other, value: set) in byNumber.entries) {
          if (other != number) {
            expect(intervalClassVector(set), isNot(vector), reason: other);
          }
        }
      }
    }
  });
}
