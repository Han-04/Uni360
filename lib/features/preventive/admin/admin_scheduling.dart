import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';

import '../../../core/widgets/worker_calendar_dialog.dart';
import 'admin_catalog.dart' show isToilet, namedOptions, taskCategory;
import 'admin_data.dart';
import 'admin_task_template_form.dart';
import 'admin_widgets.dart';

const _frequency = {'daily': 'Daily', 'weekly': 'Weekly', 'monthly': 'Monthly'};

List<String> _times(AdminRow values) {
  final times = (values['times'] as List<String?>).whereType<String>().toList();
  if (times.length != (values['times'] as List).length || times.isEmpty) {
    throw const FormatException('Choose each start time.');
  }
  if (times.toSet().length != times.length) {
    throw const FormatException('Each start time must be different.');
  }
  return times;
}

String _localTime(Object? value) {
  if (value == null) return 'Choose time';
  final parts = value.toString().split(':');
  return clockLabel(int.parse(parts[0]), int.parse(parts[1]));
}

Widget _timeFields(
  BuildContext context,
  AdminRow values,
  VoidCallback refresh, {
  bool multiple = true,
}) {
  final times = values['times'] as List<String?>;
  void addTime() {
    times.add(null);
    refresh();
  }

  Future<void> pickTime(int index, String? time) async {
    final parts = time?.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: parts == null
          ? const TimeOfDay(hour: 8, minute: 0)
          : TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
      initialEntryMode: TimePickerEntryMode.input,
      helpText: 'Start time · Malaysia time',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
        child: Theme(
          data: Theme.of(context).copyWith(
            timePickerTheme: TimePickerThemeData(
              backgroundColor: Colors.white,
              elevation: 24,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              helpTextStyle: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
              hourMinuteTextColor: WidgetStateColor.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? Colors.white
                    : Colors.black,
              ),
              hourMinuteColor: WidgetStateColor.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? Colors.black
                    : const Color(0xFFF1F3F6),
              ),
              dialHandColor: Colors.black,
              cancelButtonStyle: AdminCommandButton.pickerStyle,
              confirmButtonStyle: TextButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: Colors.black,
              ),
            ),
          ),
          child: child!,
        ),
      ),
    );
    if (picked != null && context.mounted) {
      times[index] =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}:00';
      refresh();
    }
  }

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Start times (Malaysia time)'),
      for (final (index, time) in times.indexed)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(
            spacing: 6,
            children: [
              AdminCommandButton(
                onPressed: () => pickTime(index, time),
                icon: Icons.schedule,
                label: _localTime(time),
              ),
              if (multiple && times.length > 1)
                IconButton(
                  tooltip: 'Remove time ${index + 1}',
                  onPressed: () {
                    times.removeAt(index);
                    refresh();
                  },
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
        ),
      if (multiple)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: AdminCommandButton(
            label: 'Add time',
            icon: Icons.add,
            onPressed: addTime,
          ),
        ),
    ],
  );
}

DateTime _dateOnly(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

Future<DateTime?> _pickScheduleDate(
  BuildContext context, {
  required bool end,
  required DateTime? selected,
  DateTime? earliest,
  bool Function(DateTime)? selectableDay,
  String? help,
}) async {
  final firstDate = earliest ?? DateTime.utc(1900);
  // Allow a first repeat even when the start is at the upper limit.
  final lastDate = end ? DateTime.utc(2200, 1, 31) : DateTime.utc(2200);
  DateTime local(DateTime date) => DateTime(date.year, date.month, date.day);
  final picked = await showDialog<DateTime>(
    context: context,
    builder: (context) {
      final theme = adminCatalogDialogTheme(context);
      return DialogTheme(
        data: theme,
        child: WorkerCalendarDialog(
          title: end ? 'Choose end date' : 'Choose start date',
          today: local(adminToday()),
          selected:
              selected != null &&
                  !_dateOnly(selected).isBefore(firstDate) &&
                  !_dateOnly(selected).isAfter(lastDate)
              ? local(selected)
              : null,
          initialDate: local(firstDate),
          firstDate: local(firstDate),
          lastDate: local(lastDate),
          selectableDay: selectableDay == null
              ? null
              : (day) => selectableDay(_dateOnly(day)),
          accentColor: Colors.black,
          backgroundColor: theme.backgroundColor!,
          footer: help == null ? null : Text(help),
        ),
      );
    },
  );
  return picked == null ? null : _dateOnly(picked);
}

Widget _scheduleDateFields(
  DateTime first,
  DateTime? last,
  ValueChanged<bool> choose, {
  VoidCallback? clearEnd,
}) {
  final endLabel = clearEnd == null ? 'Ends on' : 'Ends on (optional)';
  return Wrap(
    spacing: 12,
    runSpacing: 12,
    children: [
      AdminCommandButton(
        label: 'Starts on · ${isoDate(first)}',
        icon: Icons.event_outlined,
        onPressed: () => choose(false),
      ),
      AdminCommandButton(
        label: '$endLabel · ${last == null ? 'Choose date' : isoDate(last)}',
        icon: Icons.event_outlined,
        onPressed: () => choose(true),
      ),
      if (clearEnd != null && last != null)
        AdminCommandButton(label: 'Clear end date', onPressed: clearEnd),
    ],
  );
}

class AdminFacilitySchedules extends StatefulWidget {
  const AdminFacilitySchedules({
    super.key,
    required this.data,
    required this.facility,
    required this.facilityPath,
    required this.back,
  });
  final AdminData data;
  final AdminRow facility;
  final String facilityPath;
  final VoidCallback back;

  @override
  State<AdminFacilitySchedules> createState() => _AdminFacilitySchedulesState();
}

class _AdminFacilitySchedulesState extends State<AdminFacilitySchedules> {
  AdminData get data => widget.data;
  AdminRow get facility => widget.facility;
  late var listing = load();
  bool assigning = false;

  Future<(List<AdminRow>, List<AdminRow>)> load() async {
    final rows = await Future.wait([
      data
          .table('preventive_task_plan')
          .select(
            'is_active,preventive_task_definition(id,title,is_active),preventive_schedule(id,frequency,starts_on,ends_on,local_time,is_active,fixed_monthly_interval)',
          )
          .eq('facility_id', facility['id']),
      data
          .table('preventive_task_definition')
          .select(taskFields)
          .eq('is_active', true)
          .order('title', ascending: true),
    ]);
    final slots =
        [
          for (final plan in rows[0])
            if (plan['preventive_task_definition'] case final AdminRow template)
              for (final slot in adminRows(plan['preventive_schedule']))
                if (slot['is_active'] == true)
                  {
                    ...slot,
                    'template': template,
                    'plan_active': plan['is_active'],
                  },
        ]..sort(
          (a, b) => '${a['template']['title']} ${a['local_time']}'.compareTo(
            '${b['template']['title']} ${b['local_time']}',
          ),
        );
    return (
      slots,
      [
        for (final template in rows[1])
          if (template['is_active'] == true &&
              (taskCategory(template) != 'Toilet Cleaning' ||
                  isToilet(facility)))
            template,
      ],
    );
  }

  void reload() {
    final next = load();
    setState(() {
      assigning = false;
      listing = next;
    });
  }

  Future<void> edit(AdminRow slot) async {
    final saved = await adminForm(
      context,
      'Edit schedule time',
      {
        'frequency': slot['frequency'],
        'first': DateTime.parse(slot['starts_on'] as String),
        'last': slot['ends_on'] == null
            ? null
            : DateTime.parse(slot['ends_on'] as String),
        'times': <String?>[slot['local_time'] as String?],
      },
      (values, refresh) => [
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(slot['template']['title'] as String),
        ),
        AdminPanel('Dates and times', [
          adminSelect(
            values,
            'frequency',
            'Repeat',
            _frequency,
            refresh,
            required: true,
          ),
          if (values['frequency'] != 'daily') ...[
            Text(switch (values['frequency']) {
              'weekly' => 'Repeats on the weekday of the start date.',
              'monthly' when slot['fixed_monthly_interval'] == true =>
                'Repeats every 30 days from the start date.',
              _ => 'Repeats on the day of the month of the start date.',
            }),
            const SizedBox(height: 12),
          ],
          _scheduleDateFields(
            values['first'] as DateTime,
            values['last'] as DateTime?,
            (end) async {
              final key = end ? 'last' : 'first';
              final picked = await _pickScheduleDate(
                context,
                end: end,
                selected: values[key] as DateTime?,
                earliest: end ? _dateOnly(values['first'] as DateTime) : null,
              );
              if (picked == null || !mounted) return;
              values[key] = picked;
              refresh();
            },
            clearEnd: () {
              values['last'] = null;
              refresh();
            },
          ),
          const SizedBox(height: 16),
          _timeFields(context, values, refresh, multiple: false),
        ]),
      ],
      (values) async {
        final first = values['first'] as DateTime;
        final last = values['last'] as DateTime?;
        if (last != null && last.isBefore(first)) {
          throw const FormatException(
            'The end date must be on or after the start date.',
          );
        }
        await data.client.rpc(
          'save_preventive_facility_schedule',
          params: {
            'target_facility': facility['id'],
            'target_template': slot['template']['id'],
            'repeat_frequency': values['frequency'],
            'first_date': isoDate(first),
            'last_date': last == null ? null : isoDate(last),
            'times': _times(values),
            'replaced_schedule': slot['id'],
          },
        );
      },
      action: 'Save schedule',
      dialogTheme: adminCatalogDialogTheme(context),
      useCommandButton: true,
    );
    if (saved && mounted) {
      reload();
      adminMessage(context, 'Schedule saved.');
    }
  }

  Future<void> _deactivateRecord(AdminRow slot) async {
    final saved = await adminDeactivate(
      context,
      'Deactivate schedule time?',
      '${slot['template']['title']} at ${_localTime(slot['local_time'])} will stop recurring. Existing work orders will be kept.',
      () => data.write(
        data
            .table('preventive_schedule')
            .update({'is_active': false})
            .eq('id', slot['id'])
            .eq('is_active', true),
      ),
    );
    if (saved && mounted) {
      reload();
      adminMessage(context, 'Schedule deactivated.');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (!assigning) adminBackAction('Facilities', widget.back),
      AdminLoad(listing, (result) {
        final (slots, templates) = result;
        if (assigning) {
          return AdminRangeSchedule.forFacility(
            data: data,
            location: (id: facility['id'] as String, path: widget.facilityPath),
            templates: templates,
            back: reload,
          );
        }
        final active = facility['effective_active'] == true;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AdminHeading(
              '${facility['name']} schedules',
              subtitle: 'Malaysia time',
              actions: [
                AdminCommandButton(
                  label: 'Assign task template',
                  icon: Icons.event_available_outlined,
                  onPressed: active && templates.isNotEmpty
                      ? () => setState(() => assigning = true)
                      : null,
                ),
              ],
            ),
            if (!active)
              const Text(
                'Activate the facility and its parent locations to add schedules.',
              ),
            if (active && templates.isEmpty)
              const Text(
                'No active task templates are available for this location.',
              ),
            AdminTable(
              ['Task template', 'Repeats', 'Time', 'Starts', 'Ends', 'Actions'],
              [
                for (final slot in slots)
                  [
                    adminCell(
                      '${slot['template']['title']}${slot['plan_active'] != true || slot['template']['is_active'] != true ? " · Inactive assignment" : ""}',
                    ),
                    adminCell(
                      slot['frequency'] == 'every_two_days'
                          ? 'Every two days'
                          : _frequency[slot['frequency']],
                    ),
                    adminCell(_localTime(slot['local_time'])),
                    adminCell(slot['starts_on']),
                    adminCell(slot['ends_on']),
                    adminCommandRow([
                      if (slot['frequency'] == 'every_two_days')
                        const Text('Manage in Auto Schedule Task')
                      else if (active && slot['template']['is_active'] == true)
                        AdminCommandButton.edit(onPressed: () => edit(slot)),
                      AdminCommandButton.deactivate(
                        onPressed: () => _deactivateRecord(slot),
                      ),
                    ]),
                  ],
              ],
              empty: 'No task schedules for this facility.',
              darkHeading: true,
            ),
          ],
        );
      }, retry: reload),
    ],
  );
}

class AdminRangeSchedule extends StatefulWidget {
  const AdminRangeSchedule({
    super.key,
    required this.data,
    required AdminRow this.template,
    required this.back,
  }) : location = null,
       templates = const [];

  const AdminRangeSchedule.forFacility({
    super.key,
    required this.data,
    required ({String id, String path}) this.location,
    required this.templates,
    required this.back,
  }) : template = null;

  final AdminData data;
  final AdminRow? template;
  final ({String id, String path})? location;
  final List<AdminRow> templates;
  final VoidCallback back;

  @override
  State<AdminRangeSchedule> createState() => _AdminRangeScheduleState();
}

class _AdminRangeScheduleState extends State<AdminRangeSchedule> {
  static const _locationPageSize = 50;

  AdminData get data => widget.data;
  late final templates = {
    for (final template in widget.templates) template['id'] as String: template,
  };
  AdminRow? get template => widget.template ?? templates[values['template']];
  late Future<ScheduleLocationPage> locations = _loadLocations();
  int locationPage = 0;
  String appliedSearch = '';
  Timer? searchDebounce;
  bool selectingAll = false;
  bool topLevelOnly = false;
  bool groupedPatrol = false;
  AdminRow? parameters, draft;
  int? approved;
  String? approvedPatrolPlan;

  final _form = GlobalKey<FormState>();
  late final values = <String, dynamic>{
    'first': adminToday(),
    'frequency': 'daily',
    'work_minutes': widget.template?['duration_minutes'],
    'times': <String?>[null],
    'building': '',
  };
  final selected = <String, ({String path, bool topLevel})>{};
  final _checklistDrafts = <String, List<AdminChecklistStep>>{};
  bool busy = false;
  String? error;

  List<String> _templateChecklist(AdminRow task) =>
      (task['checklist'] as List? ?? const []).cast<String>();

  List<AdminChecklistStep> _checklistFor(AdminRow task) =>
      _checklistDrafts.putIfAbsent(
        task['id'] as String,
        () => [
          for (final item in _templateChecklist(task)) AdminChecklistStep(item),
        ],
      );

  String _reviewEndpoint(AdminRow input) => groupedPatrol
      ? 'review_security_patrol_route'
      : input.containsKey('checklist_override')
      ? 'review_preventive_range_with_checklist'
      : 'review_preventive_range';

  bool get _toiletsOnly => taskCategory(widget.template!) == 'Toilet Cleaning';
  List<String> get _cleaningSpaces =>
      (template?['cleaning_space_types'] as List? ?? const []).cast<String>();
  bool get _isCleaningPlan => _cleaningSpaces.isNotEmpty;
  bool get _canGroupPatrol {
    final task = widget.template;
    return task != null &&
        (taskCategory(task).trim().toLowerCase() == 'security patrol' ||
            (task['title'] as String).trim().toLowerCase() ==
                'security patrol');
  }

  String get _building => fieldText(values, 'building');
  String get _locationSearch => fieldText(values, 'search');

  Iterable<MapEntry<String, ({String path, bool topLevel})>>
  get _eligibleSelections =>
      selected.entries.where((entry) => !topLevelOnly || entry.value.topLevel);

  ({String path, bool topLevel}) _locationSelection(AdminRow row) =>
      (path: row['path'] as String, topLevel: row['is_top_level'] == true);

  Future<ScheduleLocationPage> _loadLocations() => _isCleaningPlan
      ? data.cleaningScheduleLocations(
          spaceTypes: _cleaningSpaces,
          search: appliedSearch,
          building: _building,
          page: locationPage,
        )
      : data.scheduleLocations(
          search: appliedSearch,
          building: _building,
          toiletsOnly: _toiletsOnly,
          page: locationPage,
          topLevelOnly: topLevelOnly,
        );

  void _showLocationPage(int page) {
    searchDebounce?.cancel();
    setState(() {
      appliedSearch = _locationSearch;
      locationPage = page;
      locations = _loadLocations();
    });
  }

  void _searchLocations(String value) {
    searchDebounce?.cancel();
    setState(() => values['search'] = value);
    searchDebounce = Timer(
      const Duration(milliseconds: 300),
      () => _showLocationPage(0),
    );
  }

  Future<void> _toggleAllLocations() async {
    if (selectingAll) return;
    final filter = (appliedSearch, _building, topLevelOnly);
    setState(() => selectingAll = true);
    try {
      final matches = _isCleaningPlan
          ? (await data.cleaningScheduleLocations(
              spaceTypes: _cleaningSpaces,
              search: filter.$1,
              building: filter.$2,
              page: null,
            )).rows
          : await data.allScheduleLocations(
              search: filter.$1,
              building: filter.$2,
              toiletsOnly: _toiletsOnly,
              topLevelOnly: filter.$3,
            );
      if (!mounted || filter != (_locationSearch, _building, topLevelOnly)) {
        return;
      }
      final matching = {
        for (final row in matches) row['id'] as String: _locationSelection(row),
      };
      setState(() {
        if (matching.keys.every(selected.containsKey)) {
          matching.keys.forEach(selected.remove);
        } else {
          selected.addAll(matching);
        }
      });
    } catch (error) {
      if (mounted) adminMessage(context, adminError(error));
    } finally {
      if (mounted) setState(() => selectingAll = false);
    }
  }

  @override
  void dispose() {
    searchDebounce?.cancel();
    super.dispose();
  }

  DateTime get _first => values['first'] as DateTime;
  DateTime? get _last => values['last'] as DateTime?;

  int get _repeatDays => switch ((groupedPatrol, values['frequency'])) {
    (false, 'weekly') => 7,
    (false, 'monthly') => 30,
    _ => 1,
  };

  String? get _repeatHelp => _repeatDays == 1
      ? null
      : 'Repeats every $_repeatDays days. Choose an end date on a repeat day.';

  bool _validEnd(DateTime date) {
    final days = date.difference(_first).inDays;
    if (_repeatDays == 1) return days >= 0;
    return days >= _repeatDays && days % _repeatDays == 0;
  }

  void _refreshDates() => setState(() {
    if (_last case final last? when !_validEnd(last)) values['last'] = null;
    error = null;
  });

  DateTime get _earliestEnd =>
      _first.add(Duration(days: _repeatDays == 1 ? 0 : _repeatDays));

  Future<void> _chooseDate({required bool end}) async {
    final picked = await _pickScheduleDate(
      context,
      end: end,
      selected: end ? _last : _first,
      earliest: end ? _earliestEnd : null,
      selectableDay: end ? _validEnd : null,
      help: end ? _repeatHelp : null,
    );
    if (picked == null || !mounted) return;
    values[end ? 'last' : 'first'] = picked;
    _refreshDates();
  }

  Widget _locations() => FutureBuilder<ScheduleLocationPage>(
    future: locations,
    builder: (context, snapshot) {
      final waiting =
          snapshot.connectionState != ConnectionState.done ||
          appliedSearch != _locationSearch;
      final result = waiting ? null : snapshot.data;
      final rows = result?.rows ?? const <AdminRow>[];
      final total = result?.total ?? 0;
      final term = appliedSearch.toLowerCase();
      final building = _building;
      final eligibleSelections = _eligibleSelections.toList();
      final selectedMatches = eligibleSelections.where((entry) {
        final path = entry.value.path;
        return (building.isEmpty ||
                path == building ||
                path.startsWith('$building / ')) &&
            path.toLowerCase().contains(term);
      }).length;
      final bool? allSelected = selectedMatches == 0
          ? false
          : selectedMatches == total
          ? true
          : null;

      return AdminPanel(_toiletsOnly ? 'Toilets to clean' : 'Facilities', [
        TextFormField(
          initialValue: _locationSearch,
          decoration: const InputDecoration(
            labelText: 'Search by building, floor or room',
          ),
          onChanged: _searchLocations,
        ),
        const SizedBox(height: 14),
        adminSelect(values, 'building', 'Building or site', {
          '': 'All locations',
          for (final name in snapshot.data?.buildings ?? const <String>[])
            name: name,
        }, () => _showLocationPage(0)),
        if (!_toiletsOnly)
          CheckboxListTile(
            title: const Text('Top-level facilities only'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: topLevelOnly,
            onChanged: selectingAll
                ? null
                : (checked) {
                    topLevelOnly = checked == true;
                    _showLocationPage(0);
                  },
          ),
        if (_canGroupPatrol)
          CheckboxListTile(
            title: const Text('Schedule as one Security Patrol route'),
            subtitle: groupedPatrol
                ? const Text(
                    'Checkpoints follow the order you select the facilities.',
                  )
                : null,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: groupedPatrol,
            onChanged: (checked) {
              groupedPatrol = checked == true;
              _refreshDates();
            },
          ),
        CheckboxListTile(
          title: const Text('Select all results'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          tristate: true,
          value: allSelected,
          onChanged: total == 0 || selectingAll
              ? null
              : (_) => _toggleAllLocations(),
        ),
        if (waiting || selectingAll) const LinearProgressIndicator(),
        if (!waiting && snapshot.hasError) ...[
          Text(adminError(snapshot.error!)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => _showLocationPage(locationPage),
              child: const Text('Retry'),
            ),
          ),
        ],
        if (result != null) ...[
          Text(
            '${rows.length} of $total results · ${eligibleSelections.length} selected',
          ),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No facilities match these filters.'),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView.builder(
                itemCount: rows.length,
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                primary: false,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final id = row['id'] as String;
                  final path = row['path'] as String;
                  return CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(path),
                    value: selected.containsKey(id),
                    onChanged: selectingAll
                        ? null
                        : (checked) => setState(() {
                            if (checked == true) {
                              selected[id] = _locationSelection(row);
                            } else {
                              selected.remove(id);
                            }
                          }),
                  );
                },
              ),
            ),
          if (locationPage > 0 || total > _locationPageSize)
            AdminPager(
              page: locationPage,
              next: (locationPage + 1) * _locationPageSize < total,
              change: _showLocationPage,
            ),
        ],
      ]);
    },
  );

  Widget _timing() => AdminPanel('Dates and times', [
    if (groupedPatrol) ...[
      const Text('Hourly · 60 minutes per round · 11 rounds per day'),
      const SizedBox(height: 8),
      const Text('8:00 AM–12:00 PM and 1:00 PM–8:00 PM · Malaysia time'),
      const SizedBox(height: 16),
      _scheduleDateFields(_first, _last, (end) => _chooseDate(end: end)),
    ] else ...[
      adminSelect(values, 'frequency', 'Repeat', _frequency, _refreshDates),
      if (_repeatHelp case final help?) ...[
        Text(help),
        const SizedBox(height: 12),
      ],
      _scheduleDateFields(_first, _last, (end) => _chooseDate(end: end)),
      const SizedBox(height: 16),
      adminText(
        values,
        'work_minutes',
        'Work time per location (minutes)',
        required: true,
        minimumNumber: 1,
        maximumNumber: 720,
      ),
      _timeFields(context, values, () => setState(() {})),
    ],
  ]);

  Future<void> generate() async {
    final task = template;
    if (busy ||
        selectingAll ||
        task == null ||
        !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final targets = switch (widget.location) {
        final location? => [location.id],
        null => _eligibleSelections.map((entry) => entry.key).toList(),
      };
      if (targets.isEmpty) {
        throw const FormatException('Select at least one location.');
      }
      final last = _last;
      if ((last == null && !_isCleaningPlan) ||
          (last != null && !_validEnd(last))) {
        throw FormatException(
          _repeatHelp ?? 'Choose an end date on or after the start date.',
        );
      }
      final checklist = widget.location == null
          ? null
          : [for (final step in _checklistFor(task)) step.text.trim()];
      if (_isCleaningPlan) {
        final count = await data.client.rpc<int>(
          'save_cleaning_schedule',
          params: {
            'target_template': task['id'],
            'target_facilities': targets,
            'starts': isoDate(_first),
            'ends': last == null ? null : isoDate(last),
            'repeats': values['frequency'],
            'start_times': _times(values),
            'work_minutes': int.parse(fieldText(values, 'work_minutes')),
            'checklist_override':
                checklist != null &&
                    !listEquals(checklist, _templateChecklist(task))
                ? checklist
                : null,
          },
        );
        if (mounted) {
          adminMessage(
            context,
            '$count cleaning schedules saved. Use Optimize cleaning day to assign workers.',
          );
          widget.back();
        }
        return;
      }
      final input = {
        'target_facilities': targets,
        'target_template': task['id'],
        'first_date': isoDate(_first),
        'last_date': isoDate(last!),
        if (!groupedPatrol) ...{
          'repeat_frequency': values['frequency'],
          'times': _times(values),
          'work_minutes': int.parse(fieldText(values, 'work_minutes')),
        },
        if (checklist != null &&
            !listEquals(checklist, _templateChecklist(task)))
          'checklist_override': checklist,
      };
      final result = await data.client.rpc(
        _reviewEndpoint(input),
        params: input,
      ) as AdminRow;
      if (mounted) {
        setState(() {
          draft = result;
          parameters = input;
          approved = null;
          approvedPatrolPlan = null;
        });
        Scrollable.maybeOf(context)?.position.jumpTo(0);
      }
    } catch (failure) {
      if (mounted) setState(() => error = adminError(failure));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _schedulePanels(AdminRow task) {
    const gap = 20.0;
    final timing = KeyedSubtree(key: ValueKey(task['id']), child: _timing());
    if (widget.location != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: gap,
        children: [
          AdminChecklistEditor(
            key: ValueKey(('checklist', task['id'])),
            title: 'Checklist',
            steps: _checklistFor(task),
            refresh: () => setState(() {}),
          ),
          timing,
        ],
      );
    }

    final locations = _locations();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final sideBySide = width >= 880;
        final locationsWidth = sideBySide ? (width - gap) * .55 : width;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            SizedBox(width: locationsWidth, child: locations),
            SizedBox(
              width: sideBySide ? width - gap - locationsWidth : width,
              child: timing,
            ),
          ],
        );
      },
    );
  }

  Widget scheduleForm() => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: widget.location == null ? double.infinity : 760,
    ),
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IgnorePointer(
            ignoring: busy,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.location != null)
                  adminSelect(
                    values,
                    'template',
                    'Task template',
                    namedOptions(widget.templates, name: 'title'),
                    () => setState(() {
                      values['work_minutes'] = template?['duration_minutes'];
                      error = null;
                    }),
                    required: true,
                  ),
                if (template case final task?) _schedulePanels(task),
              ],
            ),
          ),
          if (error case final message?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                message,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: AdminCommandButton(
              onPressed: busy || selectingAll || template == null
                  ? null
                  : generate,
              icon: Icons.auto_awesome_outlined,
              label: _isCleaningPlan
                  ? busy
                        ? 'Saving…'
                        : 'Save cleaning schedule'
                  : busy
                  ? 'Generating…'
                  : 'Auto Schedule',
            ),
          ),
        ],
      ),
    ),
  );

  Widget _content() {
    final input = parameters;
    final result = draft;
    final location = widget.location;
    final checklist = input?['checklist_override'] as List<String>?;
    final routeLocations = <String>[
      if (groupedPatrol && input != null)
        for (final id in (input['target_facilities'] as List).cast<String>())
          if (selected[id] case final facility?) facility.path,
    ]..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AdminHeading(
          input != null
              ? 'Review auto schedule'
              : location != null
              ? 'Assign task template'
              : 'Schedule task',
          subtitle: [
            if (input != null || location == null) template!['title'] as String,
            if (location != null) location.path,
          ].join(' · '),
          actions: [
            if (input != null)
              OutlinedButton(
                onPressed: () => setState(() {
                  parameters = null;
                  draft = null;
                  approved = null;
                  approvedPatrolPlan = null;
                }),
                child: const Text('Edit schedule'),
              ),
          ],
        ),
        if (input == null) scheduleForm(),
        if (input != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '${input['first_date']} to ${input['last_date']} · Malaysia time',
            ),
          ),
        if (input != null && location != null && approved == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: AdminTaskChecklist(
              items: checklist ?? _templateChecklist(template!),
            ),
          ),
        if (routeLocations.isNotEmpty && approved == null)
          ExpansionTile(
            title: Text('Route locations · ${routeLocations.length} selected'),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  [
                    for (final (index, path) in routeLocations.indexed)
                      '${index + 1}. $path',
                  ].join('\n'),
                ),
              ),
            ],
          ),
        if (result != null && approved == null)
          _ScheduleDraft(
            key: ObjectKey(result),
            draft: result,
            location: (row) =>
                location?.path ?? selected[row['facility_id']]?.path,
            approve: (reviewed, verified) async {
              final value = await data.client.rpc(
                _reviewEndpoint(input!),
                params: {
                  ...input,
                  'reviewed': checklist == null
                      ? reviewed
                      : {'rows': reviewed, 'checklist': checklist},
                  'verified': verified,
                },
              );
              if (!groupedPatrol) return value as int;
              final result = value as AdminRow;
              approvedPatrolPlan = result['plan_id'] as String?;
              return result['approved'] as int;
            },
            published: (count) => setState(() => approved = count),
          ),
        if (approved case final count?) ...[
          Text('$count assignments approved.'),
          AdminScheduledTasks(
            data: data,
            first: DateTime.parse(input!['first_date'] as String),
            last: DateTime.parse(input['last_date'] as String),
            template: input['target_template'] as String,
            facilities: groupedPatrol
                ? null
                : (input['target_facilities'] as List).cast<String>(),
            patrolPlan: approvedPatrolPlan,
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      adminBackAction(
        widget.location == null ? 'Task templates' : 'Facility schedules',
        widget.back,
      ),
      _content(),
    ],
  );
}

class AdminScheduledTasks extends StatefulWidget {
  const AdminScheduledTasks({
    super.key,
    required this.data,
    required this.first,
    this.last,
    this.template,
    this.facilities,
    this.patrolPlan,
    this.coverageOnly = false,
    this.overviewSearch = false,
  });
  final AdminData data;
  final DateTime first;
  final DateTime? last;
  final String? template;
  final List<String>? facilities;
  final String? patrolPlan;
  final bool coverageOnly;
  final bool overviewSearch;

  @override
  State<AdminScheduledTasks> createState() => _ScheduledTasksState();
}

class _ScheduledTasksState extends State<AdminScheduledTasks> {
  int page = 0;
  String search = '';
  Map<String, AdminRow> workers = {};
  late var listing = load();

  Future<List<AdminRow>> load() async {
    if (widget.overviewSearch) {
      return widget.data.overviewScheduledTasksPage(widget.first, search, page);
    }
    final plan = widget.template != null || widget.facilities != null
        ? ',preventive_task_plan!inner(id)'
        : '';
    final rows = await widget.data.withCatalogWorkOrders((orders) async {
      var query = orders.gte('scheduled_for', midnight(widget.first));
      if (widget.coverageOnly) {
        query = query
            .gte('scheduled_for', DateTime.now().toUtc().toIso8601String())
            .eq('status', 'assigned')
            .isFilter('worker_id', null);
      }
      if (widget.last case final last?) {
        query = query.lt(
          'scheduled_for',
          midnight(last.add(const Duration(days: 1))),
        );
      }
      if (widget.template case final template?) {
        query = query.eq('preventive_task_plan.task_definition_id', template);
      }
      if (widget.facilities case final ids?) {
        query = query.inFilter('preventive_task_plan.facility_id', ids);
      }
      if (widget.patrolPlan case final plan?) {
        query = query.eq('plan_id', plan);
      }
      return query
          .order('scheduled_for', ascending: true)
          .order('id')
          .range(page * 20, (page + 1) * 20);
    }, fields: '$orderFields$plan');
    if (rows.isNotEmpty && workers.isEmpty) {
      workers = await widget.data.workerDirectory();
    }
    return rows;
  }

  void reload() {
    final next = load();
    setState(() {
      listing = next;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AdminHeading(
        widget.coverageOnly ? 'Tasks needing coverage' : 'Scheduled tasks',
        subtitle: widget.last == null
            ? 'Upcoming from ${isoDate(widget.first)} · Malaysia time'
            : '${isoDate(widget.first)}${widget.first == widget.last ? "" : " to ${isoDate(widget.last!)}"} · Malaysia time',
        actions: [
          OutlinedButton(onPressed: reload, child: const Text('Refresh')),
        ],
      ),
      if (widget.overviewSearch) ...[
        AdminSearch('Search by location, worker, or task', (value) {
          search = value;
          page = 0;
          reload();
        }),
        const SizedBox(height: 12),
      ],
      AdminLoad(
        listing,
        (rows) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AdminTable(
              ['Date', 'Task', 'Location', 'Time', 'Worker', 'Status'],
              [
                for (final row in rows.take(20))
                  [
                    adminCell(isoDate(adminDay(row['scheduled_for']))),
                    adminCell(row['title']),
                    adminCell(
                      widget.patrolPlan != null
                          ? 'Patrol route (${adminRows(row['preventive_work_order_target']).length} facilities)'
                          : orderLocation(row),
                    ),
                    adminCell(scheduleTime(row)),
                    adminCell(
                      row['worker_id'] == null
                          ? '—'
                          : workerLabel(
                              widget.overviewSearch && row['full_name'] != null
                                  ? row
                                  : workers[row['worker_id']],
                            ),
                    ),
                    adminCell(
                      row['worker_id'] == null
                          ? 'Coverage needed'
                          : orderStatus(row),
                    ),
                  ],
              ],
              empty: 'No scheduled assignments match these filters.',
              darkHeading: true,
            ),
            AdminPager(
              page: page,
              next: rows.length > 20,
              change: (number) {
                page = number;
                reload();
              },
            ),
          ],
        ),
        retry: reload,
      ),
    ],
  );
}

class _ScheduleDraft extends StatefulWidget {
  const _ScheduleDraft({
    super.key,
    required this.draft,
    required this.location,
    required this.approve,
    required this.published,
  });
  final AdminRow draft;
  final String? Function(AdminRow) location;
  final Future<int> Function(List<AdminRow>, List<AdminRow>?) approve;
  final ValueChanged<int> published;

  @override
  State<_ScheduleDraft> createState() => _ScheduleDraftState();
}

class _ScheduleDraftState extends State<_ScheduleDraft> {
  bool verified = false;

  @override
  Widget build(BuildContext context) {
    final rows = adminRows(widget.draft['rows']);
    final warnings = adminRows(widget.draft['warnings']);
    final assigned = rows.where((row) => row['worker_id'] != null).toList();
    final workloads = <(String, String), (AdminRow, int)>{};
    final totals = <String, (AdminRow, int, int)>{};
    for (final row in assigned) {
      final id = row['worker_id'] as String;
      final key = (id, isoDate(adminDay(row['occurrence'])));
      final minutes = row['duration_minutes'] as int;
      final daily = workloads[key];
      final period = totals[id];
      workloads[key] = (daily?.$1 ?? row, (daily?.$2 ?? 0) + minutes);
      totals[id] = (row, (period?.$2 ?? 0) + 1, (period?.$3 ?? 0) + minutes);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (warnings.isNotEmpty) ...[
          const AdminHeading(
            'Verify existing tasks',
            subtitle:
                'Confirm that another visit is intentional before approving.',
          ),
          AdminTable(
            ['Date', 'Location', 'Task', 'Existing time', 'Source'],
            [
              for (final row in warnings)
                [
                  adminCell(row['date']),
                  adminCell(row['location'] ?? 'Campaign'),
                  adminCell(row['task']),
                  adminCell(_localTime(row['time'])),
                  adminCell(row['source']),
                ],
            ],
            empty: 'No duplicates.',
            darkHeading: true,
          ),
          CheckboxListTile(
            value: verified,
            onChanged: (value) => setState(() => verified = value == true),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'I verified these existing tasks and intend to proceed.',
            ),
          ),
        ],
        AdminHeading(
          'Draft assignments',
          subtitle:
              '${assigned.length} assigned · ${rows.length - assigned.length} unassigned · Malaysia time',
          actions: [
            FilledButton(
              onPressed: assigned.isNotEmpty && (warnings.isEmpty || verified)
                  ? () async {
                      int? count;
                      final saved = await adminConfirm(
                        context,
                        'Approve schedule?',
                        'Publish ${assigned.length} reviewed assignments as work orders. Unassigned tasks will stay available for another draft.',
                        'Approve assignments',
                        () async {
                          count = await widget.approve(
                            rows,
                            verified ? warnings : null,
                          );
                        },
                      );
                      if (saved && mounted) widget.published(count!);
                    }
                  : null,
              child: const Text('Approve assignments'),
            ),
          ],
        ),
        AdminTable(
          ['Date', 'Task', 'Location', 'Time', 'Duration', 'Worker'],
          [
            for (final row in rows)
              [
                adminCell(isoDate(adminDay(row['occurrence']))),
                adminCell(row['title']),
                adminCell(widget.location(row) ?? row['facility']),
                adminCell(
                  row['starts'] != null
                      ? scheduleTime(row, start: 'starts', end: 'ends')
                      : 'From ${malaysiaClock(row['occurrence'])}',
                ),
                adminCell('${row['duration_minutes']} min'),
                adminCell(
                  row['worker_name'] ?? 'Unassigned · No eligible worker',
                ),
              ],
          ],
          empty: 'No outstanding tasks match this schedule.',
          darkHeading: true,
        ),
        if (workloads.keys.map((key) => key.$2).toSet().length > 1) ...[
          const AdminHeading('Work added across this period'),
          AdminTable(
            ['Worker', 'Tasks', 'Draft work time'],
            [
              for (final (row, count, minutes) in totals.values)
                [
                  adminCell('${row['worker_name']} · ${row['employee_id']}'),
                  adminCell(count),
                  adminCell('$minutes min'),
                ],
            ],
            empty: 'No assignments.',
            darkHeading: true,
          ),
        ],
        if (workloads.isNotEmpty) ...[
          const AdminHeading('Staff workload by date'),
          AdminTable(
            [
              'Date',
              'Worker',
              'Worked',
              'Existing load',
              'Added',
              'Projected / daily limit',
            ],
            [
              for (final entry in workloads.entries)
                [
                  adminCell(entry.key.$2),
                  adminCell(
                    '${entry.value.$1['worker_name']} · ${entry.value.$1['employee_id']}',
                  ),
                  adminCell('${entry.value.$1['worked_minutes']} min'),
                  adminCell('${entry.value.$1['booked_before']} min'),
                  adminCell('${entry.value.$2} min'),
                  adminCell(
                    '${(entry.value.$1['booked_before'] as num) + entry.value.$2} / ${entry.value.$1['work_limit']} min',
                  ),
                ],
            ],
            empty: 'No assignments.',
            darkHeading: true,
          ),
        ],
      ],
    );
  }
}
