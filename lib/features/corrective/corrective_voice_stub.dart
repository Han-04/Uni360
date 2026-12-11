import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import 'corrective_voice_recorder.dart';
export 'corrective_voice_recorder.dart' show CorrectiveVoice;

const _voiceChannel = MethodChannel('uni360/repair_voice');
bool get correctiveVoiceAvailable => const {
  TargetPlatform.android,
  TargetPlatform.iOS,
}.contains(defaultTargetPlatform);

Future<CorrectiveVoice?> recordCorrectiveVoice(BuildContext context) =>
    showCorrectiveVoiceRecorder(context, _NativeVoiceBackend());

Future<void> previewCorrectiveVoice(BuildContext context, Uint8List bytes) =>
    showCorrectiveVoicePreview(context, _NativeVoiceBackend(), bytes);

class _NativeVoiceBackend implements CorrectiveVoiceBackend {
  VideoPlayerController? _player;
  final _previewPlaying = ValueNotifier(false);
  Directory? _previewDirectory;
  bool _recording = false;

  @override
  ValueListenable<bool> get previewPlaying => _previewPlaying;

  void _syncPreview() =>
      _previewPlaying.value = _player?.value.isPlaying ?? false;

  @override
  Future<void> start() async {
    try {
      await _voiceChannel.invokeMethod<void>('start');
      _recording = true;
    } on MissingPluginException {
      throw const FormatException(
        'Reinstall the updated Uni360 app to enable microphone recording.',
      );
    } on PlatformException catch (error) {
      throw FormatException(error.message ?? 'Could not start recording.');
    }
  }

  @override
  Future<void> pause() => _voiceChannel.invokeMethod<void>('pause');

  @override
  Future<void> resume() => _voiceChannel.invokeMethod<void>('resume');

  @override
  Future<Uint8List?> stop() async {
    try {
      return await _voiceChannel.invokeMethod<Uint8List>('stop');
    } finally {
      _recording = false;
    }
  }

  @override
  Future<double?> level() async =>
      (await _voiceChannel.invokeMethod<num>('level'))?.toDouble();

  @override
  Future<void> play(Uint8List bytes) async {
    var player = _player;
    if (player == null) {
      final temp = await getTemporaryDirectory();
      final directory = await temp.createTemp('uni360-voice-');
      _previewDirectory = directory;
      final file = await File('${directory.path}/message.m4a')
          .writeAsBytes(bytes);
      player = VideoPlayerController.file(file);
      try {
        await player.initialize();
        _player = player;
        player.addListener(_syncPreview);
      } catch (_) {
        await player.dispose();
        await directory.delete(recursive: true);
        _previewDirectory = null;
        rethrow;
      }
    }
    if (player.value.isCompleted) await player.seekTo(Duration.zero);
    await player.play();
  }

  @override
  Future<void> pausePreview() async => await _player?.pause();

  @override
  Future<void> close() async {
    if (_recording) {
      _recording = false;
      try {
        await _voiceChannel.invokeMethod<void>('cancel');
      } on Exception {
        // The native recorder may already have stopped.
      }
    }
    try {
      final player = _player;
      _player = null;
      player?.removeListener(_syncPreview);
      _syncPreview();
      await player?.dispose();
      await _previewDirectory?.delete(recursive: true);
    } on Exception {
      // Temporary previews are also cleared by the operating system.
    }
  }
}
