import 'package:flutter/material.dart';

import 'admin_data.dart';
import 'admin_daily_cleaning_schedule.dart';
import 'admin_fixed_patrol.dart';
import 'admin_schedule_review.dart';
import 'admin_widgets.dart';

class AdminCleaningOptimizer extends StatefulWidget {
  const AdminCleaningOptimizer({super.key, required this.data});

  final AdminData data;

  @override
  State<AdminCleaningOptimizer> createState() => _AdminCleaningOptimizerState();
}

class _AdminCleaningOptimizerState extends State<AdminCleaningOptimizer> {
  late var templates = widget.data.cleaningTemplates();
  late var schedules = widget.data.savedCleaningSchedules(0);
  late var fixed = widget.data.fixedCampusCleaningSchedule();
  List<AdminRow>? creating;
  bool reviewing = false;
  bool viewingPatrol = false;
  int page = 0;
  AdminRow? selection;
  DateTime? firstDate;

  void showSchedule(AdminRow row, [DateTime? starts]) {
    setState(() {
      creating = null;
      selection = row;
      firstDate = starts;
    });
    Scrollable.maybeOf(context)?.position.jumpTo(0);
  }

  void listSchedules([int? nextPage]) {
    setState(() {
      selection = null;
      page = nextPage ?? page;
      schedules = widget.data.savedCleaningSchedules(page);
      fixed = widget.data.fixedCampusCleaningSchedule();
    });
  }

  void openSchedule(List<AdminRow> rows) {
    setState(() => creating = rows);
    Scrollable.maybeOf(context)?.position.jumpTo(0);
  }

  Future<void> setEquipment() => adminForm(
    context,
    'Set shared equipment capacity',
    {},
    (values, _) => [
      adminText(values, 'name', 'Equipment name', max: 120, required: true),
      adminText(
        values,
        'quantity',
        'Available units',
        required: true,
        minimumNumber: 1,
        maximumNumber: 1000,
      ),
    ],
    (values) => widget.data.client.rpc<void>(
      'set_cleaning_equipment',
      params: {
        'equipment_name': fieldText(values, 'name'),
        'available_units': int.parse(fieldText(values, 'quantity')),
      },
    ),
    action: 'Save capacity',
  );

  @override
  Widget build(BuildContext context) {
    if (creating case final choices?) {
      return AdminDailyCleaningSchedule(
        data: widget.data,
        templates: choices,
        eventOnly: true,
        initialDate: adminToday(),
        back: () => setState(() => creating = null),
        onSaved: showSchedule,
      );
    }
    if (reviewing) {
      return AdminScheduleReview(
        data: widget.data,
        backLabel: 'Auto Schedule Task',
        back: () => setState(() => reviewing = false),
      );
    }
    if (viewingPatrol) {
      return AdminFixedPatrol(
        data: widget.data,
        back: () => setState(() => viewingPatrol = false),
      );
    }
    if (selection case final row?) {
      return _SavedCleaningDetails(
        key: ValueKey(row['id']),
        data: widget.data,
        schedule: row,
        initialDate: firstDate,
        back: () => listSchedules(),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AdminHeading(
          'Auto Schedule Task',
          actions: [
            AdminCommandButton(
              label: 'Review auto schedule',
              onPressed: () => setState(() => reviewing = true),
            ),
            AdminCommandButton(
              label: 'Shared equipment',
              onPressed: setEquipment,
            ),
          ],
        ),
        const SizedBox(height: 24),
        const AdminHeading('Fixed Daily Task'),
        AdminLoad(
          fixed,
          (row) => AdminTable(
            ['Schedule', 'Latest draft date', 'Generated', 'Actions'],
            [
              [
                adminCell("${row['name']}\nSun 11:50 PM MYT"),
                adminCell(row['work_date']),
                Text(switch (row['generated_at']) {
                  final Object value => malaysiaStamp(value),
                  null => 'No draft yet',
                }),
                AdminCommandButton(
                  label: 'View fixed schedule',
                  onPressed: () => showSchedule(row),
                ),
              ],
              [
                adminCell('Fixed Security Patrol\nSun 8:00 AM MYT'),
                const Text(''),
                const Text(''),
                AdminCommandButton(
                  label: 'Open fixed patrol',
                  onPressed: () {
                    setState(() => viewingPatrol = true);
                    Scrollable.maybeOf(context)?.position.jumpTo(0);
                  },
                ),
              ],
            ],
            empty: 'No fixed cleaning schedule.',
            darkHeading: true,
          ),
          retry: () =>
              setState(() => fixed = widget.data.fixedCampusCleaningSchedule()),
        ),
        const SizedBox(height: 24),
        AdminLoad(
          templates,
          (rows) => AdminHeading(
            'Saved event schedules',
            actions: [
              AdminCommandButton(
                label: 'Add event schedule',
                icon: Icons.add,
                onPressed: rows.isEmpty ? null : () => openSchedule(rows),
              ),
            ],
          ),
          retry: () =>
              setState(() => templates = widget.data.cleaningTemplates()),
        ),
        AdminLoad(
          schedules,
          (rows) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AdminTable(
                [
                  'Schedule',
                  'Starts',
                  'Latest draft date',
                  'Generated',
                  'Actions',
                ],
                [
                  for (final row in rows.take(15))
                    [
                      adminCell(row['name']),
                      adminCell(row['starts_on']),
                      adminCell(row['work_date']),
                      Text(switch (row['generated_at']) {
                        final Object value => malaysiaStamp(value),
                        null => 'No draft yet',
                      }),
                      AdminCommandButton(
                        label: 'Open schedule',
                        onPressed: () => showSchedule(row),
                      ),
                    ],
                ],
                empty: 'No saved schedules.',
                darkHeading: true,
              ),
              AdminPager(
                page: page,
                next: rows.length > 15,
                change: listSchedules,
              ),
            ],
          ),
          retry: () => listSchedules(),
        ),
      ],
    );
  }
}

class _SavedCleaningDetails extends StatefulWidget {
  const _SavedCleaningDetails({
    super.key,
    required this.data,
    required this.schedule,
    required this.initialDate,
    required this.back,
  });

  final AdminData data;
  final AdminRow schedule;
  final DateTime? initialDate;
  final VoidCallback back;

  @override
  State<_SavedCleaningDetails> createState() => _SavedCleaningDetailsState();
}

class _SavedCleaningDetailsState extends State<_SavedCleaningDetails> {
  String get scheduleId => widget.schedule['id'] as String;
  bool get isFixed => widget.schedule['is_fixed'] == true;
  late DateTime day =
      widget.initialDate ??
      DateTime.tryParse(widget.schedule['work_date']?.toString() ?? '') ??
      DateTime.tryParse(widget.schedule['starts_on']?.toString() ?? '') ??
      adminToday();
  late var draft = widget.data.savedCleaningDraft(scheduleId, day);
  String? error;
  bool busy = false;

  Future<void> pickDate() async {
    final next = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: DateTime(2000),
      lastDate: DateTime(2200),
    );
    if (next != null && mounted) {
      setState(() {
        day = next;
        error = null;
        draft = widget.data.savedCleaningDraft(scheduleId, day);
      });
    }
  }

  void reload() {
    setState(() {
      error = null;
      draft = widget.data.savedCleaningDraft(scheduleId, day);
    });
  }

  Future<void> generate() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.data.generateCleaningDraft({
        'work_date': isoDate(day),
        'saved_schedule_id': scheduleId,
      });
      if (mounted) setState(() => draft = Future.value(result));
    } catch (e) {
      if (mounted) setState(() => error = adminError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> publish(AdminRow preview) async {
    var count = 0;
    final saved = await adminForm(
      context,
      'Publish cleaning schedule?',
      {},
      (_, _) => [
        Text(
          'Create ${preview['assignments']} work orders for ${isoDate(day)}.',
        ),
      ],
      (_) async {
        count = await widget.data.publishSavedCleaningDraft(
          preview['id'] as String,
        );
      },
      action: 'Publish assignments',
    );
    if (saved && mounted) {
      reload();
      adminMessage(context, '$count cleaning assignments published.');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      adminBackAction('Auto Schedule Task', widget.back),
      AdminHeading(widget.schedule['name'] as String),
      const SizedBox(height: 12),
      if (isFixed)
        _FixedCleaningTemplates(data: widget.data)
      else
        _CleaningRowsPage(
          headers: const ['Template', ..._cleaningRuleHeaders],
          load: (page) => widget.data.savedCleaningRules(scheduleId, page),
          cells: (row) => [adminCell(row['title']), ..._cleaningRuleCells(row)],
          empty: 'No saved rules for this schedule.',
        ),
      const SizedBox(height: 20),
      if (isFixed)
        _FixedCleaningWeek(data: widget.data, scheduleId: scheduleId)
      else
        ...eventDraft(),
    ],
  );

  List<Widget> eventDraft() => [
    const AdminHeading('Generate a draft'),
    Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: busy ? null : pickDate,
          icon: const Icon(Icons.calendar_today_outlined),
          label: Text(isoDate(day)),
        ),
        AdminCommandButton(
          label: 'Generate draft',
          icon: Icons.auto_awesome_outlined,
          onPressed: busy || day.isBefore(adminToday()) ? null : generate,
        ),
      ],
    ),
    if (busy) const LinearProgressIndicator(),
    if (error case final message?)
      Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    AdminLoad(
      draft,
      (value) => value == null
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No draft yet for this date.'),
            )
          : _SavedCleaningDraft(
              key: ValueKey(value['id']),
              data: widget.data,
              draft: value,
              publish: busy || day.isBefore(adminToday())
                  ? null
                  : () => publish(value),
            ),
      retry: reload,
    ),
  ];
}

class _FixedCleaningWeek extends StatefulWidget {
  const _FixedCleaningWeek({required this.data, required this.scheduleId});

  final AdminData data;
  final String scheduleId;

  @override
  State<_FixedCleaningWeek> createState() => _FixedCleaningWeekState();
}

class _FixedCleaningWeekState extends State<_FixedCleaningWeek> {
  late var week = widget.data.fixedCleaningPublishedWeek();

  void reload() {
    setState(() {
      week = widget.data.fixedCleaningPublishedWeek();
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AdminHeading(
        'Weekly assignments',
        actions: [
          AdminCommandButton(
            label: 'Refresh week',
            icon: Icons.refresh,
            onPressed: reload,
          ),
        ],
      ),
      AdminLoad(week, (row) {
        final start = DateTime.parse(row['week_start'] as String);
        final dates = (row['published_dates'] as List).cast<String>();
        return _PublishedWeekCalendar(
          key: ValueKey((isoDate(start), dates.join(','))),
          data: widget.data,
          scheduleId: widget.scheduleId,
          start: start,
          dates: dates,
        );
      }, retry: reload),
    ],
  );
}

class _PublishedWeekCalendar extends StatefulWidget {
  const _PublishedWeekCalendar({
    super.key,
    required this.data,
    required this.scheduleId,
    required this.start,
    required this.dates,
  });

  final AdminData data;
  final String scheduleId;
  final DateTime start;
  final List<String> dates;

  @override
  State<_PublishedWeekCalendar> createState() => _PublishedWeekCalendarState();
}

class _PublishedWeekCalendarState extends State<_PublishedWeekCalendar> {
  late final publishedDates = widget.dates.toSet();
  late DateTime? day = widget.dates.isEmpty
      ? null
      : DateTime.parse(
          publishedDates.contains(isoDate(adminToday()))
              ? isoDate(adminToday())
              : widget.dates.first,
        );
  late Future<AdminRow?> draft = widget.data.savedCleaningDraft(
    widget.scheduleId,
    day!,
  );

  void selectDay(DateTime date) {
    setState(() {
      day = date;
      draft = widget.data.savedCleaningDraft(widget.scheduleId, date);
    });
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final start = widget.start;
    final saturday = DateTime(start.year, start.month, start.day + 5);
    final firstDate = DateTime(start.year, start.month);
    final lastDate = DateTime(saturday.year, saturday.month + 1, 0);
    final today = DateUtils.dateOnly(adminToday());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${localizations.formatMediumDate(start)} – '
          '${localizations.formatMediumDate(saturday)} · Malaysia time',
        ),
        SizedBox(
          width: 370,
          child: Card(
            color: Colors.white,
            child: CalendarDatePicker(
              initialDate: day,
              currentDate: today.isBefore(firstDate) || today.isAfter(lastDate)
                  ? start
                  : today,
              firstDate: firstDate,
              lastDate: lastDate,
              selectableDayPredicate: (date) =>
                  publishedDates.contains(isoDate(date)),
              onDateChanged: selectDay,
            ),
          ),
        ),
        if (day case final selected?)
          AdminLoad(
            draft,
            (value) => value == null || value['published_at'] == null
                ? const Text(
                    'Published assignments are unavailable for this date.',
                  )
                : _SavedCleaningDraft(
                    key: ValueKey(value['id']),
                    data: widget.data,
                    draft: value,
                    publish: null,
                  ),
            retry: () => selectDay(selected),
          )
        else
          const Text(
            'No fixed cleaning assignments have been published for this week.',
          ),
      ],
    );
  }
}

const _cleaningRuleHeaders = [
  'Location',
  'Repeats',
  'Starts',
  'Ends',
  'Time',
  'Status',
];

List<Widget> _cleaningRuleCells(AdminRow row) => [
  adminCell(row['facility_path']),
  adminCell(switch (row['frequency']) {
    'every_two_days' => 'Every two days',
    'daily' => 'Daily',
    'weekly' => 'Weekly',
    'monthly' => 'Monthly',
    _ => row['frequency'],
  }),
  adminCell(row['starts_on']),
  adminCell(row['ends_on']),
  adminCell(row['local_time']),
  Text(row['is_active'] == true ? 'Active' : 'Inactive'),
];

class _FixedCleaningTemplates extends StatefulWidget {
  const _FixedCleaningTemplates({required this.data});

  final AdminData data;

  @override
  State<_FixedCleaningTemplates> createState() =>
      _FixedCleaningTemplatesState();
}

class _FixedCleaningTemplatesState extends State<_FixedCleaningTemplates> {
  static const pageSize = 25;
  String search = '';
  String? expandedTemplate;
  int page = 0;
  Future<List<AdminRow>>? entries;
  late var templates = widget.data.fixedCleaningTemplates(search);

  void load(String query) {
    setState(() {
      search = query.trim();
      expandedTemplate = null;
      entries = null;
      page = 0;
      templates = widget.data.fixedCleaningTemplates(search);
    });
  }

  void openPage(String id, int nextPage) {
    setState(() {
      expandedTemplate = id;
      page = nextPage;
      entries = widget.data.fixedCleaningTemplateRules(id, search, page);
    });
  }

  void toggleTemplate(String id) {
    if (expandedTemplate == id) {
      setState(() {
        expandedTemplate = null;
        entries = null;
        page = 0;
      });
    } else {
      openPage(id, 0);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AdminSearch('Search by template or location', load),
      AdminLoad(
        templates,
        (rows) => FutureBuilder<List<AdminRow>>(
          future: entries,
          builder: (context, snapshot) {
            final locations = snapshot.connectionState == ConnectionState.done
                ? snapshot.data
                : null;
            final id = expandedTemplate;
            final expandedRows = id == null
                ? const <List<Widget>>[]
                : locationRows(id, locations, snapshot.hasError);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AdminTable(
                  const ['Template', ..._cleaningRuleHeaders],
                  [
                    for (final row in rows) ...[
                      templateRow(row),
                      if (row['template_id'] == id) ...expandedRows,
                    ],
                  ],
                  empty: 'No matching templates or locations.',
                  darkHeading: true,
                ),
                if (id != null &&
                    locations != null &&
                    (page > 0 || locations.length > pageSize))
                  AdminPager(
                    page: page,
                    next: locations.length > pageSize,
                    change: (next) => openPage(id, next),
                  ),
              ],
            );
          },
        ),
        retry: () => load(search),
      ),
    ],
  );

  List<List<Widget>> locationRows(
    String id,
    List<AdminRow>? locations,
    bool failed,
  ) {
    if (locations != null && locations.isNotEmpty) {
      return [
        for (final row in locations.take(pageSize))
          [const SizedBox.shrink(), ..._cleaningRuleCells(row)],
      ];
    }
    return [
      [
        const SizedBox.shrink(),
        if (failed)
          TextButton(
            onPressed: () => openPage(id, page),
            child: const Text('Could not load locations. Retry'),
          )
        else if (locations != null)
          const Text('No matching scheduled locations.')
        else
          const LinearProgressIndicator(),
        for (var i = 1; i < _cleaningRuleHeaders.length; i++)
          const SizedBox.shrink(),
      ],
    ];
  }

  List<Widget> templateRow(AdminRow row) {
    final id = row['template_id'] as String;
    final expanded = expandedTemplate == id;
    final count = row['rule_count'];
    return [
      Semantics(
        expanded: expanded,
        child: TextButton.icon(
          icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
          label: Text(row['title'] as String),
          onPressed: () => toggleTemplate(id),
        ),
      ),
      Text(count == 1 ? '1 scheduled entry' : '$count scheduled entries'),
      for (var i = 1; i < _cleaningRuleHeaders.length; i++)
        const SizedBox.shrink(),
    ];
  }
}

class _SavedCleaningDraft extends StatefulWidget {
  const _SavedCleaningDraft({
    super.key,
    required this.data,
    required this.draft,
    required this.publish,
  });

  final AdminData data;
  final AdminRow draft;
  final VoidCallback? publish;

  @override
  State<_SavedCleaningDraft> createState() => _SavedCleaningDraftState();
}

class _SavedCleaningDraftState extends State<_SavedCleaningDraft> {
  static const pageSize = 15;
  int page = 0;
  String? expandedWorker;
  bool showUnassigned = false;

  String clock(int minute) =>
      '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final id = draft['id'] as String;
    final workers = adminRows(draft['workers']);
    final count = draft['assignments'] as int;
    final unassigned = draft['unassigned'] as int;
    final published = draft['published_at'];
    final workerCount = workers.length == 1
        ? '1 worker'
        : '${workers.length} workers';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        AdminHeading(
          'Cleaning draft',
          subtitle:
              '$count assignments · $workerCount · $unassigned unassigned · ${draft['travel']} min walking',
          actions: [
            if (published == null && widget.publish != null)
              AdminCommandButton(
                label: 'Publish assignments',
                onPressed: count == 0 ? null : widget.publish,
              ),
          ],
        ),
        Text(
          'Generated ${malaysiaStamp(draft['generated_at'])} (Malaysia time)',
        ),
        if (published != null)
          Text('Published ${malaysiaStamp(published)} (Malaysia time)'),
        if (workers.isEmpty)
          Text(
            unassigned == 0
                ? 'No cleaning schedules are due.'
                : 'No assignments fit this date.',
          ),
        for (final worker in workers.skip(page * pageSize).take(pageSize))
          ...workerPanel(worker, id),
        if (workers.length > pageSize)
          AdminPager(
            page: page,
            next: (page + 1) * pageSize < workers.length,
            change: (next) => setState(() {
              page = next;
              expandedWorker = null;
            }),
          ),
        if (unassigned > 0) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Unassigned tasks ($unassigned)'),
            trailing: Icon(
              showUnassigned ? Icons.expand_less : Icons.expand_more,
            ),
            onTap: () => setState(() => showUnassigned = !showUnassigned),
          ),
          if (showUnassigned)
            _CleaningRowsPage(
              key: ValueKey((id, 'unassigned')),
              headers: const ['Task', 'Space', 'Reason'],
              load: (page) =>
                  widget.data.savedCleaningDraftRows(id, null, page),
              cells: (row) => [
                adminCell(row['title']),
                adminCell(row['path']),
                adminCell(row['reason']),
              ],
              empty: 'All tasks were assigned.',
            ),
        ],
      ],
    );
  }

  List<Widget> workerPanel(AdminRow worker, String draftId) {
    final workerId = worker['worker_id'] as String;
    final expanded = expandedWorker == workerId;
    return [
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(worker['worker_name'] as String),
        subtitle: Text(
          '${worker['tasks']} tasks · ${worker['travel']} min walking',
        ),
        trailing: Icon(expanded ? Icons.expand_less : Icons.expand_more),
        onTap: () =>
            setState(() => expandedWorker = expanded ? null : workerId),
      ),
      if (expanded)
        _CleaningRowsPage(
          key: ValueKey((draftId, workerId)),
          headers: const ['Time', 'Task', 'Space', 'Walk from previous task'],
          load: (page) =>
              widget.data.savedCleaningDraftRows(draftId, workerId, page),
          cells: (row) => [
            Text('${clock(row['starts'] as int)}–${clock(row['ends'] as int)}'),
            adminCell(row['title']),
            adminCell(row['path']),
            Text("${row['travel']} min"),
          ],
          empty: 'No tasks for this worker.',
        ),
    ];
  }
}

class _CleaningRowsPage extends StatefulWidget {
  const _CleaningRowsPage({
    super.key,
    required this.headers,
    required this.load,
    required this.cells,
    required this.empty,
  });

  final List<String> headers;
  final Future<List<AdminRow>> Function(int page) load;
  final List<Widget> Function(AdminRow row) cells;
  final String empty;

  @override
  State<_CleaningRowsPage> createState() => _CleaningRowsPageState();
}

class _CleaningRowsPageState extends State<_CleaningRowsPage> {
  static const pageSize = 25;
  int page = 0;
  late var rows = widget.load(page);

  void load(int next) {
    setState(() {
      page = next;
      rows = widget.load(page);
    });
  }

  @override
  Widget build(BuildContext context) => AdminLoad(
    rows,
    (data) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AdminTable(
          widget.headers,
          data.take(pageSize).map(widget.cells).toList(),
          empty: widget.empty,
          darkHeading: true,
        ),
        if (page > 0 || data.length > pageSize)
          AdminPager(page: page, next: data.length > pageSize, change: load),
      ],
    ),
    retry: () => load(page),
  );
}
