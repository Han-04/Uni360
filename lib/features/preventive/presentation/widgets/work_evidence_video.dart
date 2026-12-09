import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

class WorkEvidenceVideo extends StatefulWidget {
  const WorkEvidenceVideo({
    super.key,
    required this.url,
    this.autoplay = false,
    this.audioOnly = false,
  });

  final String url;
  final bool autoplay;
  final bool audioOnly;

  @override
  State<WorkEvidenceVideo> createState() => _WorkEvidenceVideoState();
}

class _WorkEvidenceVideoState extends State<WorkEvidenceVideo> {
  final _unsupportedPlatform =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);
  VideoPlayerController? _player;
  Future<void>? _loading;

  @override
  void initState() {
    super.initState();
    if (!_unsupportedPlatform) {
      final player = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      _player = player;
      _loading = _initialize(player);
    }
  }

  Future<void> _initialize(VideoPlayerController player) async {
    await player.initialize();
    if (!mounted || !widget.autoplay || (kIsWeb && widget.audioOnly)) return;
    try {
      if (kIsWeb) await player.setVolume(0);
      if (!mounted) return;
      await player.play();
    } on Exception {
      // Browser autoplay rules may require a press on the player controls.
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Widget _message(String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(message, textAlign: TextAlign.center),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final media = widget.audioOnly ? 'voice message' : 'video';
    if (player == null) {
      return _message('In-app playback is unavailable on this platform.');
    }
    return FutureBuilder<void>(
      future: _loading,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _message('Could not play the $media.');
        if (snapshot.connectionState != ConnectionState.done) {
          return Center(
            child: CircularProgressIndicator(semanticsLabel: 'Loading $media'),
          );
        }
        return ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: player,
          builder: (context, value, _) => value.hasError
              ? _message('Could not play the $media.')
              : WorkEvidenceVideoPlayback(
                  player: player,
                  value: value,
                  audioOnly: widget.audioOnly,
                ),
        );
      },
    );
  }
}

class WorkEvidenceVideoPlayback extends StatelessWidget {
  const WorkEvidenceVideoPlayback({
    super.key,
    required this.player,
    required this.value,
    this.audioOnly = false,
  });

  final VideoPlayerController player;
  final VideoPlayerValue value;
  final bool audioOnly;

  @override
  Widget build(BuildContext context) {
    final duration = value.duration.inMilliseconds;
    final media = audioOnly ? 'voice message' : 'video';
    return Column(
      mainAxisSize: audioOnly ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (!audioOnly)
          Expanded(
            child: ColoredBox(
              color: const Color(0xFF101523),
              child: Center(
                child: AspectRatio(
                  aspectRatio: value.aspectRatio,
                  child: VideoPlayer(player),
                ),
              ),
            ),
          ),
        Row(
          children: [
            IconButton(
              tooltip: value.isPlaying ? 'Pause $media' : 'Play $media',
              icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
              onPressed: value.isPlaying ? player.pause : player.play,
            ),
            if (!audioOnly)
              IconButton(
                tooltip: value.volume == 0 ? 'Unmute video' : 'Mute video',
                icon: Icon(
                  value.volume == 0 ? Icons.volume_off : Icons.volume_up,
                ),
                onPressed: () => player.setVolume(value.volume == 0 ? 1 : 0),
              ),
            Expanded(
              child: Slider(
                value: duration == 0
                    ? 0
                    : (value.position.inMilliseconds / duration)
                          .clamp(0, 1)
                          .toDouble(),
                semanticFormatterCallback: (fraction) =>
                    '${(fraction * 100).round()}% of $media',
                onChanged: duration == 0
                    ? null
                    : (fraction) => player.seekTo(
                        Duration(milliseconds: (duration * fraction).round()),
                      ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
