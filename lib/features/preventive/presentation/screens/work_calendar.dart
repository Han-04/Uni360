import 'package:flutter/material.dart';

import '../../../../core/theme/neomorphic_theme.dart';
import '../../../../core/widgets/worker_calendar_dialog.dart';
import '../../data/assigned_work_repository.dart';

class WorkCalendar extends StatelessWidget {
  const WorkCalendar({
    super.key,
    required this.selected,
    required this.orders,
    required this.palette,
  });

  final DateTime? selected;
  final Future<List<AssignedWork>> orders;
  final NeomorphicPalette palette;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<AssignedWork>>(
    future: orders,
    builder: (context, snapshot) {
      final overdueColor = palette.dark
          ? const Color(0xFFFFA6AE)
          : const Color(0xFFB12D38);
      final dates = <DateTime, bool>{};
      for (final order in snapshot.data ?? const <AssignedWork>[]) {
        final day = DateUtils.dateOnly(order.starts);
        dates[day] =
            dates[day] == true ||
            order.displayStatus == AssignedWorkStatus.overdue;
      }
      return WorkerCalendarDialog(
        title: 'Task calendar',
        today: malaysiaToday(),
        selected: selected,
        firstDate: DateTime(1),
        lastDate: DateTime(9999, 12, 31),
        palette: palette,
        markers: {
          for (final entry in dates.entries)
            entry.key: (
              color: entry.value
                  ? (DateUtils.isSameDay(entry.key, selected)
                        ? const Color(0xFFFFA6AE)
                        : overdueColor)
                  : DateUtils.isSameDay(entry.key, selected)
                  ? Colors.white
                  : palette.link,
              label: entry.value ? 'Overdue tasks' : 'Has tasks',
            ),
        },
        footer: switch (snapshot.connectionState) {
          ConnectionState.waiting => const LinearProgressIndicator(
            semanticsLabel: 'Loading task markers',
          ),
          _ when snapshot.hasError => Text(
            'Task markers are unavailable.',
            style: TextStyle(color: palette.muted),
          ),
          _ => Wrap(
            alignment: WrapAlignment.center,
            spacing: 16,
            runSpacing: 6,
            children: [
              for (final (label, color) in [
                ('Tasks', palette.link),
                ('Overdue', overdueColor),
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 8, color: color),
                    const SizedBox(width: 6),
                    Text(label),
                  ],
                ),
            ],
          ),
        },
      );
    },
  );
}
