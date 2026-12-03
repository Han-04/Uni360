import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/theme/neomorphic_theme.dart';
import '../widgets/work_evidence_video.dart';

enum EvidenceVideoChoice { retake, upload }

class WorkEvidenceVideoReview extends StatefulWidget {
  const WorkEvidenceVideoReview({
    super.key,
    required this.recording,
    required this.darkAppearance,
  });

  final File recording;
  final ValueNotifier<bool>? darkAppearance;

  @override
  State<WorkEvidenceVideoReview> createState() =>
      _WorkEvidenceVideoReviewState();
}

class _WorkEvidenceVideoReviewState extends State<WorkEvidenceVideoReview> {
  late final _player = VideoPlayerController.file(widget.recording);
  late final _loading = _player.initialize();

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NeomorphicPage(
    title: 'Review video',
    darkAppearance: widget.darkAppearance,
    builder: (context, palette) => FutureBuilder<void>(
      future: _loading,
      builder: (context, snapshot) => ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: _player,
        builder: (context, value, _) {
          final failed = snapshot.hasError || value.hasError;
          final ready = value.isInitialized && !failed;
          return Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: NeomorphicPanel(
                        palette: palette,
                        prominent: true,
                        padding: const EdgeInsets.all(8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: ready
                              ? WorkEvidenceVideoPlayback(
                                  player: _player,
                                  value: value,
                                )
                              : Center(
                                  child: failed
                                      ? const Padding(
                                          padding: EdgeInsets.all(16),
                                          child: Text(
                                            'Could not play this recording. Retake the video to try again.',
                                            textAlign: TextAlign.center,
                                          ),
                                        )
                                      : CircularProgressIndicator(
                                          color: palette.link,
                                          semanticsLabel: 'Preparing preview',
                                        ),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    NeomorphicPrimaryButton(
                      onPressed: ready
                          ? () => Navigator.pop(
                              context,
                              EvidenceVideoChoice.upload,
                            )
                          : null,
                      icon: Icons.cloud_upload_outlined,
                      label: 'Upload video',
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () =>
                          Navigator.pop(context, EvidenceVideoChoice.retake),
                      icon: const Icon(Icons.videocam_outlined),
                      label: const Text('Retake video'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
