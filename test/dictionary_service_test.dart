import 'dart:convert';

import 'package:deutsch_lesen/services/dictionary_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// Trimmed excerpts of real de.wiktionary.org pages.
const _pages = {
  'Haus': r"""
== Haus ({{Sprache|Deutsch}}) ==
=== {{Wortart|Substantiv|Deutsch}}, {{n}} ===

{{Bedeutungen}}
:[1] Gebäude, das Menschen zum Wohnen dient

==== {{Übersetzungen}} ====
*{{en}}: {{Ü|en|house}}

=== {{Wortart|Deklinierte Form|Deutsch}} ===

{{Grammatische Merkmale}}
*Genitiv Singular des Substantivs '''[[Hau]]'''

{{Grundformverweis Dekl|Hau}}
""",
  'Hau': r"""
== Hau ({{Sprache|Deutsch}}) ==
=== {{Wortart|Substantiv|Deutsch}}, {{m}} ===

{{Bedeutungen}}
:[1] Schlag

==== {{Übersetzungen}} ====
*{{en}}: {{Ü|en|blow}}
""",
  'schönen': r"""
== schönen ({{Sprache|Deutsch}}) ==
=== {{Wortart|Verb|Deutsch}} ===

{{Bedeutungen}}
:[1] klar machen

==== {{Übersetzungen}} ====
*{{en}}: {{Ü|en|clarify}}

=== {{Wortart|Deklinierte Form|Deutsch}} ===

{{Grammatische Merkmale}}
*Akkusativ Singular Maskulinum der Positivform des Adjektivs '''[[schön]]'''

{{Grundformverweis Dekl|schön}}
""",
  'schön': r"""
== schön ({{Sprache|Deutsch}}) ==
=== {{Wortart|Adjektiv|Deutsch}} ===

{{Bedeutungen}}
:[1] ästhetisch ansprechend

==== {{Übersetzungen}} ====
*{{en}}: {{Ü|en|beautiful}}
""",
};

/// Serves [_pages] like the de.wiktionary API; everything else is missing.
final _wiktionary = MockClient((req) async {
  if (req.url.host != 'de.wiktionary.org') return http.Response('', 404);
  final titles = req.url.queryParameters['titles']!.split('|');
  return http.Response.bytes(
    utf8.encode(
      jsonEncode({
        'query': {
          'pages': [
            for (final t in titles)
              if (_pages[t] case final text?)
                {
                  'title': t,
                  'revisions': [
                    {
                      'slots': {
                        'main': {'content': text},
                      },
                    },
                  ],
                }
              else
                {'title': t, 'missing': true},
          ],
        },
      }),
    ),
    200,
  );
});

void main() {
  test('a word with its own noun entry shows that noun first', () async {
    final r = await DictionaryService(client: _wiktionary).lookup('Haus');
    expect(r.main?.word, 'Haus');
    expect(r.main?.english, ['house']);
    // The other reading is still there, just not first.
    expect(r.lemmaEntries.map((e) => e.word), ['Hau']);
  });

  test('a declined adjective form shows the adjective first', () async {
    final r = await DictionaryService(client: _wiktionary).lookup('schönen');
    expect(r.main?.word, 'schön');
    expect(r.main?.english, ['beautiful']);
  });
}
