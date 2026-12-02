import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

/// Deutsche Welle "Deutsch lernen" podcasts used for listening practice.
enum DwFeed {
  topThema(
    title: 'Top-Thema',
    shortTitle: 'Top-Thema',
    level: 'B1',
    description: 'One news topic, ~3 min, with vocabulary',
    url: 'https://rss.dw.com/xml/DKpodcast_topthemamitvokabeln_de',
  ),
  langsam(
    title: 'Langsam gesprochene Nachrichten',
    shortTitle: 'Nachrichten',
    level: 'B2',
    description: 'The day\'s news read slowly, ~10 min',
    url: 'https://rss.dw.com/xml/DKpodcast_lgn_de',
  );

  final String title;

  /// Fits a segmented button on a phone.
  final String shortTitle;
  final String level;
  final String description;
  final String url;
  const DwFeed({
    required this.title,
    required this.shortTitle,
    required this.level,
    required this.description,
    required this.url,
  });
}

class DwEpisode {
  final String id;
  final DwFeed feed;
  final String title;
  final DateTime? date;
  final String audioUrl;
  final String pageUrl;
  final Duration? duration;

  const DwEpisode({
    required this.id,
    required this.feed,
    required this.title,
    this.date,
    required this.audioUrl,
    required this.pageUrl,
    this.duration,
  });
}

/// Reads DW podcast feeds and the episode scripts from learngerman.dw.com.
class DwService {
  final http.Client? _client;
  DwService({http.Client? client}) : _client = client;

  Future<String> _get(String url) async {
    final uri = Uri.parse(url);
    final res = await (_client?.get(uri) ?? http.get(uri)).timeout(
      const Duration(seconds: 30),
    );
    if (res.statusCode != 200) {
      throw Exception('DW request failed (${res.statusCode})');
    }
    return utf8.decode(res.bodyBytes);
  }

  Future<List<DwEpisode>> episodes(DwFeed feed) async =>
      parseFeed(await _get(feed.url), feed);

  /// The episode's script as paragraphs.
  Future<List<String>> transcript(DwEpisode e) async {
    final paragraphs = parseTranscript(await _get(e.pageUrl));
    if (paragraphs.isEmpty) {
      throw Exception('No script found for this episode.');
    }
    return paragraphs;
  }

  static final _itunes = 'http://www.itunes.com/dtds/podcast-1.0.dtd';

  static List<DwEpisode> parseFeed(String xml, DwFeed feed) {
    final doc = XmlDocument.parse(xml);
    final out = <DwEpisode>[];
    for (final item in doc.findAllElements('item')) {
      String? text(String name) => item.getElement(name)?.innerText.trim();
      final audio = item.getElement('enclosure')?.getAttribute('url');
      final link = text('link');
      final id = text('guid');
      if (audio == null || link == null || id == null) continue;
      out.add(
        DwEpisode(
          id: id,
          feed: feed,
          title: text('title') ?? '',
          date: _parseRfc822(text('pubDate')),
          audioUrl: audio,
          // Tracking parameters aren't needed to read the page.
          pageUrl: link.split('?').first,
          duration: _parseDuration(
            item.getElement('duration', namespace: _itunes)?.innerText,
          ),
        ),
      );
    }
    return out;
  }

  /// Extracts the script from an episode page. The page embeds its data as
  /// `window.__APOLLO_STATE__`: Top-Thema has it in `Lesson.manuscript`, the
  /// slow news in `Article.text`.
  static List<String> parseTranscript(String page) {
    final start = page.indexOf('window.__APOLLO_STATE__');
    if (start < 0) return [];
    final end = page.indexOf('</script>', start);
    final open = page.indexOf('{', start);
    final close = page.lastIndexOf('}', end < 0 ? page.length : end);
    if (open < 0 || close <= open) return [];
    final Map<String, dynamic> state;
    try {
      state =
          jsonDecode(page.substring(open, close + 1)) as Map<String, dynamic>;
    } catch (_) {
      return [];
    }
    String? html;
    for (final MapEntry(:key, :value) in state.entries) {
      if (value is! Map) continue;
      if (key.startsWith('Lesson:') && value['manuscript'] is String) {
        html = value['manuscript'] as String;
        break;
      }
      if (key.startsWith('Article:') &&
          value['text'] is String &&
          (value['text'] as String).length > 200) {
        html = value['text'] as String;
      }
    }
    return html == null ? [] : htmlToParagraphs(html);
  }

  /// Paragraphs from DW's rich text: <p>/<h2> blocks, and blank lines made
  /// of double <br>. Glossary markup around words is dropped.
  static List<String> htmlToParagraphs(String html) {
    final frag = html_parser.parseFragment(html);
    final buf = StringBuffer();
    void walk(dom.Node n) {
      if (n is dom.Text) {
        buf.write(n.text);
      } else if (n is dom.Element) {
        final tag = n.localName;
        if (tag == 'br') {
          buf.write('\n');
          return;
        }
        final block = tag == 'p' || tag == 'h2' || tag == 'h3' || tag == 'div';
        if (block) buf.write('\n\n');
        n.nodes.forEach(walk);
        if (block) buf.write('\n\n');
      }
    }

    frag.nodes.forEach(walk);
    return buf
        .toString()
        .split(RegExp(r'\n\s*\n'))
        .map((p) => p.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((p) => p.isNotEmpty)
        .toList();
  }

  static const _months = {
    'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6, //
    'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
  };

  /// "Tue, 1 Dec 2026 09:54:00 GMT"
  static DateTime? _parseRfc822(String? s) {
    final m = RegExp(
      r'(\d{1,2}) (\w{3}) (\d{4}) (\d{2}):(\d{2})',
    ).firstMatch(s ?? '');
    final month = _months[m?.group(2)];
    if (m == null || month == null) return null;
    return DateTime.utc(
      int.parse(m.group(3)!),
      month,
      int.parse(m.group(1)!),
      int.parse(m.group(4)!),
      int.parse(m.group(5)!),
    );
  }

  /// "09:52" or "1:02:03"
  static Duration? _parseDuration(String? s) {
    final parts = (s ?? '').trim().split(':').map(int.tryParse).toList();
    if (parts.isEmpty || parts.any((p) => p == null)) return null;
    var seconds = 0;
    for (final p in parts) {
      seconds = seconds * 60 + p!;
    }
    return Duration(seconds: seconds);
  }
}
