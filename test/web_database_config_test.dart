import 'package:flutter_test/flutter_test.dart';
import 'package:raspisanie_app/core/database/web_database_config.dart';

void main() {
  test('web database assets use stable same-origin names', () {
    expect(webDatabaseName, 'raspisanie');
    expect(sqlite3WasmAsset, 'sqlite3.wasm');
    expect(driftWorkerAsset, 'drift_worker.js');
  });

  test('web storage rejects the non-persistent in-memory fallback', () {
    expect(
        () => requirePersistentWebStorage(false), throwsA(isA<StateError>()));
  });
}
