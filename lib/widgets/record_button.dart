import 'dart:async';

import 'package:flutter/material.dart';
import 'package:record/record.dart';

/// Records the microphone to a WAV file (16 kHz mono, small enough to send
/// to Gemini). Tap to start, tap again to stop; stops by itself at
/// [maxDuration].
class RecordButton extends StatefulWidget {
  final String label;
  final Duration maxDuration;

  /// Where to write the recording.
  final Future<String> Function() pathFor;
  final void Function(String path, Duration duration) onRecorded;
  final bool enabled;

  const RecordButton({
    super.key,
    required this.label,
    required this.maxDuration,
    required this.pathFor,
    required this.onRecorded,
    this.enabled = true,
  });

  @override
  State<RecordButton> createState() => _RecordButtonState();
}

class _RecordButtonState extends State<RecordButton> {
  final _recorder = AudioRecorder();
  Timer? _timer;
  DateTime? _startedAt;
  String? _error;

  bool get _recording => _startedAt != null;

  Duration get _elapsed => _startedAt == null
      ? Duration.zero
      : DateTime.now().difference(_startedAt!);

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _error = null);
    try {
      if (!await _recorder.hasPermission()) {
        setState(
          () => _error =
              'Microphone permission is needed. Allow it in the phone\'s '
              'app settings.',
        );
        return;
      }
      final path = await widget.pathFor();
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: path,
      );
      setState(() => _startedAt = DateTime.now());
      _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (_elapsed >= widget.maxDuration) {
          _stop();
        } else {
          setState(() {});
        }
      });
    } catch (e) {
      setState(() => _error = 'Could not start recording: $e');
    }
  }

  Future<void> _stop() async {
    _timer?.cancel();
    final duration = _elapsed;
    setState(() => _startedAt = null);
    final path = await _recorder.stop();
    if (path == null) {
      setState(() => _error = 'Nothing was recorded — try again.');
      return;
    }
    if (duration < const Duration(seconds: 1)) {
      setState(() => _error = 'Too short — hold on a bit longer.');
      return;
    }
    widget.onRecorded(path, duration);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = _elapsed;
    final mm = e.inMinutes;
    final ss = (e.inSeconds % 60).toString().padLeft(2, '0');
    final maxM = widget.maxDuration.inMinutes;
    final maxS = (widget.maxDuration.inSeconds % 60).toString().padLeft(2, '0');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 56,
          child: _recording
              ? FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.error,
                  ),
                  onPressed: _stop,
                  icon: const Icon(Icons.stop),
                  label: Text('Stopp · $mm:$ss / $maxM:$maxS'),
                )
              : FilledButton.icon(
                  onPressed: widget.enabled ? _start : null,
                  icon: const Icon(Icons.mic),
                  label: Text(widget.label),
                ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _error!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }
}
