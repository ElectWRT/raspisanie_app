/// Stable names keep a user's database attached to the same web origin.
const webDatabaseName = 'raspisanie';
const sqlite3WasmAsset = 'sqlite3.wasm';
const driftWorkerAsset = 'drift_worker.js';

void requirePersistentWebStorage(bool isPersistent) {
  if (!isPersistent) {
    throw StateError(
      'This browser could not open persistent storage for the schedule '
      'database. No in-memory database was opened, so schedule data will '
      'not be lost silently. Check site storage permissions and reload.',
    );
  }
}
