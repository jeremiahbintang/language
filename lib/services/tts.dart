import 'package:flutter_tts/flutter_tts.dart';

/// German text-to-speech through the phone's own TTS engine (free, offline
/// if the German voice is installed).
class GermanTts {
  GermanTts._();
  static final instance = GermanTts._();

  final _tts = FlutterTts();
  Future<bool>? _ready;

  /// Whether a German voice is available; sets it up on first use.
  Future<bool> get ready => _ready ??= _init();

  Future<bool> _init() async {
    try {
      final ok = await _tts.isLanguageAvailable('de-DE');
      if (ok != true) return false;
      await _tts.setLanguage('de-DE');
      await _tts.setSpeechRate(0.45); // a little slower than normal
      await _tts.awaitSpeakCompletion(true);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Speaks [text]; returns false if no German voice is available.
  Future<bool> speak(String text) async {
    if (!await ready) return false;
    await _tts.stop();
    await _tts.speak(text);
    return true;
  }

  Future<void> stop() => _tts.stop();
}
