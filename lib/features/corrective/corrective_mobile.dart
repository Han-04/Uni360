import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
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
import 'corrective_dispatch_voice.dart';
import 'corrective_facility_scanner.dart';
import 'corrective_notifications.dart';
import 'corrective_repository.dart';
import 'corrective_widgets.dart';
import 'corrective_voice_recorder.dart' show CorrectiveVoiceButton;
import 'corrective_voice_stub.dart'
    if (dart.library.js_interop) 'corrective_voice_web.dart';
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
    final result = await Navigator.of(context).push(
      correctivePage<IncidentReportResult>(
        context,
        builder: (_) => _display(
          IncidentReportScreen(
            widget.repository,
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
    final title = switch (_tab) {
      CorrectiveMobileTab.assigned => 'Task Assigned',
      CorrectiveMobileTab.reports => 'My Reports',
      CorrectiveMobileTab.updates => 'Updates',
      _ => 'Corrective Maintenance',
    };
    return _display(
      NeomorphicPage(
        title: title,
        titleStyle: TextStyle(
          fontSize: MediaQuery.sizeOf(context).width < 390 ? 15 : 18,
          fontWeight: FontWeight.w800,
        ),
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
    useGradientSelection: true,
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
          : incident.reporterId == actor && incident.repeatOf == null;
    }).toList();
    final items = all.where((incident) {
      final status = incident.data['withdrawn_at'] == null
          ? (assigned ? incident.status : incident.reporterStatus)
          : 'withdrawn';
      final matchesStatus = switch (_effectiveStatus) {
        '' => true,
        'open' => !(assigned ? incident.closed : incident.reporterClosed),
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
          (incident) => !(assigned ? incident.closed : incident.reporterClosed),
        )
        .length;
    final resolved = all
        .where(
          (incident) =>
              (assigned ? incident.status : incident.reporterStatus) ==
              'resolved',
        )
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
      SectionHeading(assigned ? 'Assigned incidents' : 'Your reports'),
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
          child: IncidentTile(
            incident,
            reporterView: !assigned,
            assisting: assigned && incident.helperIds.contains(actor),
            onOpen: () => _open(incident.id),
          ),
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
              if (entry.key != 'merged')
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
  int? _draftAttempt;
  int? _resumedAttempt;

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
    final mode = await widget.repository.verifyLocation(widget.id, {
      'check_mode': true,
    });
    if (!mounted) return;
    if (mode['qr_only'] == true) {
      final qr = await _scanCheckInQr();
      if (!mounted || qr == null) return;
      await widget.repository.action(
        widget.id,
        'check_in',
        payload: {'qr': qr},
      );
      return;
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
    final qr = await _scanCheckInQr();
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

  Future<String?> _scanCheckInQr() => Navigator.of(context).push(
    correctivePage<String>(
      context,
      builder: (_) => const CorrectiveFacilityScanner(),
    ),
  );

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
    final request = await showDispatchVoiceDialog(
      context,
      title: escalate ? 'Escalate repair for review' : 'Request assistance',
    );
    if (!mounted || request == null) return;
    await _run(
      () => widget.repository.dispatchVoiceAction(
        widget.id,
        escalate ? 'escalate_repair' : 'request_help',
        request.voices.map((voice) => voice.bytes),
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

  String _evidenceDraftKey(int attempt) =>
      'corrective.evidence.${widget.account.id}.${widget.id}.$attempt';

  Future<void> _syncEvidence(int attempt) async {
    final preferences = await SharedPreferences.getInstance();
    final key = _evidenceDraftKey(attempt);
    final saved = preferences.getString(key);
    if (saved == null) return;
    final draft = jsonDecode(saved) as Map<String, dynamic>;
    final path =
        draft['path'] as String? ??
        await widget.repository.upload(
          widget.id,
          base64Decode(draft['bytes'] as String),
          report: false,
          video: draft['kind'] == 'video',
          voice: draft['kind'] == 'voice',
        );
    if (draft['path'] == null) {
      await preferences.setString(key, jsonEncode({...draft, 'path': path}));
    }
    await widget.repository.action(
      widget.id,
      'add_evidence',
      payload: {'path': path, 'attempt': attempt},
    );
    await preferences.remove(key);
  }

  Future<void> _saveEvidence(int attempt, String kind, Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > 10485760) {
      throw const CorrectiveException('Capture a file up to 10 MB.');
    }
    final preferences = await SharedPreferences.getInstance();
    final key = _evidenceDraftKey(attempt);
    await _syncEvidence(attempt);
    final stored = await preferences.setString(
      key,
      jsonEncode({'kind': kind, 'bytes': base64Encode(bytes)}),
    );
    if (!stored) {
      throw const CorrectiveException('Could not save the evidence draft.');
    }
    await _syncEvidence(attempt);
  }

  Future<void> _capture(int attempt, {bool video = false}) => _run(() async {
    await _syncEvidence(attempt);
    if (!mounted) return;
    final picker = ImagePicker();
    while (mounted) {
      final file = video
          ? await picker.pickVideo(
              source: ImageSource.camera,
              maxDuration: const Duration(seconds: 30),
            )
          : await picker.pickImage(
              source: ImageSource.camera,
              maxWidth: 1600,
              imageQuality: 82,
            );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (!video) {
        final choice = await showDialog<String>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('Check your photo'),
            content: Image.memory(bytes, fit: BoxFit.contain),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Discard'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialog, 'retake'),
                child: const Text('Retake'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, 'keep'),
                child: const Text('Keep photo'),
              ),
            ],
          ),
        );
        if (choice == 'retake') continue;
        if (choice != 'keep') return;
      }
      await _saveEvidence(attempt, video ? 'video' : 'photo', bytes);
      return;
    }
  });

  Future<void> _recordUpdate(int attempt) => _run(() async {
    await _syncEvidence(attempt);
    if (!mounted) return;
    final voice = await recordCorrectiveVoice(context);
    if (voice != null) await _saveEvidence(attempt, 'voice', voice.bytes);
  });

  Future<void> _removeEvidence(int attempt, String path) => _run(() async {
    await widget.repository.action(
      widget.id,
      'remove_evidence',
      payload: {'path': path, 'attempt': attempt},
    );
    await widget.repository.discardDraft(path);
  });

  Widget _work(CorrectiveDetail detail, {required bool disabled}) {
    final incident = detail.incident;
    final attempt = incident.attempt;
    final visit = detail.visit;
    if (_draftAttempt != attempt) {
      _draftAttempt = attempt;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final preferences = await SharedPreferences.getInstance();
        if (mounted && preferences.containsKey(_evidenceDraftKey(attempt))) {
          await _run(() => _syncEvidence(attempt));
        }
      });
    }
    final paths = [
      for (final item in detail.photos)
        if (item['attempt'] == attempt) item['path'] as String,
    ];
    final videos = paths.where(correctiveIsVideo).length;
    final voices = paths.where(correctiveIsVoice).length;
    final photos = paths.length - videos - voices;
    return CorrectivePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CorrectiveHeading('Repair evidence'),
          if (visit?['started_at'] case final String started) ...[
            correctiveGap(6),
            _WorkTimer(DateTime.parse(started)),
          ],
          correctiveGap(),
          Text(
            'Photos $photos/5  •  Video $videos/1  •  Voice update $voices/1',
          ),
          if (_nativeMobile) ...[
            correctiveGap(8),
            OutlinedButton.icon(
              onPressed: disabled || photos >= 5
                  ? null
                  : () => _capture(attempt),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Take photo'),
            ),
            correctiveGap(10),
            OutlinedButton.icon(
              onPressed: disabled || videos >= 1
                  ? null
                  : () => _capture(attempt, video: true),
              icon: const Icon(Icons.videocam_outlined),
              label: const Text('Record video'),
            ),
          ],
          if (_nativeMobile && correctiveVoiceAvailable) ...[
            correctiveGap(10),
            CorrectiveVoiceButton(
              onPressed: disabled || voices >= 1
                  ? null
                  : () => _recordUpdate(attempt),
            ),
          ],
          if (paths.isNotEmpty) ...[
            correctiveGap(12),
            CorrectiveEvidenceGallery(
              repository: widget.repository,
              paths: paths,
              onRemove: disabled
                  ? null
                  : (path) => _removeEvidence(attempt, path),
            ),
          ],
          correctiveGap(),
          const Text(
            'Evidence saves automatically. Add a photo and voice update to submit.',
          ),
          correctiveGap(12),
          OutlinedButton.icon(
            onPressed: disabled
                ? null
                : () => _run(() => _syncEvidence(attempt)),
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save draft'),
          ),
          correctiveGap(8),
          FilledButton.icon(
            onPressed: disabled || photos == 0 || voices == 0
                ? null
                : () => _run(() async {
                    await _syncEvidence(attempt);
                    await widget.repository.action(
                      widget.id,
                      'submit_evidence',
                      payload: {'attempt': attempt},
                    );
                  }),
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
          final assisting = incident.helperIds.contains(widget.account.id);
          final showVisitTab =
              widget.account.role == AccountRole.worker &&
              (assignedToMe || assisting) &&
              detail.visit?['check_in_at'] != null;
          if (assignedToMe &&
              incident.status == 'checked_in' &&
              _resumedAttempt != incident.attempt) {
            _resumedAttempt = incident.attempt;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                unawaited(
                  _run(() => widget.repository.action(widget.id, 'start')),
                );
              }
            });
          }
          final updating =
              _busy || snapshot.connectionState != ConnectionState.done;
          final reportSections = <Widget>[
            IncidentSummary(
              incident,
              widget.repository,
              reporterView: true,
              assisting: assisting,
            ),
            correctiveGap(),
            if (assignedToMe) ...[
              if (incident.status == 'rework') ...[
                for (final event
                    in detail.events
                        .where((event) => event['event'] == 'Rework requested')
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
            ],
            CorrectiveStage(incident, reporterView: true),
            if (incident.reporterId == widget.account.id &&
                incident.priorReportPhotos.isNotEmpty) ...[
              correctiveGap(),
              CorrectiveAttachmentHistory(incident, widget.repository),
            ],
            correctiveGap(),
            if (incident.canEditReport(widget.account.id)) ...[
              Wrap(
                spacing: 12,
                runSpacing: 12,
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
            if (incident.reporterId == widget.account.id &&
                incident.revisions.isNotEmpty) ...[
              CorrectiveReportRevisions(incident, widget.repository),
            ],
          ];
          final visitSections = <Widget>[
            if (assisting) ...[
              CorrectiveDetailSection(
                icon: Icons.handshake_outlined,
                title: 'Assigned to assist',
                children: [
                  Text(
                    'You are assisting ${incident.worker ?? 'the lead worker'}.',
                  ),
                ],
              ),
              correctiveGap(),
            ],
            if (assignedToMe) ...[
              if (incident.assistanceDeclineReason case final reason?) ...[
                CorrectiveDetailSection(
                  icon: Icons.person_off_outlined,
                  iconColor: Theme.of(context).colorScheme.error,
                  title: 'Assistance declined',
                  children: [
                    Text(
                      'Reason from admin',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    Text(reason),
                  ],
                ),
                correctiveGap(),
              ],
              if (incident.status == 'in_progress' &&
                  (incident.resumeInstructions != null ||
                      incident.resumeVoices.isNotEmpty)) ...[
                CorrectiveDetailSection(
                  icon: Icons.play_circle_outline,
                  title: 'Instructions to resume repair',
                  children: [
                    if (incident.resumeInstructions case final note?)
                      Text(note),
                    for (final (index, path) in incident.resumeVoices.indexed)
                      CorrectiveVoiceMessage(
                        widget.repository,
                        path,
                        key: ValueKey(path),
                        label: incident.resumeVoices.length == 1
                            ? 'Play voice instruction'
                            : 'Play voice instruction ${index + 1}',
                      ),
                  ],
                ),
                correctiveGap(),
              ],
              if (incident.helperNames.isNotEmpty) ...[
                CorrectiveDetailSection(
                  icon: Icons.groups_outlined,
                  title: 'Assigned helpers',
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final name in incident.helperNames)
                          Chip(
                            avatar: const Icon(Icons.person_outline, size: 18),
                            label: Text(name),
                          ),
                      ],
                    ),
                  ],
                ),
                correctiveGap(),
              ],
              if (incident.status == 'checked_in')
                const CorrectiveMessage('Check-in verified. Starting work…'),
              if (incident.status == 'escalated')
                const CorrectiveMessage(
                  'Escalation review is pending. An administrator will decide what happens next.',
                ),
              if (incident.status == 'in_progress') ...[
                _work(detail, disabled: updating),
                correctiveGap(),
                OutlinedButton.icon(
                  onPressed: updating
                      ? null
                      : () => _askDispatch(escalate: true),
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Escalate repair'),
                ),
                correctiveGap(),
              ],
              if (incident.status != 'in_progress' || detail.visits.length > 1)
                if (showVisitTab || widget.account.role != AccountRole.worker)
                  CorrectiveVisits(detail, widget.repository),
              if (detail.visit?['worker_id'] == widget.account.id &&
                  detail.visit?['check_in_at'] != null &&
                  const {
                    'checked_in',
                    'in_progress',
                    'rework',
                  }.contains(incident.status)) ...[
                OutlinedButton.icon(
                  onPressed: updating || incident.assistanceRequestedAt != null
                      ? null
                      : () => _askDispatch(),
                  icon: const Icon(Icons.support_agent),
                  label: Text(
                    incident.assistanceRequestedAt == null
                        ? 'Request assistance'
                        : 'Assistance awaiting admin review',
                  ),
                ),
                correctiveGap(14),
                OutlinedButton.icon(
                  onPressed: updating
                      ? null
                      : () => Navigator.of(context).push(
                          correctivePage<IncidentReportResult>(
                            context,
                            builder: (_) => IncidentReportScreen(
                              widget.repository,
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
          ];
          Widget sections(String page, List<Widget> children) => ListView(
            key: PageStorageKey('incident-${widget.id}-$page'),
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
            children: children,
          );
          final feedback = <Widget>[
            if (updating) const LinearProgressIndicator(),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                child: CorrectiveMessage(error),
              ),
          ];
          if (!showVisitTab) {
            return Column(
              children: [
                ...feedback,
                Expanded(
                  child: sections('report', [
                    ...reportSections,
                    ...visitSections,
                  ]),
                ),
              ],
            );
          }
          return DefaultTabController(
            length: 2,
            child: Column(
              children: [
                const TabBar(
                  tabs: [
                    Tab(text: 'Report details'),
                    Tab(text: 'Site visit'),
                  ],
                ),
                ...feedback,
                Expanded(
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(
                      dragDevices: {
                        ...ScrollConfiguration.of(context).dragDevices,
                        PointerDeviceKind.mouse,
                      },
                    ),
                    child: TabBarView(
                      children: [
                        sections('report', reportSections),
                        sections('visit', visitSections),
                      ],
                    ),
                  ),
                ),
              ],
            ),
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
