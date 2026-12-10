import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

typedef CorrectiveVoice = ({Uint8List bytes});

class CorrectiveVoiceButton extends StatelessWidget {
  const CorrectiveVoiceButton({
    super.key,
    this.onPressed,
    this.replace = false,
  });

  final VoidCallback? onPressed;
  final bool replace;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    icon: const Icon(Icons.mic_outlined),
    label: Text(replace ? 'Replace voice message' : 'Record voice message'),
  );
}

abstract interface class CorrectiveVoiceBackend {
  Future<void> start();
  Future<void> pause();
  Future<void> resume();
  Future<Uint8List?> stop();
  Future<double?> level();
  ValueListenable<bool> get previewPlaying;
  Future<void> play(Uint8List bytes);
  Future<void> pausePreview();
  Future<void> close();
}

Future<CorrectiveVoice?> showCorrectiveVoiceRecorder(
  BuildContext context,
  CorrectiveVoiceBackend backend,
) => showModalBottomSheet<CorrectiveVoice>(
  context: context,
  isDismissible: false,
  enableDrag: false,
  builder: (_) => _VoiceRecorder(backend),
);

Future<void> showCorrectiveVoicePreview(
  BuildContext context,
  CorrectiveVoiceBackend backend,
  Uint8List bytes,
) async {
  var busy = false;
  try {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (context, refresh) {
          return PopScope(
            canPop: !busy,
            child: AlertDialog(
              title: const Text('Voice message'),
              content: ValueListenableBuilder<bool>(
                valueListenable: backend.previewPlaying,
                builder: (context, playing, _) => FilledButton.tonalIcon(
                  onPressed: busy
                      ? null
                      : () async {
                          refresh(() => busy = true);
                          try {
                            if (playing) {
                              await backend.pausePreview();
                            } else {
                              await backend.play(bytes);
                            }
                          } on Exception {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Could not control the recording.',
                                  ),
                                ),
                              );
                            }
                          } finally {
                            if (context.mounted) refresh(() => busy = false);
                          }
                        },
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                  label: Text(
                    playing ? 'Pause voice message' : 'Play voice message',
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(dialog),
                  child: const Text('Close'),
                ),
              ],
            ),
          );
        },
      ),
    );
  } finally {
    await backend.close();
  }
}

class _VoiceRecorder extends StatefulWidget {
  const _VoiceRecorder(this.backend);
  final CorrectiveVoiceBackend backend;

  @override
  State<_VoiceRecorder> createState() => _VoiceRecorderState();
}

class _VoiceRecorderState extends State<_VoiceRecorder> {
  static const _maxDuration = Duration(seconds: 60);
  final _elapsed = Stopwatch();
  final _levels = List<double>.filled(24, 0, growable: true);
  Timer? _timer;
  Timer? _recordingLimit;
  bool _active = false, _paused = false, _busy = false, _readingLevel = false;
  bool _meterAvailable = false;
  Duration? _lastSound;
  Uint8List? _draft;
  String? _error;

  Future<void> _run(Future<void> Function() action, String fallback) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = fallback);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() => _run(() async {
    await widget.backend.start();
    if (!mounted) {
      await widget.backend.close();
      return;
    }
    _active = true;
    _meterAvailable = false;
    _lastSound = null;
    _levels.fillRange(0, _levels.length, 0);
    _elapsed
      ..reset()
      ..start();
    _recordingLimit = Timer(_maxDuration, _stop);
    _timer = Timer.periodic(const Duration(milliseconds: 75), (_) => _tick());
  }, 'Allow microphone access to record a message.');

  Future<void> _tick() async {
    if (!mounted || !_active || _paused || _busy) return;
    if (_elapsed.elapsed >= _maxDuration) {
      await _stop();
      return;
    }
    if (_readingLevel) return;
    _readingLevel = true;
    double? level;
    try {
      level = await widget.backend.level().timeout(
        const Duration(milliseconds: 350),
      );
    } catch (_) {
      // Metering is optional. The timer and recording still work.
    } finally {
      _readingLevel = false;
    }
    if (mounted && _active && !_paused && !_busy) {
      // Show quieter speech without turning a silent input into a waveform.
      final amplitude = level != null && level.isFinite && level > 0
          ? ((20 * math.log(level) / math.ln10 + 54) / 42)
                .clamp(0.0, 1.0)
                .toDouble()
          : 0.0;
      setState(() {
        _meterAvailable = level != null;
        if (amplitude > 0) _lastSound = _elapsed.elapsed;
        _levels.removeAt(0);
        _levels.add(amplitude);
      });
    }
  }

  Future<void> _togglePause() => _run(() async {
    if (_paused) {
      await widget.backend.resume();
      _elapsed.start();
      _recordingLimit = Timer(_maxDuration - _elapsed.elapsed, _stop);
    } else {
      await widget.backend.pause();
      _elapsed.stop();
      _recordingLimit?.cancel();
    }
    _paused = !_paused;
  }, 'Could not pause or resume recording.');

  Future<void> _stop() => _run(() async {
    _timer?.cancel();
    _recordingLimit?.cancel();
    _elapsed.stop();
    _active = false;
    _paused = false;
    final bytes = await widget.backend.stop();
    if (bytes == null || bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
      throw const FormatException('No usable audio was recorded. Try again.');
    }
    _draft = bytes;
  }, 'Could not save the recording. Try again.');

  @override
  void dispose() {
    _timer?.cancel();
    _recordingLimit?.cancel();
    unawaited(widget.backend.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final seconds = _elapsed.elapsed.inSeconds.clamp(0, _maxDuration.inSeconds);
    final time =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    final lastSound = _lastSound;
    final recordingStatus = _paused
        ? 'Recording paused'
        : !_meterAvailable && seconds >= 1
        ? 'Recording · Live waveform unavailable'
        : lastSound != null &&
              _elapsed.elapsed - lastSound < const Duration(seconds: 1)
        ? 'Recording · Sound detected'
        : seconds >= 2
        ? 'Recording · No sound detected'
        : 'Recording';
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Voice message',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 14),
              if (_error case final error?) ...[
                Text(error, style: TextStyle(color: colors.error)),
                const SizedBox(height: 10),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  children: [
                    if (_active)
                      IconButton(
                        tooltip: 'Stop recording',
                        onPressed: _busy ? null : _stop,
                        icon: const Icon(Icons.stop_rounded),
                      )
                    else if (_draft case final bytes?)
                      ValueListenableBuilder<bool>(
                        valueListenable: widget.backend.previewPlaying,
                        builder: (_, playing, _) => IconButton(
                          tooltip: playing
                              ? 'Pause recorded message'
                              : 'Play recorded message',
                          onPressed: _busy
                              ? null
                              : () => _run(
                                  playing
                                      ? widget.backend.pausePreview
                                      : () => widget.backend.play(bytes),
                                  'Could not control the recording.',
                                ),
                          icon: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                        ),
                      )
                    else
                      IconButton(
                        tooltip: 'Start recording',
                        onPressed: _busy ? null : _start,
                        icon: const Icon(Icons.mic),
                      ),
                    Expanded(
                      child: ExcludeSemantics(
                        child: SizedBox(
                          height: 34,
                          child: Row(
                            children: [
                              for (final level in _levels)
                                Expanded(
                                  child: Center(
                                    child: Container(
                                      width: 3,
                                      height:
                                          4 +
                                          (level * 48).clamp(0, 30).toDouble(),
                                      decoration: BoxDecoration(
                                        color: colors.onPrimaryContainer,
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        time,
                        style: TextStyle(color: colors.onPrimaryContainer),
                      ),
                    ),
                  ],
                ),
              ),
              if (_active) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      _paused
                          ? Icons.pause_circle_outline
                          : Icons.fiber_manual_record,
                      size: 14,
                      color: _paused ? colors.onSurfaceVariant : colors.error,
                    ),
                    const SizedBox(width: 6),
                    Flexible(child: Text(recordingStatus)),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Discard'),
                  ),
                  if (_active)
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _togglePause,
                      icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
                      label: Text(_paused ? 'Resume' : 'Pause'),
                    ),
                  if (_draft case final bytes?)
                    FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => Navigator.pop(context, (bytes: bytes)),
                      icon: const Icon(Icons.check),
                      label: const Text('Attach'),
                    ),
                ],
              ),
              if (_busy) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
    );
  }
}
