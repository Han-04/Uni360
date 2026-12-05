import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/neomorphic_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../data/campus_position.dart';
import '../widgets/campus_map.dart';

class WorkOrderResult extends StatefulWidget {
  const WorkOrderResult({
    super.key,
    required this.palette,
    required this.title,
    this.position,
    this.recordedAt,
    this.error,
  });

  final NeomorphicPalette palette;
  final String title;
  final CampusPosition? position;
  final DateTime? recordedAt;
  final String? error;

  @override
  State<WorkOrderResult> createState() => _WorkOrderResultState();
}

class _WorkOrderResultState extends State<WorkOrderResult> {
  bool _fitPosition = true;

  @override
  Widget build(BuildContext context) {
    final success = widget.error == null;
    final color = success ? const Color(0xFF087F70) : const Color(0xFFB43132);
    final position = widget.position;
    final beyondMap =
        position != null &&
        !CampusProjection.covers(position.latitude, position.longitude);
    final visiblePosition = _fitPosition || !beyondMap ? position : null;
    final recordedAt = widget.recordedAt;
    final theme = Theme.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(16),
      constraints: const BoxConstraints(maxWidth: 440),
      child: NeomorphicPanel(
        palette: widget.palette,
        prominent: true,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: CircleAvatar(
                  radius: 27,
                  backgroundColor: color,
                  foregroundColor: Colors.white,
                  child: Icon(
                    success ? Icons.check_rounded : Icons.close_rounded,
                    size: 34,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                widget.title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (widget.error case final error?) ...[
                const SizedBox(height: 6),
                Text(error, textAlign: TextAlign.center),
                const SizedBox(height: 14),
                Text(
                  'TAR UMT Kuala Lumpur campus',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: CampusMap(
                    label: visiblePosition == null
                        ? 'Map showing the TAR UMT campus boundary'
                        : 'Map showing the TAR UMT campus boundary and your GPS location',
                    aspectRatio: 1.55,
                    position: visiblePosition,
                    fitPosition: _fitPosition,
                    showVerificationBoundary: true,
                    dark: widget.palette.dark,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    _legend(
                      Icons.crop_square_rounded,
                      widget.palette.dark
                          ? const Color(0xFF83DDBA)
                          : const Color(0xFF157455),
                      'Campus boundary',
                    ),
                    if (visiblePosition != null)
                      _legend(
                        Icons.circle,
                        widget.palette.dark
                            ? const Color(0xFF85AEFF)
                            : const Color(0xFF2563EB),
                        'Your location',
                      ),
                  ],
                ),
                if (beyondMap)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () =>
                          setState(() => _fitPosition = !_fitPosition),
                      child: Text(
                        _fitPosition
                            ? 'Focus on campus'
                            : 'Show both locations',
                      ),
                    ),
                  ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: () => launchUrl(
                      Uri.https('www.openstreetmap.org', '/copyright'),
                    ),
                    child: const Text('© OpenStreetMap contributors'),
                  ),
                ),
              ],
              if (recordedAt != null) ...[
                const SizedBox(height: 14),
                Text('Date · ${dateLabel(recordedAt)}'),
                Text(
                  'Time · ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(recordedAt), alwaysUse24HourFormat: false)} Malaysia time',
                ),
              ],
              const SizedBox(height: 12),
              NeomorphicPrimaryButton(
                onPressed: () => Navigator.pop(context),
                label: 'OK',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _legend(IconData icon, Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: color, size: 14),
      const SizedBox(width: 5),
      Text(label),
    ],
  );
}
