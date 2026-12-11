import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'corrective_repository.dart';
import 'corrective_widgets.dart';

class CorrectiveNotifications extends StatefulWidget {
  const CorrectiveNotifications({
    super.key,
    required this.repository,
    required this.openIncident,
    this.scrollable = false,
    this.emptyState,
    this.onRead,
    this.incidents = const [],
  });
  final CorrectiveRepository repository;
  final ValueChanged<String> openIncident;
  final bool scrollable;
  final Widget? emptyState;
  final VoidCallback? onRead;
  final List<CorrectiveIncident> incidents;

  @override
  State<CorrectiveNotifications> createState() =>
      _CorrectiveNotificationsState();
}

class _CorrectiveNotificationsState extends State<CorrectiveNotifications> {
  late Future<List<CorrectiveRow>> _updates;
  late final RealtimeChannel _channel;
  bool _unreadOnly = false;

  @override
  void initState() {
    super.initState();
    _updates = widget.repository.notifications();
    _channel = widget.repository.watch('notifications', _refresh);
  }

  String _updateMessage(String title) => switch (title) {
    'Reported' => 'Your report was received. Open it to see its progress.',
    'Report approved' => 'Campus operations accepted the report for repair.',
    'More information requested' =>
      'Open the report to read the request and send a reply.',
    'Inspection requested' => 'Campus operations requested an inspection.',
    'Assigned' || 'Assigned to you' || 'Reassigned' =>
      'A worker was assigned. Open the incident for the latest information.',
    'Work approved' =>
      'The repair was verified. Open the incident to see the outcome.',
    'Rework requested' =>
      'More work is required. Open the incident for the reviewer’s remarks.',
    'Evidence rejected' || 'Report dismissed' => 'Campus operations closed the case. Open the history to see the decision.',
    'Assignment transferred' ||
    'Assignment withdrawn' => 'This assignment is no longer in your work list.',
    'Report merged' => 'Open your report to see its progress.',
    'Report updated' => 'Your latest submission was saved to this report.',
    'Escalated' || 'External assistance required' =>
      'Campus operations is arranging further help.',
    'Report withdrawn' => 'The reporter withdrew this report.',
    'Report rejected' => 'Open the incident to see the review decision.',
    'Assistance declined' =>
      'Open the incident to see why the request was declined.',
    'Worker requested assistance' || 'Repair escalation needs review' =>
      'Open the incident to review the request and its evidence.',
    'Repair resumed' =>
      'You can continue the repair. Open the incident for instructions.',
    _ => 'Open the incident to see its current status and history.',
  };

  Widget _card(CorrectiveRow update, CorrectiveIncident? incident) {
    final unread = update['read_at'] == null;
    final title = update['title'] as String;
    final time = DateTime.tryParse('${update['created_at']}');
    final accessible =
        title != 'Assignment transferred' && title != 'Assignment withdrawn';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CorrectivePanel(
        padding: EdgeInsets.zero,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 10,
          ),
          onTap: () => _open(update),
          leading: Badge(
            isLabelVisible: unread,
            child: Icon(
              unread
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_none,
            ),
          ),
          trailing: accessible ? const Icon(Icons.chevron_right) : null,
          title: Text(
            title == 'Report merged' ? 'Report status updated' : title,
            style: TextStyle(
              fontWeight: unread ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 3),
              Text(
                [
                  if (incident != null) incident.reference,
                  update['incident_title'] as String,
                ].join(' · '),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (incident != null) Text(incident.facility),
              const SizedBox(height: 5),
              Text(_updateMessage(title)),
              if (incident != null || unread) ...[
                const SizedBox(height: 7),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (unread) const CorrectiveBadge('New'),
                    if (incident != null) ...[
                      CorrectiveBadge.priority(incident.urgency),
                      CorrectiveBadge('Now: ${incident.reporterStatusLabel}'),
                    ],
                  ],
                ),
              ],
              if (time != null) ...[
                const SizedBox(height: 6),
                Text(
                  correctiveTime(time),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    unawaited(widget.repository.unwatch(_channel));
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _updates = widget.repository.notifications();
    });
  }

  Future<void> _open(CorrectiveRow notification) async {
    try {
      await widget.repository.markRead(notification['id'] as int);
      if (!mounted) return;
      widget.onRead?.call();
      _refresh();
      if (!{
        'Assignment transferred',
        'Assignment withdrawn',
      }.contains(notification['title'])) {
        widget.openIncident(notification['incident_id'] as String);
      }
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(correctiveError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _updates,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return CorrectiveMessage(
          correctiveError(snapshot.error!),
          onRetry: _refresh,
        );
      }
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final notifications = snapshot.data!;
      if (notifications.isEmpty) {
        return widget.emptyState ??
            const CorrectiveMessage(
              'Incident and assignment updates will appear here.',
            );
      }
      final unread = notifications
          .where((update) => update['read_at'] == null)
          .length;
      final incidents = {
        for (final incident in widget.incidents) incident.id: incident,
      };
      final items = [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('All updates'),
                selected: !_unreadOnly,
                onSelected: (_) => setState(() => _unreadOnly = false),
              ),
              ChoiceChip(
                label: Text('Unread ($unread)'),
                selected: _unreadOnly,
                onSelected: (_) => setState(() => _unreadOnly = true),
              ),
            ],
          ),
        ),
        if (_unreadOnly && unread == 0)
          const CorrectiveMessage(
            'You’re caught up. There are no unread updates in this feed.',
          ),
        for (final update in notifications)
          if (!_unreadOnly || update['read_at'] == null)
            _card(update, incidents[update['incident_id']]),
      ];
      return widget.scrollable
          ? ListView(shrinkWrap: true, children: items)
          : Column(children: items);
    },
  );
}
