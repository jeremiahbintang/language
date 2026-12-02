import 'dart:convert';

import 'package:http/http.dart' as http;

class GrammarException implements Exception {
  final String message;
  GrammarException(this.message);
  @override
  String toString() => message;
}

/// Explains the grammar of a German sentence via the Google Gemini API
/// (free tier, raw HTTP). Uses the user's own API key from Google AI Studio.
class GrammarService {
  /// "-latest" alias so the app keeps working when Google retires a version.
  /// Flash-Lite has the most generous free-tier daily quota.
  static const defaultModel = 'gemini-flash-lite-latest';

  static const _system = '''
You are a patient German tutor for an English-speaking learner (around A2–B1).
The learner tapped a word while reading and wants to understand it in context.
Answer in English, concise, using Markdown-free plain text with short headings
in CAPS and "-" bullets. Cover:
WORD: the base form (with article and plural for nouns; infinitive and
principal parts for verbs), and its exact form here (case, number, gender,
person, tense, mood, as relevant) and why it has that form.
MEANING: what it means in this sentence.
SENTENCE: a natural English translation.
GRAMMAR: the structure — verb position, separable verbs, cases triggered by
prepositions or verbs, subordinate clauses, word order, idioms. Only what is
actually present; keep it short.
If the text uses older spelling (e.g. "daß", "Thür"), mention the modern spelling.''';

  Future<String> explain({
    required String apiKey,
    required String word,
    required String sentence,
    String model = defaultModel,
  }) async {
    final http.Response res;
    try {
      res = await http.post(
        Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/'
          '${Uri.encodeComponent(model)}:generateContent',
        ),
        headers: {'content-type': 'application/json', 'x-goog-api-key': apiKey},
        body: jsonEncode({
          'system_instruction': {
            'parts': [
              {'text': _system},
            ],
          },
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': 'Sentence: $sentence\nTapped word: $word'},
              ],
            },
          ],
          'generationConfig': {'maxOutputTokens': 4096, 'temperature': 0.3},
        }),
      );
    } catch (e) {
      throw GrammarException('Network error: $e');
    }

    final Map<String, dynamic> body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw GrammarException('Gemini API error: HTTP ${res.statusCode}');
    }
    if (res.statusCode != 200) {
      final msg = body['error']?['message'] ?? 'HTTP ${res.statusCode}';
      throw GrammarException(switch (res.statusCode) {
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
      throw GrammarException('Gemini declined to answer this one ($blocked).');
    }
    final candidates = (body['candidates'] as List?) ?? const [];
    if (candidates.isEmpty) {
      throw GrammarException('Empty response from Gemini.');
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
    if (text.isEmpty) {
      final reason = first['finishReason'];
      throw GrammarException(
        reason == 'SAFETY'
            ? 'Gemini declined to answer this one.'
            : 'Empty response from Gemini${reason != null ? ' ($reason)' : ''}.',
      );
    }
    return text;
  }
}
