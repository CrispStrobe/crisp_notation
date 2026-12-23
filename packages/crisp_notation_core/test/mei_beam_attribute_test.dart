// MEI can state a beam on its notes instead of with a `<beam>` element:
// `@beam="i"` opens it, `"m"` continues and `"t"` ends it, a number naming
// the level (`i1`, `i2` for a beam nested in it).

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

String _mei(String layer) => '''<?xml version="1.0" encoding="UTF-8"?>
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
<music><body><mdiv><score>
<scoreDef meter.count="2" meter.unit="4"><staffGrp>
<staffDef n="1" lines="5" clef.shape="G" clef.line="2"/></staffGrp></scoreDef>
<section><measure n="1"><staff n="1"><layer n="1">
$layer
</layer></staff></measure></section>
</score></mdiv></body></music></mei>''';

void main() {
  test('beam attributes group their notes', () {
    final s = scoreFromMei(_mei('''
<note pname="c" oct="5" dur="8" beam="i"/>
<note pname="d" oct="5" dur="8" beam="t"/>
<note pname="e" oct="5" dur="16" beam="i1"/>
<chord dur="16" beam="m1"><note pname="f" oct="5"/><note pname="a" oct="5"/></chord>
<note pname="g" oct="5" dur="16" beam="m1"/>
<note pname="a" oct="5" dur="16" beam="t1"/>'''));
    final ids = [for (final e in s.measures.single.elements) e.id!];
    expect(s.beamSpans, [BeamSpan(ids[0], ids[1]), BeamSpan(ids[2], ids[5])]);
    expect(s.beamsExplicit, isTrue);
  });

  test('only the outer level makes a group', () {
    final s = scoreFromMei(_mei('''
<note pname="c" oct="5" dur="16" beam="i1 i2"/>
<note pname="d" oct="5" dur="16" beam="m1 t2"/>
<note pname="e" oct="5" dur="8" beam="t1"/>
<note pname="f" oct="5" dur="4"/>'''));
    final ids = [for (final e in s.measures.single.elements) e.id!];
    expect(s.beamSpans, [BeamSpan(ids[0], ids[2])]);
  });
}
