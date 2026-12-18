import 'package:flutter_test/flutter_test.dart';
import 'package:LenOS/fs/record_codec.dart';
import 'package:LenOS/headspace.dart';

void main() {
  String kind(String name, String text) =>
      RecordCodec.describe(RecordCodec.fromText(name, text));

  test('LenOS files are named by the type they import', () {
    expect(kind('a.len', 'mixin LenOS-DEVICE\nimport.LenOS:Program\n{\n}'),
        'Program');
    expect(kind('b.len', '// note\nmixin LenOS-DEVICE\nimport.LenOS:package {'),
        'Package');
  });

  test('a Text record gets the same names as a .len file', () {
    expect(kind('a.txt', 'mixin LenOS-DEVICE\nimport.LenOS: Program'),
        'Program');
    expect(kind('a.txt', 'hello'), 'LenOS');
  });

  test('the type is found only within the first 4 lines', () {
    expect(kind('a.len', '// one\n// two\n\nimport.LenOS:Program'), 'Program');
    expect(kind('a.len', '1\n2\n3\n4\nimport.LenOS:Program'), 'LenOS');
  });

  test('without a header it is a plain LenOS file', () {
    expect(kind('a.len', 'hello'), 'LenOS');
  });

  test('Headspace and other types keep their names', () {
    final h = Headspace(name: 'A', traits: ['x', 'y', 'z']).toRecord();
    expect(RecordCodec.describe(h), 'Headspace');
    expect(kind('a.json', '{}'), '.json file');
  });
}
