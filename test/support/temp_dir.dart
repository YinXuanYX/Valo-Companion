import 'dart:io';

/// Deletes a test's temp dir. A provider's background work (e.g. the catalog's patch check) can still hold a
/// file for a moment after the test ends on Windows; the OS cleans temp later, so that is not a test failure.
void deleteTempDir(Directory dir) {
  try {
    dir.deleteSync(recursive: true);
  } on FileSystemException {
    // still in use by a finishing background write
  }
}
