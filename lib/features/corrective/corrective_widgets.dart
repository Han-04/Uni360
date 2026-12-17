import 'package:flutter/material.dart';

import '../../core/utils/formatters.dart';

import '../../core/theme/app_theme.dart';
import '../preventive/presentation/widgets/work_evidence_video.dart';
import 'corrective_repository.dart';

const correctiveAccent = Color(0xFFC3472E);
const correctiveTint = Color(0xFFFFEDE7);
const _withdrawnInk = Color(0xFF9F161C);
const _withdrawnFill = Color(0xFFFFE6E7);
const _pendingInk = Color(0xFF755200);
const _pendingFill = Color(0xFFFFF0A7);
const _successInk = Color(0xFF16623A);
const _successFill = Color(0xFFD8F5E4);

Future<bool> confirmPendingReportEdit(
  BuildContext context,
  CorrectiveIncident incident,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        icon: const Icon(Icons.edit_outlined),
        title: Text('Edit report ${incident.reference}?'),
        content: const Text(
          'You can change the report details or replace the attachment. '
          'You’ll review your changes before saving.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Continue to edit'),
          ),
        ],
      ),
    ) ??
    false;

MaterialPageRoute<T> correctivePage<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  ThemeData? theme,
}) {
  final pageTheme = theme ?? Theme.of(context);
  return MaterialPageRoute<T>(
    builder: (_) => Theme(
      data: pageTheme,
      child: Builder(builder: builder),
    ),
  );
}

String correctiveTime(DateTime value) {
  final date = value.toUtc().add(const Duration(hours: 8));
  final month = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][date.month - 1];
  return '${date.day} $month · ${timeLabel(date)}';
}

Widget correctiveGap([double height = 12]) => SizedBox(height: height);

String correctiveDuration(Duration duration) {
  final elapsed = duration.isNegative ? Duration.zero : duration;
  return [
    elapsed.inHours,
    elapsed.inMinutes % 60,
    elapsed.inSeconds % 60,
  ].map((value) => value.toString().padLeft(2, '0')).join(':');
}

class CorrectiveHero extends StatelessWidget {
  const CorrectiveHero({
    super.key,
    required this.title,
    required this.subtitle,
    this.icon = Icons.handyman_outlined,
    this.gradientColors = const [Color(0xFF10243D), Color(0xFF154D59)],
  });
  final String title, subtitle;
  final IconData icon;
  final List<Color> gradientColors;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      gradient: LinearGradient(colors: gradientColors),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Stack(
      children: [
        Positioned(
          right: -18,
          bottom: -34,
          child: Icon(
            icon,
            size: 175,
            color: Colors.white.withValues(alpha: .09),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: const Color(0xFF87E3D1), size: 28),
              correctiveGap(16),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 29,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                ),
              ),
              correctiveGap(8),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Color(0xFFE0EEF3),
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class CorrectivePanel extends StatelessWidget {
  const CorrectivePanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final card = CardTheme.of(context);
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: card.color ?? colors.surface,
      elevation: card.elevation ?? 0,
      shadowColor: card.shadowColor,
      clipBehavior: Clip.antiAlias,
      shape:
          card.shape ??
          RoundedRectangleBorder(
            side: BorderSide(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(16),
          ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class CorrectiveBadge extends StatelessWidget {
  const CorrectiveBadge(
    this.label, {
    super.key,
    this.alert = false,
    this.foreground,
    this.background,
  });
  factory CorrectiveBadge.priority(String urgency) => urgency == 'Medium'
      ? const CorrectiveBadge(
          'Medium',
          foreground: Color(0xFFAD4400),
          background: Color(0xFFFFEBD9),
        )
      : CorrectiveBadge(urgency, alert: correctiveHighPriority(urgency));

  factory CorrectiveBadge.status(
    CorrectiveIncident incident, {
    bool reporterView = false,
  }) {
    final status = reporterView ? incident.reporterStatus : incident.status;
    final (foreground, background) = switch (status) {
      _ when incident.withdrawn => (_withdrawnInk, _withdrawnFill),
      'reported' ||
      'needs_info' ||
      'inspection' ||
      'submitted' => (_pendingInk, _pendingFill),
      'approved' || 'resolved' => (_successInk, _successFill),
      'escalated' ||
      'rework' ||
      'rejected' => (correctiveAccent, correctiveTint),
      _ => (null, null),
    };
    return CorrectiveBadge(
      reporterView ? incident.reporterStatusLabel : incident.statusLabel,
      foreground: foreground,
      background: background,
    );
  }

  final String label;
  final bool alert;
  final Color? foreground, background;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color:
          background ??
          (alert
              ? correctiveTint
              : Theme.of(context).colorScheme.primary.withValues(alpha: .10)),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Text(
        label,
        style: TextStyle(
          color:
              foreground ??
              (alert
                  ? const Color(0xFF9D3320)
                  : Theme.of(context).colorScheme.primary),
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class CorrectiveOverdueIcon extends StatelessWidget {
  const CorrectiveOverdueIcon(this.target, {super.key});

  final DateTime target;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Overdue · Target ${correctiveTime(target)}',
    child: Icon(
      Icons.error_outline_rounded,
      size: 20,
      color: Theme.of(context).colorScheme.error,
    ),
  );
}

class CorrectiveOverdue extends StatelessWidget {
  const CorrectiveOverdue(this.target, {super.key});

  final DateTime target;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        CorrectiveBadge(
          'Overdue',
          foreground: colors.onErrorContainer,
          background: colors.errorContainer,
        ),
        Text(
          'Target: ${correctiveTime(target)}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class IncidentTile extends StatelessWidget {
  const IncidentTile(
    this.incident, {
    super.key,
    required this.onOpen,
    this.selected = false,
    this.reporterView = false,
    this.assisting = false,
    this.showDeadline = false,
  });
  final CorrectiveIncident incident;
  final VoidCallback onOpen;
  final bool selected;
  final bool reporterView;
  final bool assisting;
  final bool showDeadline;

  @override
  Widget build(BuildContext context) => Material(
    color: selected
        ? Theme.of(context).colorScheme.primary.withValues(alpha: .10)
        : Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(
        color: selected
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.outlineVariant,
      ),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 7,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        incident.reference,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      CorrectiveBadge.priority(incident.urgency),
                      if (assisting)
                        const CorrectiveBadge('Assist')
                      else
                        CorrectiveBadge.status(
                          incident,
                          reporterView: reporterView,
                        ),
                      if (incident.reportAmount > 1)
                        Text('${incident.reportAmount} reports'),
                      if (incident.target case final target?
                          when showDeadline && incident.overdue)
                        CorrectiveOverdueIcon(target),
                    ],
                  ),
                  correctiveGap(8),
                  Text(
                    incident.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                  correctiveGap(4),
                  Text(
                    incident.facility,
                    style: const TextStyle(color: AppColors.muted),
                  ),
                  if (incident.worker != null)
                    Text(
                      'Assigned to ${incident.worker}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    ),
  );
}

class CorrectiveHeading extends StatelessWidget {
  const CorrectiveHeading(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Text(
    title,
    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
  );
}

class CorrectiveMessage extends StatelessWidget {
  const CorrectiveMessage(
    this.message, {
    super.key,
    this.onRetry,
    this.icon = Icons.info_outline,
  });
  final String message;
  final VoidCallback? onRetry;
  final IconData icon;

  @override
  Widget build(BuildContext context) => CorrectivePanel(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
        if (onRetry != null)
          TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}

class CorrectiveHistory extends StatelessWidget {
  const CorrectiveHistory(this.events, {super.key});
  final List<CorrectiveRow> events;

  @override
  Widget build(BuildContext context) => CorrectivePanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const CorrectiveHeading('Incident history'),
        for (final event in events)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 5, right: 10),
                  child: Icon(
                    Icons.circle,
                    size: 9,
                    color: event['event'] == 'Report withdrawn'
                        ? _withdrawnInk
                        : Theme.of(context).colorScheme.primary,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        event['event'] as String,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: event['event'] == 'Report withdrawn'
                              ? _withdrawnInk
                              : null,
                        ),
                      ),
                      Text(
                        '${event['actor_name']} · ${correctiveTime(DateTime.parse(event['occurred_at'] as String))}',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                      if ((event['note'] as String).isNotEmpty)
                        Text(event['note'] as String),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class CorrectivePhoto extends StatefulWidget {
  const CorrectivePhoto(
    this.repository,
    this.path, {
    super.key,
    required this.label,
    this.thumbnail = false,
    this.previewHeight,
  });
  final CorrectiveRepository repository;
  final String path, label;
  final bool thumbnail;
  final double? previewHeight;

  @override
  State<CorrectivePhoto> createState() => _CorrectivePhotoState();
}

class _CorrectivePhotoState extends State<CorrectivePhoto> {
  late final _thumbnail = widget.repository.photoUrl(widget.path);
  bool get _video => correctiveIsVideo(widget.path);

  Future<void> _open() async {
    final photo = widget.repository.photoUrl(widget.path);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(widget.label),
        content: SizedBox(
          width: 540,
          child: FutureBuilder(
            future: photo,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(correctiveError(snapshot.error!));
              }
              if (!snapshot.hasData) {
                return const Center(
                  heightFactor: 2,
                  child: CircularProgressIndicator(),
                );
              }
              if (_video) {
                return SizedBox(
                  height: MediaQuery.sizeOf(context).height * .48,
                  child: WorkEvidenceVideo(url: snapshot.data!, autoplay: true),
                );
              }
              return InteractiveViewer(
                child: Image.network(
                  snapshot.data!,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) =>
                      const Text('The photograph could not be displayed.'),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_video && widget.previewHeight != null) {
      return SizedBox(
        height: widget.previewHeight,
        child: FilledButton.tonalIcon(
          onPressed: _open,
          icon: const Icon(Icons.play_circle_outline),
          label: Text(widget.label),
        ),
      );
    }
    if (!widget.thumbnail && widget.previewHeight == null) {
      return OutlinedButton.icon(
        icon: Icon(_video ? Icons.videocam_outlined : Icons.photo_outlined),
        label: Text(widget.label),
        onPressed: _open,
      );
    }
    return Tooltip(
      message: widget.label,
      child: Material(
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(10),
        color: AppColors.background,
        child: InkWell(
          onTap: _open,
          child: SizedBox(
            width: widget.previewHeight == null ? 70 : double.infinity,
            height: widget.previewHeight ?? 70,
            child: FutureBuilder(
              future: _thumbnail,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(child: Text('Photo preview unavailable'));
                }
                if (!snapshot.hasData) return const Icon(Icons.photo_outlined);
                return Image.network(
                  snapshot.data!,
                  fit: widget.previewHeight == null
                      ? BoxFit.cover
                      : BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(Icons.photo_outlined),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class CorrectiveAttachmentHistory extends StatelessWidget {
  const CorrectiveAttachmentHistory(
    this.incident,
    this.repository, {
    super.key,
  });
  final CorrectiveIncident incident;
  final CorrectiveRepository repository;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('Previous report attachments'),
    children: [
      CorrectiveEvidenceGallery(
        repository: repository,
        paths: incident.priorReportPhotos,
      ),
    ],
  );
}

class CorrectiveReportRevisions extends StatelessWidget {
  const CorrectiveReportRevisions(this.incident, this.repository, {super.key});

  final CorrectiveIncident incident;
  final CorrectiveRepository repository;

  @override
  Widget build(BuildContext context) => CorrectiveDetailSection(
    title: 'Report submission history',
    icon: Icons.history,
    children: [
      for (final (index, revision) in incident.revisions.indexed)
        CorrectivePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              CorrectiveHeading(
                index == 0 ? 'Original submission' : 'Submission ${index + 1}',
              ),
              if (DateTime.tryParse('${revision['created_at']}')
                  case final date?)
                Text(correctiveTime(date)),
              Text(
                revision['title'] as String,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              correctiveGap(4),
              Text(revision['location'] as String),
              Text(revision['description'] as String),
              _GroupedEvidence(
                repository: repository,
                paths: (revision['attachments'] as List? ?? const [])
                    .whereType<String>()
                    .toSet()
                    .toList(),
              ),
            ],
          ),
        ),
    ],
  );
}

class IncidentSummary extends StatelessWidget {
  const IncidentSummary(
    this.incident,
    this.repository, {
    super.key,
    this.showHeading = true,
    this.reporterView = false,
    this.assisting = false,
  });
  final CorrectiveIncident incident;
  final CorrectiveRepository repository;
  final bool showHeading;
  final bool reporterView;
  final bool assisting;

  @override
  Widget build(BuildContext context) {
    final attachments = {
      ...incident.reportAttachments,
      ?incident.voicePath,
    }.toList();
    final linkedReference = incident.data['linked_reference'];
    final linkedStatus =
        correctiveStatuses[incident.data['linked_status']] ?? 'Awaiting review';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        CorrectivePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              if (!showHeading) const CorrectiveHeading('Priority'),
              Wrap(
                spacing: 8,
                runSpacing: 7,
                children: [
                  if (showHeading) CorrectiveBadge(incident.reference),
                  CorrectiveBadge.priority(incident.urgency),
                  if (showHeading && assisting)
                    const CorrectiveBadge('Assist')
                  else if (showHeading)
                    CorrectiveBadge.status(
                      incident,
                      reporterView: reporterView,
                    ),
                ],
              ),
              if (showHeading)
                Text(
                  incident.title,
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              if (!incident.verifiedPriority)
                const Text('AI estimate · Pending review'),
            ],
          ),
        ),
        CorrectiveDetailSection(
          icon: Icons.place_outlined,
          title: 'Location',
          children: [
            Text(
              incident.facility,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (incident.location.trim().isNotEmpty) Text(incident.location),
            if (incident.data['location_method'] == 'qr')
              const Text('Facility identified by QR'),
          ],
        ),
        if (incident.description.trim().isNotEmpty)
          CorrectiveDetailSection(
            icon: Icons.description_outlined,
            title: 'Reporter description',
            children: [Text(incident.description)],
          ),
        CorrectiveDetailSection(
          icon: Icons.info_outline,
          title: 'Report details',
          children: [
            _IncidentDetailField('Category', incident.category),
            _IncidentDetailField('Reported by', incident.reporter),
            _IncidentDetailField(
              'Reported on',
              correctiveTime(incident.created),
            ),
            if (incident.worker case final worker?)
              _IncidentDetailField('Assigned to', worker),
            if (incident.due case final due?)
              _IncidentDetailField('Response window ends', correctiveTime(due)),
            if (!reporterView && linkedReference is int)
              _IncidentDetailField(
                'Linked case',
                'CM-${linkedReference.toString().padLeft(4, '0')} · $linkedStatus',
              ),
            if (incident.data['feedback_rating'] case final int rating)
              _IncidentDetailField('Reporter feedback', '$rating/5'),
          ],
        ),
        if (incident.photoAssessment case final assessment?)
          CorrectiveDetailSection(
            icon: Icons.image_search_outlined,
            title: 'Photo analysis',
            children: [
              Text(assessment),
              if (incident.photoCategory case final category?)
                Text('Photo category · $category'),
              if (incident.photoPriority case final priority?)
                Text('Photo priority · $priority'),
            ],
          ),
        CorrectiveDetailSection(
          icon: Icons.attach_file,
          title: 'Attachments',
          children: [
            _GroupedEvidence(repository: repository, paths: attachments),
          ],
        ),
      ],
    );
  }
}

class CorrectiveDetailSection extends StatelessWidget {
  const CorrectiveDetailSection({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
    this.iconColor,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final accent = iconColor ?? colors.primary;

    return CorrectivePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Row(
            spacing: 10,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(icon, color: accent, size: 20),
                ),
              ),
              Expanded(child: CorrectiveHeading(title)),
            ],
          ),
          ...children,
        ],
      ),
    );
  }
}

class _IncidentDetailField extends StatelessWidget {
  const _IncidentDetailField(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(value),
      ],
    );
  }
}

class _GroupedEvidence extends StatelessWidget {
  const _GroupedEvidence({required this.repository, required this.paths});

  final CorrectiveRepository repository;
  final List<String> paths;

  @override
  Widget build(BuildContext context) {
    final groups = [
      ('Voice messages', paths.where(correctiveIsVoice).toList()),
      ('Videos', paths.where(correctiveIsVideo).toList()),
      (
        'Photos',
        paths
            .where(
              (path) => !correctiveIsVoice(path) && !correctiveIsVideo(path),
            )
            .toList(),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        for (final (title, media) in groups)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              if (media.isEmpty)
                const Text('Did not provide')
              else
                CorrectiveEvidenceGallery(repository: repository, paths: media),
            ],
          ),
      ],
    );
  }
}

class CorrectiveEvidenceGallery extends StatelessWidget {
  const CorrectiveEvidenceGallery({
    super.key,
    required this.repository,
    required this.paths,
    this.onRemove,
  });

  final CorrectiveRepository repository;
  final List<String> paths;
  final ValueChanged<String>? onRemove;

  @override
  Widget build(BuildContext context) {
    if (paths.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 760
            ? 4
            : constraints.maxWidth >= 440
            ? 3
            : 2;
        final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (index, path) in paths.indexed)
              SizedBox(
                key: ValueKey(path),
                width: width,
                child: Card.outlined(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (correctiveIsVoice(path))
                          CorrectiveVoiceMessage(repository, path)
                        else
                          CorrectivePhoto(
                            repository,
                            path,
                            previewHeight: 104,
                            label: correctiveIsVideo(path)
                                ? 'Play video'
                                : 'Photo ${index + 1}',
                          ),
                        if (onRemove case final remove?)
                          Align(
                            alignment: Alignment.centerRight,
                            child: IconButton(
                              tooltip: 'Remove evidence',
                              onPressed: () => remove(path),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class CorrectiveVoiceMessage extends StatelessWidget {
  const CorrectiveVoiceMessage(
    this.repository,
    this.path, {
    super.key,
    this.label = 'Play voice message',
  });
  final CorrectiveRepository repository;
  final String path;
  final String label;

  Future<void> _play(BuildContext context) async {
    late final source = Future<String>.sync(() => repository.photoUrl(path));
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Voice message'),
        content: SizedBox(
          width: 360,
          height: 72,
          child: FutureBuilder<String>(
            future: source,
            builder: (_, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: Text('Could not load the voice message.'),
                );
              }
              if (snapshot.data case final url?) {
                return WorkEvidenceVideo(
                  url: url,
                  audioOnly: true,
                  autoplay: true,
                );
              }
              return const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Loading voice message',
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      OutlinedButton.icon(
        onPressed: () => _play(context),
        icon: const Icon(Icons.play_circle_outline),
        label: Text(label),
      ),
    ],
  );
}

class CorrectiveVisits extends StatelessWidget {
  const CorrectiveVisits(this.detail, this.repository, {super.key});
  final CorrectiveDetail detail;
  final CorrectiveRepository repository;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final visit in detail.visits)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _CorrectiveVisitCard(
            visit: visit,
            incident: detail.incident,
            paths: [
              for (final item in detail.photos)
                if (item['attempt'] == visit['attempt']) item['path'] as String,
            ],
            repository: repository,
          ),
        ),
    ],
  );
}

class _CorrectiveVisitCard extends StatelessWidget {
  const _CorrectiveVisitCard({
    required this.visit,
    required this.incident,
    required this.paths,
    required this.repository,
  });

  final CorrectiveRow visit;
  final CorrectiveIncident incident;
  final List<String> paths;
  final CorrectiveRepository repository;

  @override
  Widget build(BuildContext context) {
    final checkedIn = DateTime.parse(visit['check_in_at'] as String);
    final started = DateTime.tryParse(visit['started_at'] as String? ?? '');
    final submitted = DateTime.tryParse(visit['submitted_at'] as String? ?? '');
    final notes = (visit['notes'] as String?)?.trim() ?? '';
    final checkedItems = visit['checklist_checked'] as List? ?? const [];
    final checklist = submitted != null && !paths.any(correctiveIsVoice)
        ? incident.checklist
        : const <String>[];
    final latitude = visit['latitude'];
    final longitude = visit['longitude'];

    return CorrectivePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              CorrectiveHeading('Site visit ${visit['attempt']}'),
              CorrectiveBadge(
                submitted != null
                    ? 'Submitted'
                    : started != null
                    ? 'Work started'
                    : 'Checked in',
              ),
            ],
          ),
          CorrectiveDetailSection(
            icon: Icons.verified_outlined,
            title: 'Check-in verification',
            children: [
              Text(
                visit['distance_m'] == null
                    ? 'Facility QR verified (RobotStaff demo)'
                    : 'Geofence and facility QR verified',
              ),
              _VisitFields(
                children: [
                  _IncidentDetailField(
                    'Check-in time',
                    correctiveTime(checkedIn),
                  ),
                  if (visit['distance_m'] case final num distance)
                    _IncidentDetailField(
                      'Distance from site centre',
                      '${distance.round()} m',
                    ),
                  if (visit['accuracy_m'] case final num accuracy)
                    _IncidentDetailField(
                      'GPS accuracy',
                      '${accuracy.round()} m',
                    ),
                  if (latitude is num && longitude is num)
                    _IncidentDetailField(
                      'Recorded coordinates',
                      '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}',
                    ),
                ],
              ),
            ],
          ),
          if (started != null || submitted != null)
            CorrectiveDetailSection(
              icon: Icons.schedule_outlined,
              title: 'Work timing',
              children: [
                _VisitFields(
                  children: [
                    if (started != null)
                      _IncidentDetailField(
                        'Start time',
                        correctiveTime(started),
                      ),
                    if (submitted != null)
                      _IncidentDetailField(
                        'Submission time',
                        correctiveTime(submitted),
                      ),
                    if (started != null && submitted != null)
                      _IncidentDetailField(
                        'Time spent',
                        correctiveDuration(submitted.difference(started)),
                      ),
                  ],
                ),
              ],
            ),
          if (notes.isNotEmpty)
            CorrectiveDetailSection(
              icon: Icons.notes_outlined,
              title: 'Visit notes',
              children: [Text(notes)],
            ),
          if (checklist.isNotEmpty)
            CorrectiveDetailSection(
              icon: Icons.checklist_outlined,
              title: 'Recorded checklist',
              children: [
                for (final (index, label) in checklist.indexed)
                  Row(
                    spacing: 8,
                    children: [
                      Icon(
                        checkedItems.contains(index)
                            ? Icons.check_circle_outline
                            : Icons.radio_button_unchecked,
                        size: 18,
                        semanticLabel: checkedItems.contains(index)
                            ? 'Completed'
                            : 'Incomplete',
                      ),
                      Expanded(child: Text(label)),
                    ],
                  ),
              ],
            ),
          if (paths.isNotEmpty)
            CorrectiveDetailSection(
              icon: Icons.attach_file,
              title: 'Visit evidence',
              children: [
                _GroupedEvidence(repository: repository, paths: paths),
              ],
            ),
        ],
      ),
    );
  }
}

class _VisitFields extends StatelessWidget {
  const _VisitFields({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const spacing = 16.0;
      final columns = constraints.maxWidth >= 720
          ? 4
          : constraints.maxWidth >= 340
          ? 2
          : 1;
      final width = (constraints.maxWidth - (columns - 1) * spacing) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: 12,
        children: [
          for (final field in children) SizedBox(width: width, child: field),
        ],
      );
    },
  );
}

bool matchesCampusLocation(String path, String query) {
  final words = path.toLowerCase().split(RegExp(r'[^a-z0-9]+'));
  final terms = query
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((term) => term.isNotEmpty)
      .toList();
  final block = RegExp(r'\bblock\s+([a-z0-9]+)\b');
  final requestedBlock = block.firstMatch(query.toLowerCase())?[1];
  if (requestedBlock != null &&
      block.firstMatch(path.toLowerCase())?[1] != requestedBlock) {
    return false;
  }
  return terms.isNotEmpty &&
      terms.every(
        (term) => words.any(
          (word) => term.length == 1 ? word == term : word.startsWith(term),
        ),
      );
}

class CorrectiveStage extends StatelessWidget {
  const CorrectiveStage(this.incident, {super.key, this.reporterView = false});

  final CorrectiveIncident incident;
  final bool reporterView;

  @override
  Widget build(BuildContext context) {
    final stage = switch (reporterView
        ? incident.reporterStatus
        : incident.status) {
      _
          when (reporterView ? incident.reporterClosed : incident.closed) ||
              incident.archived =>
        'Outcome',
      'reported' || 'needs_info' || 'inspection' => 'Review',
      'submitted' => 'Verification',
      _ => 'Repair',
    };
    return Semantics(
      label: 'Current stage: $stage',
      excludeSemantics: true,
      child: Chip(
        avatar: const Icon(Icons.timeline_outlined, size: 18),
        label: Text('Current stage: $stage'),
      ),
    );
  }
}
