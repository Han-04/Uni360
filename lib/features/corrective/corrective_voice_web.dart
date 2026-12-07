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
    showDialog<CorrectiveVoice>(
      context: context,
      barrierDismissible: false,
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
      _startSpeech(stream.getAudioTracks().toDart.first);
      _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (!mounted) return;
        if (_elapsed.elapsed.inSeconds >= 60) _stop();
        setState(() {});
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
    if (_url case final url?) web.URL.revokeObjectURL(url);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _recorder?.state;
    final active = state == 'recording' || state == 'paused';
    return AlertDialog(
      icon: Icon(Icons.mic, color: Theme.of(context).colorScheme.primary),
      title: const Text('Voice message'),
      content: Text(
        _error ??
            (_draft != null
                ? 'Listen back before attaching your message.'
                : active
                ? '${state == 'paused' ? 'Paused' : 'Recording'} · ${_elapsed.elapsed.inSeconds}s'
                : 'Record up to 60 seconds. Campus operations can listen to your message.'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (active)
          IconButton(
            tooltip: state == 'paused' ? 'Resume' : 'Pause',
            icon: Icon(state == 'paused' ? Icons.play_arrow : Icons.pause),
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
        if (active) FilledButton(onPressed: _stop, child: const Text('Finish')),
        if (state == null)
          FilledButton(
            onPressed: _starting ? null : _start,
            child: const Text('Record'),
          ),
        if (_draft != null && !_saving) ...[
          IconButton(
            tooltip: 'Play recorded message',
            icon: const Icon(Icons.play_circle_outline),
            onPressed: () {
              _player?.pause();
              _player = web.HTMLAudioElement()..src = _url!;
              unawaited(_player!.play().toDart);
            },
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _draft),
            child: const Text('Send'),
          ),
        ],
      ],
    );
  }
}
