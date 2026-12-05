import 'package:flutter/material.dart';

import 'admin_data.dart';
import 'admin_widgets.dart';

typedef _SelectedLocation = ({String path, String building});
typedef _DailyTemplate = ({
  Map<String, _SelectedLocation> locations,
  List<TimeOfDay> times,
});

class AdminDailyCleaningSchedule extends StatefulWidget {
  const AdminDailyCleaningSchedule({
    super.key,
    required this.data,
    required this.templates,
    required this.initialDate,
    required this.back,
    required this.onSaved,
  });

  final AdminData data;
  final List<AdminRow> templates;
  final DateTime initialDate;
  final VoidCallback back;
  final void Function(
    Set<String> templates,
    Set<String> buildings,
    DateTime starts,
  )
  onSaved;

  @override
  State<AdminDailyCleaningSchedule> createState() =>
      _AdminDailyCleaningScheduleState();
}

class _AdminDailyCleaningScheduleState
    extends State<AdminDailyCleaningSchedule> {
  late DateTime starts = widget.initialDate;
  final chosen = <String, _DailyTemplate>{};
  AdminRow? editing;
  Future<ScheduleLocationPage>? locations;
  String search = '';
  String building = '';
  int page = 0;
  bool saving = false;
  bool selectingAll = false;
  String? error;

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
    if (selected) {
      chosen[template['id'] as String] = (
        locations: {},
        times: [const TimeOfDay(hour: 8, minute: 0)],
      );
      open(template);
    } else {
      chosen.remove(template['id']);
      open(
        widget.templates
            .where((row) => chosen.containsKey(row['id']))
            .firstOrNull,
      );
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
    final value = await showTimePicker(
      context: context,
      initialTime: initial,
      initialEntryMode: TimePickerEntryMode.input,
      helpText: index == null
          ? 'Add earliest start time'
          : 'Edit earliest start time',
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

  Future<void> save() async {
    if (saving ||
        selectingAll ||
        chosen.isEmpty ||
        chosen.values.any((template) => template.locations.isEmpty)) {
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final count = await widget.data.saveDailyCleaningSchedules({
        'starts_on': isoDate(starts),
        'schedule_templates': [
          for (final entry in chosen.entries)
            {
              'template_id': entry.key,
              'facility_ids': entry.value.locations.keys.toList(),
              'start_times': entry.value.times.map(clockValue).toList(),
            },
        ],
      });
      if (!mounted) return;
      adminMessage(context, '$count daily template-location schedules saved.');
      widget.onSaved(
        chosen.keys.toSet(),
        chosen.values
            .expand(
              (template) =>
                  template.locations.values.map((space) => space.building),
            )
            .toSet(),
        starts,
      );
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
    final times = chosen[id]!.times;
    return AdminSectionCard(
      'Earliest start times for ${template['title']}',
      subtitle: 'Malaysia time. Each time creates a separate daily occurrence.',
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
                    label: Text(time.format(context)),
                  ),
                  if (times.length > 1)
                    IconButton(
                      tooltip: 'Remove ${time.format(context)}',
                      onPressed: saving
                          ? null
                          : () => setState(() => times.removeAt(index)),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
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
      const AdminHeading(
        'Create daily schedule',
        subtitle: 'Choose templates and set their fixed locations and earliest start times.',
      ),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: saving ? null : chooseDate,
        icon: const Icon(Icons.calendar_today_outlined),
        label: Text('Starts ${isoDate(starts)}'),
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
              onSelected: saving ? null : (value) => selectTemplate(row, value),
            ),
        ],
      ),
      if (chosen.isNotEmpty) ...[
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final row in widget.templates)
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
      if (chosen.values.any((template) => template.locations.isEmpty))
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text('Select at least one location for each template.'),
        ),
      const SizedBox(height: 16),
      AdminCommandButton(
        label: saving ? 'Saving…' : 'Save daily schedule',
        onPressed:
            saving ||
                selectingAll ||
                chosen.isEmpty ||
                chosen.values.any((template) => template.locations.isEmpty)
            ? null
            : save,
      ),
    ],
  );
}
