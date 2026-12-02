import 'dart:typed_data';

const recordingSupported = false;

Future<String> recordingPath(String sessionId, int index) =>
    throw UnsupportedError('Recording needs the Android app.');

Future<Uint8List> readRecording(String path) =>
    throw UnsupportedError('Recording needs the Android app.');

Future<bool> recordingExists(String path) async => false;

Future<void> deleteRecordings(String sessionId) async {}
