import 'package:flutter_test/flutter_test.dart';

import '../../tool/gen_tokens.dart';

void main() {
  test('the web CSS hex is upper case whatever case the tokens hold', () {
    expect(cssHex('#ffffff'), '#FFFFFF');
    expect(cssHex('#0e1220a6'), '#0E1220A6');
    expect(cssHex('#242B3B'), '#242B3B');
  });
}
