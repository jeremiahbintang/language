import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

/// Play/pause button for a recording on the device.
class ClipPlayer extends StatefulWidget {
  final String path;
  const ClipPlayer({super.key, required this.path});

  @override
  State<ClipPlayer> createState() => _ClipPlayerState();
}

class _ClipPlayerState extends State<ClipPlayer> {
  AudioPlayer? _player;

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    var p = _player;
    if (p == null) {
      p = _player = AudioPlayer();
      try {
        await p.setFilePath(widget.path);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Recording not found.')));
        }
        return;
      }
      setState(() {});
    }
    if (p.playing) {
      await p.pause();
    } else {
      if (p.processingState == ProcessingState.completed) {
        await p.seek(Duration.zero);
      }
      await p.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _player;
    if (p == null) {
      return IconButton(
        tooltip: 'Aufnahme anhören',
        icon: const Icon(Icons.play_circle_outline),
        onPressed: _toggle,
      );
    }
    return StreamBuilder<PlayerState>(
      stream: p.playerStateStream,
      builder: (context, s) {
        final playing =
            (s.data?.playing ?? false) &&
            s.data?.processingState != ProcessingState.completed;
        return IconButton(
          tooltip: playing ? 'Pause' : 'Aufnahme anhören',
          icon: Icon(
            playing ? Icons.pause_circle_outline : Icons.play_circle_outline,
          ),
          onPressed: _toggle,
        );
      },
    );
  }
}
