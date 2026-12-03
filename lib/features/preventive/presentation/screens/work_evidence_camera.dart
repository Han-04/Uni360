import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/neomorphic_theme.dart';
import '../../data/assigned_work_repository.dart';

class WorkEvidenceCamera extends StatefulWidget {
  const WorkEvidenceCamera({
    super.key,
    this.darkAppearance,
    this.recordVideo = false,
  });

  final ValueNotifier<bool>? darkAppearance;
  final bool recordVideo;

  @override
  State<WorkEvidenceCamera> createState() => _WorkEvidenceCameraState();
}

class _WorkEvidenceCameraState extends State<WorkEvidenceCamera>
    with WidgetsBindingObserver {
  CameraController? _camera;
  Future<void> _closing = Future.value();
  int _request = 0;
  bool _paused = false, _taking = false;
  String? _error;
  Timer? _recordingLimit;
  static const _maxVideoSeconds = 20;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  Future<void> _open() async {
    final request = ++_request;
    setState(() => _error = null);
    try {
      await _closing;
      if (!mounted || request != _request) return;
      final devices = await availableCameras();
      if (!mounted || request != _request) return;
      if (devices.isEmpty) {
        throw CameraException(
          'NoCamera',
          'This device has no available camera.',
        );
      }
      final selected = devices.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => devices.first,
      );
      final camera = CameraController(
        selected,
        widget.recordVideo ? ResolutionPreset.medium : ResolutionPreset.high,
        enableAudio: widget.recordVideo,
        videoBitrate: widget.recordVideo ? 2000000 : null,
      );
      _camera = camera;
      await camera.initialize();
      if (mounted && request == _request) setState(() {});
    } on CameraException catch (error) {
      if (!mounted || request != _request) return;
      _release();
      setState(
        () => _error = switch (error.code) {
          'CameraAccessDenied' || 'CameraAccessDeniedWithoutPrompt' =>
            'Allow camera access for Uni360 in device settings.',
          'CameraAccessRestricted' =>
            'Camera access is restricted on this device.',
          'AudioAccessDenied' || 'AudioAccessDeniedWithoutPrompt' =>
            'Allow microphone access for Uni360 to record video.',
          'AudioAccessRestricted' =>
            'Microphone access is restricted on this device.',
          'NoCamera' => 'This device has no available camera.',
          _ => 'Could not open the camera. Try again.',
        },
      );
    } on Exception {
      if (!mounted || request != _request) return;
      _release();
      setState(() => _error = 'Could not open the camera. Try again.');
    }
  }

  void _release() {
    ++_request;
    _recordingLimit?.cancel();
    final camera = _camera;
    _camera = null;
    if (camera != null) {
      _closing = camera.dispose().catchError((Object _) {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _paused = true;
      _release();
      setState(() {});
    } else if (state == AppLifecycleState.resumed && _paused) {
      _paused = false;
      _open();
    }
  }

  Future<void> _take() async {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized || _taking) return;
    setState(() {
      _taking = true;
      _error = null;
    });
    File? temporaryFile;
    try {
      final video = widget.recordVideo;
      if (video && !camera.value.isRecordingVideo) {
        await camera.startVideoRecording(enablePersistentRecording: false);
        if (!mounted || _camera != camera) return;
        _recordingLimit = Timer(
          const Duration(seconds: _maxVideoSeconds),
          _take,
        );
        return;
      }
      _recordingLimit?.cancel();
      final evidence = video
          ? await camera.stopVideoRecording()
          : await camera.takePicture();
      temporaryFile = File(evidence.path);
      if (!mounted || _camera != camera) return;
      if (await evidence.length() > AssignedWorkRepository.maxEvidenceBytes) {
        if (mounted) {
          setState(
            () => _error = video
                ? 'This video is over 10 MB. Record a shorter clip.'
                : 'This photo is over 10 MB. Try taking another.',
          );
        }
        return;
      }
      if (mounted && _camera == camera) {
        Navigator.pop<File>(context, temporaryFile);
        temporaryFile = null;
      }
    } on Exception {
      if (mounted && _camera == camera) {
        setState(
          () => _error = widget.recordVideo
              ? 'Could not record the video. Try again.'
              : 'Could not take the photo. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _taking = false);
      if (temporaryFile != null) await discardCapturedEvidence(temporaryFile);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NeomorphicPage(
    title: widget.recordVideo ? 'Record evidence video' : 'Take evidence photo',
    titleStyle: MediaQuery.sizeOf(context).width < 360
        ? const TextStyle(fontSize: 18)
        : null,
    darkAppearance: widget.darkAppearance,
    builder: _cameraView,
  );

  Widget _cameraView(BuildContext context, NeomorphicPalette palette) {
    final camera = _camera;
    final ready = camera != null && camera.value.isInitialized;
    final recording = ready && camera.value.isRecordingVideo;
    final error = _error;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: NeomorphicPanel(
                  palette: palette,
                  prominent: true,
                  padding: const EdgeInsets.all(8),
                  child: ready
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: ColoredBox(
                            color: const Color(0xFF101523),
                            child: Center(child: CameraPreview(camera)),
                          ),
                        )
                      : Center(
                          child: error == null
                              ? CircularProgressIndicator(
                                  color: palette.link,
                                  semanticsLabel: 'Opening camera',
                                )
                              : SingleChildScrollView(
                                  padding: const EdgeInsets.all(18),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const NeomorphicIconTile(
                                        Icons.no_photography_outlined,
                                      ),
                                      const SizedBox(height: 14),
                                      Text(error, textAlign: TextAlign.center),
                                    ],
                                  ),
                                ),
                        ),
                ),
              ),
              if (ready && error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              if (widget.recordVideo && ready) ...[
                Text(
                  recording
                      ? 'Recording… Stops after $_maxVideoSeconds seconds.'
                      : 'Record up to $_maxVideoSeconds seconds with sound.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.muted),
                ),
                const SizedBox(height: 8),
              ],
              NeomorphicPrimaryButton(
                onPressed: _taking
                    ? null
                    : ready
                    ? _take
                    : error != null
                    ? _open
                    : null,
                icon: !ready
                    ? Icons.refresh
                    : recording
                    ? Icons.stop_rounded
                    : widget.recordVideo
                    ? Icons.videocam_outlined
                    : Icons.photo_camera_outlined,
                label: _taking
                    ? 'Capturing…'
                    : ready
                    ? recording
                          ? 'Stop recording'
                          : widget.recordVideo
                          ? 'Record video'
                          : 'Capture photo'
                    : error == null
                    ? 'Opening camera…'
                    : 'Retry camera',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> discardCapturedEvidence(File file) async {
  try {
    await file.delete();
  } on FileSystemException {
    // Cleanup is best effort for files already removed from the camera cache.
  }
}
