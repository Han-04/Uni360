import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'corrective_voice_recorder.dart';
export 'corrective_voice_recorder.dart' show CorrectiveVoice;

bool get correctiveVoiceAvailable =>
    globalContext.has('MediaRecorder') &&
    web.MediaRecorder.isTypeSupported('audio/webm');

Future<CorrectiveVoice?> recordCorrectiveVoice(BuildContext context) =>
    showCorrectiveVoiceRecorder(context, _WebVoiceBackend());

Future<void> previewCorrectiveVoice(BuildContext context, Uint8List bytes) =>
    showCorrectiveVoicePreview(context, _WebVoiceBackend(), bytes);

class _WebVoiceBackend implements CorrectiveVoiceBackend {
  web.MediaRecorder? _recorder;
  web.MediaStream? _stream;
  web.AudioContext? _audio;
  web.AnalyserNode? _analyser;
  web.HTMLAudioElement? _player;
  final _previewPlaying = ValueNotifier(false);
  String? _url;
  static const _sampleCount = 2048;
  final _samples = Uint8List(_sampleCount).toJS;

  @override
  ValueListenable<bool> get previewPlaying => _previewPlaying;

  void _syncPreview() {
    final player = _player;
    _previewPlaying.value =
        player != null &&
        !player.paused &&
        !player.ended &&
        player.error == null;
  }

  late final _previewListener = ((web.Event _) => _syncPreview()).toJS;
  static const _previewEvents = ['play', 'pause', 'ended', 'error'];

  @override
  Future<void> start() async {
    // Request Web Audio activation while the Record tap is still active.
    try {
      final audio = web.AudioContext();
      _audio = audio;
      unawaited(_activateMeter(audio));
    } catch (_) {
      // Recording remains usable without microphone metering.
    }
    try {
      final stream = await web.window.navigator.mediaDevices
          .getUserMedia(web.MediaStreamConstraints(audio: true.toJS))
          .toDart;
      _stream = stream;
      final recorder = web.MediaRecorder(
        stream,
        web.MediaRecorderOptions(mimeType: 'audio/webm'),
      );
      recorder.start();
      _recorder = recorder;
    } catch (_) {
      await _releaseCapture();
      rethrow;
    }
    try {
      final audio = _audio;
      final stream = _stream;
      if (audio == null || stream == null) return;
      final analyser = audio.createAnalyser()..fftSize = _sampleCount;
      audio.createMediaStreamSource(stream).connect(analyser);
      _analyser = analyser;
    } catch (_) {
      // Recording remains usable without microphone metering.
    }
  }

  Future<void> _activateMeter(web.AudioContext audio) async {
    try {
      await audio.resume().toDart;
    } catch (_) {
      // Browser audio policy may leave the meter suspended.
    }
  }

  @override
  Future<void> pause() async => _recorder!.pause();

  @override
  Future<void> resume() async {
    if (_audio case final audio? when audio.state == 'suspended') {
      unawaited(_activateMeter(audio));
    }
    _recorder!.resume();
  }

  @override
  Future<Uint8List?> stop() async {
    final recorder = _recorder;
    if (recorder == null || recorder.state == 'inactive') return null;
    final chunks = <web.Blob>[];
    final stopped = Completer<void>();
    recorder.addEventListener(
      'dataavailable',
      ((web.BlobEvent event) {
        if (event.data.size > 0) chunks.add(event.data);
      }).toJS,
    );
    recorder.addEventListener(
      'stop',
      ((web.Event _) {
        if (!stopped.isCompleted) stopped.complete();
      }).toJS,
    );
    try {
      recorder.stop();
      await stopped.future.timeout(const Duration(seconds: 5));
      final blob = web.Blob(
        chunks.toJS,
        web.BlobPropertyBag(type: 'audio/webm'),
      );
      return (await blob.arrayBuffer().toDart).toDart.asUint8List();
    } finally {
      await _releaseCapture();
    }
  }

  @override
  Future<double?> level() async {
    final analyser = _analyser;
    if (analyser == null || _audio?.state != 'running') return null;
    analyser.getByteTimeDomainData(_samples);
    var peak = 0;
    for (final sample in _samples.toDart) {
      final amplitude = (sample - 128).abs();
      if (amplitude > peak) peak = amplitude;
    }
    return peak / 128;
  }

  @override
  Future<void> play(Uint8List bytes) async {
    var player = _player;
    if (player == null) {
      final url = web.URL.createObjectURL(
        web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: 'audio/webm')),
      );
      _url = url;
      player = web.HTMLAudioElement()..src = url;
      _player = player;
      for (final event in _previewEvents) {
        player.addEventListener(event, _previewListener);
      }
    }
    if (player.ended) player.currentTime = 0;
    await player.play().toDart;
    _syncPreview();
  }

  @override
  Future<void> pausePreview() async {
    _player?.pause();
    _syncPreview();
  }

  Future<void> _releaseCapture() async {
    _recorder = null;
    for (final track
        in _stream?.getTracks().toDart ?? <web.MediaStreamTrack>[]) {
      track.stop();
    }
    _stream = null;
    _analyser = null;
    final audio = _audio;
    _audio = null;
    if (audio != null) {
      try {
        await audio.close().toDart;
      } catch (_) {}
    }
  }

  @override
  Future<void> close() async {
    if (_player case final player?) {
      for (final event in _previewEvents) {
        player.removeEventListener(event, _previewListener);
      }
      player.pause();
    }
    _player = null;
    _syncPreview();
    if (_url case final url?) web.URL.revokeObjectURL(url);
    _url = null;
    await _releaseCapture();
  }
}
