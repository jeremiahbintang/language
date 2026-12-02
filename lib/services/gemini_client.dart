import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// A recording sent along with the prompt, introduced by [label].
class GeminiAudio {
  final String label;
  final String mimeType;
  final Uint8List bytes;
  const GeminiAudio(this.label, this.bytes, {this.mimeType = 'audio/wav'});
}

class GeminiException implements Exception {
  final String message;
  GeminiException(this.message);
  @override
  String toString() => message;
}

/// Minimal client for the Google Gemini API (free tier, raw HTTP). Uses the
/// user's own API key from Google AI Studio.
class GeminiClient {
  /// Cheap model with the biggest free daily quota: word explanations and
  /// generating exam tasks. "-latest" so retired versions don't break the app.
  static const defaultModel = 'gemini-flash-lite-latest';

  /// Stronger model for marking texts (smaller free quota).
  static const markingModel = 'gemini-flash-latest';

  final http.Client? _http;
  GeminiClient({http.Client? httpClient}) : _http = httpClient;

  /// Returns the model's text answer. With [responseSchema] (Gemini's
  /// OpenAPI-style schema) the answer is JSON matching it.
  Future<String> generate({
    required String apiKey,
    required String model,
    required String system,
    required String prompt,
    Map<String, dynamic>? responseSchema,
    List<GeminiAudio> audio = const [],
    int maxOutputTokens = 4096,
    double temperature = 0.3,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/'
      '${Uri.encodeComponent(model)}:generateContent',
    );
    final headers = {
      'content-type': 'application/json',
      'x-goog-api-key': apiKey,
    };
    final body = jsonEncode({
      'system_instruction': {
        'parts': [
          {'text': system},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': prompt},
            for (final a in audio) ...[
              {'text': a.label},
              {
                'inline_data': {
                  'mime_type': a.mimeType,
                  'data': base64Encode(a.bytes),
                },
              },
            ],
          ],
        },
      ],
      'generationConfig': {
        'maxOutputTokens': maxOutputTokens,
        'temperature': temperature,
        if (responseSchema != null) ...{
          'responseMimeType': 'application/json',
          'responseSchema': responseSchema,
        },
      },
    });

    final http.Response res;
    try {
      final c = _http;
      res =
          await (c != null
                  ? c.post(uri, headers: headers, body: body)
                  : http.post(uri, headers: headers, body: body))
              .timeout(Duration(seconds: audio.isEmpty ? 90 : 180));
    } catch (e) {
      throw GeminiException('Network error: $e');
    }
    return parseResponse(res.statusCode, utf8.decode(res.bodyBytes), model);
  }

  /// Extracts the answer text from a generateContent response, or throws a
  /// [GeminiException] with a message suitable for the UI.
  static String parseResponse(int status, String rawBody, String model) {
    final Map<String, dynamic> body;
    try {
      body = jsonDecode(rawBody) as Map<String, dynamic>;
    } catch (_) {
      throw GeminiException('Gemini API error: HTTP $status');
    }
    if (status != 200) {
      final msg = body['error']?['message'] ?? 'HTTP $status';
      throw GeminiException(switch (status) {
        400 when '$msg'.contains('API key') =>
          'Invalid API key. Check it in Settings.',
        401 || 403 => 'Invalid API key. Check it in Settings.',
        404 => 'Model "$model" not found. Check the model name in Settings.',
        429 =>
          'Free-tier limit reached — wait a minute (or until tomorrow '
              'if the daily quota is used up).',
        _ => 'Gemini API error: $msg',
      });
    }

    final blocked = body['promptFeedback']?['blockReason'];
    if (blocked != null) {
      throw GeminiException('Gemini declined to answer this one ($blocked).');
    }
    final candidates = (body['candidates'] as List?) ?? const [];
    if (candidates.isEmpty) {
      throw GeminiException('Empty response from Gemini.');
    }
    final first = candidates.first as Map<String, dynamic>;
    final parts = (first['content']?['parts'] as List?) ?? const [];
    final text = parts
        .cast<Map<String, dynamic>>()
        // Skip thought summaries if a thinking model returns them.
        .where((p) => p['thought'] != true && p['text'] is String)
        .map((p) => p['text'] as String)
        .join()
        .trim();
    final reason = first['finishReason'];
    if (text.isEmpty) {
      throw GeminiException(
        reason == 'SAFETY'
            ? 'Gemini declined to answer this one.'
            : 'Empty response from Gemini${reason != null ? ' ($reason)' : ''}.',
      );
    }
    if (reason == 'MAX_TOKENS') {
      throw GeminiException('Gemini\'s answer was cut off — try again.');
    }
    return text;
  }

  /// Decodes a JSON answer, tolerating a ```json fence around it.
  static Map<String, dynamic> decodeJson(String text) {
    var t = text.trim();
    if (t.startsWith('```')) {
      t = t.replaceFirst(RegExp(r'^```(?:json)?\s*'), '');
      t = t.replaceFirst(RegExp(r'\s*```$'), '');
    }
    try {
      return jsonDecode(t) as Map<String, dynamic>;
    } catch (_) {
      throw GeminiException('Gemini sent an unreadable answer — try again.');
    }
  }
}
