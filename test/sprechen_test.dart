import 'dart:convert';
import 'dart:typed_data';

import 'package:deutsch_lesen/screens/sprechen_feedback_screen.dart';
import 'package:deutsch_lesen/screens/sprechen_screen.dart';
import 'package:deutsch_lesen/services/exam_models.dart';
import 'package:deutsch_lesen/services/gemini_client.dart';
import 'package:deutsch_lesen/services/sprechen_models.dart';
import 'package:deutsch_lesen/services/sprechen_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _planen = SprechenTask(
  type: SprechenType.planen,
  topic: 'Abschiedsfeier',
  situation: 'Sie möchten eine Abschiedsfeier für Ihre Chefin planen.',
  points: ['Wann?', 'Wo?', 'Essen?', 'Wer kauft ein?'],
  partnerName: 'Lena',
  partnerOpening: 'Hallo! Wollen wir die Feier planen?',
);

const _praes = SprechenTask(
  type: SprechenType.praesentation,
  topic: 'Smartphones',
  situation: 'Sollten Kinder ein Smartphone haben?',
  points: ['Thema', 'Erfahrung', 'Heimatland', 'Vor- und Nachteile', 'Ende'],
);

/// Fake recordings: the path's bytes are the path itself.
Future<Uint8List> _read(String path) async =>
    Uint8List.fromList(utf8.encode('audio:$path'));

/// A Gemini mock answering every request with [answer] (as JSON text).
http.Client _gemini(
  Map<String, dynamic> answer, {
  void Function(Map<String, dynamic> body)? onRequest,
}) => MockClient((req) async {
  onRequest?.call(jsonDecode(req.body) as Map<String, dynamic>);
  return http.Response.bytes(
    utf8.encode(
      jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': jsonEncode(answer)},
              ],
            },
            'finishReason': 'STOP',
          },
        ],
      }),
    ),
    200,
  );
});

SprechenService _service(
  Map<String, dynamic> answer, {
  void Function(Map<String, dynamic> body)? onRequest,
}) => SprechenService(
  gemini: GeminiClient(httpClient: _gemini(answer, onRequest: onRequest)),
  read: _read,
);

List<Map<String, dynamic>> _parts(Map<String, dynamic> body) =>
    (body['contents'][0]['parts'] as List).cast<Map<String, dynamic>>();

Map<String, dynamic> _marking({List<String> transcripts = const []}) => {
  'transcripts': transcripts,
  'parts': [
    {
      'teil': 3,
      'criteria': [
        {'key': 'erfuellung', 'band': 'A', 'comment': 'Answered well.'},
      ],
    },
    {
      'teil': 2,
      'criteria': [
        for (final k in schreibenCriteria.keys)
          {'key': k, 'band': 'B', 'comment': 'ok'},
      ],
    },
    {'teil': 1, 'criteria': []}, // not asked for: ignored
  ],
  'aussprache': {'band': 'B', 'comment': 'Clear.'},
  'summary': 'Good structure.',
  'mistakes': [
    {
      'original': 'Ich habe gegeht.',
      'correction': 'Ich bin gegangen.',
      'explanation': 'gehen takes sein.',
      'category': 'Verbform',
      'cardFront': 'Ich ___ gegangen.',
      'cardAnswer': 'bin',
    },
  ],
  'betterPhrases': ['Statt »sehr gut« besser: »hervorragend«'],
};

void main() {
  group('generateTask', () {
    test('Teil 1 needs a partner opening line', () async {
      final ok = await _service({
        'topic': 'Feier',
        'situation': 'Sie möchten …',
        'points': ['Wann?', 'Wo?', 'Was?', 'Wer?'],
        'partnerName': 'Lena',
        'partnerOpening': 'Hallo!',
      }).generateTask(apiKey: 'K', model: 'lite', type: SprechenType.planen);
      expect(ok.type, SprechenType.planen);
      expect(ok.partnerOpening, 'Hallo!');

      expect(
        () => _service({
          'topic': 'Feier',
          'situation': 'Sie möchten …',
          'points': ['Wann?', 'Wo?', 'Was?', 'Wer?'],
        }).generateTask(apiKey: 'K', model: 'lite', type: SprechenType.planen),
        throwsA(isA<GeminiException>()),
      );
    });
  });

  test('examinerQuestion sends the recording as audio', () async {
    late Map<String, dynamic> body;
    final r =
        await _service({
          'transcript': 'Heute spreche ich über Smartphones.',
          'question': 'Wie alt waren Sie bei Ihrem ersten Handy?',
        }, onRequest: (b) => body = b).examinerQuestion(
          apiKey: 'K',
          model: 'lite',
          task: _praes,
          presentationPath: '/rec/0.wav',
        );
    expect(r.question, startsWith('Wie alt'));
    expect(r.transcript, contains('Smartphones'));
    final audio = _parts(body).firstWhere((p) => p.containsKey('inline_data'));
    expect(audio['inline_data']['mime_type'], 'audio/wav');
    expect(
      utf8.decode(base64Decode(audio['inline_data']['data'] as String)),
      'audio:/rec/0.wav',
    );
  });

  test(
    'partnerTurn sends the history and closes after the last turn',
    () async {
      late Map<String, dynamic> body;
      final r =
          await _service({
            'transcript': 'Am Freitag?',
            'reply': 'Super, Freitag passt!',
            'finished': false,
          }, onRequest: (b) => body = b).partnerTurn(
            apiKey: 'K',
            model: 'lite',
            task: _planen,
            history: const [
              SpeechTurn(
                Speaker.partner,
                'Hallo! Wollen wir die Feier planen?',
              ),
            ],
            turnPath: '/rec/1.wav',
            userTurnNumber: SprechenService.maxUserTurns,
          );
      expect(r.reply, 'Super, Freitag passt!');
      expect(r.finished, isTrue, reason: 'last allowed turn ends the dialogue');
      final prompt = _parts(body).first['text'] as String;
      expect(prompt, contains('You: Hallo! Wollen wir die Feier planen?'));
      expect(prompt, contains('last turn'));
      final system = body['system_instruction']['parts'][0]['text'] as String;
      expect(system, contains('Lena'));
      expect(system, contains('Wann? / Wo?'));
    },
  );

  group('mark', () {
    final session = SprechenSession(
      id: 's1',
      task: _praes,
      started: DateTime(2026, 12, 2),
      finished: true,
      turns: const [
        SpeechTurn(Speaker.user, 'old transcript', audioPath: '/rec/0.wav'),
        SpeechTurn(Speaker.examiner, 'Wie alt waren Sie?'),
        SpeechTurn(Speaker.user, '', audioPath: '/rec/2.wav'),
      ],
    );

    test('sends every recording and the examiner line', () async {
      late Map<String, dynamic> body;
      final marked = await _service(
        _marking(transcripts: ['Heute spreche ich …', 'Ich war zwölf.']),
        onRequest: (b) => body = b,
      ).mark(apiKey: 'K', model: 'flash', session: session);

      final parts = _parts(body);
      expect(parts.where((p) => p.containsKey('inline_data')), hasLength(2));
      final prompt = parts.first['text'] as String;
      expect(prompt, contains('Examiner: Wie alt waren Sie?'));
      expect(prompt, contains('Teil 2, Teil 3'));

      expect(marked.turns[0].text, 'Heute spreche ich …');
      expect(marked.turns[2].text, 'Ich war zwölf.');
      expect(marked.marked, isTrue);
    });

    test('parts in exam order, missing criteria count as E', () {
      final m = SprechenService.applyMarking(
        session,
        _marking(),
        model: 'flash',
      );
      final f = m.feedback!;
      expect(f.parts.map((p) => p.teil), [2, 3]);
      // Teil 2: all B → 30/40. Teil 3: A + three E → 0.25 × 16 = 4.
      expect(f.parts[0].points, 30);
      expect(f.parts[1].points, 4);
      // Aussprache B → 12/16. Total 46/72.
      expect(f.points, 46);
      expect(f.maxPoints, 72);
      // Transcripts missing: keep what was there.
      expect(m.turns[0].text, 'old transcript');
    });
  });

  test('SprechenSession JSON round trip', () {
    final s = SprechenService.applyMarking(
      SprechenSession(
        id: 'x',
        task: _praes,
        started: DateTime(2026),
        turns: const [
          SpeechTurn(
            Speaker.user,
            'Hallo',
            audioPath: '/a.wav',
            duration: Duration(seconds: 95),
          ),
        ],
      ),
      _marking(),
      model: 'm',
    );
    final back = SprechenSession.fromJson(
      jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
    );
    expect(back.turns.single.duration, const Duration(seconds: 95));
    expect(back.feedback!.points, s.feedback!.points);
    expect(back.feedback!.mistakes.single.cardAnswer, 'bin');
    expect(back.feedback!.aussprache.name, 'Aussprache');
  });

  testWidgets('Teil 1 screen shows the partner and the record button', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(
      MaterialApp(
        home: SprechenScreen(
          session: SprechenSession(
            id: 'w',
            task: _planen,
            started: DateTime(2026),
            turns: const [
              SpeechTurn(
                Speaker.partner,
                'Hallo! Wollen wir die Feier planen?',
              ),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Hallo! Wollen wir die Feier planen?'), findsOneWidget);
    expect(find.text('Antworten'), findsOneWidget);
    expect(find.text('Wann?'), findsOneWidget);
  });

  testWidgets('feedback screen shows parts, Aussprache and phrases', (t) async {
    SharedPreferences.setMockInitialValues({});
    final s = SprechenService.applyMarking(
      SprechenSession(
        id: 'f',
        task: _praes,
        started: DateTime(2026),
        finished: true,
        turns: const [
          SpeechTurn(Speaker.user, 'Hallo', audioPath: '/a.wav'),
          SpeechTurn(Speaker.examiner, 'Frage?'),
          SpeechTurn(Speaker.user, 'Antwort', audioPath: '/b.wav'),
        ],
      ),
      _marking(),
      model: 'm',
    );
    await t.pumpWidget(MaterialApp(home: SprechenFeedbackScreen(session: s)));
    await t.pumpAndSettle();
    expect(find.text('≈ 46 / 72 Punkte'), findsOneWidget);
    expect(find.text('Teil 2 · ≈ 30/40'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Aussprache'), 200);
    expect(find.text('Aussprache'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Als Karte lernen'), 200);
    await t.tap(find.text('Als Karte lernen'));
    await t.pumpAndSettle();
    expect(find.text('Karte gespeichert'), findsOneWidget);
  });
}
