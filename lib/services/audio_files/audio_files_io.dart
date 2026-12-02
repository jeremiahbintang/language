import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

const recordingSupported = true;

/// A new file path for recording [index] of session [sessionId].
Future<String> recordingPath(String sessionId, int index) async {
  final dir = Directory(
    '${(await getApplicationDocumentsDirectory()).path}/sprechen/$sessionId',
  );
  await dir.create(recursive: true);
  return '${dir.path}/$index.wav';
}

Future<Uint8List> readRecording(String path) => File(path).readAsBytes();

Future<bool> recordingExists(String path) => File(path).exists();

/// Removes all recordings of a session.
Future<void> deleteRecordings(String sessionId) async {
  final dir = Directory(
    '${(await getApplicationDocumentsDirectory()).path}/sprechen/$sessionId',
  );
  if (await dir.exists()) await dir.delete(recursive: true);
}
