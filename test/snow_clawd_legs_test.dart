import 'package:flutter_test/flutter_test.dart';
import 'package:snow_playground/snow_playground.dart';

void main() {
  test(
    'all four crab legs have identical eight-pixel length in all gait poses',
    () {
      for (var frame = 0; frame < 12; frame++) {
        for (final still in [true, false]) {
          final legs = snowClawdLegs(frame, still: still, rootShift: frame % 3);
          expect(legs, hasLength(4));
          for (final pair in legs) {
            expect(pair, hasLength(2));
            expect(pair.first.top, -8);
            expect(pair.last.bottom, 0);
            expect(pair.first.height + pair.last.height, 8);
            expect(pair.every((r) => r.width == 4), isTrue);
          }
        }
      }
    },
  );
}
