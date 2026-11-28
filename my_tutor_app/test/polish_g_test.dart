import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/widgets/common.dart';

// Round G polish: number ranges stay on one line.
void main() {
  test('number ranges are glued together', () {
    expect(keepRangesTogether('تمارين 1–5.'), 'تمارين 1⁠–⁠5.');
    expect(keepRangesTogether('pages 3 - 4'), 'pages 3⁠-⁠4');
    expect(keepRangesTogether('الدرجة ١٠/١٢'), 'الدرجة ١٠⁠/⁠١٢');
    expect(keepRangesTogether('no range - here'), 'no range - here');
    expect(keepRangesTogether(''), '');
  });
}
