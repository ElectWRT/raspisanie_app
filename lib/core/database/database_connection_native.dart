import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

LazyDatabase openDatabaseConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'raspisanie.sqlite'));

    // Keep NativeDatabase in the foreground isolate. createInBackground has
    // failed to start reliably on some of this app's target devices.
    return NativeDatabase(file);
  });
}
