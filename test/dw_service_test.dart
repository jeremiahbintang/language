import 'dart:convert';

import 'package:deutsch_lesen/services/dw_service.dart';
import 'package:flutter_test/flutter_test.dart';

// Trimmed from the real DW feed (rss.dw.com/xml/DKpodcast_topthemamitvokabeln_de).
const _feed = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
<channel>
<title>Top-Thema mit Vokabeln</title>
<item>
  <guid isPermaLink="false">80103194</guid>
  <pubDate>Tue, 1 Dec 2026 12:43:00 GMT</pubDate>
  <title>Projekt „Starmind“: Wem gehört der Himmel?</title>
  <link>https://learngerman.dw.com/de/projekt-starmind/l-80103194?maca=de-DKpodcast</link>
  <enclosure url="https://radiodownloaddw-a.akamaihd.net/x/podcast-2296-80103194.mp3" type="audio/mpeg" length="2900000"/>
  <itunes:duration>03:01</itunes:duration>
</item>
<item>
  <guid isPermaLink="false">99</guid>
  <title>No audio, skipped</title>
  <link>https://learngerman.dw.com/de/x/l-99</link>
</item>
</channel>
</rss>''';

String _page(Map<String, dynamic> state) =>
    '<html><script>window.__ENV__={"a":1};</script>'
    '<script>window.__APOLLO_STATE__=${jsonEncode(state)};</script></html>';

void main() {
  test('parseFeed reads episodes with audio', () {
    final eps = DwService.parseFeed(_feed, DwFeed.topThema);
    expect(eps, hasLength(1));
    final e = eps.single;
    expect(e.id, '80103194');
    expect(e.title, 'Projekt „Starmind“: Wem gehört der Himmel?');
    expect(e.date, DateTime.utc(2026, 12, 1, 12, 43));
    expect(e.duration, const Duration(minutes: 3, seconds: 1));
    expect(e.audioUrl, endsWith('80103194.mp3'));
    expect(
      e.pageUrl,
      'https://learngerman.dw.com/de/projekt-starmind/l-80103194',
    );
  });

  test('Top-Thema script: Lesson.manuscript, glossary markup dropped', () {
    final page = _page({
      'ROOT_QUERY': {'__typename': 'Query'},
      'Lesson:80103194': {
        'manuscript':
            '<p><strong>Projekt Starmind<br />\n<br />\nBis zu eine Million '
            '<span class="editable placeholder" data-type="GLOSSARY" '
            'title="Glosar">Satelliten</span> zusätzlich.</strong><br />\n'
            '<br />\nDas Unternehmen &bdquo;SpaceX&ldquo; darf bauen.</p>\n',
      },
    });
    expect(DwService.parseTranscript(page), [
      'Projekt Starmind',
      'Bis zu eine Million Satelliten zusätzlich.',
      'Das Unternehmen „SpaceX“ darf bauen.',
    ]);
  });

  test('slow news script: Article.text with headings', () {
    final page = _page({
      'Article:1': {'text': 'short teaser'},
      'Article:80104450': {
        'text':
            '<h2>Kanada meldet Cyberangriffe</h2>\n\n<p>Die kanadische '
            'Regierung ist Ziel von Angriffen geworden.<br>\n&#160;</p>\n\n'
            '<h2>Macron warnt USA</h2>\n\n<p>${'Frankreichs Präsident warnt. ' * 10}</p>',
      },
    });
    final p = DwService.parseTranscript(page);
    expect(p.first, 'Kanada meldet Cyberangriffe');
    expect(p[1], 'Die kanadische Regierung ist Ziel von Angriffen geworden.');
    expect(p[2], 'Macron warnt USA');
    expect(p, hasLength(4));
  });

  test('a page without embedded data has no script', () {
    expect(DwService.parseTranscript('<html></html>'), isEmpty);
  });
}
