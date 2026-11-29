import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/backup_service.dart';

void main() {
  test('rejects malformed and foreign backups before touching services',
      () async {
    await expectLater(
      BackupService.instance.restoreBackup('not json'),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      BackupService.instance.restoreBackup(jsonEncode({'app': 'other'})),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      BackupService.instance.restoreBackup(
        jsonEncode({'app': 'linky', 'schema': 99}),
      ),
      throwsA(isA<FormatException>()),
    );
  });
}
