import 'package:flutter/material.dart';

import 'admin_data.dart';
import 'admin_daily_cleaning_schedule.dart';
import 'admin_schedule_review.dart';
import 'admin_widgets.dart';

class AdminCleaningOptimizer extends StatefulWidget {
  const AdminCleaningOptimizer({super.key, required this.data});

  final AdminData data;

  @override
  State<AdminCleaningOptimizer> createState() => _AdminCleaningOptimizerState();
}

class _AdminCleaningOptimizerState extends State<AdminCleaningOptimizer> {
  late var buildings = widget.data.cleaningBuildings().then((rows) {
    catalogBuildings = rows;
    return rows;
  });
  late var templates = widget.data.cleaningTemplates();
  List<AdminRow> catalogBuildings = [];
  List<AdminRow>? creating;
  bool reviewing = false;
  final selected = <String>{};
  final selectedTemplates = <String>{};
  DateTime day = adminToday();
  AdminRow? draft;
  String? error;
  bool busy = false;
  String buildingSearch = '';

  AdminRow get scope => {
    'work_date': isoDate(day),
    'building_ids': selected.toList()..sort(),
    if (selectedTemplates.isNotEmpty)
      'template_ids': selectedTemplates.toList()..sort(),
  };

  void saved(
    Set<String> templateIds,
    Set<String> buildingNames,
    DateTime starts,
  ) {
    setState(() {
      creating = null;
      draft = null;
      error = null;
      day = starts;
      selectedTemplates
        ..clear()
        ..addAll(templateIds);
      selected
        ..clear()
        ..addAll(
          catalogBuildings
              .where((row) => buildingNames.contains(row['name']))
              .map((row) => row['id'] as String),
        );
    });
  }

  Future<void> generate() async {
    setState(() {
      busy = true;
      error = null;
      draft = null;
    });
    try {
      final result = await widget.data.generateCleaningDraft(scope);
      if (mounted) setState(() => draft = result);
    } catch (e) {
      if (mounted) setState(() => error = adminError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> approve(AdminRow preview) async {
    final assignments = adminRows(preview['assignments']);
    var count = 0;
    final approved = await adminForm(
      context,
      'Publish cleaning schedule?',
      {},
      (_, _) => [
        Text('Create ${assignments.length} work orders for ${isoDate(day)}.'),
      ],
      (_) async {
        count = await widget.data.publishCleaningDraft({
          'work_date': isoDate(day),
          'building_ids': selected.toList()..sort(),
          'reviewed_revision': preview['revision'],
          'assignments': assignments
              .map(
                (row) => {
                  'task_id': row['task_id'],
                  'worker_id': row['worker_id'],
                  'starts': row['starts'],
                },
              )
              .toList(),
        });
      },
      action: 'Publish assignments',
    );
    if (!approved || !mounted) return;
    setState(() => draft = null);
    adminMessage(context, '$count cleaning assignments published.');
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
    (values) async {
      await widget.data.client.rpc<void>(
        'set_cleaning_equipment',
        params: {
          'equipment_name': fieldText(values, 'name'),
          'available_units': int.parse(fieldText(values, 'quantity')),
        },
      );
      if (mounted) setState(() => draft = null);
    },
    action: 'Save capacity',
  );

  Future<void> pickDate() async {
    final next = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: adminToday(),
      lastDate: DateTime(2200),
    );
    if (next != null && mounted) {
      setState(() {
        day = next;
        draft = null;
      });
    }
  }

  String time(int minute) =>
      '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    if (creating case final choices?) {
      return AdminDailyCleaningSchedule(
        data: widget.data,
        templates: choices,
        initialDate: day,
        back: () => setState(() => creating = null),
        onSaved: saved,
      );
    }
    if (reviewing) {
      return AdminScheduleReview(
        data: widget.data,
        backLabel: 'Auto Schedule Task',
        back: () => setState(() => reviewing = false),
      );
    }
    final preview = draft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AdminHeading(
          'Auto Schedule Task',
          subtitle: 'Use the fixed locations and recurring times saved on your cleaning checklists.',
          actions: [
            AdminCommandButton(
              label: 'Review auto schedule',
              onPressed: busy ? null : () => setState(() => reviewing = true),
            ),
            AdminCommandButton(
              label: 'Shared equipment',
              onPressed: busy ? null : setEquipment,
            ),
          ],
        ),
        const SizedBox(height: 16),
        AdminLoad(
          templates,
          (rows) => AdminCommandButton(
            label: 'Create daily schedule',
            icon: Icons.add,
            onPressed: busy || rows.isEmpty
                ? null
                : () {
                    setState(() => creating = rows);
                    Scrollable.maybeOf(context)?.position.jumpTo(0);
                  },
          ),
          retry: () =>
              setState(() => templates = widget.data.cleaningTemplates()),
        ),
        const SizedBox(height: 24),
        const AdminHeading('Generate a draft'),
        OutlinedButton.icon(
          onPressed: busy ? null : pickDate,
          icon: const Icon(Icons.calendar_today_outlined),
          label: Text(isoDate(day)),
        ),
        const SizedBox(height: 12),
        AdminSearch(
          'Find a building',
          (value) => setState(() {
            buildingSearch = value.trim().toLowerCase();
          }),
        ),
        AdminLoad(
          buildings,
          (rows) => Wrap(
            spacing: 8,
            children: [
              for (final row in rows.where(
                (row) =>
                    selected.contains(row['id']) ||
                    (row['name'] as String).toLowerCase().contains(
                      buildingSearch,
                    ),
              ))
                FilterChip(
                  label: Text(row['name'] as String),
                  selected: selected.contains(row['id']),
                  onSelected: busy
                      ? null
                      : (value) => setState(() {
                          final id = row['id'] as String;
                          if (value) {
                            selected.add(id);
                          } else {
                            selected.remove(id);
                          }
                          draft = null;
                        }),
                ),
            ],
          ),
          retry: () => setState(
            () => buildings = widget.data.cleaningBuildings().then(
              (rows) => catalogBuildings = rows,
            ),
          ),
        ),
        const SizedBox(height: 12),
        AdminLoad(
          templates,
          (rows) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Templates for this draft'),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('All saved templates'),
                    selected: selectedTemplates.isEmpty,
                    onSelected: busy
                        ? null
                        : (_) => setState(() {
                            selectedTemplates.clear();
                            draft = null;
                          }),
                  ),
                  for (final row in rows)
                    FilterChip(
                      label: Text(row['title'] as String),
                      selected: selectedTemplates.contains(row['id']),
                      onSelected: busy
                          ? null
                          : (enabled) => setState(() {
                              final id = row['id'] as String;
                              if (enabled) {
                                selectedTemplates.add(id);
                              } else {
                                selectedTemplates.remove(id);
                              }
                              draft = null;
                            }),
                    ),
                ],
              ),
            ],
          ),
          retry: () =>
              setState(() => templates = widget.data.cleaningTemplates()),
        ),
        const SizedBox(height: 12),
        AdminCommandButton(
          label: 'Generate draft',
          icon: Icons.auto_awesome_outlined,
          onPressed: busy || selected.isEmpty ? null : generate,
        ),
        if (busy) const LinearProgressIndicator(),
        if (error case final message?)
          Text(
            message,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (preview != null) ...previewWidgets(preview),
      ],
    );
  }

  List<Widget> previewWidgets(AdminRow preview) {
    final assignments = adminRows(preview['assignments']);
    final unassigned = adminRows(preview['unassigned']);
    final workers = assignments.map((row) => row['worker_id']).toSet().length;
    final cleanerCount = workers == 1 ? '1 cleaner' : '$workers cleaners';
    final travel = assignments.fold<int>(
      0,
      (total, row) => total + (row['travel'] as int),
    );
    return [
      const SizedBox(height: 20),
      AdminHeading(
        'Cleaning draft',
        subtitle:
            '${assignments.length} assignments · $cleanerCount · $travel min walking · Malaysia time',
        actions: [
          AdminCommandButton(
            label: 'Publish assignments',
            onPressed: assignments.isEmpty ? null : () => approve(preview),
          ),
        ],
      ),
      if (preview['optimal'] == false)
        const Text(
          'The solver reached its time limit and returned a feasible draft.',
        ),
      AdminTable(
        ['Cleaner', 'Time', 'Task', 'Space', 'Walk from previous task'],
        [
          for (final row in assignments)
            [
              adminCell(row['worker_name']),
              Text('${time(row['starts'] as int)}–${time(row['ends'] as int)}'),
              adminCell(row['title']),
              adminCell(row['path']),
              Text("${row['travel']} min"),
            ],
        ],
        empty: unassigned.isEmpty
            ? 'No cleaning schedules are due.'
            : 'No assignments fit this date.',
      ),
      if (unassigned.isNotEmpty) ...[
        const SizedBox(height: 16),
        const AdminHeading('Unassigned tasks'),
        AdminTable(
          ['Task', 'Space', 'Reason'],
          [
            for (final row in unassigned)
              [
                adminCell(row['title']),
                adminCell(row['path']),
                adminCell(row['reason']),
              ],
          ],
          empty: 'All tasks were assigned.',
        ),
      ],
    ];
  }
}
