import 'package:auraaq/features/backup/backup_service.dart' show mergePref;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('restoring a backup joins settings with what the device has', () {
    expect(mergePref(null, 'x'), 'x');
    expect(mergePref('mine', 'theirs'), 'mine');
    expect(mergePref('{"a":1}', '{"a":2,"b":3}'), '{"a":1,"b":3}');
    expect(
      mergePref('[{"s":1,"a":1,"n":"mine"}]', '[{"s":1,"a":1,"n":"old"},{"s":2,"a":5}]'),
      '[{"s":1,"a":1,"n":"mine"},{"s":2,"a":5}]',
    );
  });
}
