import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/link.dart';
import 'package:video_player/video_player.dart';

class WorkEvidenceVideo extends StatefulWidget {
  const WorkEvidenceVideo({super.key, required this.url});

  final String url;

  @override
  State<WorkEvidenceVideo> createState() => _WorkEvidenceVideoState();
}

class _WorkEvidenceVideoState extends State<WorkEvidenceVideo> {
  final _usesExternalPlayer =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);
  VideoPlayerController? _player;
  Future<void>? _loading;

  @override
  void initState() {
    super.initState();
    if (!_usesExternalPlayer) {
      final player = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      _player = player;
      _loading = player.initialize();
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Widget _externalLink() => Center(
    child: Link(
      uri: Uri.parse(widget.url),
      target: LinkTarget.blank,
      builder: (context, open) => OutlinedButton.icon(
        onPressed: open,
        icon: const Icon(Icons.open_in_new),
        label: const Text('Open video in browser'),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final player = _player;
    if (player == null) return _externalLink();
    return FutureBuilder<void>(
      future: _loading,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _externalLink();
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(semanticsLabel: 'Loading video'),
          );
        }
        return ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: player,
          builder: (context, value, _) => value.hasError
              ? _externalLink()
              : WorkEvidenceVideoPlayback(player: player, value: value),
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
  });

  final VideoPlayerController player;
  final VideoPlayerValue value;

  @override
  Widget build(BuildContext context) {
    final duration = value.duration.inMilliseconds;
    return Column(
      children: [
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
              tooltip: value.isPlaying ? 'Pause video' : 'Play video',
              icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
              onPressed: value.isPlaying ? player.pause : player.play,
            ),
            Expanded(
              child: Slider(
                value: duration == 0
                    ? 0
                    : (value.position.inMilliseconds / duration)
                          .clamp(0, 1)
                          .toDouble(),
                semanticFormatterCallback: (fraction) =>
                    '${(fraction * 100).round()}% of video',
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
