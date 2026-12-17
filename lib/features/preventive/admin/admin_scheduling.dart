import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';

import '../../../core/widgets/worker_calendar_dialog.dart';
import 'admin_catalog.dart' show isToilet, namedOptions, taskCategory;
import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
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
    final picked = await pickAdminTime(
      context,
      parts == null
          ? const TimeOfDay(hour: 8, minute: 0)
          : TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
      title: 'Start time',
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
  bool _showingHistory = false;
  final _searchController = TextEditingController();
  Map<String, AdminRow> workers = {};
  late var listing = load();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<List<AdminRow>> load() async {
    if (widget.overviewSearch) {
      return widget.data.overviewScheduledTasksPage(widget.first, search, page);
    }
    final plan = widget.template != null || widget.facilities != null
        ? ',preventive_task_plan!inner(id)'
        : '';
    final rows = await widget.data.withCatalogWorkOrders((orders) async {
      if (widget.coverageOnly && _showingHistory) {
        return orders
            .lt('scheduled_for', DateTime.now().toUtc().toIso8601String())
            .eq('status', 'assigned')
            .isFilter('worker_id', null)
            .order('scheduled_for', ascending: false)
            .order('id')
            .range(page * 20, (page + 1) * 20);
      }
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

  void _applySearch() {
    final next = _searchController.text.trim();
    if (next == search && page == 0) return;
    search = next;
    page = 0;
    reload();
  }

  void _clearSearch() {
    _searchController.clear();
    if (search.isEmpty) {
      setState(() {});
      return;
    }
    search = '';
    page = 0;
    reload();
  }

  Future<void> _assignManually(AdminRow row) async {
    final assigned = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AssignCoverageDialog(
        data: widget.data,
        order: row,
        location: widget.patrolPlan != null
            ? 'Patrol route (${adminRows(row['preventive_work_order_target']).length} facilities)'
            : orderLocation(row),
      ),
    );
    if (assigned == true && mounted) {
      reload();
      adminMessage(context, 'Worker assigned.');
    }
  }

  Widget _statusPill(AdminRow row) {
    final uncovered = row['worker_id'] == null;
    final label = uncovered
        ? (_showingHistory ? 'Unassigned (passed)' : 'Coverage needed')
        : orderStatus(row);
    final (bg, border, dot, fg) = switch (label) {
      'Unassigned (passed)' => (
        ModernAdminPalette.roseSoft,
        ModernAdminPalette.roseBorder,
        ModernAdminPalette.rose,
        ModernAdminPalette.roseDark,
      ),
      'Coverage needed' => (
        ModernAdminPalette.amberSoft,
        ModernAdminPalette.amberBorder,
        ModernAdminPalette.amber,
        ModernAdminPalette.amberDark,
      ),
      'Overdue' => (
        ModernAdminPalette.roseSoft,
        ModernAdminPalette.roseBorder,
        ModernAdminPalette.rose,
        ModernAdminPalette.roseDark,
      ),
      'Completed' => (
        ModernAdminPalette.emeraldSoft,
        ModernAdminPalette.emeraldBorder,
        ModernAdminPalette.emerald,
        ModernAdminPalette.emeraldDark,
      ),
      'Awaiting approval' || 'In progress' => (
        const Color(0xFFF0F9FF),
        const Color(0xFFBAE6FD),
        const Color(0xFF0284C7),
        const Color(0xFF0369A1),
      ),
      _ => (
        ModernAdminPalette.indigoSoft,
        ModernAdminPalette.indigoBorder,
        ModernAdminPalette.indigo,
        ModernAdminPalette.indigoDark,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 7, color: dot),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTable(List<AdminRow> visibleRows) {
    const dateWidth = 112.0;
    const timeWidth = 136.0;
    const statusWidth = 148.0;
    const minTaskWidth = 160.0;
    const minLocationWidth = 190.0;
    const minWorkerWidth = 160.0;
    const horizontalPadding = 32.0;
    const minTableWidth =
        horizontalPadding +
        dateWidth +
        minTaskWidth +
        minLocationWidth +
        timeWidth +
        minWorkerWidth +
        statusWidth;

    return LayoutBuilder(
      builder: (context, constraints) {
        final tableWidth = constraints.maxWidth > minTableWidth
            ? constraints.maxWidth
            : minTableWidth;
        final content = SizedBox(
          width: tableWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: ModernAdminPalette.canvas,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    const SizedBox(width: dateWidth, child: _SchedHeader('DATE')),
                    const Expanded(flex: 2, child: _SchedHeader('TASK')),
                    const Expanded(flex: 3, child: _SchedHeader('LOCATION')),
                    const SizedBox(width: timeWidth, child: _SchedHeader('TIME')),
                    const Expanded(flex: 2, child: _SchedHeader('WORKER')),
                    const SizedBox(
                      width: statusWidth,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: _SchedHeader('STATUS'),
                      ),
                    ),
                    if (widget.coverageOnly && !_showingHistory)
                      const SizedBox(
                        width: 170,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: _SchedHeader('ACTIONS'),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1, color: ModernAdminPalette.border),
              for (var i = 0; i < visibleRows.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, color: ModernAdminPalette.subtle),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: dateWidth,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: ModernAdminPalette.subtle,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              isoDate(
                                adminDay(visibleRows[i]['scheduled_for']),
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: ModernAdminPalette.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Text(
                            (visibleRows[i]['title'] ?? '').toString(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Text(
                            widget.patrolPlan != null
                                ? 'Patrol route (${adminRows(visibleRows[i]['preventive_work_order_target']).length} facilities)'
                                : orderLocation(visibleRows[i]),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              color: ModernAdminPalette.inkSecondary,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: timeWidth,
                        child: Text(
                          scheduleTime(visibleRows[i]),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: ModernAdminPalette.inkSecondary,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Text(
                            visibleRows[i]['worker_id'] == null
                                ? 'Unassigned'
                                : workerLabel(
                                    widget.overviewSearch &&
                                            visibleRows[i]['full_name'] != null
                                        ? visibleRows[i]
                                        : workers[visibleRows[i]['worker_id']],
                                  ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: visibleRows[i]['worker_id'] == null
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: visibleRows[i]['worker_id'] == null
                                  ? ModernAdminPalette.amberDark
                                  : ModernAdminPalette.inkSecondary,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: statusWidth,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: _statusPill(visibleRows[i]),
                        ),
                      ),
                      if (widget.coverageOnly && !_showingHistory)
                        SizedBox(
                          width: 170,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                backgroundColor: ModernAdminPalette.indigoSoft,
                                foregroundColor: ModernAdminPalette.indigoDark,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                ),
                              ),
                              onPressed: () => _assignManually(visibleRows[i]),
                              icon: const Icon(
                                Icons.person_add_alt_1_outlined,
                                size: 16,
                              ),
                              label: const Text(
                                'Assign manually',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
        if (constraints.maxWidth >= minTableWidth) return content;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: content,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = widget.coverageOnly && _showingHistory
        ? 'Passed-date unassigned tasks that were not assigned · Malaysia time'
        : widget.last == null
        ? 'Upcoming from ${isoDate(widget.first)} · Malaysia time'
        : '${isoDate(widget.first)}${widget.first == widget.last ? "" : " to ${isoDate(widget.last!)}"} · Malaysia time';

    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.coverageOnly && _showingHistory) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: ModernAdminPalette.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: ModernAdminPalette.border),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.person_search_outlined,
                    size: 14,
                    color: ModernAdminPalette.indigo,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Tasks needing coverage',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: ModernAdminPalette.indigoDark,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 15,
                      color: ModernAdminPalette.inkFaint,
                    ),
                  ),
                  Text(
                    'History',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          // Hero Header
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: widget.coverageOnly && !_showingHistory
                            ? ModernAdminPalette.amberSoft
                            : ModernAdminPalette.indigoSoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: widget.coverageOnly && !_showingHistory
                              ? ModernAdminPalette.amberBorder
                              : ModernAdminPalette.indigoBorder,
                        ),
                      ),
                      child: Icon(
                        widget.coverageOnly && _showingHistory
                            ? Icons.history_rounded
                            : widget.coverageOnly
                            ? Icons.person_search_outlined
                            : Icons.event_note_rounded,
                        color: widget.coverageOnly && !_showingHistory
                            ? ModernAdminPalette.amberDark
                            : ModernAdminPalette.indigo,
                        size: 25,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.coverageOnly && _showingHistory
                                ? 'Coverage history'
                                : widget.coverageOnly
                                ? 'Tasks needing coverage'
                                : 'Scheduled tasks',
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            subtitle,
                            style: const TextStyle(
                              fontSize: 14,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.indigoSoft,
                      foregroundColor: ModernAdminPalette.indigoDark,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: reload,
                    icon: const Icon(Icons.refresh_rounded, size: 19),
                    label: const Text(
                      'Refresh',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  if (widget.coverageOnly && !_showingHistory)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigo,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        _showingHistory = true;
                        page = 0;
                        reload();
                      },
                      icon: const Icon(Icons.history_rounded, size: 19),
                      label: const Text(
                        'History',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    )
                  else if (widget.coverageOnly && _showingHistory)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ModernAdminPalette.ink,
                        backgroundColor: ModernAdminPalette.surface,
                        side: const BorderSide(
                          color: ModernAdminPalette.border,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        _showingHistory = false;
                        page = 0;
                        reload();
                      },
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: const Text(
                        'Back to coverage',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 22),

          // Main Elevated Card
          Container(
            decoration: BoxDecoration(
              color: ModernAdminPalette.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ModernAdminPalette.border),
              boxShadow: ModernAdminPalette.cardShadow,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 15,
                  ),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        widget.coverageOnly && _showingHistory
                            ? 'Passed unassigned work orders'
                            : widget.coverageOnly
                            ? 'Upcoming unassigned work orders'
                            : 'Scheduled work orders',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      if (widget.overviewSearch)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 320),
                              child: TextField(
                                controller: _searchController,
                                onChanged: (_) => setState(() {}),
                                onSubmitted: (_) => _applySearch(),
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  color: ModernAdminPalette.ink,
                                ),
                                decoration: InputDecoration(
                                  hintText:
                                      'Search by location, worker, or task…',
                                  hintStyle: const TextStyle(
                                    fontSize: 13.5,
                                    color: ModernAdminPalette.inkFaint,
                                  ),
                                  prefixIcon: const Icon(
                                    Icons.search_rounded,
                                    size: 19,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                  suffixIcon: _searchController.text.isNotEmpty
                                      ? IconButton(
                                          tooltip: 'Clear search',
                                          onPressed: _clearSearch,
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 17,
                                            color: ModernAdminPalette.inkMuted,
                                          ),
                                        )
                                      : null,
                                  filled: true,
                                  fillColor: ModernAdminPalette.canvas,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 11,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(11),
                                    borderSide: const BorderSide(
                                      color: ModernAdminPalette.border,
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(11),
                                    borderSide: const BorderSide(
                                      color: ModernAdminPalette.border,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(11),
                                    borderSide: const BorderSide(
                                      color: ModernAdminPalette.indigo,
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                backgroundColor: ModernAdminPalette.indigoSoft,
                                foregroundColor: ModernAdminPalette.indigoDark,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 15,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                              onPressed: _applySearch,
                              icon: const Icon(Icons.search_rounded, size: 17),
                              label: const Text(
                                'Search',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: ModernAdminPalette.border),
                AdminLoad(
                  listing,
                  (rows) {
                    final visibleRows = rows.take(20).toList();
                    final hasNext = rows.length > 20;
                    if (visibleRows.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 52,
                        ),
                        child: Center(
                          child: Column(
                            children: [
                              Container(
                                width: 56,
                                height: 56,
                                decoration: BoxDecoration(
                                  color: ModernAdminPalette.emeraldSoft,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: ModernAdminPalette.emeraldBorder,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.task_alt_rounded,
                                  size: 28,
                                  color: ModernAdminPalette.emerald,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                widget.coverageOnly && _showingHistory
                                    ? 'No passed unassigned tasks'
                                    : widget.coverageOnly
                                    ? 'No tasks need coverage'
                                    : 'No scheduled tasks found',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: ModernAdminPalette.ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                widget.coverageOnly && _showingHistory
                                    ? 'There are no past-date tasks that remained unassigned.'
                                    : widget.coverageOnly
                                    ? 'All upcoming preventive tasks currently have an assigned worker.'
                                    : 'No scheduled assignments match these filters.',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: ModernAdminPalette.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildTable(visibleRows),
                        if (page > 0 || hasNext) ...[
                          const Divider(
                            height: 1,
                            color: ModernAdminPalette.border,
                          ),
                          Container(
                            color: ModernAdminPalette.canvas,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: ModernAdminPalette.surface,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: ModernAdminPalette.border,
                                    ),
                                  ),
                                  child: Text(
                                    'Page ${page + 1}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: ModernAdminPalette.inkSecondary,
                                    ),
                                  ),
                                ),
                                Row(
                                  children: [
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            ModernAdminPalette.inkSecondary,
                                        backgroundColor:
                                            ModernAdminPalette.surface,
                                        side: const BorderSide(
                                          color: ModernAdminPalette.border,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(9),
                                        ),
                                      ),
                                      onPressed: page > 0
                                          ? () {
                                              page--;
                                              reload();
                                            }
                                          : null,
                                      icon: const Icon(
                                        Icons.chevron_left_rounded,
                                        size: 18,
                                      ),
                                      label: const Text(
                                        'Previous',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            ModernAdminPalette.inkSecondary,
                                        backgroundColor:
                                            ModernAdminPalette.surface,
                                        side: const BorderSide(
                                          color: ModernAdminPalette.border,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(9),
                                        ),
                                      ),
                                      iconAlignment: IconAlignment.end,
                                      onPressed: hasNext
                                          ? () {
                                              page++;
                                              reload();
                                            }
                                          : null,
                                      icon: const Icon(
                                        Icons.chevron_right_rounded,
                                        size: 18,
                                      ),
                                      label: const Text(
                                        'Next',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                  retry: reload,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SchedHeader extends StatelessWidget {
  const _SchedHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.7,
      color: ModernAdminPalette.inkMuted,
    ),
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

class _AssignCoverageDialog extends StatefulWidget {
  const _AssignCoverageDialog({
    required this.data,
    required this.order,
    required this.location,
  });

  final AdminData data;
  final AdminRow order;
  final String location;

  @override
  State<_AssignCoverageDialog> createState() => _AssignCoverageDialogState();
}

class _AssignCoverageDialogState extends State<_AssignCoverageDialog> {
  final _search = TextEditingController();
  List<AdminRow> _workers = const [];
  bool _loading = true;
  bool _saving = false;
  String? _selectedWorkerId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.data.eligibleWorkersForWorkOrder(
        widget.order['id'] as String,
      );
      if (!mounted) return;
      setState(() {
        _workers = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = adminError(e);
      });
    }
  }

  Future<void> _assign() async {
    final workerId = _selectedWorkerId;
    if (_saving || workerId == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.data.assignCoverageWorker(
        widget.order['id'] as String,
        workerId,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = adminError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? _workers
        : [
            for (final w in _workers)
              if ((w['full_name'] ?? '').toString().toLowerCase().contains(q) ||
                  (w['employee_id'] ?? '').toString().toLowerCase().contains(q))
                w,
          ];

    return Dialog(
      backgroundColor: ModernAdminPalette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: const Icon(
                      Icons.person_add_alt_1_rounded,
                      color: ModernAdminPalette.indigo,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Assign manually',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        Text(
                          'Select an eligible, available worker for this task.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _saving
                        ? null
                        : () => Navigator.pop(context, false),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ModernAdminPalette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (widget.order['title'] ?? '').toString(),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.location,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: ModernAdminPalette.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${isoDate(adminDay(widget.order['scheduled_for']))} · ${scheduleTime(widget.order)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: ModernAdminPalette.indigoDark,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_workers.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 28,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.amberSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ModernAdminPalette.amberBorder),
                  ),
                  child: const Column(
                    children: [
                      Icon(
                        Icons.person_off_outlined,
                        size: 30,
                        color: ModernAdminPalette.amberDark,
                      ),
                      SizedBox(height: 8),
                      Text(
                        'No eligible worker',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: ModernAdminPalette.amberDark,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'No active worker with the required role, skills, and shift availability is free during this time slot.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: ModernAdminPalette.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search eligible workers by name or ID…',
                    hintStyle: const TextStyle(
                      fontSize: 13,
                      color: ModernAdminPalette.inkFaint,
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      size: 18,
                      color: ModernAdminPalette.inkMuted,
                    ),
                    filled: true,
                    fillColor: ModernAdminPalette.subtle,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: const BorderSide(
                        color: ModernAdminPalette.border,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: const BorderSide(
                        color: ModernAdminPalette.border,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: const BorderSide(
                        color: ModernAdminPalette.indigo,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: filtered.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Center(
                            child: Text(
                              'No matching eligible workers.',
                              style: TextStyle(
                                fontSize: 13,
                                color: ModernAdminPalette.inkMuted,
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: (_, index) {
                            final w = filtered[index];
                            final id = w['worker_id'] as String;
                            final selected = _selectedWorkerId == id;
                            final count =
                                (w['assigned_today'] as num?)?.toInt() ?? 0;
                            return Material(
                              color: selected
                                  ? ModernAdminPalette.indigoSoft
                                  : ModernAdminPalette.canvas,
                              borderRadius: BorderRadius.circular(11),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(11),
                                onTap: _saving
                                    ? null
                                    : () => setState(() {
                                        _selectedWorkerId = id;
                                        _error = null;
                                      }),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(
                                      color: selected
                                          ? ModernAdminPalette.indigo
                                          : ModernAdminPalette.border,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        selected
                                            ? Icons.radio_button_checked_rounded
                                            : Icons
                                                  .radio_button_unchecked_rounded,
                                        size: 18,
                                        color: selected
                                            ? ModernAdminPalette.indigo
                                            : ModernAdminPalette.inkFaint,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              (w['full_name'] ?? '').toString(),
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                                color: selected
                                                    ? ModernAdminPalette
                                                          .indigoDark
                                                    : ModernAdminPalette.ink,
                                              ),
                                            ),
                                            Text(
                                              '${w['employee_id'] ?? ''} · ${w['job_role'] ?? ''}',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color:
                                                    ModernAdminPalette.inkMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: ModernAdminPalette.surface,
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                          border: Border.all(
                                            color: ModernAdminPalette.border,
                                          ),
                                        ),
                                        child: Text(
                                          '$count ${count == 1 ? 'task' : 'tasks'} today',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: ModernAdminPalette.inkMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
              if (_error case final msg?) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ModernAdminPalette.roseBorder),
                  ),
                  child: Text(
                    msg,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: ModernAdminPalette.roseDark,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: ModernAdminPalette.inkMuted,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                    onPressed: _saving
                        ? null
                        : () => Navigator.pop(context, false),
                    child: Text(
                      _workers.isEmpty ? 'Close' : 'Cancel',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (_workers.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigo,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: _saving || _selectedWorkerId == null
                          ? null
                          : _assign,
                      icon: _saving
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.check_rounded, size: 17),
                      label: Text(
                        _saving ? 'Assigning…' : 'Assign worker',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
