import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';

import 'admin_data.dart';
import 'admin_widgets.dart';

typedef _SelectedLocation = ({String path, String building});
typedef _DailyTemplate = ({
  Map<String, _SelectedLocation> locations,
  List<TimeOfDay> times,
});

AdminRow? _templateByTitle(List<AdminRow> rows, String title) => rows
    .where((row) => row['title'].toString().trim().toLowerCase() == title)
    .firstOrNull;

bool hasAlternatingFloorTemplates(List<AdminRow> rows) =>
    _templateByTitle(rows, 'sweep floor') != null &&
    _templateByTitle(rows, 'mop floor') != null;

class AdminDailyCleaningSchedule extends StatefulWidget {
  const AdminDailyCleaningSchedule({
    super.key,
    required this.data,
    required this.templates,
    required this.initialDate,
    required this.back,
    required this.onSaved,
    this.alternatingFloors = false,
    this.eventOnly = false,
  });

  final AdminData data;
  final List<AdminRow> templates;
  final bool alternatingFloors;
  final bool eventOnly;
  final DateTime initialDate;
  final VoidCallback back;
  final void Function(AdminRow saved, DateTime starts) onSaved;

  @override
  State<AdminDailyCleaningSchedule> createState() =>
      _AdminDailyCleaningScheduleState();
}

class _AdminDailyCleaningScheduleState
    extends State<AdminDailyCleaningSchedule> {
  static const _sharedFloorId = 'alternating-floor-pair';

  late DateTime starts = widget.initialDate;
  final chosen = <String, _DailyTemplate>{};
  AdminRow? floorEditor;
  ({String sweep, String mop})? floorIds;
  AdminRow? editing;
  Future<ScheduleLocationPage>? locations;
  String search = '';
  String building = '';
  int page = 0;
  bool saving = false;
  bool selectingAll = false;
  String? error;
  String eventName = '';

  @override
  void initState() {
    super.initState();
    if (widget.alternatingFloors) {
      final sweep = _templateByTitle(widget.templates, 'sweep floor')!;
      final mop = _templateByTitle(widget.templates, 'mop floor')!;
      chosen[sweep['id'] as String] = newDailyTemplate();
      chosen[mop['id'] as String] = newDailyTemplate();
      setAlternating(true);
    }
  }

  _DailyTemplate newDailyTemplate() =>
      (locations: {}, times: [const TimeOfDay(hour: 8, minute: 0)]);

  List<AdminRow> get selectedTemplates => [
    for (final row in widget.templates)
      if (chosen.containsKey(row['id'])) row,
  ];

  List<AdminRow> get editors => [
    for (final row in selectedTemplates)
      if (row['id'] == floorIds?.sweep)
        floorEditor!
      else if (row['id'] != floorIds?.mop)
        row,
  ];

  void setAlternating(bool enabled) {
    if (!enabled) {
      final previous = editing;
      clearAlternating();
      open(previous?['id'] == _sharedFloorId ? editors.firstOrNull : previous);
      return;
    }
    final templates = selectedTemplates;
    final sweep = _templateByTitle(templates, 'sweep floor')!;
    final mop = _templateByTitle(templates, 'mop floor')!;
    final sweepId = sweep['id'] as String;
    final mopId = mop['id'] as String;
    final sweepTypes = (sweep['cleaning_space_types'] as List).toSet();
    final mopTypes = (mop['cleaning_space_types'] as List).toSet();
    final sharedTypes = sweepTypes.intersection(mopTypes);
    final sweepLocations = chosen[sweepId]!.locations;
    final mopLocations = chosen[mopId]!.locations;
    floorIds = (sweep: sweepId, mop: mopId);
    floorEditor = {
      'id': _sharedFloorId,
      'title': 'Sweep and mop',
      'cleaning_space_types': sharedTypes.toList(),
    };
    chosen[_sharedFloorId] = (
      locations: {
        for (final entry in sweepLocations.entries)
          if (sharedTypes.containsAll(sweepTypes) ||
              mopLocations.containsKey(entry.key))
            entry.key: entry.value,
        for (final entry in mopLocations.entries)
          if (sharedTypes.containsAll(mopTypes)) entry.key: entry.value,
      },
      times: [chosen[sweepId]!.times.first],
    );
    open(floorEditor);
  }

  void clearAlternating() {
    final ids = floorIds;
    final shared = chosen.remove(_sharedFloorId);
    if (ids != null && shared != null) {
      for (final id in [ids.sweep, ids.mop]) {
        if (chosen[id]?.locations.isEmpty == true) {
          chosen[id] = (
            locations: {...shared.locations},
            times: [...shared.times],
          );
        }
      }
    }
    floorEditor = null;
    floorIds = null;
  }

  _SelectedLocation locationDetails(AdminRow row) =>
      (path: row['path'] as String, building: row['building'] as String);

  void load({int pageNumber = 0}) {
    final types = (editing!['cleaning_space_types'] as List).cast<String>();
    setState(() {
      page = pageNumber;
      locations = widget.data.cleaningScheduleLocations(
        spaceTypes: types,
        search: search,
        building: building,
        page: page,
      );
    });
  }

  void open(AdminRow? row) {
    setState(() {
      editing = row;
      search = '';
      building = '';
      page = 0;
      locations = null;
    });
    if (row != null) load();
  }

  void selectTemplate(AdminRow template, bool selected) {
    final id = template['id'] as String;
    if (selected) {
      chosen[id] = newDailyTemplate();
      open(template);
    } else {
      if (id == floorIds?.sweep || id == floorIds?.mop) clearAlternating();
      chosen.remove(id);
      open(editors.firstOrNull);
    }
  }

  Future<void> chooseDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: starts,
      firstDate: adminToday(),
      lastDate: DateTime(2200),
    );
    if (date != null && mounted) setState(() => starts = date);
  }

  Future<void> chooseTime(String id, {int? index}) async {
    final times = chosen[id]!.times;
    final initial = index == null
        ? times.last.replacing(hour: (times.last.hour + 1) % 24)
        : times[index];
    final field = widget.eventOnly ? 'start time' : 'earliest start time';
    final value = await showTimePicker(
      context: context,
      initialTime: initial,
      initialEntryMode: TimePickerEntryMode.input,
      helpText: index == null ? 'Add $field' : 'Edit $field',
    );
    if (value == null || !mounted) return;
    if (index != null && times[index] == value) return;
    if (times.contains(value)) {
      adminMessage(context, 'This template already has that start time.');
      return;
    }
    setState(() {
      if (index == null) {
        times.add(value);
      } else {
        times[index] = value;
      }
      times.sort((a, b) => minutes(a).compareTo(minutes(b)));
    });
  }

  int minutes(TimeOfDay value) => value.hour * 60 + value.minute;

  String clockValue(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  Future<void> toggleAllLocations(AdminRow template) async {
    if (saving || selectingAll) return;
    final id = template['id'] as String;
    final selections = chosen[id]!.locations;
    final filter = (search, building);
    setState(() {
      selectingAll = true;
      error = null;
    });
    try {
      final result = await widget.data.cleaningScheduleLocations(
        spaceTypes: (template['cleaning_space_types'] as List).cast<String>(),
        search: filter.$1,
        building: filter.$2,
        page: null,
      );
      if (!mounted ||
          editing?['id'] != id ||
          !identical(chosen[id]?.locations, selections) ||
          filter != (search, building)) {
        return;
      }
      setState(() {
        final matches = {
          for (final row in result.rows)
            row['id'] as String: locationDetails(row),
        };
        if (matches.keys.every(selections.containsKey)) {
          matches.keys.forEach(selections.remove);
        } else {
          selections.addAll(matches);
        }
      });
    } catch (e) {
      if (mounted) setState(() => error = adminError(e));
    } finally {
      if (mounted) setState(() => selectingAll = false);
    }
  }

  bool get canSave =>
      !saving &&
      !selectingAll &&
      (!widget.eventOnly || eventName.trim().isNotEmpty) &&
      editors.isNotEmpty &&
      editors.every((row) => chosen[row['id']]!.locations.isNotEmpty);

  Future<bool> confirmEventOverlap(
    String date,
    List<AdminRow> conflicts,
  ) async {
    String formatClock(Object? value) {
      final parts = (value as String).split(':');
      return clockLabel(int.parse(parts[0]), int.parse(parts[1]));
    }

    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Cleaning time conflict'),
            scrollable: true,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'These times overlap fixed cleaning on $date (Malaysia time).',
                ),
                const SizedBox(height: 12),
                for (final conflict in conflicts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '${conflict['event_task']} · ${formatClock(conflict['event_start'])}–${formatClock(conflict['event_end'])}\n'
                      'Fixed ${conflict['fixed_task']} · ${formatClock(conflict['fixed_start'])}–${formatClock(conflict['fixed_end'])} · '
                      '${conflict['location_count']} selected location(s)',
                    ),
                  ),
                const Text(
                  'You can change the times or allow different cleaners to work at the same location at the same time.',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Edit times'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Schedule Anyway'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> save() async {
    if (!canSave) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final settings = {
        for (final editor in editors)
          editor['id'] as String: chosen[editor['id']]!,
      };
      final daily = settings.entries.where(
        (entry) => entry.key != _sharedFloorId,
      );
      final shared = settings[_sharedFloorId];
      final ids = floorIds;
      final schedules = [
        for (final entry in daily)
          {
            'template_id': entry.key,
            'facility_ids': entry.value.locations.keys.toList(),
            'start_times': entry.value.times.map(clockValue).toList(),
          },
      ];
      final eventRequest = {
        'event_name': eventName.trim(),
        'event_date': isoDate(starts),
        'schedule_templates': schedules,
        'allow_overlap': false,
      };
      var saved = widget.eventOnly
          ? await widget.data.createEventCleaningSchedule(eventRequest)
          : await widget.data.createSavedCleaningSchedule({
              'starts_on': isoDate(starts),
              'schedule_templates': schedules,
              if (shared != null && ids != null)
                'alternating_floor_schedule': {
                  'facility_ids': shared.locations.keys.toList(),
                  'sweep_template': ids.sweep,
                  'mop_template': ids.mop,
                  'earliest_start': clockValue(shared.times.single),
                },
            });
      if (!mounted) return;
      final conflicts = adminRows(saved['conflicts']);
      if (widget.eventOnly && conflicts.isNotEmpty) {
        final confirmed = await confirmEventOverlap(isoDate(starts), conflicts);
        if (!mounted) return;
        if (!confirmed) {
          setState(() => saving = false);
          return;
        }
        saved = await widget.data.createEventCleaningSchedule({
          ...eventRequest,
          'allow_overlap': true,
        });
        if (!mounted) return;
      }
      final count = saved['count'];
      adminMessage(
        context,
        shared != null
            ? 'Saved $count schedules, including alternating sweep and mop for ${shared.locations.length} locations.'
            : '$count daily template-location schedules saved.',
      );
      widget.onSaved(saved, starts);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = adminError(e);
        });
      }
    }
  }

  Widget startTimes(AdminRow template) {
    final id = template['id'] as String;
    final paired = id == _sharedFloorId;
    final times = chosen[id]!.times;
    final heading = widget.eventOnly
        ? 'Exact start times'
        : 'Earliest start times';
    return AdminSectionCard(
      paired
          ? 'Earliest start time for sweep and mop'
          : '$heading for ${template['title']}',
      subtitle: widget.eventOnly
          ? 'Malaysia time. The draft leaves a round unassigned if no cleaner is available at its selected time.'
          : paired
          ? 'Malaysia time'
          : 'Malaysia time. Each time creates a separate daily occurrence.',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (index, time) in times.indexed)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: saving
                        ? null
                        : () => chooseTime(id, index: index),
                    icon: const Icon(Icons.schedule),
                    label: Text(clockLabel(time.hour, time.minute)),
                  ),
                  if (times.length > 1)
                    IconButton(
                      tooltip: 'Remove ${clockLabel(time.hour, time.minute)}',
                      onPressed: saving
                          ? null
                          : () => setState(() => times.removeAt(index)),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            if (!paired)
              AdminCommandButton(
                label: 'Add time',
                icon: Icons.add,
                onPressed: saving ? null : () => chooseTime(id),
              ),
          ],
        ),
      ),
    );
  }

  Widget locationPicker(
    AdminRow template,
    Future<ScheduleLocationPage> pending,
  ) {
    final id = template['id'] as String;
    final selected = chosen[id]!.locations;
    final matchingSelected = selected.values
        .where(
          (space) =>
              (building.isEmpty || space.building == building) &&
              space.path.toLowerCase().contains(search.toLowerCase()),
        )
        .length;
    return AdminSectionCard(
      'Locations for ${template['title']}',
      subtitle: '${selected.length} fixed locations selected',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AdminSearch('Find a location', (value) {
              search = value;
              load();
            }, key: ValueKey(id)),
            AdminLoad(
              pending,
              (result) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButton<String>(
                    value: building,
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('All buildings'),
                      ),
                      for (final name in result.buildings)
                        DropdownMenuItem(value: name, child: Text(name)),
                    ],
                    onChanged: saving
                        ? null
                        : (value) {
                            building = value ?? '';
                            load();
                          },
                  ),
                  CheckboxListTile(
                    title: Text(
                      selectingAll
                          ? 'Updating selection…'
                          : 'Select all matching locations',
                    ),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    tristate: true,
                    value: matchingSelected == 0
                        ? false
                        : matchingSelected == result.total
                        ? true
                        : null,
                    onChanged: saving || selectingAll || result.total == 0
                        ? null
                        : (_) => toggleAllLocations(template),
                  ),
                  if (result.rows.isEmpty) const Text('No matching locations.'),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 350),
                    child: ListView(
                      key: ValueKey((id, page, search, building)),
                      shrinkWrap: true,
                      children: [
                        for (final location in result.rows)
                          CheckboxListTile(
                            title: Text(location['path'] as String),
                            value: selected.containsKey(location['id']),
                            controlAffinity: ListTileControlAffinity.leading,
                            onChanged: saving || selectingAll
                                ? null
                                : (checked) => setState(() {
                                    final locationId = location['id'] as String;
                                    if (checked == true) {
                                      selected[locationId] = locationDetails(
                                        location,
                                      );
                                    } else {
                                      selected.remove(locationId);
                                    }
                                  }),
                          ),
                      ],
                    ),
                  ),
                  if (result.total > 50)
                    AdminPager(
                      page: page,
                      next: (page + 1) * 50 < result.total,
                      change: (number) => load(pageNumber: number),
                    ),
                ],
              ),
              retry: () => load(pageNumber: page),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      adminBackAction('Auto Schedule Task', widget.back),
      AdminHeading(
        widget.eventOnly
            ? 'Add event cleaning schedule'
            : 'Create daily schedule',
        subtitle: widget.eventOnly
            ? 'Choose the event date, tasks, locations, and exact start times.'
            : 'Choose templates and set their fixed locations and earliest start times.',
      ),
      const SizedBox(height: 16),
      if (widget.eventOnly) ...[
        SizedBox(
          width: 360,
          child: TextField(
            enabled: !saving,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Event name'),
            onChanged: (name) => setState(() => eventName = name),
          ),
        ),
        const SizedBox(height: 8),
      ],
      OutlinedButton.icon(
        onPressed: saving ? null : chooseDate,
        icon: const Icon(Icons.calendar_today_outlined),
        label: Text(
          '${widget.eventOnly ? 'Event date' : 'Starts'} ${isoDate(starts)}',
        ),
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final row in widget.templates)
            FilterChip(
              label: Text(row['title'] as String),
              selected: chosen.containsKey(row['id']),
              onSelected: saving || selectingAll
                  ? null
                  : (value) => selectTemplate(row, value),
            ),
        ],
      ),
      if (!widget.eventOnly && hasAlternatingFloorTemplates(selectedTemplates))
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('Alternate sweep and mop every two days'),
          subtitle: const Text(
            'Sweep and mop use one set of locations split into two groups. '
            'Other selected templates keep their daily times.',
          ),
          value: floorIds != null,
          onChanged: saving || selectingAll
              ? null
              : (value) => setAlternating(value == true),
        ),
      if (editors.isNotEmpty) ...[
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final row in editors)
              if (chosen[row['id']] case final spaces?)
                ChoiceChip(
                  label: Text(
                    '${row['title']} · ${spaces.locations.length} locations · ${spaces.times.length} times',
                  ),
                  selected: row['id'] == editing?['id'],
                  onSelected: saving ? null : (_) => open(row),
                ),
          ],
        ),
        const SizedBox(height: 12),
      ],
      if (editing case final template?) ...[
        startTimes(template),
        const SizedBox(height: 16),
        if (locations case final pending?) locationPicker(template, pending),
      ],
      if (error case final message?)
        Text(
          message,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (editors.any((row) => chosen[row['id']]!.locations.isEmpty))
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text('Select at least one location for each template.'),
        ),
      if (floorIds != null)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(
            'Saving replaces upcoming sweep and mop schedules at the shared locations.',
          ),
        ),
      const SizedBox(height: 16),
      AdminCommandButton(
        label: saving
            ? 'Saving…'
            : widget.eventOnly
            ? 'Save event schedule'
            : floorIds != null
            ? 'Save schedule'
            : 'Save daily schedule',
        onPressed: canSave ? save : null,
      ),
    ],
  );
}
