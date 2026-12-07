import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/neomorphic_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/curved_back_button.dart';
import '../../core/widgets/worker_bottom_navigation.dart';
import '../../shared/account/account.dart';
import 'corrective_assistant.dart';
import 'corrective_assistant_avatar.dart';
import 'corrective_facility_scanner.dart';
import 'corrective_notifications.dart';
import 'corrective_repository.dart';
import 'corrective_widgets.dart';
import 'incident_report_screen.dart';

enum CorrectiveMobileTab {
  assigned(WorkerDestination('Assigned', Icons.assignment_outlined)),
  reports(WorkerDestination('My reports', Icons.description_outlined)),
  help(
    WorkerDestination(
      'Ask Uni',
      Icons.smart_toy_outlined,
      art: CorrectiveAssistantAvatar(size: 24),
    ),
  ),
  updates(WorkerDestination('Updates', Icons.notifications_outlined)),
  profile(WorkerDestination('Profile', Icons.person_outline));

  const CorrectiveMobileTab(this.destination);
  final WorkerDestination destination;
}

class CorrectiveMobile extends StatefulWidget {
  const CorrectiveMobile({
    super.key,
    required this.repository,
    required this.account,
    required this.profile,
    this.darkAppearance,
    this.initialTab = CorrectiveMobileTab.assigned,
  });
  final CorrectiveRepository repository;
  final Account account;
  final Widget profile;
  final ValueNotifier<bool>? darkAppearance;
  final CorrectiveMobileTab initialTab;

  @override
  State<CorrectiveMobile> createState() => _CorrectiveMobileState();
}

class _CorrectiveMobileState extends State<CorrectiveMobile>
    with WidgetsBindingObserver {
  late final _tabs = [
    if (widget.account.role == AccountRole.worker) CorrectiveMobileTab.assigned,
    CorrectiveMobileTab.reports,
    if (widget.account.role != AccountRole.worker) CorrectiveMobileTab.help,
    CorrectiveMobileTab.updates,
    CorrectiveMobileTab.profile,
  ];
  late CorrectiveMobileTab _tab = _tabs.contains(widget.initialTab)
      ? widget.initialTab
      : _tabs.first;
  late final RealtimeChannel _channel;
  List<CorrectiveIncident>? _items;
  String? _error;
  int _request = 0;
  bool _loading = true;
  String? _priority, _status;
  int _updatesRefresh = 0;
  int _unread = 0;
  int _unreadRequest = 0;
  bool _largerText = false;
  bool _hideClosed = false;
  int _preferenceChanges = 0;
  String get _effectiveStatus => _status ?? (_hideClosed ? 'open' : '');

  String _preferenceKey(String name) => 'corrective.${widget.account.id}.$name';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _channel = widget.repository.watch('mobile', _load);
    unawaited(_load());
    unawaited(_loadDisplaySettings());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(widget.repository.unwatch(_channel));
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    unawaited(_loadUnread());
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.list(widget.account.id);
      if (mounted && request == _request) setState(() => _items = rows);
    } on Exception catch (error) {
      if (mounted && request == _request) {
        setState(() {
          _error = correctiveError(error);
          if (error is PostgrestException) _items = null;
        });
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _loadUnread() async {
    final request = ++_unreadRequest;
    try {
      final unread = await widget.repository.unreadNotifications();
      if (mounted && request == _unreadRequest && unread != _unread) {
        setState(() => _unread = unread);
      }
    } on Exception {
      // Keep the last known count during a temporary connection error.
    }
  }

  Future<void> _loadDisplaySettings() async {
    final revision = _preferenceChanges;
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!mounted || revision != _preferenceChanges) return;
      setState(() {
        _largerText =
            preferences.getBool(_preferenceKey('largerText')) ?? false;
        _hideClosed =
            preferences.getBool(_preferenceKey('hideClosed')) ?? false;
      });
    } on Exception {
      // Defaults work when device preferences are unavailable.
    }
  }

  Widget _display(Widget screen) => _largerText
      ? MediaQuery.withClampedTextScaling(minScaleFactor: 1.22, child: screen)
      : screen;

  Future<void> _settings() async {
    final result = await showDialog<({bool largerText, bool hideClosed})>(
      context: context,
      builder: (dialog) {
        var largerText = _largerText;
        var hideClosed = _hideClosed;
        return StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: const Text('Maintenance display settings'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Larger text'),
                  value: largerText,
                  onChanged: (value) => update(() => largerText = value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Start with open incidents'),
                  subtitle: const Text(
                    'Closed incidents are still available in Filters.',
                  ),
                  value: hideClosed,
                  onChanged: (value) => update(() => hideClosed = value),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, (
                  largerText: largerText,
                  hideClosed: hideClosed,
                )),
                child: const Text('Save settings'),
              ),
            ],
          ),
        );
      },
    );
    if (!mounted || result == null) return;
    setState(() {
      _preferenceChanges++;
      _largerText = result.largerText;
      _hideClosed = result.hideClosed;
      _status = null;
    });
    final largerTextKey = _preferenceKey('largerText');
    final hideClosedKey = _preferenceKey('hideClosed');
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool(largerTextKey, result.largerText);
      await preferences.setBool(hideClosedKey, result.hideClosed);
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Settings apply until you leave this screen.'),
          ),
        );
      }
    }
  }

  Future<void> _assistant() async {
    final action = await showCorrectiveAssistant(
      context,
      repository: widget.repository,
      loadIncidents: () => widget.repository.list(widget.account.id),
      actorId: widget.account.id,
      topics: const {
        CorrectiveHelpTopic.report: 'Start a report',
        CorrectiveHelpTopic.tracking: 'Open My reports',
        CorrectiveHelpTopic.updates: 'Open Updates',
        CorrectiveHelpTopic.assignment: null,
      },
    );
    if (!mounted) return;
    if (action?.incidentId case final id?) {
      await _open(id);
      return;
    }
    switch (action?.topic) {
      case CorrectiveHelpTopic.report:
        await _report();
      case CorrectiveHelpTopic.tracking:
        _selectTab(CorrectiveMobileTab.reports);
      case CorrectiveHelpTopic.updates:
        _selectTab(CorrectiveMobileTab.updates);
      default:
        break;
    }
  }

  Future<void> _open(String id) async {
    await Navigator.of(context).push(
      correctivePage<void>(
        context,
        builder: (_) => _display(
          CorrectiveJobScreen(
            darkAppearance: widget.darkAppearance,
            repository: widget.repository,
            account: widget.account,
            id: id,
          ),
        ),
      ),
    );
    if (mounted) unawaited(_load());
  }

  Future<void> _report() async {
    final ownReports =
        (_items ?? [])
            .where(
              (incident) =>
                  incident.reporterId == widget.account.id &&
                  !incident.withdrawn,
            )
            .toList()
          ..sort((a, b) => b.created.compareTo(a.created));
    final result = await Navigator.of(context).push(
      correctivePage<IncidentReportResult>(
        context,
        builder: (_) => _display(
          IncidentReportScreen(
            widget.repository,
            recentLocation: ownReports.firstOrNull,
            darkAppearance: widget.darkAppearance,
          ),
        ),
      ),
    );
    if (!mounted || result == null) return;
    _selectTab(CorrectiveMobileTab.reports);
    unawaited(_load());
    if (result.openDetails) await _open(result.id);
  }

  void _selectTab(CorrectiveMobileTab tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _priority = null;
      _status = null;
    });
  }

  Future<void> _refreshCurrentTab() async {
    if (_tab == CorrectiveMobileTab.updates) {
      setState(() => _updatesRefresh++);
      unawaited(_loadUnread());
      return;
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final showingUpdates = _tab == CorrectiveMobileTab.updates;
    final showingProfile = _tab == CorrectiveMobileTab.profile;
    final compact = MediaQuery.sizeOf(context).width < 375;
    if (showingProfile) {
      return _display(
        NeomorphicPage(
          title: 'My profile',
          darkAppearance: widget.darkAppearance,
          builder: (_, _) => widget.profile,
          actions: [
            IconButton(
              tooltip: 'Maintenance display settings',
              onPressed: _settings,
              icon: const Icon(Icons.tune_outlined),
            ),
          ],
          bottomNavigationBar: _navigation(),
        ),
      );
    }
    final title = showingUpdates
        ? (compact ? 'Updates' : 'Corrective updates')
        : (compact ? 'Corrective' : 'Corrective Maintenance');
    return _display(
      NeomorphicPage(
        title: title,
        darkAppearance: widget.darkAppearance,
        actions: [
          IconButton(
            tooltip: 'Maintenance assistant',
            onPressed: _assistant,
            icon: const CorrectiveAssistantAvatar(),
          ),
          IconButton(
            tooltip: showingUpdates ? 'Refresh updates' : 'Refresh incidents',
            onPressed: _refreshCurrentTab,
            icon: const Icon(Icons.refresh),
          ),
        ],
        builder: (_, _) => RefreshIndicator(
          onRefresh: _refreshCurrentTab,
          child: ListView(
            key: ValueKey(_tab),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            children: showingUpdates
                ? [
                    CorrectiveNotifications(
                      key: ValueKey(_updatesRefresh),
                      repository: widget.repository,
                      openIncident: _open,
                      incidents: _items ?? const [],
                      onRead: _loadUnread,
                      emptyState: const EmptyState(
                        title: 'No updates yet',
                        message:
                            'Incident and assignment updates will appear here.',
                        illustration: Image(
                          image: AssetImage(
                            'assets/notifications/empty-mailbox.png',
                          ),
                          width: 104,
                          height: 120,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                  ]
                : _incidentList(),
          ),
        ),
        bottomNavigationBar: _navigation(),
      ),
    );
  }

  Widget _navigation() => WorkerBottomNavigation(
    key: const ValueKey('corrective-footer'),
    destinations: [
      for (final tab in _tabs)
        if (tab == CorrectiveMobileTab.updates)
          WorkerDestination(
            tab.destination.label,
            tab.destination.icon,
            unread: _unread > 0,
          )
        else
          tab.destination,
    ],
    selectedIndex: _tabs.indexOf(_tab),
    onDestinationSelected: (index) {
      final tab = _tabs[index];
      if (tab == CorrectiveMobileTab.help) {
        unawaited(_assistant());
      } else {
        _selectTab(tab);
      }
    },
    centerAction: _report,
  );

  List<Widget> _incidentList() {
    final assigned = _tab == CorrectiveMobileTab.assigned;
    final actor = widget.account.id;
    final all = (_items ?? []).where((incident) {
      return assigned
          ? incident.workerId == actor || incident.helperIds.contains(actor)
          : incident.reporterId == actor;
    }).toList();
    final items = all.where((incident) {
      final status = incident.data['withdrawn_at'] == null
          ? incident.status
          : 'withdrawn';
      final matchesStatus = switch (_effectiveStatus) {
        '' => true,
        'open' => !incident.closed,
        _ => status == _effectiveStatus,
      };
      return (_priority == null || incident.urgency == _priority) &&
          matchesStatus;
    }).toList();
    if (assigned) {
      items.sort((a, b) {
        final priority = correctiveUrgencies
            .indexOf(b.urgency)
            .compareTo(correctiveUrgencies.indexOf(a.urgency));
        return priority == 0 ? b.created.compareTo(a.created) : priority;
      });
    }
    final open = all
        .where(
          (incident) => !closedCorrectiveStatuses.contains(incident.status),
        )
        .length;
    final resolved = all
        .where((incident) => incident.status == 'resolved')
        .length;
    final awaitingReply = assigned
        ? null
        : all
              .where(
                (incident) =>
                    incident.status == 'needs_info' && !incident.closed,
              )
              .firstOrNull;

    return [
      _IncidentOverview(
        title: assigned ? 'Incident response' : 'Reports overview',
        icon: assigned ? Icons.handyman_outlined : Icons.description_outlined,
        summary: _items == null ? null : '$open open · $resolved resolved',
      ),
      if (awaitingReply case final report?) ...[
        correctiveGap(10),
        CorrectivePanel(
          padding: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.reply_outlined),
            title: const Text('Your reply is needed'),
            subtitle: Text('${report.reference} · ${report.title}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(report.id),
          ),
        ),
      ],
      SectionHeading(assigned ? 'Assigned incidents' : 'Report history'),
      if (_loading && _items == null) const LinearProgressIndicator(),
      if (_error != null) ...[
        CorrectiveMessage(
          _items == null
              ? _error!
              : 'Showing the last loaded incidents. $_error',
          onRetry: _load,
        ),
        correctiveGap(),
      ],
      if (all.isNotEmpty) ...[_filters(), correctiveGap(10)],
      if (!_loading && _error == null && items.isEmpty)
        if (all.isNotEmpty)
          const CorrectiveMessage('No incidents match these filters.')
        else
          EmptyState(
            icon: assigned
                ? Icons.assignment_outlined
                : Icons.description_outlined,
            title: assigned ? 'No assignments yet' : 'No reports yet',
            message: assigned
                ? 'New corrective assignments will appear here.'
                : 'Your incident reports will appear here.',
          ),
      for (final incident in items)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: IncidentTile(incident, onOpen: () => _open(incident.id)),
        ),
    ];
  }

  Widget _filters() => SurfaceCard(
    padding: EdgeInsets.zero,
    child: ExpansionTile(
      key: ValueKey(_tab),
      shape: const Border(),
      collapsedShape: const Border(),
      leading: const Icon(Icons.tune_outlined),
      title: Text(
        _priority == null && _effectiveStatus.isEmpty
            ? 'Filters'
            : 'Filters applied',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey(('priority', _priority)),
          initialValue: _priority ?? '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Priority'),
          items: [
            const DropdownMenuItem(value: '', child: Text('All priorities')),
            for (final value in correctiveUrgencies)
              DropdownMenuItem(value: value, child: Text(value)),
          ],
          onChanged: (value) =>
              setState(() => _priority = value == '' ? null : value),
        ),
        correctiveGap(),
        DropdownButtonFormField<String>(
          key: ValueKey(('status', _status)),
          initialValue: _effectiveStatus,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Status'),
          items: [
            const DropdownMenuItem(value: '', child: Text('All statuses')),
            const DropdownMenuItem(
              value: 'open',
              child: Text('Open incidents'),
            ),
            for (final entry in correctiveStatuses.entries)
              DropdownMenuItem(
                value: entry.key,
                child: Text(entry.value, overflow: TextOverflow.ellipsis),
              ),
            const DropdownMenuItem(
              value: 'withdrawn',
              child: Text('Withdrawn'),
            ),
          ],
          onChanged: (value) => setState(() => _status = value ?? ''),
        ),
        if (_priority != null || _effectiveStatus.isNotEmpty)
          TextButton(
            onPressed: () => setState(() {
              _priority = null;
              _status = '';
            }),
            child: const Text('Clear filters'),
          ),
      ],
    ),
  );
}

class _ReportProgress extends StatelessWidget {
  const _ReportProgress({required this.detail, required this.actor});

  final CorrectiveDetail detail;
  final String actor;

  @override
  Widget build(BuildContext context) {
    final incident = detail.incident;
    final assigned = incident.workerId == actor;
    final (stage, next) = switch (incident.status) {
      _ when incident.withdrawn => (null, 'The reporter withdrew this report.'),
      'reported' => (1, 'Campus operations will review the report.'),
      'needs_info' when incident.reporterId == actor => (
        1,
        'Use Send requested information below to help the reviewer.',
      ),
      'needs_info' => (1, 'The reviewer is waiting for more information.'),
      'inspection' => (1, 'Campus operations requested an inspection.'),
      'approved' => (2, 'Campus operations will arrange a worker.'),
      'escalated' ||
      'external' => (2, 'Campus operations is arranging further help.'),
      'assigned' when assigned => (
        2,
        'Acknowledge the assignment to get started.',
      ),
      'assigned' => (2, 'The assigned worker will acknowledge the job.'),
      'acknowledged' when assigned => (
        2,
        'Check in at the facility when you arrive.',
      ),
      'checked_in' when assigned => (2, 'Start the work timer when you begin.'),
      'in_progress' || 'rework' when assigned => (
        2,
        'Complete the checklist and submit your repair evidence.',
      ),
      'acknowledged' ||
      'checked_in' ||
      'in_progress' ||
      'rework' => (2, 'The worker is handling the repair.'),
      'submitted' => (3, 'An administrator will check the completed work.'),
      'resolved' => (3, 'Campus operations verified the completed work.'),
      'merged' => (null, 'Follow the linked case for further updates.'),
      'dismissed' || 'rejected' => (
        null,
        'Campus operations closed this case. See Incident history for the decision.',
      ),
      _ => (null, 'See Incident history for the latest changes.'),
    };
    final note = incident.status == 'resolved'
        ? (detail.events
                  .where((event) => event['event'] == 'Work approved')
                  .firstOrNull?['note']
              as String?)
        : null;
    final color = Theme.of(context).colorScheme.primary;
    return CorrectivePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CorrectiveHeading(incident.closed ? 'Outcome' : 'What happens next'),
          const SizedBox(height: 6),
          Text(next),
          if (note != null && note.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(note),
          ],
          if (stage != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (index, label) in const [
                  'Reported',
                  'Review',
                  'Repair',
                  'Outcome',
                ].indexed)
                  Semantics(
                    label:
                        '$label, ${index == stage
                            ? 'current step'
                            : index < stage
                            ? 'completed'
                            : 'upcoming'}',
                    excludeSemantics: true,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: index == stage
                            ? color.withValues(alpha: .12)
                            : Colors.transparent,
                        border: Border.all(
                          color: color.withValues(
                            alpha: index == stage ? .5 : .22,
                          ),
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        child: Text(
                          index < stage ? '✓ $label' : label,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _IncidentOverview extends StatelessWidget {
  const _IncidentOverview({
    required this.title,
    required this.icon,
    this.summary,
  });

  final String title;
  final IconData icon;
  final String? summary;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [WorkerColors.blue, WorkerColors.deepBlue],
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.all(17),
      child: Row(
        children: [
          Icon(icon, color: Colors.white, size: 25),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (summary case final value?)
                  Text(value, style: const TextStyle(color: Color(0xFFE5EDFF))),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class CorrectiveJobScreen extends StatefulWidget {
  const CorrectiveJobScreen({
    super.key,
    this.darkAppearance,
    required this.repository,
    required this.account,
    required this.id,
  });
  final CorrectiveRepository repository;
  final ValueNotifier<bool>? darkAppearance;
  final Account account;
  final String id;

  @override
  State<CorrectiveJobScreen> createState() => _CorrectiveJobScreenState();
}

class _CorrectiveJobScreenState extends State<CorrectiveJobScreen> {
  final _notes = TextEditingController();
  late final RealtimeChannel _channel;
  late Future<CorrectiveDetail> _details = widget.repository.detail(widget.id);
  String? _error;
  bool _busy = false;
  bool _confirmed = false;
  int? _draftAttempt;

  bool get _nativeMobile =>
      !kIsWeb &&
      {
        TargetPlatform.android,
        TargetPlatform.iOS,
      }.contains(defaultTargetPlatform);

  @override
  void initState() {
    super.initState();
    _channel = widget.repository.watch('job', () {
      if (mounted && !_busy) _reload();
    }, incidentId: widget.id);
  }

  @override
  void dispose() {
    unawaited(widget.repository.unwatch(_channel));
    _notes.dispose();
    super.dispose();
  }

  void _reload() => setState(() {
    _details = widget.repository.detail(widget.id);
  });

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
      if (mounted) _reload();
    } on Exception catch (error) {
      if (mounted) setState(() => _error = correctiveError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkIn(CorrectiveIncident incident) => _run(() async {
    if (!_nativeMobile) {
      throw const CorrectiveException(
        'Open Uni360 on Android or iOS for GPS and camera check-in.',
      );
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const CorrectiveException(
        'Turn on location services before checking in.',
      );
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      throw const CorrectiveException(
        'Allow precise location in device settings and try again.',
      );
    }
    var position = await _readPosition();
    final location = await widget.repository.verifyLocation(
      widget.id,
      _positionPayload(position),
    );
    if (!mounted) return;
    final scan = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Inside the facility geofence'),
        content: Text(
          '${incident.facility}\n'
          '${(location['distance_m'] as num).round()} m from the check-in point · '
          'GPS accuracy ${(location['accuracy_m'] as num).round()} m',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Scan facility QR'),
          ),
        ],
      ),
    );
    if (!mounted || scan != true) return;
    final qr = await Navigator.of(context).push(
      correctivePage<String>(
        context,
        builder: (_) => const CorrectiveFacilityScanner(),
      ),
    );
    if (!mounted || qr == null) return;
    if (DateTime.now().difference(position.timestamp).inSeconds > 15) {
      position = await _readPosition();
    }
    await widget.repository.action(
      widget.id,
      'check_in',
      payload: {..._positionPayload(position), 'qr': qr},
    );
  });

  CorrectiveRow _positionPayload(Position position) => {
    'latitude': position.latitude,
    'longitude': position.longitude,
    'accuracy': position.accuracy,
  };

  Future<Position> _readPosition() async {
    final Position position;
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
    } on TimeoutException {
      throw const CorrectiveException(
        'Could not get a GPS fix. Move to an open area and try again.',
      );
    }
    if (position.isMocked) {
      throw const CorrectiveException(
        'Turn off mock locations and use the device GPS to check in.',
      );
    }
    return position;
  }

  Future<void> _askDispatch({bool escalate = false}) async {
    var message = '';
    final note = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(escalate ? 'Contact dispatch' : 'Request assistance'),
        content: TextField(
          maxLength: 2000,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'How can the administrator help?',
          ),
          onChanged: (value) => message = value.trim(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, message),
            child: Text(
              escalate ? 'Escalate with captured evidence' : 'Send in Uni360',
            ),
          ),
        ],
      ),
    );
    if (!mounted || note == null) return;
    await _run(
      () => widget.repository.action(
        widget.id,
        escalate ? 'escalate_repair' : 'request_help',
        payload: {'notes': note},
      ),
    );
  }

  Future<void> _reporterResponse({required bool feedback}) async {
    var note = '';
    var rating = 5;
    var unresolved = false;
    final answer = await showDialog<CorrectiveRow>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(
            feedback ? 'Rate the repair' : 'Send requested information',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (feedback) ...[
                  DropdownButtonFormField<int>(
                    initialValue: rating,
                    decoration: const InputDecoration(
                      labelText: 'Satisfaction',
                    ),
                    items: [
                      for (final value in [5, 4, 3, 2, 1])
                        DropdownMenuItem(
                          value: value,
                          child: Text('$value out of 5'),
                        ),
                    ],
                    onChanged: (value) => update(() => rating = value ?? 5),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: unresolved,
                    title: const Text('The fault is still present'),
                    onChanged: (value) =>
                        update(() => unresolved = value ?? false),
                  ),
                ],
                TextField(
                  maxLength: 2000,
                  minLines: 2,
                  maxLines: 5,
                  decoration: InputDecoration(
                    labelText: feedback
                        ? 'Comment (optional)'
                        : 'Additional details',
                  ),
                  onChanged: (value) => note = value.trim(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, {
                'note': note,
                if (feedback) 'rating': rating,
                if (feedback) 'unresolved': unresolved,
              }),
              child: const Text('Send'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || answer == null) return;
    await _run(
      () => widget.repository.reporterAction(
        widget.id,
        feedback ? 'feedback' : 'reply',
        answer,
      ),
    );
  }

  Future<void> _editPending(CorrectiveIncident incident) async {
    if (!incident.canEditReport(widget.account.id)) return;
    if (!await confirmPendingReportEdit(context, incident) || !mounted) return;
    final updated = await Navigator.of(context).push<IncidentReportResult>(
      correctivePage<IncidentReportResult>(
        context,
        builder: (_) => IncidentReportScreen(
          widget.repository,
          pending: incident,
          darkAppearance: widget.darkAppearance,
        ),
      ),
    );
    if (mounted && updated != null) _reload();
  }

  Future<void> _withdraw(CorrectiveIncident incident) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        icon: Icon(
          Icons.warning_amber_rounded,
          color: Theme.of(dialog).colorScheme.error,
        ),
        title: const Text('Withdraw this report?'),
        content: Text(
          '${incident.reference} will leave the review queue. You can still see it in your history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: _withdrawStyle(dialog),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Withdraw'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _run(
      () => widget.repository.reporterAction(widget.id, 'withdraw', const {}),
    );
  }

  ButtonStyle _withdrawStyle(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FilledButton.styleFrom(
      backgroundColor: colors.error,
      foregroundColor: colors.onError,
    );
  }

  Future<void> _capture() => _run(() async {
    final XFile? photo;
    try {
      photo = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 82,
      );
    } on Exception {
      throw const CorrectiveException(
        'The camera could not open. Check the camera permission and try again.',
      );
    }
    if (photo == null) return;
    final path = await widget.repository.upload(
      widget.id,
      await photo.readAsBytes(),
      report: false,
    );
    try {
      await widget.repository.action(
        widget.id,
        'photo',
        payload: {'photo': path},
      );
    } on Exception {
      await widget.repository.discardDraft(path);
      rethrow;
    }
  });

  Widget _work(CorrectiveDetail detail, {required bool disabled}) {
    final incident = detail.incident;
    final visit = detail.visit;
    if (_draftAttempt != incident.attempt) {
      _draftAttempt = incident.attempt;
      _notes.text = visit?['notes'] as String? ?? '';
      _confirmed = false;
    }
    final checked = (visit?['checklist_checked'] as List? ?? const [])
        .cast<int>()
        .toSet();
    final photos = detail.photos
        .where((photo) => photo['attempt'] == incident.attempt)
        .toList();
    return CorrectivePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CorrectiveHeading('Complete the site visit'),
          if (visit?['started_at'] case final String started) ...[
            correctiveGap(6),
            _WorkTimer(DateTime.parse(started)),
          ],
          correctiveGap(8),
          for (final (index, label) in incident.checklist.indexed)
            CheckboxListTile(
              value: checked.contains(index),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(label),
              onChanged: disabled
                  ? null
                  : (value) {
                      final next = {...checked};
                      if (value == true) {
                        next.add(index);
                      } else {
                        next.remove(index);
                      }
                      _run(
                        () => widget.repository.action(
                          widget.id,
                          'checklist',
                          payload: {'checked': next.toList()},
                        ),
                      );
                    },
            ),
          correctiveGap(),
          Text('Completion photographs · ${photos.length}/5'),
          if (photos.isNotEmpty) ...[
            correctiveGap(8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (index, photo) in photos.indexed)
                  CorrectivePhoto(
                    key: ValueKey(photo['path']),
                    widget.repository,
                    photo['path'] as String,
                    label: 'View photograph ${index + 1}',
                    thumbnail: true,
                  ),
              ],
            ),
          ],
          correctiveGap(),
          if (_nativeMobile)
            OutlinedButton.icon(
              onPressed: disabled || photos.length >= 5 ? null : _capture,
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Capture completion photo'),
            )
          else
            const Text(
              'Use the Android or iOS app to capture completion evidence.',
            ),
          correctiveGap(),
          TextField(
            controller: _notes,
            enabled: !disabled,
            maxLength: 2000,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'Completion notes',
              alignLabelWithHint: true,
            ),
          ),
          OutlinedButton.icon(
            onPressed: disabled
                ? null
                : () => _run(
                    () => widget.repository.action(
                      widget.id,
                      'draft',
                      payload: {'notes': _notes.text.trim()},
                    ),
                  ),
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save draft'),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _confirmed,
            title: const Text(
              'I confirm all checklist items were completed correctly.',
            ),
            onChanged: disabled
                ? null
                : (value) => setState(() => _confirmed = value ?? false),
          ),
          FilledButton.icon(
            onPressed:
                disabled ||
                    !_confirmed ||
                    checked.length != incident.checklist.length ||
                    photos.isEmpty
                ? null
                : () {
                    _run(
                      () => widget.repository.action(
                        widget.id,
                        'submit',
                        payload: {
                          'notes': _notes.text.trim(),
                          'confirmed': _confirmed,
                        },
                      ),
                    );
                  },
            icon: const Icon(Icons.fact_check_outlined),
            label: const Text('Submit for review'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appearance = widget.darkAppearance;
    if (appearance == null) return _page(null);
    final base = buildWorkerTheme(Theme.of(context));
    return ValueListenableBuilder<bool>(
      valueListenable: appearance,
      builder: (_, dark, _) {
        final palette = NeomorphicPalette(dark);
        final theme = palette.applyTo(base);
        return Theme(
          data: dark
              ? theme.copyWith(
                  scaffoldBackgroundColor: theme.colorScheme.surface,
                  appBarTheme: theme.appBarTheme.copyWith(
                    backgroundColor: theme.colorScheme.surface,
                    foregroundColor: theme.colorScheme.onSurface,
                  ),
                  inputDecorationTheme: theme.inputDecorationTheme.copyWith(
                    fillColor: theme.colorScheme.surfaceContainerHigh,
                  ),
                )
              : theme,
          child: _page(
            NeomorphicAppearanceButton(
              darkAppearance: appearance,
              palette: palette,
            ),
          ),
        );
      },
    );
  }

  Widget _page(Widget? themeSwitch) => Scaffold(
    appBar: AppBar(
      leading: CurvedBackButton.forRoute(context),
      title: const Text('Incident details'),
      actions: [
        ?themeSwitch,
        IconButton(
          tooltip: 'Refresh incident',
          onPressed: _busy ? null : _reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder(
        future: _details,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Padding(
              padding: const EdgeInsets.all(18),
              child: CorrectiveMessage(
                correctiveError(snapshot.error!),
                onRetry: _reload,
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final detail = snapshot.data!;
          final incident = detail.incident;
          final assignedToMe = incident.workerId == widget.account.id;
          final updating =
              _busy || snapshot.connectionState != ConnectionState.done;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
            children: [
              IncidentSummary(incident, widget.repository),
              correctiveGap(),
              _ReportProgress(detail: detail, actor: widget.account.id),
              if (incident.reporterId == widget.account.id &&
                  incident.priorReportPhotos.isNotEmpty) ...[
                correctiveGap(),
                CorrectiveAttachmentHistory(incident, widget.repository),
              ],
              correctiveGap(),
              if (updating) const LinearProgressIndicator(),
              if (_error case final error?) ...[
                CorrectiveMessage(error),
                correctiveGap(),
              ],
              if (incident.canEditReport(widget.account.id)) ...[
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: updating ? null : () => _editPending(incident),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit pending report'),
                    ),
                    FilledButton.icon(
                      style: _withdrawStyle(context),
                      onPressed: updating ? null : () => _withdraw(incident),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Withdraw report'),
                    ),
                  ],
                ),
                correctiveGap(),
              ],
              if (incident.reporterId == widget.account.id &&
                  incident.status == 'needs_info') ...[
                FilledButton.icon(
                  onPressed: updating
                      ? null
                      : () => _reporterResponse(feedback: false),
                  icon: const Icon(Icons.reply),
                  label: const Text('Send requested information'),
                ),
                correctiveGap(),
              ],
              if (incident.reporterId == widget.account.id &&
                  (incident.status == 'resolved' ||
                      incident.data['linked_status'] == 'resolved') &&
                  incident.data['feedback_rating'] == null) ...[
                OutlinedButton.icon(
                  onPressed: updating
                      ? null
                      : () => _reporterResponse(feedback: true),
                  icon: const Icon(Icons.star_outline),
                  label: const Text('Rate the repair'),
                ),
                correctiveGap(),
              ],
              if (incident.helperIds.contains(widget.account.id))
                CorrectiveMessage(
                  'You are assisting ${incident.worker ?? 'the assigned worker'} on this incident.',
                ),
              if (assignedToMe) ...[
                if (incident.helperNames.isNotEmpty)
                  CorrectiveMessage(
                    'Assigned helpers: ${incident.helperNames.join(', ')}',
                  ),
                if (incident.status == 'rework') ...[
                  for (final event
                      in detail.events
                          .where(
                            (event) => event['event'] == 'Rework requested',
                          )
                          .take(1))
                    CorrectiveMessage(event['note'] as String),
                  correctiveGap(8),
                  TextField(
                    controller: _notes,
                    enabled: !updating,
                    maxLength: 2000,
                    decoration: const InputDecoration(
                      labelText: 'Rework response (optional)',
                    ),
                  ),
                ],
                if (incident.status == 'assigned' ||
                    incident.status == 'rework') ...[
                  FilledButton.icon(
                    onPressed: updating
                        ? null
                        : () => _run(
                            () => widget.repository.action(
                              widget.id,
                              'acknowledge',
                              payload: incident.status == 'rework'
                                  ? {'notes': _notes.text.trim()}
                                  : const {},
                            ),
                          ),
                    icon: const Icon(Icons.check),
                    label: Text(
                      incident.status == 'rework'
                          ? 'Acknowledge rework'
                          : 'Acknowledge assignment',
                    ),
                  ),
                  correctiveGap(),
                ],
                if (incident.status == 'acknowledged') ...[
                  FilledButton.icon(
                    onPressed: updating ? null : () => _checkIn(incident),
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Scan facility QR and check in'),
                  ),
                  correctiveGap(),
                ],
                if (incident.status == 'checked_in') ...[
                  CorrectivePanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const CorrectiveHeading('Check-in verified'),
                        correctiveGap(8),
                        for (final item in incident.checklist)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 5),
                            child: Text('• $item'),
                          ),
                        correctiveGap(10),
                        FilledButton.icon(
                          onPressed: updating
                              ? null
                              : () => _run(
                                  () => widget.repository.action(
                                    widget.id,
                                    'start',
                                  ),
                                ),
                          icon: const Icon(Icons.timer_outlined),
                          label: const Text('Start work timer'),
                        ),
                      ],
                    ),
                  ),
                  correctiveGap(),
                ],
                if (incident.status == 'in_progress') ...[
                  _work(detail, disabled: updating),
                  OutlinedButton.icon(
                    onPressed: updating
                        ? null
                        : () => _askDispatch(escalate: true),
                    icon: const Icon(Icons.flag_outlined),
                    label: const Text('Escalate repair with evidence'),
                  ),
                  correctiveGap(),
                ],
                if (incident.status != 'in_progress' ||
                    detail.visits.length > 1)
                  CorrectiveVisits(detail, widget.repository),
                if (!closedCorrectiveStatuses.contains(incident.status)) ...[
                  OutlinedButton.icon(
                    onPressed:
                        updating ||
                            incident.assistanceRequestedAt != null ||
                            !const {
                              'assigned',
                              'acknowledged',
                              'checked_in',
                              'in_progress',
                              'rework',
                            }.contains(incident.status)
                        ? null
                        : () => _askDispatch(),
                    icon: const Icon(Icons.support_agent),
                    label: Text(
                      incident.assistanceRequestedAt == null
                          ? 'Request assistance'
                          : 'Assistance requested',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: updating
                        ? null
                        : () => Navigator.of(context).push(
                            correctivePage<IncidentReportResult>(
                              context,
                              builder: (_) => IncidentReportScreen(
                                widget.repository,
                                initialFacility: incident.facilityId,
                                darkAppearance: widget.darkAppearance,
                              ),
                            ),
                          ),
                    icon: const Icon(Icons.add),
                    label: const Text('Report another fault here'),
                  ),
                  correctiveGap(),
                ],
              ],
              CorrectiveHistory(detail.events),
            ],
          );
        },
      ),
    ),
  );
}

class _WorkTimer extends StatefulWidget {
  const _WorkTimer(this.started);
  final DateTime started;

  @override
  State<_WorkTimer> createState() => _WorkTimerState();
}

class _WorkTimerState extends State<_WorkTimer> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    'Elapsed time · ${correctiveDuration(DateTime.now().difference(widget.started))}',
  );
}
