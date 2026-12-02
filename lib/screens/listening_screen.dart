import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../services/card_store.dart';
import '../services/dw_service.dart';
import '../services/errors.dart';
import '../services/quiz.dart';
import '../widgets/quiz_section.dart';
import 'reader_screen.dart' show TappableParagraph;

/// DW podcast episodes for listening practice.
class EpisodesScreen extends StatefulWidget {
  const EpisodesScreen({super.key});

  @override
  State<EpisodesScreen> createState() => _EpisodesScreenState();
}

class _EpisodesScreenState extends State<EpisodesScreen> {
  final _dw = DwService();
  DwFeed _feed = DwFeed.topThema;
  late Future<List<DwEpisode>> _episodes = _dw.episodes(_feed);

  void _select(DwFeed f) => setState(() {
    _feed = f;
    _episodes = _dw.episodes(f);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Hören')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SegmentedButton<DwFeed>(
              segments: [
                for (final f in DwFeed.values)
                  ButtonSegment(
                    value: f,
                    label: Text('${f.shortTitle} · ${f.level}'),
                  ),
              ],
              selected: {_feed},
              onSelectionChanged: (s) => _select(s.first),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              '${_feed.title}: ${_feed.description}. Deutsche Welle, Deutsch lernen.',
              style: theme.textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: FutureBuilder<List<DwEpisode>>(
              future: _episodes,
              builder: (context, s) {
                if (s.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (s.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(friendlyError(s.error!)),
                        TextButton(
                          onPressed: () => _select(_feed),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  );
                }
                final eps = s.data!;
                return ListView.builder(
                  itemCount: eps.length,
                  itemBuilder: (context, i) {
                    final e = eps[i];
                    final d = e.date?.toLocal();
                    return ListTile(
                      leading: const Icon(Icons.headphones_outlined),
                      title: Text(e.title),
                      subtitle: Text(
                        [
                          if (d != null) '${d.day}.${d.month}.${d.year}',
                          if (e.duration != null) _fmt(e.duration!),
                        ].join(' · '),
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ListeningScreen(episode: e),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Listen to an episode, answer exam-style questions, then read the script.
class ListeningScreen extends StatefulWidget {
  final DwEpisode episode;
  const ListeningScreen({super.key, required this.episode});

  @override
  State<ListeningScreen> createState() => _ListeningScreenState();
}

class _ListeningScreenState extends State<ListeningScreen> {
  final _player = AudioPlayer();
  late final Future<List<String>> _script = DwService().transcript(
    widget.episode,
  );
  bool _showScript = false;
  String? _audioError;
  Set<String> _marked = const {};

  @override
  void initState() {
    super.initState();
    _player.setUrl(widget.episode.audioUrl).catchError((Object e) {
      if (mounted) setState(() => _audioError = friendlyError(e));
      return null;
    });
    _loadMarked();
  }

  Future<void> _loadMarked() async {
    final forms = await CardStore().highlightForms();
    if (mounted) setState(() => _marked = forms);
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = widget.episode;
    return Scaffold(
      appBar: AppBar(title: Text(e.feed.title)),
      body: Column(
        children: [
          Material(
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: _audioError != null
                  ? Text(
                      'Audio: $_audioError',
                      style: TextStyle(color: theme.colorScheme.error),
                    )
                  : _PlayerBar(player: _player),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<String>>(
              future: _script,
              builder: (context, s) {
                if (s.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (s.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Script not available: ${friendlyError(s.error!)}\n'
                        'You can still listen.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                final paragraphs = s.data!;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
                  children: [
                    Text(e.title, style: theme.textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      'Read the questions, then listen and answer — like in '
                      'the exam. The script stays hidden until you check.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    QuizSection(
                      kind: QuizKind.hoeren,
                      title: e.title,
                      source: 'DW ${e.feed.title}',
                      paragraphs: paragraphs,
                      onChecked: () => setState(() => _showScript = true),
                    ),
                    const Divider(height: 40),
                    if (!_showScript)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => setState(() => _showScript = true),
                          icon: const Icon(Icons.article_outlined),
                          label: const Text('Skript zeigen'),
                        ),
                      )
                    else ...[
                      Text('Skript', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        'Tap any word for its meaning.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      for (final p in paragraphs)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: TappableParagraph(
                            paragraph: p,
                            fontSize: 17,
                            source: 'DW: ${e.title}',
                            marked: _marked,
                            onSheetClosed: _loadMarked,
                          ),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerBar extends StatelessWidget {
  final AudioPlayer player;
  const _PlayerBar({required this.player});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlayerState>(
      stream: player.playerStateStream,
      builder: (context, ps) {
        final state = ps.data;
        final playing = state?.playing ?? false;
        final loading =
            state?.processingState == ProcessingState.loading ||
            state?.processingState == ProcessingState.buffering;
        final completed = state?.processingState == ProcessingState.completed;
        return StreamBuilder<Duration>(
          stream: player.positionStream,
          builder: (context, pos) {
            final total = player.duration ?? Duration.zero;
            final p = pos.data ?? Duration.zero;
            final max = total.inMilliseconds.toDouble();
            return Row(
              children: [
                IconButton(
                  tooltip: '10 s zurück',
                  icon: const Icon(Icons.replay_10),
                  onPressed: () => player.seek(
                    p - const Duration(seconds: 10) < Duration.zero
                        ? Duration.zero
                        : p - const Duration(seconds: 10),
                  ),
                ),
                IconButton.filled(
                  tooltip: playing ? 'Pause' : 'Abspielen',
                  icon: loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          playing && !completed
                              ? Icons.pause
                              : Icons.play_arrow,
                        ),
                  onPressed: () {
                    if (completed) {
                      player.seek(Duration.zero);
                      player.play();
                    } else if (playing) {
                      player.pause();
                    } else {
                      player.play();
                    }
                  },
                ),
                Expanded(
                  child: Slider(
                    value: max <= 0
                        ? 0
                        : p.inMilliseconds.clamp(0, max.toInt()).toDouble(),
                    max: max <= 0 ? 1 : max,
                    onChanged: max <= 0
                        ? null
                        : (v) => player.seek(Duration(milliseconds: v.round())),
                  ),
                ),
                Text(_fmt(p), style: Theme.of(context).textTheme.bodySmall),
                StreamBuilder<double>(
                  stream: player.speedStream,
                  builder: (context, sp) {
                    final speed = sp.data ?? 1.0;
                    return TextButton(
                      onPressed: () =>
                          player.setSpeed(speed == 1.0 ? 0.8 : 1.0),
                      child: Text(speed == 1.0 ? '1×' : '0.8×'),
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }
}

String _fmt(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
