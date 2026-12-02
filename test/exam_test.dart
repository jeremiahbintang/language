import 'dart:convert';

import 'package:deutsch_lesen/services/card_store.dart';
import 'package:deutsch_lesen/services/exam_models.dart';
import 'package:deutsch_lesen/services/exam_service.dart';
import 'package:deutsch_lesen/services/exam_store.dart';
import 'package:deutsch_lesen/services/gemini_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _task = SchreibenTask(
  teil: SchreibenTeil.teil1,
  topic: 'Umzug',
  situation: 'Sie sind umgezogen.',
  points: ['Beschreiben Sie die Wohnung.', 'Begründen Sie den Umzug.'],
);

Map<String, dynamic> _geminiBody(String text, {String reason = 'STOP'}) => {
  'candidates': [
    {
      'content': {
        'parts': [
          {'text': text},
        ],
      },
      'finishReason': reason,
    },
  ],
};

void main() {
  group('countWords', () {
    test('ignores punctuation, keeps umlauts and hyphenated words', () {
      expect(countWords(''), 0);
      expect(countWords('Liebe Anna, wie geht’s? – Gut!'), 5);
      expect(countWords('Ich schreibe eine E-Mail über die Prüfung.'), 7);
      expect(countWords('Am 3. Mai'), 3);
    });
  });

  group('Marking', () {
    Marking marking(List<String> bands) => Marking(
      criteria: [
        for (final (i, k) in schreibenCriteria.keys.indexed)
          CriterionResult(k, Band.parse(bands[i]), ''),
      ],
      summary: '',
      correctedText: '',
      mistakes: const [],
      model: 'm',
      markedAt: DateTime(2026),
    );

    test('points are the average band share of the Teil maximum', () {
      final m = marking(['A', 'B', 'B', 'C']); // (1 + .75 + .75 + .5) / 4
      expect(m.fraction, 0.75);
      expect(m.pointsFor(SchreibenTeil.teil1), 30);
      expect(m.pointsFor(SchreibenTeil.teil3), 15);
    });

    test('rounds to half points', () {
      final m = marking(['A', 'A', 'A', 'B']); // 0.9375 × 20 = 18.75
      expect(m.pointsFor(SchreibenTeil.teil3), 19);
      expect(formatPoints(18.5), '18.5');
      expect(formatPoints(19), '19');
    });

    test('parseMarking orders criteria and fills missing ones with E', () {
      final m = ExamService.parseMarking({
        'criteria': [
          {'key': 'strukturen', 'band': 'B', 'comment': 'ok'},
          {'key': 'erfuellung', 'band': 'a', 'comment': 'all points'},
          {'key': 'nonsense', 'band': 'A', 'comment': ''},
        ],
        'summary': 'Good.',
        'correctedText': 'Text.',
        'mistakes': [],
      }, model: 'gemini-x');
      expect(m.criteria.map((c) => c.key), schreibenCriteria.keys);
      expect(m.criteria.map((c) => c.band), [Band.a, Band.e, Band.e, Band.b]);
      expect(m.model, 'gemini-x');
    });

    test('parseMarking rejects an answer without marks', () {
      expect(
        () => ExamService.parseMarking({'criteria': []}, model: 'm'),
        throwsA(isA<GeminiException>()),
      );
    });
  });

  group('Mistake', () {
    const m = Mistake(
      original: 'Ich freue mich über deinen Besuch.',
      correction: 'Ich freue mich auf deinen Besuch.',
      explanation: '"sich freuen auf" = look forward to.',
      category: 'Präposition',
      cardFront: 'Ich freue mich ___ deinen Besuch.',
      cardAnswer: 'auf',
    );

    test('becomes a gap flashcard', () {
      final c = m.toFlashcard(source: 'Schreiben', now: DateTime(2026));
      expect(c.wordType, mistakeWordType);
      expect(c.word, 'Ich freue mich ___ deinen Besuch.');
      expect(c.english, 'auf');
      expect(c.example, contains('über deinen Besuch'));
      expect(c.id, m.cardId);
    });

    test('needs a gap and an answer to be a card', () {
      expect(m.canBeCard, isTrue);
      expect(
        Mistake.fromJson({...m.toJson(), 'cardFront': 'no gap'}).canBeCard,
        isFalse,
      );
      expect(
        Mistake.fromJson({...m.toJson(), 'cardAnswer': ' '}).canBeCard,
        isFalse,
      );
    });

    test('mistake cards are not highlighted while reading', () async {
      SharedPreferences.setMockInitialValues({});
      final store = CardStore();
      await store.add(m.toFlashcard(source: 's'));
      expect(await store.highlightForms(), isEmpty);
    });
  });

  group('SchreibenAttempt', () {
    test('JSON round trip keeps task, text, status and marking', () {
      final a = SchreibenAttempt(
        id: '1',
        task: _task,
        text: 'Liebe Anna',
        status: AttemptStatus.marked,
        started: DateTime(2026, 12, 1, 10),
        updated: DateTime(2026, 12, 1, 10, 20),
        timed: true,
        marking: Marking(
          criteria: const [CriterionResult('erfuellung', Band.b, 'ok')],
          summary: 's',
          correctedText: 'c',
          mistakes: const [],
          model: 'm',
          markedAt: DateTime(2026, 12, 1, 10, 21),
        ),
      );
      final b = SchreibenAttempt.fromJson(
        jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>,
      );
      expect(b.task.topic, 'Umzug');
      expect(b.task.points, hasLength(2));
      expect(b.text, 'Liebe Anna');
      expect(b.status, AttemptStatus.marked);
      expect(b.timed, isTrue);
      expect(b.marking!.criteria.single.band, Band.b);
    });
  });

  group('ExamStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test(
      'saves, replaces, lists newest first and gives recent topics',
      () async {
        final store = ExamStore();
        SchreibenAttempt at(String id, int day, String topic) =>
            SchreibenAttempt(
              id: id,
              task: SchreibenTask(
                teil: SchreibenTeil.teil2,
                topic: topic,
                situation: 's',
                points: const ['p'],
              ),
              started: DateTime(2026, 11, day),
              updated: DateTime(2026, 11, day),
            );
        await store.save(at('a', 1, 'Handy'));
        await store.save(at('b', 2, 'Sport'));
        await store.save(at('a', 1, 'Handy').copyWith(text: 'Hallo'));

        final all = await store.all();
        expect(all.map((a) => a.id), ['b', 'a']);
        expect(all.last.text, 'Hallo');
        expect(await store.recentTopics(), ['Sport', 'Handy']);

        await store.remove('b');
        expect((await store.all()).map((a) => a.id), ['a']);
      },
    );
  });

  group('GeminiClient', () {
    test('parses text and rejects cut-off answers', () {
      expect(
        GeminiClient.parseResponse(200, jsonEncode(_geminiBody('hi')), 'm'),
        'hi',
      );
      expect(
        () => GeminiClient.parseResponse(
          200,
          jsonEncode(_geminiBody('{"a":', reason: 'MAX_TOKENS')),
          'm',
        ),
        throwsA(isA<GeminiException>()),
      );
    });

    test('turns quota errors into a friendly message', () {
      expect(
        () => GeminiClient.parseResponse(
          429,
          jsonEncode({
            'error': {'message': 'Resource exhausted'},
          }),
          'm',
        ),
        throwsA(
          isA<GeminiException>().having(
            (e) => e.message,
            'message',
            contains('Free-tier limit'),
          ),
        ),
      );
    });

    test('decodeJson tolerates a code fence', () {
      expect(GeminiClient.decodeJson('```json\n{"a": 1}\n```'), {'a': 1});
      expect(
        () => GeminiClient.decodeJson('not json'),
        throwsA(isA<GeminiException>()),
      );
    });
  });

  group('ExamService', () {
    test('generateTask asks for JSON and avoids recent topics', () async {
      late Map<String, dynamic> sent;
      final client = MockClient((req) async {
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        expect(req.headers['x-goog-api-key'], 'KEY');
        expect(req.url.path, endsWith('/models/lite:generateContent'));
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(
              _geminiBody(
                jsonEncode({
                  'topic': 'Geburtstag',
                  'situation': 'Ihre Freundin hatte Geburtstag.',
                  'stimulus': '',
                  'points': [
                    'Beschreiben Sie …',
                    'Begründen Sie …',
                    'Machen Sie …',
                  ],
                }),
              ),
            ),
          ),
          200,
        );
      });
      final task = await ExamService(gemini: GeminiClient(httpClient: client))
          .generateTask(
            apiKey: 'KEY',
            model: 'lite',
            teil: SchreibenTeil.teil1,
            avoidTopics: ['Umzug', 'Sport'],
          );

      expect(task.teil, SchreibenTeil.teil1);
      expect(task.topic, 'Geburtstag');
      expect(task.stimulus, isNull);
      expect(task.points, hasLength(3));
      final config = sent['generationConfig'] as Map<String, dynamic>;
      expect(config['responseMimeType'], 'application/json');
      expect(config['responseSchema'], isNotNull);
      final prompt = sent['contents'][0]['parts'][0]['text'] as String;
      expect(prompt, contains('Teil 1'));
      expect(prompt, contains('Umzug, Sport'));
    });

    test('mark sends the task and the text with its word count', () async {
      late String prompt;
      final client = MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        prompt = body['contents'][0]['parts'][0]['text'] as String;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(
              _geminiBody(
                jsonEncode({
                  'criteria': [
                    for (final k in schreibenCriteria.keys)
                      {'key': k, 'band': 'B', 'comment': ''},
                  ],
                  'summary': 'Solid.',
                  'correctedText': 'Liebe Anna, ich bin umgezogen.',
                  'mistakes': [],
                }),
              ),
            ),
          ),
          200,
        );
      });
      final attempt = SchreibenAttempt(
        id: 'x',
        task: _task,
        text: 'Liebe Anna, ich bin umgezieht.',
        started: DateTime(2026),
        updated: DateTime(2026),
      );
      final m = await ExamService(
        gemini: GeminiClient(httpClient: client),
      ).mark(apiKey: 'K', model: 'flash', attempt: attempt);

      expect(prompt, contains('Sie sind umgezogen.'));
      expect(prompt, contains('- Begründen Sie den Umzug.'));
      expect(prompt, contains('(5 words)'));
      expect(prompt, contains('ich bin umgezieht'));
      expect(m.pointsFor(SchreibenTeil.teil1), 30);
      expect(m.model, 'flash');
    });
  });
}
