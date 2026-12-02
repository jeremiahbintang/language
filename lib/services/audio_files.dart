/// Where Sprechen recordings live. Recording needs the Android app; on the
/// web these helpers report that it isn't supported.
library;

export 'audio_files/audio_files_stub.dart'
    if (dart.library.io) 'audio_files/audio_files_io.dart';
