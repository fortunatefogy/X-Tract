import 'package:flutter_test/flutter_test.dart';
import 'package:linky/services/media_editor_service.dart';

void main() {
  test('validates trim ranges', () {
    expect(
      MediaEditorService.validateTrim(
        start: const Duration(seconds: 2),
        end: const Duration(seconds: 5),
      ),
      isNull,
    );
    expect(
      MediaEditorService.validateTrim(
        start: const Duration(seconds: -1),
        end: const Duration(seconds: 5),
      ),
      isNotNull,
    );
    expect(
      MediaEditorService.validateTrim(
        start: const Duration(seconds: 5),
        end: const Duration(seconds: 5),
      ),
      isNotNull,
    );
    expect(
      MediaEditorService.validateTrim(
        start: const Duration(seconds: 2),
        end: const Duration(milliseconds: 2500),
      ),
      isNotNull,
    );
    expect(
      MediaEditorService.validateTrim(
        start: const Duration(seconds: 5),
        end: const Duration(seconds: 9),
        duration: const Duration(seconds: 8),
      ),
      isNotNull,
    );
  });
}
