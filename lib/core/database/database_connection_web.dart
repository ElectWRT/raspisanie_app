import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';

import 'web_database_config.dart';

DatabaseConnection openDatabaseConnection() =>
    DatabaseConnection.delayed(_openPersistentDatabase());

Future<DatabaseConnection> _openPersistentDatabase() async {
  final result = await WasmDatabase.open(
    databaseName: webDatabaseName,
    sqlite3Uri: Uri.parse(sqlite3WasmAsset),
    driftWorkerUri: Uri.parse(driftWorkerAsset),
  );

  if (result.chosenImplementation == WasmStorageImplementation.inMemory) {
    await result.resolvedExecutor.close();
    requirePersistentWebStorage(false);
  }

  return result.resolvedExecutor;
}
