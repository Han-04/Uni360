import 'package:flutter/material.dart';

import '../../core/theme/neomorphic_theme.dart';
import '../../core/utils/formatters.dart';
import '../preventive/data/assigned_work_repository.dart' show malaysiaTime;

String attendanceTime(BuildContext context, DateTime time) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(malaysiaTime(time)),
      alwaysUse24HourFormat: false,
    );

class AttendanceRateRing extends StatelessWidget {
  const AttendanceRateRing({
    super.key,
    required this.attended,
    required this.scheduled,
    required this.palette,
  });

  final int? attended, scheduled;
  final NeomorphicPalette palette;

  @override
  Widget build(BuildContext context) {
    final total = scheduled ?? 0;
    final present = attended ?? 0;
    final ratio = total == 0 ? null : present / total;
    final percent = total == 0 ? '—' : '${present * 100 ~/ total}%';
    final color = switch (ratio) {
      null => palette.muted,
      >= .95 =>
        palette.dark ? const Color(0xFF70DEA2) : const Color(0xFF23824D),
      >= .80 =>
        palette.dark ? const Color(0xFFFFD365) : const Color(0xFF987000),
      _ => palette.dark ? const Color(0xFFFF9898) : const Color(0xFFB43132),
    };
    return Semantics(
      label: 'Attendance',
      value: ratio == null ? 'No percentage available' : percent,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 64,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: CircularProgressIndicator(
                value: ratio ?? 0,
                color: color,
                backgroundColor: palette.muted.withValues(alpha: .24),
                strokeWidth: 5,
                strokeCap: StrokeCap.round,
              ),
            ),
            Text(
              percent,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class WorkerAttendanceMonth extends StatelessWidget {
  const WorkerAttendanceMonth({
    super.key,
    required this.month,
    required this.attended,
    required this.scheduled,
    required this.days,
    this.darkAppearance,
  });

  final DateTime month;
  final int? attended, scheduled;
  final List<Map<String, dynamic>> days;
  final ValueNotifier<bool>? darkAppearance;

  @override
  Widget build(BuildContext context) => NeomorphicPage(
    title: MaterialLocalizations.of(context).formatMonthYear(month),
    darkAppearance: darkAppearance,
    builder: (context, palette) => ListView(
      padding: const EdgeInsets.all(18),
      children: [
        NeomorphicPanel(
          palette: palette,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Status meaning',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        for (final status in _DayStatus.values)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              status.badge(announce: false),
                              const SizedBox(width: 5),
                              Text(status.label),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AttendanceRateRing(
                attended: attended,
                scheduled: scheduled,
                palette: palette,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.only(bottom: 6, left: 2),
          child: Text('Malaysia time', style: TextStyle(color: palette.muted)),
        ),
        NeomorphicPanel(
          palette: palette,
          padding: EdgeInsets.zero,
          child: days.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: Text('No attendance records this month.'),
                )
              : _table(context, palette),
        ),
      ],
    ),
  );

  Widget _table(BuildContext context, NeomorphicPalette palette) {
    final heading = Theme.of(context).textTheme.labelLarge
        ?.copyWith(fontWeight: FontWeight.w700);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(2),
          1: FlexColumnWidth(3),
          2: IntrinsicColumnWidth(),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(
          horizontalInside: BorderSide(
            color: palette.muted.withValues(alpha: .20),
          ),
        ),
        children: [
          TableRow(
            decoration: BoxDecoration(
              color: palette.link.withValues(alpha: .14),
            ),
            children: [
              _cell(Text('Date', style: heading)),
              _cell(Text('Time', style: heading)),
              _cell(Text('Status', style: heading)),
            ],
          ),
          for (final day in days)
            TableRow(
              children: [
                _cell(
                  Text(dateLabel(DateTime.parse(day['work_day'] as String))),
                ),
                _cell(_times(context, day)),
                _cell(
                  Center(
                    child: _DayStatus.values
                        .byName(day['status'] as String)
                        .badge(),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _times(BuildContext context, Map<String, dynamic> day) {
    final inTime = DateTime.tryParse(day['clock_in']?.toString() ?? '');
    final outTime = DateTime.tryParse(day['clock_out']?.toString() ?? '');
    if (inTime == null) return const Text('—');
    final start = attendanceTime(context, inTime);
    final end = outTime == null ? '—' : attendanceTime(context, outTime);
    return Semantics(
      label: 'Clock in $start, clock out ${outTime == null ? 'pending' : end}',
      excludeSemantics: true,
      child: Text('$start – $end'),
    );
  }

  Widget _cell(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
    child: child,
  );
}

enum _DayStatus {
  present('P', 'Present', Color(0xFF23824D)),
  absent('A', 'Absent', Color(0xFFB43132)),
  leave('L', 'Leave', Color(0xFFFFD365));

  const _DayStatus(this.code, this.label, this.color);

  final String code, label;
  final Color color;

  Widget badge({bool announce = true}) => Semantics(
    label: announce ? label : null,
    excludeSemantics: true,
    child: Container(
      alignment: Alignment.center,
      width: 23,
      height: 23,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        code,
        style: TextStyle(
          color: this == leave ? const Color(0xFF332600) : Colors.white,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
