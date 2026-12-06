import 'package:flutter/material.dart';

import 'admin_data.dart';
import 'admin_widgets.dart';

const _shiftLabels = {
  '0': 'Overnight · 12:00 AM–8:00 AM',
  '8': 'Day · 8:00 AM–4:00 PM',
  '16': 'Evening · 4:00 PM–12:00 AM',
};
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class AdminFixedPatrol extends StatefulWidget {
  const AdminFixedPatrol({super.key, required this.data, required this.back});

  final AdminData data;
  final VoidCallback back;

  @override
  State<AdminFixedPatrol> createState() => _AdminFixedPatrolState();
}

class _AdminFixedPatrolState extends State<AdminFixedPatrol> {
  late var summary = load();
  List<AdminRow>? editedRoute;
  bool? editedEnabled;
  bool busy = false;
  String? error;
  String search = '';
  int page = 0;
  Future<ScheduleLocationPage>? locations;
  String? selectedDate;
  String? selectedWeek;

  Future<AdminRow> load() => widget.data.fixedPatrolSummary(selectedWeek);

  void refresh() {
    setState(() {
      summary = load();
    });
  }

  void searchLocations(String query, [int next = 0]) {
    setState(() {
      search = query;
      page = next;
      locations = widget.data.scheduleLocations(
        search: query,
        building: '',
        toiletsOnly: false,
        page: next,
        topLevelOnly: query.isEmpty,
      );
    });
  }

  Future<void> save(List<AdminRow> route, bool enabled) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.data.client.rpc<void>(
        'save_fixed_patrol_route',
        params: {
          'checkpoint_ids': route.map((row) => row['id']).toList(),
          'publish_enabled': enabled,
        },
      );
      if (!mounted) return;
      setState(() {
        editedRoute = null;
        editedEnabled = null;
        summary = load();
      });
      adminMessage(context, 'Fixed patrol route saved.');
    } catch (e) {
      if (mounted) setState(() => error = adminError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editGuard(AdminRow guard) async {
    final changed = await adminForm(
      context,
      'Repeating shifts for ${guard['name']}',
      {
        'shift': guard['shift_hour']?.toString() ?? '0',
        'days': guard['weekdays'],
      },
      (values, refresh) {
        final days = values['days'] as int;
        final count = [
          for (var i = 0; i < 7; i++)
            if ((days & (1 << i)) != 0) i,
        ].length;
        return [
          adminSelect(values, 'shift', 'Shift', _shiftLabels, refresh),
          Wrap(
            spacing: 6,
            children: [
              for (var i = 0; i < 7; i++)
                FilterChip(
                  label: Text(_weekdays[i]),
                  selected: (days & (1 << i)) != 0,
                  onSelected: (days & (1 << i)) != 0 || count < 5
                      ? (_) {
                          values['days'] = days ^ (1 << i);
                          refresh();
                        }
                      : null,
                ),
            ],
          ),
          Text('${count * 7} of 35 working hours per week'),
        ];
      },
      (values) => widget.data.client.rpc<void>(
        'save_fixed_patrol_roster',
        params: {
          'target_worker': guard['id'],
          'start_hour': int.parse(values['shift'] as String),
          'workdays': values['days'],
        },
      ),
      action: 'Save shifts',
    );
    if (changed && mounted) refresh();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      adminBackAction('Auto Schedule Task', widget.back),
      AdminHeading(
        'Fixed Security Patrol',
        subtitle: 'Hourly patrols. Publishes Sunday at 8:00 AM Malaysia time.',
        actions: [
          AdminCommandButton(
            label: 'Refresh',
            icon: Icons.refresh,
            onPressed: refresh,
          ),
        ],
      ),
      const SizedBox(height: 16),
      AdminLoad(summary, details, retry: refresh),
    ],
  );

  Widget details(AdminRow data) {
    final route = editedRoute ?? adminRows(data['checkpoints']);
    final enabled = editedEnabled ?? data['enabled'] == true;
    final guards = adminRows(data['guards']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        publishedRounds(data),
        const SizedBox(height: 20),
        AdminHeading(
          'Ordered route checkpoints',
          subtitle: 'Each patrol round reserves 60 minutes.',
          actions: [
            AdminCommandButton(
              label: 'Use campus map suggestion',
              onPressed: busy
                  ? null
                  : () => setState(() {
                      editedRoute = adminRows(data['suggested_checkpoints']);
                    }),
            ),
            AdminCommandButton(
              label: 'Save route',
              onPressed: route.isEmpty || busy
                  ? null
                  : () => save(route, enabled),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Enable automatic publishing'),
          value: enabled,
          onChanged: busy
              ? null
              : (value) => setState(() => editedEnabled = value),
        ),
        if (busy) const LinearProgressIndicator(),
        if (error case final message?)
          Text(
            message,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        AdminTable(
          const ['Order', 'Checkpoint', 'Actions'],
          [
            for (final (index, row) in route.indexed)
              [
                Text('${index + 1}'),
                adminCell(
                  row['active'] == false
                      ? "${row['path']} (inactive)"
                      : row['path'],
                ),
                Wrap(
                  children: [
                    IconButton(
                      tooltip: 'Move up',
                      onPressed: index == 0 || busy
                          ? null
                          : () => move(route, index, index - 1),
                      icon: const Icon(Icons.arrow_upward),
                    ),
                    IconButton(
                      tooltip: 'Move down',
                      onPressed: index + 1 == route.length || busy
                          ? null
                          : () => move(route, index, index + 1),
                      icon: const Icon(Icons.arrow_downward),
                    ),
                    IconButton(
                      tooltip: 'Remove checkpoint',
                      onPressed: busy
                          ? null
                          : () => setState(
                              () => editedRoute = [...route]..removeAt(index),
                            ),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ],
          ],
          empty: 'Choose the ordered checkpoints for this route.',
          darkHeading: true,
        ),
        AdminSearch('Find a checkpoint by location', searchLocations),
        if (locations case final results?)
          AdminLoad(
            results,
            (result) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AdminTable(
                  const ['Location', 'Actions'],
                  [
                    for (final row in result.rows)
                      [
                        adminCell(row['path']),
                        AdminCommandButton(
                          label: 'Add checkpoint',
                          onPressed:
                              busy ||
                                  route.any((item) => item['id'] == row['id'])
                              ? null
                              : () => setState(
                                  () => editedRoute = [...route, row],
                                ),
                        ),
                      ],
                  ],
                  empty: 'No matching locations.',
                  darkHeading: true,
                ),
                AdminPager(
                  page: page,
                  next: (page + 1) * 50 < result.total,
                  change: (next) => searchLocations(search, next),
                ),
              ],
            ),
            retry: () => searchLocations(search, page),
          ),
        const SizedBox(height: 20),
        const AdminHeading('Repeating guard shifts'),
        AdminTable(
          const ['Guard', 'Shift', 'Workdays', 'Weekly hours', 'Actions'],
          [
            for (final row in guards)
              [
                adminCell(row['name']),
                adminCell(_shiftLabels[row['shift_hour']?.toString()]),
                adminCell(workdays(row).join(', ')),
                Text('${workdays(row).length * 7}'),
                AdminCommandButton.edit(onPressed: () => editGuard(row)),
              ],
          ],
          empty:
              'No active guards are eligible for the Security Patrol template.',
          darkHeading: true,
        ),
      ],
    );
  }

  void move(List<AdminRow> route, int from, int to) {
    final next = [...route];
    next.insert(to, next.removeAt(from));
    setState(() => editedRoute = next);
  }

  List<String> workdays(AdminRow guard) => [
    for (var i = 0; i < 7; i++)
      if (((guard['weekdays'] as int) & (1 << i)) != 0) _weekdays[i],
  ];

  Widget publishedRounds(AdminRow data) {
    final rows = adminRows(data['rounds']);
    if (rows.isEmpty) {
      return const Text('No fixed patrol week has been published yet.');
    }
    final days = rows
        .map((row) => isoDate(adminDay(row['starts']!)))
        .toSet()
        .toList();
    final selected = days.contains(selectedDate) ? selectedDate! : days.first;
    final uncovered = rows.where((row) => row['reason'] != null).length;
    final weeks = (data['weeks'] as List? ?? const []).cast<String>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AdminHeading(
          'Weekly patrol assignments',
          subtitle:
              'Week of ${data['week']} · ${rows.length - uncovered} covered · $uncovered need attention',
        ),
        if (weeks.length > 1)
          DropdownButton<String>(
            value: data['week'] as String?,
            items: [
              for (final week in weeks)
                DropdownMenuItem(value: week, child: Text('Week of $week')),
            ],
            onChanged: (week) {
              setState(() {
                selectedWeek = week;
                selectedDate = null;
                summary = load();
              });
            },
          ),
        if (uncovered > 0)
          Text(
            'Review the rounds marked as needing coverage.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final day in days)
              ChoiceChip(
                label: Text(
                  MaterialLocalizations.of(context)
                      .formatMediumDate(DateTime.parse(day)),
                ),
                selected: day == selected,
                onSelected: (_) => setState(() => selectedDate = day),
              ),
          ],
        ),
        AdminTable(
          const ['Round starts', 'Guard', 'Coverage'],
          [
            for (final row in rows)
              if (isoDate(adminDay(row['starts']!)) == selected)
                [
                  Text(malaysiaClock(row['starts']!)),
                  adminCell(row['worker']),
                  adminCell(row['reason'] ?? 'Covered'),
                ],
          ],
          empty: 'No rounds for this date.',
          darkHeading: true,
        ),
      ],
    );
  }
}
