import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/widgets/worker_bottom_navigation.dart';
import '../preventive/admin/admin_widgets.dart';
import '../preventive/admin/modern_admin_theme.dart';
import '../preventive/data/campus_position.dart';
import '../preventive/presentation/widgets/campus_map.dart';
import 'corrective_analytics.dart';
import 'corrective_assistant.dart';
import 'corrective_assistant_avatar.dart';
import 'corrective_case_pdf.dart';
import 'corrective_dispatch_voice.dart';
import 'corrective_facility_qr_screen.dart';
import 'corrective_notifications.dart';
import 'corrective_repository.dart';
import 'corrective_widgets.dart';
import 'incident_report_screen.dart';

enum CorrectiveAdminPage {
  incidents('Review Incident', Icons.fact_check_outlined),
  dispatch('Assign Work', Icons.assignment_ind_outlined),
  assigned('Assigned Staff', Icons.groups_outlined),
  evidence('Verified Worked', Icons.verified_outlined),
  analytics('Analytics', Icons.bar_chart_outlined),
  settings('Facility QR', Icons.qr_code_2_outlined);

  const CorrectiveAdminPage(this.label, this.icon);
  final String label;
  final IconData icon;
}

class CorrectiveAdmin extends StatefulWidget {
  const CorrectiveAdmin({
    super.key,
    required this.repository,
    required this.administratorId,
    this.page = CorrectiveAdminPage.incidents,
    this.onNavigate,
  });
  final CorrectiveRepository repository;
  final String administratorId;
  final CorrectiveAdminPage page;
  final ValueChanged<CorrectiveAdminPage>? onNavigate;

  @override
  State<CorrectiveAdmin> createState() => _CorrectiveAdminState();
}

class _CorrectiveAdminState extends State<CorrectiveAdmin> {
  final _query = TextEditingController();
  late final RealtimeChannel _channel;
  late Future<List<CorrectiveIncident>> _list;
  String? _selected;
  CorrectiveIncident? _editing;
  bool _reportOpen = false;
  bool _filtersOpen = false;
  String _scope = 'all';
  String? _urgency, _categoryFilter, _facilityFilter;
  DateTimeRange? _dateFilter;
  Timer? _refreshTimer;
  Timer? _refreshFallback;

  @override
  void initState() {
    super.initState();
    _list = _request();
    _channel = widget.repository.watch('dispatch', () {
      _refreshTimer?.cancel();
      _refreshTimer = Timer(const Duration(milliseconds: 250), _refresh);
    });
    _refreshFallback = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_selected == null && !_reportOpen) _refresh();
    });
  }

  @override
  void didUpdateWidget(covariant CorrectiveAdmin oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page == widget.page) return;
    _selected = null;
    _editing = null;
    _reportOpen = false;
    _filtersOpen = false;
    _query.clear();
    _scope = 'all';
    _urgency = _categoryFilter = _facilityFilter = null;
    _dateFilter = null;
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _refreshFallback?.cancel();
    _query.dispose();
    unawaited(widget.repository.unwatch(_channel));
    super.dispose();
  }

  Future<List<CorrectiveIncident>> _request() =>
      widget.repository.list(widget.administratorId, admin: true);

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _list = _request();
    });
  }

  Future<void> _selectDates() async {
    final page = widget.page;
    final result = await showDialog<DateTimeRange>(
      context: context,
      builder: (context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 488, maxHeight: 580),
            child: LayoutBuilder(
              builder: (context, size) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(size: Size(size.maxWidth, size.maxHeight)),
                child: DatePickerTheme(
                  data: DatePickerTheme.of(context).copyWith(
                    rangePickerShape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  child: DateRangePickerDialog(
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now().add(const Duration(days: 1)),
                    initialDateRange: _dateFilter,
                    initialEntryMode: DatePickerEntryMode.calendarOnly,
                    helpText: 'Report dates',
                    saveText: 'Apply dates',
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted && widget.page == page && result != null) {
      setState(() => _dateFilter = result);
    }
  }

  void _clearExtraFilters() => setState(() {
    _urgency = _categoryFilter = _facilityFilter = null;
    _dateFilter = null;
  });

  Future<void> _report([CorrectiveIncident? incident]) async {
    if (incident != null) {
      if (!incident.canEditReport(widget.repository.actorId)) return;
      if (!await confirmPendingReportEdit(context, incident) || !mounted) {
        return;
      }
    }
    setState(() {
      _editing = incident;
      _reportOpen = true;
    });
  }

  void _closeReport(IncidentReportResult? result) => setState(() {
    _editing = null;
    _reportOpen = false;
    if (result != null) {
      _list = _request();
      if (result.openDetails) _selected = result.id;
    }
  });

  void _open(String id) => setState(() => _selected = id);

  Future<void> _assistant() async {
    final action = await showCorrectiveAssistant(
      context,
      repository: widget.repository,
      loadIncidents: _request,
      topics: const {
        CorrectiveHelpTopic.review: 'Open review queue',
        CorrectiveHelpTopic.dispatch: 'Open assignment queue',
        CorrectiveHelpTopic.completion: 'Open evidence queue',
        CorrectiveHelpTopic.assignment: null,
        CorrectiveHelpTopic.report: 'Start a report',
      },
    );
    if (!mounted) return;
    if (action?.incidentId case final id?) {
      _open(id);
      return;
    }
    final topic = action?.topic;
    final page = switch (topic) {
      CorrectiveHelpTopic.review => CorrectiveAdminPage.incidents,
      CorrectiveHelpTopic.dispatch => CorrectiveAdminPage.dispatch,
      CorrectiveHelpTopic.completion => CorrectiveAdminPage.evidence,
      _ => null,
    };
    if (page != null) widget.onNavigate?.call(page);
    if (topic == CorrectiveHelpTopic.report) _report();
  }

  static const _workQueueStatuses = {
    CorrectiveAdminPage.incidents: {'reported', 'needs_info', 'inspection'},
    CorrectiveAdminPage.dispatch: {'approved', 'escalated', 'external'},
    CorrectiveAdminPage.evidence: {'submitted'},
  };

  bool _matchesWorkQueue(
    CorrectiveIncident incident,
    CorrectiveAdminPage page,
  ) =>
      !incident.archived &&
      !incident.closed &&
      (page != CorrectiveAdminPage.dispatch || incident.workerId == null) &&
      (_workQueueStatuses[page]?.contains(incident.status) ?? false);

  void _showSummaryScope(String scope) => setState(() {
    _query.clear();
    _scope = scope;
    _urgency = _categoryFilter = _facilityFilter = null;
    _dateFilter = null;
  });

  Widget _workSummary(List<CorrectiveIncident> rows) {
    final cards = [
      for (final (page, label) in const [
        (CorrectiveAdminPage.incidents, 'Reports to review'),
        (CorrectiveAdminPage.dispatch, 'Repairs to assign'),
        (CorrectiveAdminPage.evidence, 'Completed work to check'),
      ])
        (
          label,
          rows.where((incident) => _matchesWorkQueue(incident, page)).length,
          page.icon,
          () {
            if (page == CorrectiveAdminPage.incidents) {
              _showSummaryScope('review');
            } else {
              widget.onNavigate?.call(page);
            }
          },
        ),
      (
        'Overdue incidents',
        rows.where((incident) => incident.overdue).length,
        Icons.schedule_outlined,
        () => _showSummaryScope('overdue'),
      ),
    ];
    return LayoutBuilder(
      builder: (context, size) {
        const gap = 10.0;
        final columns = size.maxWidth >= 920
            ? 4
            : size.maxWidth >= 440
            ? 2
            : 1;
        final width = (size.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final (label, count, icon, open) in cards)
              SizedBox(
                width: width,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    minimumSize: const Size(0, 64),
                    backgroundColor: Theme.of(context).colorScheme.surface,
                  ),
                  onPressed: open,
                  child: Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Icon(
                            icon,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(label)),
                      const SizedBox(width: 8),
                      Text(
                        '$count',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  void _showNotifications(List<CorrectiveIncident> incidents) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Corrective updates'),
        content: SizedBox(
          width: 500,
          height: 400,
          child: CorrectiveNotifications(
            repository: widget.repository,
            incidents: incidents,
            scrollable: true,
            openIncident: (id) {
              Navigator.of(dialogContext).pop();
              if (mounted) _open(id);
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  List<CorrectiveIncident> _visible(List<CorrectiveIncident> rows) {
    final search = _query.text.trim().toLowerCase();
    return rows.where((incident) {
      if (incident.isDemo || incident.status == 'merged') {
        return false;
      }
      final status = incident.status;
      final matches = switch (widget.page) {
        CorrectiveAdminPage.dispatch => _matchesWorkQueue(
          incident,
          widget.page,
        ),
        CorrectiveAdminPage.evidence =>
          _matchesWorkQueue(incident, widget.page) ||
              (const {'resolved', 'dismissed', 'rejected'}.contains(status) &&
                  !incident.withdrawn),
        CorrectiveAdminPage.assigned =>
          incident.worker != null && !incident.closed && !incident.archived,
        _ when _scope == 'all' => true,
        _ when _scope == 'archive' => incident.archived,
        _ when _scope == 'fake' => incident.fakeReport,
        _ when _scope == 'withdrawn' => incident.withdrawn,
        _ when incident.archived => false,
        _ => switch (_scope) {
          'field' =>
            !incident.closed &&
                {
                  'assigned',
                  'acknowledged',
                  'checked_in',
                  'in_progress',
                  'rework',
                }.contains(status),
          _ when _scope.startsWith('status:') =>
            !incident.withdrawn && status == _scope.substring(7),
          'review' => _matchesWorkQueue(
            incident,
            CorrectiveAdminPage.incidents,
          ),
          'overdue' => incident.overdue,
          'closed' => incident.closed,
          _ => !incident.closed,
        },
      };
      if (!matches ||
          (_urgency != null && incident.urgency != _urgency) ||
          (_categoryFilter != null && incident.category != _categoryFilter) ||
          (_facilityFilter != null && incident.facility != _facilityFilter)) {
        return false;
      }
      if (_dateFilter case final dates?) {
        final malaysiaDate = incident.created.toUtc().add(
          const Duration(hours: 8),
        );
        final day = DateTime(
          malaysiaDate.year,
          malaysiaDate.month,
          malaysiaDate.day,
        );
        if (day.isBefore(dates.start) || day.isAfter(dates.end)) return false;
      }
      return [
        incident.reference,
        incident.title,
        incident.facility,
        incident.worker ?? '',
        ...incident.helperNames,
        incident.reporter,
        incident.data['linked_search'] as String? ?? '',
      ].join(' ').toLowerCase().contains(search);
    }).toList()..sort((a, b) {
      if (widget.page == CorrectiveAdminPage.evidence) {
        final reviewOrder = (a.status == 'submitted' ? 0 : 1).compareTo(
          b.status == 'submitted' ? 0 : 1,
        );
        if (reviewOrder != 0) return reviewOrder;
        if (a.status != 'submitted') {
          return (b.data['updated_at'] as String).compareTo(
            a.data['updated_at'] as String,
          );
        }
      }
      if (widget.page == CorrectiveAdminPage.assigned) {
        final escalations = (b.status == 'escalated' ? 1 : 0).compareTo(
          a.status == 'escalated' ? 1 : 0,
        );
        if (escalations != 0) return escalations;
        final requested = (b.assistanceRequestedAt == null ? 0 : 1).compareTo(
          a.assistanceRequestedAt == null ? 0 : 1,
        );
        if (requested != 0) return requested;
      }
      if (widget.page == CorrectiveAdminPage.incidents) {
        int groupRank(CorrectiveIncident incident) =>
            !incident.closed && !incident.archived && incident.reportAmount > 1
            ? incident.reportAmount
            : 0;
        final groups = groupRank(b).compareTo(groupRank(a));
        if (groups != 0) return groups;
        int reviewRank(CorrectiveIncident incident) =>
            _matchesWorkQueue(incident, CorrectiveAdminPage.incidents) &&
                incident.status == 'reported'
            ? 1
            : 0;
        final reviewOrder = reviewRank(b).compareTo(reviewRank(a));
        if (reviewOrder != 0) return reviewOrder;
      }
      final priority = correctiveUrgencies
          .indexOf(b.urgency)
          .compareTo(correctiveUrgencies.indexOf(a.urgency));
      return priority != 0 ? priority : b.created.compareTo(a.created);
    });
  }

  Widget _queue(List<CorrectiveIncident> rows, bool loading) {
    final visible = _visible(rows);
    final page = widget.page;
    final awaitingVerification = page == CorrectiveAdminPage.evidence
        ? visible.where((incident) => _matchesWorkQueue(incident, page)).length
        : 0;
    final (subtitle, empty) = switch (page) {
      CorrectiveAdminPage.assigned => (
        'Track the staff members currently responsible for repairs.',
        'There are no active staff assignments.',
      ),
      CorrectiveAdminPage.dispatch => (
        'Assign approved repairs to a worker or arrange help for escalated cases.',
        'No repairs need assignment. Approved reports and escalated cases will appear here.',
      ),
      CorrectiveAdminPage.evidence => (
        'Verify submitted repairs and browse resolved, dismissed and rejected incidents.',
        'No submitted repairs or closed incidents are available.',
      ),
      _ => (
        'Search all reports you can access, including closed, withdrawn and archived cases.',
        'No corrective incident reports are available to this account.',
      ),
    };
    final filterCount = [
      _urgency,
      _categoryFilter,
      _facilityFilter,
      _dateFilter,
    ].nonNulls.length;
    final hasFilters =
        _query.text.trim().isNotEmpty || _scope != 'all' || filterCount > 0;
    final search = TextField(
      controller: _query,
      onChanged: (_) => setState(() {}),
      decoration: const InputDecoration(
        prefixIcon: Icon(Icons.search),
        labelText: 'Search by reference, title, facility or person',
      ),
    );
    final scope = page == CorrectiveAdminPage.incidents
        ? DropdownButtonFormField<String>(
            key: ValueKey(_scope),
            initialValue: _scope,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Show incidents'),
            menuMaxHeight: 420,
            items: [
              const DropdownMenuItem(value: 'all', child: Text('All statuses')),
              const DropdownMenuItem(
                value: 'active',
                child: Text('Active incidents'),
              ),
              const DropdownMenuItem(
                value: 'review',
                child: Text('Needs a review decision'),
              ),
              for (final status in correctiveStatuses.entries)
                if (status.key != 'merged')
                  DropdownMenuItem(
                    value: 'status:${status.key}',
                    child: Text(status.value),
                  ),
              const DropdownMenuItem(value: 'field', child: Text('Field work')),
              const DropdownMenuItem(value: 'overdue', child: Text('Overdue')),
              const DropdownMenuItem(value: 'closed', child: Text('Closed')),
              const DropdownMenuItem(value: 'fake', child: Text('Marked as fake')),
              const DropdownMenuItem(
                value: 'withdrawn',
                child: Text('Withdrawn'),
              ),
              const DropdownMenuItem(value: 'archive', child: Text('Archive')),
            ],
            onChanged: (value) => setState(() => _scope = value ?? 'all'),
          )
        : null;
    final filters = FilledButton.tonalIcon(
      onPressed: () => setState(() => _filtersOpen = !_filtersOpen),
      icon: Icon(_filtersOpen ? Icons.expand_less : Icons.filter_list),
      label: Text(filterCount == 0 ? 'Filters' : 'Filters ($filterCount)'),
    );
    return LayoutBuilder(
      builder: (context, size) => ListView(
        key: PageStorageKey(('corrective-queue', page)),
        padding: modernAdminPagePadding(context),
        children: [
          AdminHeading(
            page.label,
            subtitle: subtitle,
            actions: [
              if (page == CorrectiveAdminPage.incidents)
                FilledButton.icon(
                  onPressed: () => _report(),
                  icon: const Icon(Icons.add),
                  label: const Text('Report an incident'),
                ),
              OutlinedButton.icon(
                onPressed: _assistant,
                icon: const CorrectiveAssistantAvatar(size: 24),
                label: const Text('Ask Uni'),
              ),
              IconButton(
                onPressed: () => _showNotifications(rows),
                tooltip: 'Corrective updates',
                icon: const Icon(Icons.notifications_outlined),
              ),
              IconButton(
                onPressed: _refresh,
                tooltip: 'Refresh incident queue',
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          for (final incident in rows.where(
            (row) => row.needsWorkerReview,
          )) ...[
            CorrectivePanel(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.notification_important_outlined),
                title: Text(
                  incident.status == 'escalated'
                      ? 'Repair escalation needs review'
                      : 'Worker requested assistance',
                ),
                subtitle: Text('${incident.reference} · ${incident.title}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(incident.id),
              ),
            ),
            correctiveGap(8),
          ],
          if (page == CorrectiveAdminPage.incidents &&
              (!loading || rows.isNotEmpty) &&
              widget.onNavigate != null) ...[
            _workSummary(rows),
            correctiveGap(),
          ],
          CorrectivePanel(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (size.maxWidth >= 700)
                  Row(
                    children: [
                      Expanded(child: search),
                      if (scope != null) ...[
                        const SizedBox(width: 12),
                        SizedBox(width: 200, child: scope),
                      ],
                      const SizedBox(width: 12),
                      filters,
                    ],
                  )
                else ...[
                  search,
                  if (scope != null) ...[correctiveGap(12), scope],
                  correctiveGap(12),
                  Align(alignment: Alignment.centerLeft, child: filters),
                ],
                if (_filtersOpen) _filterFields(rows, filterCount),
              ],
            ),
          ),
          correctiveGap(),
          if (loading) const LinearProgressIndicator(),
          if (!loading && visible.isNotEmpty) ...[
            Text(
              page == CorrectiveAdminPage.evidence
                  ? '$awaitingVerification awaiting verification · ${visible.length - awaitingVerification} closed'
                  : '${visible.length} ${visible.length == 1 ? 'incident' : 'incidents'}',
            ),
            correctiveGap(8),
          ],
          if (!loading && visible.isEmpty)
            CorrectiveMessage(
              hasFilters
                  ? 'No incidents match your search and filters.'
                  : empty,
            ),
          for (final (heading, incidents) in _queueSections(page, visible)) ...[
            if (heading != null) ...[
              CorrectiveHeading('$heading · ${incidents.length}'),
              correctiveGap(8),
            ],
            if (size.maxWidth >= 960)
              _incidentTable(page, incidents)
            else
              for (final incident in incidents)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: IncidentTile(
                    incident,
                    onOpen: () => _open(incident.id),
                  ),
                ),
            if (heading != null) correctiveGap(18),
          ],
        ],
      ),
    );
  }

  List<(String?, List<CorrectiveIncident>)> _queueSections(
    CorrectiveAdminPage page,
    List<CorrectiveIncident> incidents,
  ) {
    if (page == CorrectiveAdminPage.incidents) {
      final byStatus = <String, List<CorrectiveIncident>>{};
      for (final incident in incidents) {
        (byStatus[incident.statusLabel] ??= []).add(incident);
      }
      return [
        for (final label in {
          ...correctiveStatuses.values,
          'Escalation review',
          'Withdrawn',
          ...byStatus.keys,
        })
          if (byStatus[label] case final rows?) (label, rows),
      ];
    }
    if (page == CorrectiveAdminPage.evidence) {
      final pending = incidents
          .where((item) => item.status == 'submitted')
          .toList();
      final history = incidents
          .where((item) => item.status != 'submitted')
          .toList();
      return [
        if (pending.isNotEmpty) ('Awaiting verification', pending),
        if (history.isNotEmpty) ('Closed incident history', history),
      ];
    }
    return [(null, incidents)];
  }

  Widget _incidentTable(
    CorrectiveAdminPage page,
    List<CorrectiveIncident> incidents,
  ) => AdminTable(
    [
      if (page == CorrectiveAdminPage.assigned) 'Assigned staff',
      'Incident',
      'Facility',
      'Priority',
      'Status',
      'Report amount',
    ],
    [
      for (final incident in incidents)
        [
          if (page == CorrectiveAdminPage.assigned)
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(incident.worker!),
                if (incident.helperNames.isNotEmpty)
                  Text(incident.helperNames.join(', ')),
                if (incident.assistanceRequestedAt != null)
                  const Text('Assistance requested'),
              ],
            ),
          SizedBox(
            width: 220,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  incident.reference,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  incident.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 125,
            child: Text(
              incident.facility,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (incident.verifiedPriority)
            CorrectiveBadge.priority(incident.urgency)
          else
            Text('Pending review\nAI estimate: ${incident.urgency}'),
          CorrectiveBadge.status(incident),
          Text('${incident.reportAmount}'),
        ],
    ],
    empty: 'No incidents match this view.',
    onRowTap: (index) => _open(incidents[index].id),
  );

  Widget _filterFields(List<CorrectiveIncident> rows, int count) {
    final dates = _dateFilter;
    final localizations = MaterialLocalizations.of(context);
    final dateLabel = dates == null
        ? 'Select report dates'
        : '${localizations.formatShortDate(dates.start)} – ${localizations.formatShortDate(dates.end)}';
    final fields = [
      _facet(
        'Priority',
        'All priorities',
        _urgency,
        correctiveUrgencies,
        (value) => setState(() => _urgency = value),
      ),
      _facet(
        'Category',
        'All categories',
        _categoryFilter,
        rows.map((row) => row.category).toSet().toList()..sort(),
        (value) => setState(() => _categoryFilter = value),
      ),
      _facet(
        'Facility',
        'All facilities',
        _facilityFilter,
        rows.map((row) => row.facility).toSet().toList()..sort(),
        (value) => setState(() => _facilityFilter = value),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 14),
        const Divider(height: 1),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, size) {
            const gap = 12.0;
            final columns = size.maxWidth >= 640 ? 3 : 1;
            final width = (size.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final field in fields)
                  SizedBox(width: width, child: field),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: _selectDates,
              icon: const Icon(Icons.date_range),
              label: Text(dateLabel),
            ),
            if (count > 0)
              TextButton(
                onPressed: _clearExtraFilters,
                child: const Text('Clear filters'),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = _content();
    final navigate = widget.onNavigate;
    if (navigate == null || _reportOpen) return content;
    if (MediaQuery.sizeOf(context).width >= 1000) return content;
    const pages = [
      (CorrectiveAdminPage.incidents, 'Review'),
      (CorrectiveAdminPage.assigned, 'Staff'),
      (CorrectiveAdminPage.dispatch, 'Assign'),
      (CorrectiveAdminPage.evidence, 'Verify'),
      (CorrectiveAdminPage.analytics, 'Analytics'),
    ];
    return Column(
      children: [
        Expanded(child: content),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 590),
            child: WorkerBottomNavigation(
              key: const ValueKey('corrective-admin-footer'),
              destinations: [
                for (final (page, label) in pages)
                  WorkerDestination(label, page.icon),
              ],
              selectedIndex: pages.indexWhere(
                (entry) => entry.$1 == widget.page,
              ),
              onDestinationSelected: (index) => navigate(pages[index].$1),
              accent: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _content() => FutureBuilder(
    future: _list,
    builder: (context, snapshot) {
      if (_reportOpen) {
        return IncidentReportScreen(
          widget.repository,
          pending: _editing,
          administrator: true,
          onExit: _closeReport,
        );
      }
      if (_selected case final id?) {
        return _AdminIncident(
          key: ValueKey(id),
          repository: widget.repository,
          id: id,
          openEvidence: widget.page == CorrectiveAdminPage.evidence,
          onChange: _refresh,
          onBack: () => setState(() => _selected = null),
          onEdit: _report,
        );
      }
      if (widget.page == CorrectiveAdminPage.settings) {
        return CorrectiveFacilityQrScreen(widget.repository);
      }
      if (snapshot.hasError) {
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Align(
            alignment: Alignment.topLeft,
            child: CorrectiveMessage(
              correctiveError(snapshot.error!),
              onRetry: _refresh,
            ),
          ),
        );
      }
      final rows = snapshot.data ?? <CorrectiveIncident>[];
      if (widget.page == CorrectiveAdminPage.analytics) {
        return snapshot.hasData
            ? CorrectiveAnalyticsScreen(
                rows,
                onRefresh: _refresh,
                onOpenIncident: _open,
              )
            : const Center(child: CircularProgressIndicator());
      }
      return _queue(rows, snapshot.connectionState != ConnectionState.done);
    },
  );
}

Widget _facet(
  String label,
  String allLabel,
  String? selected,
  Iterable<String> source,
  ValueChanged<String?> onChanged,
) {
  final values = {...source, ?selected};
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      DropdownButtonFormField<String>(
        initialValue: selected ?? '',
        isExpanded: true,
        menuMaxHeight: 320,
        decoration: const InputDecoration(
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        ),
        items: [
          DropdownMenuItem(value: '', child: Text(allLabel)),
          for (final value in values)
            DropdownMenuItem(
              value: value,
              child: Text(value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (value) => onChanged(value == '' ? null : value),
      ),
    ],
  );
}

class _AdminIncident extends StatefulWidget {
  const _AdminIncident({
    super.key,
    required this.repository,
    required this.id,
    required this.onChange,
    required this.onBack,
    required this.onEdit,
    required this.openEvidence,
  });
  final CorrectiveRepository repository;
  final String id;
  final VoidCallback onChange;
  final VoidCallback onBack;
  final ValueChanged<CorrectiveIncident> onEdit;
  final bool openEvidence;

  @override
  State<_AdminIncident> createState() => _AdminIncidentState();
}

enum _IncidentPanel { report, evidence, history }

class _AdminIncidentState extends State<_AdminIncident> {
  Future<void> _linkedReports(CorrectiveIncident incident) async {
    final request = widget.repository.client
        .from('corrective_incident')
        .select('id,reference,title,reporter_name,location_detail,description')
        .eq('merged_into', incident.id)
        .isFilter('withdrawn_at', null)
        .order('reference');
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Reports linked to ${incident.reference}'),
        content: SizedBox(
          width: 530,
          child: FutureBuilder(
            future: request,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return const Text('Linked reports could not be loaded.');
              }
              final reports = correctiveRows(snapshot.data);
              if (reports.isEmpty) {
                return const Text('There are no linked reports.');
              }
              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final row in reports)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'CM-${row['reference'].toString().padLeft(4, '0')} · ${row['title']}',
                        ),
                        subtitle: Text(
                          '${row['reporter_name']} · ${row['location_detail']}\n${row['description']}',
                        ),
                        trailing: TextButton(
                          onPressed: () {
                            Navigator.pop(dialog);
                            unawaited(_compare(incident, row, linked: true));
                          },
                          child: const Text('Compare'),
                        ),
                      ),
                  ],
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

  Future<void> _reporterMap(CorrectiveIncident incident) async {
    final request = widget.repository.client.rpc<CorrectiveRow?>(
      'corrective_report_map',
      params: {'target': incident.id},
    );
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Reporter location'),
        scrollable: true,
        content: SizedBox(
          width: 580,
          child: FutureBuilder(
            future: request,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              final row = snapshot.data;
              if (row == null) {
                return Text(
                  snapshot.hasError
                      ? 'The location could not be loaded.'
                      : 'The reporter did not share a location.',
                );
              }
              final point = CampusPosition(
                (row['latitude'] as num).toDouble(),
                (row['longitude'] as num).toDouble(),
                (row['accuracy'] as num).toDouble(),
                DateTime.parse(row['fix_at'] as String),
              );
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Reported facility • ${incident.facility}'),
                  Text(
                    'Captured ${correctiveTime(point.timestamp)} · ±${point.accuracy.round()} m',
                  ),
                  const Text(
                    'Use this location as context when reviewing the report.',
                  ),
                  CampusMap(
                    label: 'Reporter’s shared location',
                    aspectRatio: 1.6,
                    position: point,
                    panMargin: 280,
                    fitPosition: CampusProjection.covers(
                      point.latitude,
                      point.longitude,
                    ),
                  ),
                  if (!CampusProjection.covers(point.latitude, point.longitude))
                    const Text('The shared pin is outside the campus map.'),
                  TextButton.icon(
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Open pin in Google Maps'),
                    onPressed: () => launchUrl(
                      Uri.https('www.google.com', '/maps/search/', {
                        'api': '1',
                        'query': '${point.latitude},${point.longitude}',
                      }),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                ],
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

  late final RealtimeChannel _channel;
  late Future<(CorrectiveDetail, CorrectiveRow?)> _details = _load();
  bool _busy = false;
  String? _error;
  _IncidentPanel? _panel;

  @override
  void initState() {
    super.initState();
    _channel = widget.repository.watch('review', () {
      if (mounted && !_busy) _refresh();
    }, incidentId: widget.id);
  }

  @override
  void dispose() {
    unawaited(widget.repository.unwatch(_channel));
    super.dispose();
  }

  Future<(CorrectiveDetail, CorrectiveRow?)> _load() async {
    final detail = await widget.repository.detail(widget.id);
    try {
      return (detail, await widget.repository.adminOptions(widget.id));
    } on PostgrestException catch (error) {
      if (error.code != '42501') rethrow;
      return (detail, null);
    }
  }

  void _refresh() => setState(() {
    _details = _load();
  });

  Future<void> _act(
    String action, [
    CorrectiveRow data = const {},
    Iterable<Uint8List> recordings = const [],
  ]) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (recordings.isEmpty) {
        await widget.repository.action(
          widget.id,
          action,
          admin: true,
          payload: data,
        );
      } else {
        await widget.repository.dispatchVoiceAction(
          widget.id,
          action,
          recordings,
          admin: true,
          note: data['note'] as String?,
        );
      }
      widget.onChange();
      if (mounted) {
        _refresh();
        if (action == 'decline_assistance') {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Assistance declined. Worker notified.'),
            ),
          );
        }
      }
    } on Exception catch (error) {
      if (mounted) setState(() => _error = correctiveError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _withNote(
    String action,
    String label, {
    CorrectiveRow data = const {},
  }) async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _NoteDialog(label),
    );
    if (mounted && note != null) await _act(action, {...data, 'note': note});
  }

  Future<void> _resumeRepair() async {
    final instructions = await showDispatchVoiceDialog(
      context,
      title: 'Resume repair',
      allowWrittenNote: true,
    );
    if (!mounted || instructions == null) return;
    await _act('review_escalation_resume', {
      'note': instructions.note,
    }, instructions.voices.map((voice) => voice.bytes));
  }

  Future<void> _escalate(CorrectiveIncident incident) async {
    final details = await showDialog<CorrectiveRow>(
      context: context,
      builder: (_) => _EscalationDialog(incident.urgency),
    );
    if (mounted && details != null) await _act('escalate', details);
  }

  Future<void> _compare(
    CorrectiveIncident incident,
    CorrectiveRow match, {
    bool linked = false,
  }) async {
    final detail = widget.repository.detail(match['id'] as String);
    final comparison = await showDialog<(String, String)>(
      context: context,
      builder: (dialog) => FutureBuilder(
        future: detail,
        builder: (context, snapshot) {
          final other = snapshot.data?.incident;
          final ordered = [incident, ?other]
            ..sort((a, b) {
              final date = a.created.compareTo(b.created);
              return date != 0
                  ? date
                  : (a.data['reference'] as int).compareTo(
                      b.data['reference'] as int,
                    );
            });
          final canMerge =
              !linked &&
              other != null &&
              !ordered.first.closed &&
              !ordered.first.archived &&
              const {
                'reported',
                'needs_info',
                'inspection',
              }.contains(ordered.last.status);
          return AlertDialog(
            title: Text(
              linked ? 'Compare linked reports' : 'Compare possible duplicates',
            ),
            content: SizedBox(
              width: 1000,
              child: snapshot.hasError
                  ? CorrectiveMessage(correctiveError(snapshot.error!))
                  : other == null
                  ? const LinearProgressIndicator()
                  : LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: constraints.maxWidth
                                .clamp(620.0, 1000.0)
                                .toDouble(),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 16,
                              children: [
                                for (final (i, report) in ordered.indexed)
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      spacing: 8,
                                      children: [
                                        CorrectiveHeading(
                                          i == 0
                                              ? 'Earlier report'
                                              : 'Later report',
                                        ),
                                        Text(correctiveTime(report.created)),
                                        IncidentSummary(
                                          report,
                                          widget.repository,
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
            actions: [
              if (!linked)
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Keep separate'),
                ),
              if (linked && other != null)
                OutlinedButton.icon(
                  onPressed: () =>
                      Navigator.pop(dialog, (incident.id, other.id)),
                  icon: const Icon(Icons.call_split),
                  label: const Text('Separate report'),
                ),
              if (linked)
                FilledButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Keep merged'),
                ),
              if (!linked)
                FilledButton(
                  onPressed: canMerge
                      ? () => Navigator.pop(dialog, (
                          ordered.first.id,
                          ordered.last.id,
                        ))
                      : null,
                  child: const Text('Merge into earlier report'),
                ),
            ],
          );
        },
      ),
    );
    if (!mounted || comparison == null) return;
    final note = await showDialog<String>(
      context: context,
      builder: (_) =>
          _NoteDialog(linked ? 'Separate report' : 'Merge into earlier report'),
    );
    if (!mounted || note == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (linked) {
        await widget.repository.separateComparison(
          comparison.$1,
          comparison.$2,
          note,
        );
      } else {
        await widget.repository.mergeComparison(
          comparison.$1,
          comparison.$2,
          note,
        );
      }
      widget.onChange();
      if (mounted) _refresh();
    } on Exception catch (error) {
      if (mounted) setState(() => _error = correctiveError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _review(
    CorrectiveIncident incident,
    CorrectiveRow options,
    bool disabled,
  ) {
    final triage = options['triage'] as CorrectiveRow? ?? const {};
    final evidenceQuality = triage['media_kind'] == 'video'
        ? 'Video duration verified.'
        : switch (triage['evidence_quality']) {
            'clear' => 'Photo passed exposure and contrast checks.',
            'dark' => 'The photo appears too dark.',
            'bright' => 'The photo appears overexposed.',
            'low_contrast' => 'The photo has low contrast.',
            'missing' => 'No report photo is attached.',
            _ => 'Photo quality requires a visual check.',
          };
    return CorrectivePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CorrectiveHeading('Review decision'),
          correctiveGap(8),
          Text(
            'Suggested category · ${triage['category'] ?? incident.category}',
          ),
          Text(
            'Suggested priority · ${triage['priority'] ?? incident.urgency}',
          ),
          if (triage['confidence'] != null)
            Text('Text model confidence · ${triage['confidence']}%'),
          if (triage['routing_reason'] case final String reason) Text(reason),
          Text(evidenceQuality),
          if (triage['review_required'] == true)
            const Text(
              'Manual review required. Confirm the fault and supporting evidence.',
            ),
          correctiveGap(12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: disabled
                    ? null
                    : () async {
                        final decision = await showDialog<CorrectiveRow>(
                          context: context,
                          builder: (_) => _ReviewDialog(
                            widget.repository,
                            incident,
                            triage,
                          ),
                        );
                        if (mounted && decision != null) {
                          await _act('review_approve', decision);
                        }
                      },
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Review and approve'),
              ),
              TextButton(
                onPressed: disabled
                    ? null
                    : () => _withNote('reject_report', 'Reject report'),
                child: const Text('Reject report'),
              ),
              TextButton(
                onPressed: disabled
                    ? null
                    : () => _withNote('fake', 'Mark as fake report'),
                child: const Text('Mark as fake'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _duplicateReports(
    CorrectiveIncident incident,
    CorrectiveRow options,
    bool disabled,
  ) {
    final matches = correctiveRows(options['duplicates']);
    final linked = options['linked_count'] as int? ?? 0;
    if (matches.isEmpty && linked == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CorrectiveDetailSection(
        title: 'Possible duplicates',
        icon: Icons.link_outlined,
        children: [
          if (linked > 0)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${linked + 1} reports for this case'),
              trailing: TextButton(
                onPressed: disabled ? null : () => _linkedReports(incident),
                child: const Text('View linked reports'),
              ),
            ),
          for (final match in matches)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(match['title'] as String),
              subtitle: Text(
                [
                  'CM-${match['reference'].toString().padLeft(4, '0')} · ${correctiveStatuses[match['status']] ?? match['status']}',
                  '${match['text_similarity'] ?? match['similarity']}% text similarity',
                  if (match['photo_similarity'] case final num photo)
                    '${photo.toInt()}% photo similarity',
                ].join('\n'),
              ),
              trailing: TextButton(
                onPressed: disabled ? null : () => _compare(incident, match),
                child: const Text('Compare'),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _postpone(CorrectiveRow order) async {
    const malaysiaOffset = Duration(hours: 8);
    final earliest = DateTime.now().toUtc().add(
      malaysiaOffset + const Duration(hours: 1),
    );
    final current = DateTime.parse(order['start'] as String)
        .toUtc()
        .add(malaysiaOffset);
    final base = current.isAfter(earliest) ? current : earliest;
    final day = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: base,
      lastDate: base.add(const Duration(days: 30)),
    );
    if (!mounted || day == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (!mounted || time == null) return;
    final next = DateTime.utc(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    ).subtract(malaysiaOffset);
    await _withNote(
      'postpone',
      'Postpone preventive order',
      data: {'order_id': order['id'], 'new_start': next.toIso8601String()},
    );
  }

  Widget _dispatch(
    CorrectiveIncident incident,
    CorrectiveRow options,
    bool disabled,
  ) {
    final workers = correctiveRows(options['candidates']);
    final preventive = correctiveRows(options['preventive']);
    return CorrectivePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CorrectiveHeading('Assign approved work'),
          if (options['site_configured'] != true)
            TextButton.icon(
              onPressed: disabled
                  ? null
                  : () => configureFacilityQr(
                      context,
                      widget.repository,
                      facility: (
                        id: incident.facilityId,
                        label: incident.facility,
                      ),
                      onSaved: _refresh,
                    ),
              icon: const Icon(Icons.qr_code),
              label: const Text('Set up facility check-in'),
            ),
          if (options['team'] case final String team)
            Text('Recommended team · $team'),
          correctiveGap(6),
          Text(
            'Required role · ${incident.data['required_role'] ?? 'Unspecified'}',
          ),
          if (incident.data['required_skill_id'] != null)
            const Text('A matching workforce skill is required.'),
          if ({'approved', 'escalated', 'external'}.contains(incident.status))
            TextButton.icon(
              onPressed: disabled
                  ? null
                  : () async {
                      final requirements = await showDialog<CorrectiveRow>(
                        context: context,
                        builder: (_) =>
                            _RequirementsDialog(widget.repository, incident),
                      );
                      if (mounted && requirements != null) {
                        await _act('requirements', requirements);
                      }
                    },
              icon: const Icon(Icons.tune),
              label: const Text('Edit assignment requirements'),
            ),
          if (workers.isEmpty)
            const CorrectiveMessage(
              'No worker meets the assignment requirements right now. Check clock-in, required role and skill, approved leave, and overlapping work.',
              icon: Icons.person_search_outlined,
            ),
          for (final (index, worker) in workers.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(worker['worker_name'] as String),
              subtitle: Text(
                [
                  worker['job_role']?.toString() ?? 'Qualified by skill',
                  if (index == 0) 'Recommended',
                  if (worker['standby'] == true) 'Standby',
                  'Workload ${worker['workload']}',
                ].join(' · '),
              ),
              trailing: OutlinedButton(
                onPressed: disabled
                    ? null
                    : () => _withNote(
                        'assign',
                        'Verify and assign to ${worker['worker_name']}',
                        data: {'worker_id': worker['worker_id']},
                      ),
                child: const Text('Assign'),
              ),
            ),
          correctiveGap(),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: disabled ? null : () => _act('dispatch'),
                icon: const Icon(Icons.bolt),
                label: Text(
                  workers.isEmpty
                      ? 'Retry dispatch'
                      : 'Assign recommended worker',
                ),
              ),
              OutlinedButton(
                onPressed: disabled ? null : () => _escalate(incident),
                child: const Text('Escalate'),
              ),
              TextButton(
                onPressed: disabled
                    ? null
                    : () => _withNote('dismiss', 'Dismiss report'),
                child: const Text('Dismiss report'),
              ),
            ],
          ),
          if (preventive.isNotEmpty) ...[
            correctiveGap(14),
            const Divider(),
            const CorrectiveHeading('Conflicting preventive work'),
            correctiveGap(6),
            const Text(
              'Only unstarted orders marked as lower priority can be moved. The new slot must fit the worker’s shift.',
            ),
            for (final order in preventive)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(order['title'] as String),
                subtitle: Text(
                  '${order['worker']} · ${correctiveTime(DateTime.parse(order['start'] as String))}',
                ),
                trailing: TextButton(
                  onPressed: disabled
                      ? null
                      : () {
                          if (order['deferrable'] == true) {
                            _postpone(order);
                          } else {
                            _withNote(
                              'mark_deferrable',
                              'Mark this order as lower priority',
                              data: {'order_id': order['id']},
                            );
                          }
                        },
                  child: Text(
                    order['deferrable'] == true
                        ? 'Postpone'
                        : 'Mark lower priority',
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _assistance(
    CorrectiveIncident incident,
    CorrectiveDetail detail,
    CorrectiveRow options,
    bool disabled,
  ) {
    final request = incident.assistanceRequestedAt;
    final candidates = correctiveRows(options['candidates'])
        .where(
          (worker) =>
              worker['worker_id'] != incident.workerId &&
              !incident.helperIds.contains(worker['worker_id']),
        )
        .toList();
    final capacity = (5 - incident.helperIds.length).clamp(
      0,
      candidates.length,
    );
    return CorrectivePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CorrectiveHeading('Assigned staff'),
          correctiveGap(6),
          Text('Lead worker: ${incident.worker}'),
          if (incident.status == 'escalated') ...[
            correctiveGap(),
            const CorrectiveHeading('Repair escalation needs review'),
            for (final event
                in detail.events
                    .where((event) => event['event'] == 'Escalated')
                    .take(1))
              if (event['note'] case final String note) Text(note),
            correctiveGap(),
            CorrectiveEvidenceGallery(
              repository: widget.repository,
              paths: [
                ...incident.escalationVoices,
                for (final photo in detail.photos)
                  if (photo['attempt'] == incident.attempt)
                    photo['path'] as String,
              ],
            ),
            correctiveGap(),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton(
                  onPressed: disabled ? null : _resumeRepair,
                  child: const Text('Resume with current worker'),
                ),
                OutlinedButton(
                  onPressed: disabled
                      ? null
                      : () => _withNote(
                          'review_escalation_reassign',
                          'Return to dispatch',
                        ),
                  child: const Text('Return to dispatch'),
                ),
              ],
            ),
          ],
          if (incident.helperNames.isNotEmpty) ...[
            correctiveGap(),
            Text('Helpers: ${incident.helperNames.join(', ')}'),
          ],
          if (request != null) ...[
            correctiveGap(),
            const CorrectiveHeading('Worker requested assistance'),
            for (final event
                in detail.events
                    .where(
                      (event) =>
                          event['event'] == 'Worker requested assistance',
                    )
                    .take(1))
              if (event['note'] case final String note) Text(note),
            correctiveGap(),
            CorrectiveEvidenceGallery(
              repository: widget.repository,
              paths: [
                ...incident.assistanceVoices,
                for (final photo in detail.photos)
                  if (photo['attempt'] == incident.attempt)
                    photo['path'] as String,
              ],
            ),
            correctiveGap(),
            TextButton(
              onPressed: disabled
                  ? null
                  : () => _withNote(
                      'decline_assistance',
                      'Decline assistance',
                      data: {'requested_at': request},
                    ),
              child: const Text('Decline assistance'),
            ),
            if (capacity == 0)
              const Text('No available helpers match this incident.')
            else
              FilledButton.icon(
                icon: const Icon(Icons.group_add_outlined),
                label: const Text('Choose helpers'),
                onPressed: disabled
                    ? null
                    : () async {
                        final selected = await showDialog<List<String>>(
                          context: context,
                          builder: (_) =>
                              _ChooseCorrectiveHelpers(candidates, capacity),
                        );
                        if (mounted && selected != null) {
                          await _act('assign_helpers', {
                            'worker_ids': selected,
                            'requested_at': request,
                          });
                        }
                      },
              ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1120),
      child: FutureBuilder(
        future: _details,
        builder: (context, snapshot) {
          final data = snapshot.data;
          final detail = data?.$1;
          final options = data?.$2;
          final incident = detail?.incident;
          final panel =
              _panel ??
              (incident?.status == 'submitted' ||
                      (widget.openEvidence && incident?.status == 'resolved')
                  ? _IncidentPanel.evidence
                  : _IncidentPanel.report);
          final disabled =
              _busy || snapshot.connectionState != ConnectionState.done;
          return ListView(
            padding: modernAdminPagePadding(context),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _busy ? null : widget.onBack,
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Back to incidents'),
                ),
              ),
              if (snapshot.hasError)
                CorrectiveMessage(
                  correctiveError(snapshot.error!),
                  onRetry: _refresh,
                )
              else if (incident == null || detail == null)
                const LinearProgressIndicator()
              else ...[
                AdminHeading(
                  incident.reference,
                  subtitle: incident.title,
                  actions: [
                    CorrectiveBadge.status(incident),
                    if (kIsWeb && options != null)
                      OutlinedButton.icon(
                        onPressed: disabled ? null : () => _download(detail),
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        label: const Text('Download case PDF'),
                      ),
                    IconButton(
                      onPressed: disabled ? null : _refresh,
                      tooltip: 'Refresh details',
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                if (options != null && incident.needsWorkerReview) ...[
                  _assistance(incident, detail, options, disabled),
                  correctiveGap(),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final (item, label) in const [
                      (_IncidentPanel.report, 'Report'),
                      (_IncidentPanel.evidence, 'Work & evidence'),
                      (_IncidentPanel.history, 'History'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: panel == item,
                        onSelected: (_) => setState(() => _panel = item),
                      ),
                  ],
                ),
                correctiveGap(),
                if (disabled) const LinearProgressIndicator(),
                if (_error case final error?) ...[
                  CorrectiveMessage(error),
                  correctiveGap(),
                ],
                if (panel == _IncidentPanel.report) ...[
                  if (options != null && !incident.closed && !incident.archived)
                    _duplicateReports(incident, options, disabled),
                  IncidentSummary(
                    incident,
                    widget.repository,
                    showHeading: false,
                  ),
                  correctiveGap(),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      CorrectiveStage(incident),
                      if (options != null)
                        Chip(
                          avatar: Icon(
                            options['gps_tracked'] == true
                                ? Icons.location_on_outlined
                                : Icons.location_off_outlined,
                            size: 18,
                          ),
                          label: Text(
                            options['gps_tracked'] == true
                                ? 'GPS Tracked'
                                : 'No GPS detected',
                          ),
                        ),
                    ],
                  ),
                  correctiveGap(8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.map_outlined),
                        label: const Text('View reporter location'),
                        onPressed: options?['gps_tracked'] == true
                            ? () => _reporterMap(incident)
                            : null,
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.link),
                        label: const Text('View linked reports'),
                        onPressed: () => _linkedReports(incident),
                      ),
                    ],
                  ),
                  correctiveGap(),
                  if (incident.canEditReport(widget.repository.actorId))
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: disabled
                            ? null
                            : () => widget.onEdit(incident),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Edit pending report'),
                      ),
                    ),
                  if (options != null &&
                      const {
                        'resolved',
                        'rejected',
                        'dismissed',
                      }.contains(incident.status)) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: disabled
                            ? null
                            : () => _withNote(
                                incident.archived ? 'restore' : 'archive',
                                incident.archived
                                    ? 'Restore ${incident.reference}'
                                    : 'Archive ${incident.reference}',
                              ),
                        icon: Icon(
                          incident.archived
                              ? Icons.unarchive_outlined
                              : Icons.archive_outlined,
                        ),
                        label: Text(
                          incident.archived ? 'Restore case' : 'Archive case',
                        ),
                      ),
                    ),
                    correctiveGap(),
                  ],
                  if (options != null && incident.priorReportPhotos.isNotEmpty)
                    CorrectiveAttachmentHistory(incident, widget.repository),
                  if (options != null &&
                      const {
                        'reported',
                        'needs_info',
                        'inspection',
                      }.contains(incident.status))
                    _review(incident, options, disabled),
                  if (options != null &&
                      incident.workerId != null &&
                      !incident.needsWorkerReview)
                    _assistance(incident, detail, options, disabled),
                  if (options != null &&
                      incident.workerId == null &&
                      const {
                        'approved',
                        'escalated',
                        'external',
                      }.contains(incident.status))
                    _dispatch(incident, options, disabled),
                  if (options != null && incident.revisions.isNotEmpty) ...[
                    correctiveGap(),
                    CorrectiveReportRevisions(incident, widget.repository),
                  ],
                ],
                if (panel == _IncidentPanel.evidence) ...[
                  if (detail.visits.isEmpty)
                    const CorrectiveMessage(
                      'No site visits have been recorded.',
                    )
                  else
                    CorrectiveVisits(detail, widget.repository),
                  if (options != null && incident.status == 'submitted') ...[
                    correctiveGap(),
                    CorrectivePanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const CorrectiveHeading('Review completion evidence'),
                          correctiveGap(10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton(
                                onPressed: disabled
                                    ? null
                                    : () => _withNote(
                                        'approve',
                                        'Approve and resolve incident',
                                      ),
                                child: const Text('Approve and resolve'),
                              ),
                              OutlinedButton(
                                onPressed: disabled
                                    ? null
                                    : () =>
                                          _withNote('rework', 'Request rework'),
                                child: const Text('Request rework'),
                              ),
                              OutlinedButton(
                                onPressed: disabled
                                    ? null
                                    : () => _withNote(
                                        'reject',
                                        'Reject submitted evidence',
                                      ),
                                child: const Text('Reject evidence'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
                if (panel == _IncidentPanel.history)
                  CorrectiveHistory(detail.events),
              ],
            ],
          );
        },
      ),
    ),
  );

  Future<void> _download(CorrectiveDetail detail) async {
    try {
      await exportCorrectiveCase(detail);
    } on Exception {
      if (mounted) {
        setState(() => _error = 'The case PDF could not be generated.');
      }
    }
  }
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog(this.repository, this.incident, this.suggestion);
  final CorrectiveRepository repository;
  final CorrectiveIncident incident;
  final CorrectiveRow suggestion;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  late final _catalog = widget.repository.catalog();
  late String _priority =
      (widget.suggestion['priority'] as String?) ?? widget.incident.urgency;
  String? _category;
  String _note = '';

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _catalog,
    builder: (context, snapshot) {
      final categories = correctiveRows(snapshot.data?['categories'])
          .map((item) => item['name'] as String)
          .toList();
      final suggested = widget.suggestion['category'] as String?;
      final category =
          _category ??
          (categories.contains(suggested)
              ? suggested
              : categories.contains(widget.incident.category)
              ? widget.incident.category
              : null);
      return AlertDialog(
        title: const Text('Confirm classification and priority'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (snapshot.hasError)
                  CorrectiveMessage(correctiveError(snapshot.error!))
                else if (!snapshot.hasData)
                  const LinearProgressIndicator(),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  key: ValueKey(category),
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Final category',
                  ),
                  items: [
                    for (final option in categories)
                      DropdownMenuItem(value: option, child: Text(option)),
                  ],
                  onChanged: (value) => setState(() => _category = value),
                ),
                correctiveGap(),
                DropdownButtonFormField<String>(
                  initialValue: correctiveUrgencies.contains(_priority)
                      ? _priority
                      : 'Medium',
                  decoration: const InputDecoration(
                    labelText: 'Final priority',
                  ),
                  items: [
                    for (final option in correctiveUrgencies)
                      DropdownMenuItem(value: option, child: Text(option)),
                  ],
                  onChanged: (value) =>
                      setState(() => _priority = value ?? 'Medium'),
                ),
                correctiveGap(),
                TextField(
                  maxLength: 2000,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Review notes (optional)',
                  ),
                  onChanged: (value) => _note = value.trim(),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: category == null
                ? null
                : () => Navigator.pop(context, {
                    'category': category,
                    'urgency': _priority,
                    'note': _note,
                  }),
            child: const Text('Approve report'),
          ),
        ],
      );
    },
  );
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog(this.title);
  final String title;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _EscalationDialog extends StatefulWidget {
  const _EscalationDialog(this.initialUrgency);
  final String initialUrgency;

  @override
  State<_EscalationDialog> createState() => _EscalationDialogState();
}

class _EscalationDialogState extends State<_EscalationDialog> {
  late String _urgency = widget.initialUrgency;
  String _group = 'both';
  String _reason = 'No eligible worker is available';
  String _notes = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Escalate incident'),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _reason,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Escalation reason'),
              items:
                  const [
                        'No eligible worker is available',
                        'Required qualification is unavailable',
                        'Conflicting work needs review',
                        'Further assessment is required',
                      ]
                      .map(
                        (reason) => DropdownMenuItem(
                          value: reason,
                          child: Text(reason, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
              onChanged: (value) => setState(() => _reason = value!),
            ),
            correctiveGap(),
            DropdownButtonFormField<String>(
              initialValue: _urgency,
              decoration: const InputDecoration(labelText: 'Urgency'),
              items: correctiveUrgencies
                  .map(
                    (value) =>
                        DropdownMenuItem(value: value, child: Text(value)),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _urgency = value!),
            ),
            correctiveGap(),
            DropdownButtonFormField<String>(
              initialValue: _group,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Notify in Uni360'),
              items: const [
                DropdownMenuItem(
                  value: 'both',
                  child: Text('All administrators'),
                ),
                DropdownMenuItem(
                  value: 'administrators',
                  child: Text('Administrators'),
                ),
                DropdownMenuItem(
                  value: 'supervisors',
                  child: Text('Super administrators'),
                ),
              ],
              onChanged: (value) => setState(() => _group = value!),
            ),
            correctiveGap(),
            TextFormField(
              maxLength: 1900,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Additional notes',
                alignLabelWithHint: true,
              ),
              onChanged: (value) => _notes = value.trim(),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, {
          'note': [_reason, if (_notes.isNotEmpty) _notes].join(' · '),
          'notify_group': _group,
          'urgency': _urgency,
        }),
        child: const Text('Escalate and notify'),
      ),
    ],
  );
}

class _NoteDialogState extends State<_NoteDialog> {
  final _key = GlobalKey<FormState>();
  String _note = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 460,
      child: Form(
        key: _key,
        child: TextFormField(
          autofocus: true,
          maxLength: 2000,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'Reason or review remarks',
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Enter remarks for the incident history.'
              : null,
          onChanged: (value) => _note = value.trim(),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (_key.currentState!.validate()) Navigator.pop(context, _note);
        },
        child: const Text('Confirm'),
      ),
    ],
  );
}

class _ChooseCorrectiveHelpers extends StatefulWidget {
  const _ChooseCorrectiveHelpers(this.candidates, this.capacity);

  final List<CorrectiveRow> candidates;
  final int capacity;

  @override
  State<_ChooseCorrectiveHelpers> createState() =>
      _ChooseCorrectiveHelpersState();
}

class _ChooseCorrectiveHelpersState extends State<_ChooseCorrectiveHelpers> {
  int _count = 1;
  final _selected = <String>{};

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Assign helpers'),
    scrollable: true,
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<int>(
            initialValue: _count,
            decoration: const InputDecoration(labelText: 'Number of helpers'),
            items: [
              for (var count = 1; count <= widget.capacity; count++)
                DropdownMenuItem(value: count, child: Text('$count')),
            ],
            onChanged: (count) => setState(() {
              _count = count ?? 1;
              _selected.clear();
            }),
          ),
          for (final worker in widget.candidates)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(worker['worker_name'] as String),
              value: _selected.contains(worker['worker_id']),
              onChanged:
                  !_selected.contains(worker['worker_id']) &&
                      _selected.length >= _count
                  ? null
                  : (checked) => setState(() {
                      final id = worker['worker_id'] as String;
                      if (checked == true) {
                        _selected.add(id);
                      } else {
                        _selected.remove(id);
                      }
                    }),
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
        onPressed: _selected.length == _count
            ? () => Navigator.pop(context, _selected.toList())
            : null,
        child: const Text('Assign helpers'),
      ),
    ],
  );
}

class _RequirementsDialog extends StatefulWidget {
  const _RequirementsDialog(this.repository, this.incident);
  final CorrectiveRepository repository;
  final CorrectiveIncident incident;

  @override
  State<_RequirementsDialog> createState() => _RequirementsDialogState();
}

class _RequirementsDialogState extends State<_RequirementsDialog> {
  late final Future<CorrectiveRow> _catalog = widget.repository.catalog();
  late String _role = (widget.incident.data['required_role'] as String? ?? '')
      .trim()
      .toLowerCase();
  late String _skill =
      widget.incident.data['required_skill_id'] as String? ?? '';
  late String _urgency = widget.incident.urgency;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Assignment requirements'),
    content: SizedBox(
      width: 450,
      child: FutureBuilder(
        future: _catalog,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Text(correctiveError(snapshot.error!));
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final roles = {
            '',
            _role,
            ...(snapshot.data!['roles'] as List).cast<String>(),
          };
          final skills = correctiveRows(snapshot.data!['skills']);
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _urgency,
                  decoration: const InputDecoration(labelText: 'Urgency'),
                  items: correctiveUrgencies
                      .map(
                        (value) =>
                            DropdownMenuItem(value: value, child: Text(value)),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _urgency = value!),
                ),
                correctiveGap(),
                DropdownButtonFormField<String>(
                  initialValue: _role,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Required role'),
                  items: roles
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(value.isEmpty ? 'Any role' : value),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _role = value!),
                ),
                correctiveGap(),
                DropdownButtonFormField<String>(
                  initialValue: skills.any((row) => row['id'] == _skill)
                      ? _skill
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Required skill',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('No specific skill'),
                    ),
                    for (final skill in skills)
                      DropdownMenuItem(
                        value: skill['id'] as String,
                        child: Text(skill['label'] as String),
                      ),
                  ],
                  onChanged: (value) => setState(() => _skill = value!),
                ),
              ],
            ),
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, {
          'role': _role,
          'skill_id': _skill.isEmpty ? null : _skill,
          'urgency': _urgency,
        }),
        child: const Text('Save requirements'),
      ),
    ],
  );
}
