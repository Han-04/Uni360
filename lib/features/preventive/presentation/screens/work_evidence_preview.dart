import 'package:flutter/material.dart';

import '../../../../core/theme/neomorphic_theme.dart';
import '../widgets/work_evidence_video.dart';

class WorkEvidencePreview extends StatefulWidget {
  const WorkEvidencePreview({
    super.key,
    required this.loadPhotoUrl,
    required this.photoLabel,
    this.darkAppearance,
    this.video = false,
  });

  final Future<String> Function() loadPhotoUrl;
  final String photoLabel;
  final ValueNotifier<bool>? darkAppearance;
  final bool video;

  @override
  State<WorkEvidencePreview> createState() => _WorkEvidencePreviewState();
}

class _WorkEvidencePreviewState extends State<WorkEvidencePreview> {
  late final _photoUrl = Future<String>.sync(widget.loadPhotoUrl);

  @override
  Widget build(BuildContext context) => NeomorphicPage(
    title: widget.video ? 'Evidence video' : 'Evidence photo',
    darkAppearance: widget.darkAppearance,
    builder: (context, palette) => Padding(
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
                    child: FutureBuilder<String>(
                      future: _photoUrl,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return _message(
                            widget.video
                                ? 'Could not open the video.'
                                : 'Could not open the photo.',
                          );
                        }
                        final url = snapshot.data;
                        if (url == null) return _loading(palette);
                        if (widget.video) return WorkEvidenceVideo(url: url);
                        return Image.network(
                          url,
                          fit: BoxFit.contain,
                          semanticLabel: widget.photoLabel,
                          frameBuilder: (_, child, frame, _) => frame == null
                              ? _loading(palette)
                              : ColoredBox(
                                  color: const Color(0xFF101523),
                                  child: child,
                                ),
                          errorBuilder: (_, _, _) =>
                              _message('Could not load the photo.'),
                        );
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              NeomorphicPrimaryButton(
                onPressed: () => Navigator.pop(context),
                icon: Icons.close_rounded,
                label: 'Close',
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _loading(NeomorphicPalette palette) => Center(
    child: CircularProgressIndicator(
      color: palette.link,
      semanticsLabel: widget.video
          ? 'Loading evidence video'
          : 'Loading evidence photo',
    ),
  );

  Widget _message(String message) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          NeomorphicIconTile(
            widget.video
                ? Icons.videocam_off_outlined
                : Icons.broken_image_outlined,
          ),
          const SizedBox(height: 14),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}
