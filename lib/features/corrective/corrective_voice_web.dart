import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

typedef CorrectiveVoice = ({Uint8List bytes, String? transcript});

bool get correctiveVoiceAvailable =>
    globalContext.has('MediaRecorder') &&
    web.MediaRecorder.isTypeSupported('audio/webm');

Future<CorrectiveVoice?> recordCorrectiveVoice(BuildContext context) =>
    showModalBottomSheet<CorrectiveVoice>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => const _VoiceRecorder(),
    );

Future<void> previewCorrectiveVoice(
  BuildContext context,
  Uint8List bytes,
) async {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'audio/webm'),
  );
  final url = web.URL.createObjectURL(blob);
  final player = web.HTMLAudioElement()..src = url;
  try {
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Voice message'),
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Play',
              icon: const Icon(Icons.play_arrow),
              onPressed: () => unawaited(player.play().toDart),
            ),
            IconButton(
              tooltip: 'Pause',
              icon: const Icon(Icons.pause),
              onPressed: () => player.pause(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  } finally {
    player.pause();
    web.URL.revokeObjectURL(url);
  }
}

class _VoiceRecorder extends StatefulWidget {
  const _VoiceRecorder();
  @override
  State<_VoiceRecorder> createState() => _VoiceRecorderState();
}

class _VoiceRecorderState extends State<_VoiceRecorder> {
  final _chunks = <web.Blob>[];
  final _words = <String>[];
  final _elapsed = Stopwatch();
  web.MediaRecorder? _recorder;
  web.MediaStream? _stream;
  web.HTMLAudioElement? _player;
  web.AudioContext? _audioContext;
  web.AnalyserNode? _analyser;
  final _samples = Uint8List(256);
  final _levels = List<double>.filled(24, 0, growable: true);
  JSObject? _speech;
  Completer<void>? _speechEnded;
  Timer? _timer;
  String? _error, _url;
  bool _starting = false, _saving = false;
  CorrectiveVoice? _draft;

  void _startSpeech(web.MediaStreamTrack track) {
    try {
      final name = globalContext.has('SpeechRecognition')
          ? 'SpeechRecognition'
          : 'webkitSpeechRecognition';
      final speech = globalContext
          .getProperty<JSFunction?>(name.toJS)
          ?.callAsConstructor<JSObject>();
      if (speech == null) return;
      final ended = Completer<void>();
      speech.setProperty(
        'onend'.toJS,
        (() {
          if (!ended.isCompleted) ended.complete();
        }).toJS,
      );
      speech.setProperty('continuous'.toJS, true.toJS);
      speech.setProperty(
        'onresult'.toJS,
        ((JSObject event) {
          if (_recorder?.state == 'paused') return;
          final results = event.getProperty<JSObject>('results'.toJS);
          final length = results.getProperty<JSNumber>('length'.toJS).toDartInt;
          final start = event
              .getProperty<JSNumber>('resultIndex'.toJS)
              .toDartInt;
          for (var i = start; i < length; i++) {
            final entry = results.getProperty<JSObject>(i.toJS);
            if (entry.getProperty<JSBoolean>('isFinal'.toJS).toDart) {
              _words.add(
                entry
                    .getProperty<JSObject>(0.toJS)
                    .getProperty<JSString>('transcript'.toJS)
                    .toDart,
              );
            }
          }
        }).toJS,
      );
      speech.callMethod<JSAny?>('start'.toJS, track);
      _speech = speech;
      _speechEnded = ended;
    } catch (_) {
      // The recording remains available when the browser cannot transcribe.
    }
  }

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final stream = await web.window.navigator.mediaDevices
          .getUserMedia(web.MediaStreamConstraints(audio: true.toJS))
          .toDart;
      if (!mounted) {
        for (final track in stream.getTracks().toDart) {
          track.stop();
        }
        return;
      }
      _stream = stream;
      final recorder = web.MediaRecorder(
        stream,
        web.MediaRecorderOptions(mimeType: 'audio/webm'),
      );
      _recorder = recorder;
      recorder.addEventListener(
        'dataavailable',
        ((web.BlobEvent event) {
          if (event.data.size > 0) _chunks.add(event.data);
        }).toJS,
      );
      recorder.addEventListener(
        'stop',
        ((web.Event _) {
          unawaited(_preview());
        }).toJS,
      );
      recorder.start();
      _elapsed.start();
      try {
        final audio = web.AudioContext();
        _audioContext = audio;
        final analyser = audio.createAnalyser()..fftSize = _samples.length;
        audio.createMediaStreamSource(stream).connect(analyser);
        _analyser = analyser;
      } catch (_) {
        // The audio recording remains available without the level display.
      }
      _startSpeech(stream.getAudioTracks().toDart.first);
      _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (!mounted) return;
        if (_elapsed.elapsed.inSeconds >= 60) _stop();
        if (recorder.state != 'recording') return;
        final analyser = _analyser;
        var level = 0.0;
        if (analyser != null) {
          analyser.getByteTimeDomainData(_samples.toJS);
          for (final sample in _samples) {
            final amplitude = (sample - 128).abs() / 128;
            if (amplitude > level) level = amplitude;
          }
        }
        setState(() {
          _levels.removeAt(0);
          _levels.add(level);
        });
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Allow microphone access to record a message.');
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _stop() {
    final recorder = _recorder;
    if (recorder == null || recorder.state == 'inactive') return;
    _timer?.cancel();
    _elapsed.stop();
    try {
      _speech?.callMethod<JSAny?>('stop'.toJS);
    } catch (_) {}
    setState(() => _saving = true);
    recorder.stop();
  }

  Future<void> _preview() async {
    if (!mounted) return;
    try {
      final blob = web.Blob(
        _chunks.toJS,
        web.BlobPropertyBag(type: 'audio/webm'),
      );
      final bytes = (await blob.arrayBuffer().toDart).toDart.asUint8List();
      await _speechEnded?.future.timeout(
        const Duration(seconds: 1),
        onTimeout: () {},
      );
      if (!mounted) return;
      if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
        setState(() => _error = 'No usable audio was recorded.');
        return;
      }
      _url = web.URL.createObjectURL(blob);
      final transcript = _words.join(' ').trim();
      setState(
        () => _draft = (
          bytes: bytes,
          transcript: transcript.isEmpty ? null : transcript,
        ),
      );
    } finally {
      for (final track
          in _stream?.getTracks().toDart ?? <web.MediaStreamTrack>[]) {
        track.stop();
      }
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    try {
      _speech?.callMethod<JSAny?>('abort'.toJS);
    } catch (_) {}
    for (final track
        in _stream?.getTracks().toDart ?? <web.MediaStreamTrack>[]) {
      track.stop();
    }
    _player?.pause();
    if (_audioContext case final audio?) unawaited(audio.close().toDart);
    if (_url case final url?) web.URL.revokeObjectURL(url);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _recorder?.state;
    final active = state == 'recording' || state == 'paused';
    final colors = Theme.of(context).colorScheme;
    final elapsed = _elapsed.elapsed.inSeconds;
    final time =
        '${elapsed ~/ 60}:${(elapsed % 60).toString().padLeft(2, '0')}';
    return SafeArea(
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
            if (_error case final error?) Text(error),
            Semantics(
              label: active
                  ? (state == 'paused' ? 'Recording paused' : 'Recording')
                  : 'Voice message duration',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  children: [
                    if (active)
                      IconButton(
                        tooltip: 'Stop recording',
                        onPressed: _stop,
                        icon: const Icon(Icons.stop_rounded),
                      )
                    else if (_draft != null)
                      IconButton(
                        tooltip: 'Play recorded message',
                        onPressed: () {
                          _player?.pause();
                          _player = web.HTMLAudioElement()..src = _url!;
                          unawaited(_player!.play().toDart);
                        },
                        icon: const Icon(Icons.play_arrow_rounded),
                      )
                    else
                      IconButton(
                        tooltip: 'Start recording',
                        onPressed: _starting || _saving ? null : _start,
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
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 1.2,
                                    ),
                                    child: Center(
                                      child: Container(
                                        width: 3,
                                        height:
                                            4 +
                                            (level * 48)
                                                .clamp(0, 30)
                                                .toDouble(),
                                        decoration: BoxDecoration(
                                          color: colors.onPrimaryContainer,
                                          borderRadius: BorderRadius.circular(
                                            2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      time,
                      style: TextStyle(color: colors.onPrimaryContainer),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Discard'),
                ),
                if (active)
                  OutlinedButton.icon(
                    icon: Icon(
                      state == 'paused' ? Icons.play_arrow : Icons.pause,
                    ),
                    label: Text(state == 'paused' ? 'Resume' : 'Pause'),
                    onPressed: () => setState(() {
                      if (state == 'paused') {
                        _elapsed.start();
                        _recorder!.resume();
                      } else {
                        _elapsed.stop();
                        _recorder!.pause();
                      }
                    }),
                  ),
                if (_saving) const CircularProgressIndicator(),
                if (_draft != null && !_saving)
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(context, _draft),
                    icon: const Icon(Icons.send_outlined),
                    label: const Text('Attach'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
