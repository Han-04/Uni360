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

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) => NeomorphicPage(
    title: MaterialLocalizations.of(context).formatMonthYear(month),
    darkAppearance: darkAppearance,
    builder: (context, palette) {
      final dark = palette.dark;
      final innerBg = dark
          ? Colors.white.withValues(alpha: 0.06)
          : Colors.white.withValues(alpha: 0.56);
      final innerBorder = dark
          ? Colors.white.withValues(alpha: 0.1)
          : Colors.white.withValues(alpha: 0.85);
      final totalScheduled = scheduled ?? 0;
      final totalAttended = attended ?? 0;
      final counts = <String, int>{
        for (final status in _DayStatus.values) status.name: 0,
      };
      for (final day in days) {
        final key = day['status'] as String?;
        if (key != null && counts.containsKey(key)) {
          counts[key] = counts[key]! + 1;
        }
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          // Top Summary & Status Meaning Card (keeps NeomorphicPanel card background)
          NeomorphicPanel(
            palette: palette,
            prominent: true,
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'MONTHLY OVERVIEW',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Status meaning',
                            style: TextStyle(
                              color: palette.ink,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            totalScheduled == 0
                                ? 'No scheduled days counted'
                                : '$totalAttended of $totalScheduled scheduled ${totalScheduled == 1 ? 'day' : 'days'} attended',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    AttendanceRateRing(
                      attended: attended,
                      scheduled: scheduled,
                      palette: palette,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Divider(
                  height: 1,
                  color: palette.muted.withValues(alpha: dark ? 0.2 : 0.16),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (var i = 0; i < _DayStatus.values.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: _statusSummaryTile(
                          status: _DayStatus.values[i],
                          count: counts[_DayStatus.values[i].name] ?? 0,
                          palette: palette,
                          innerBg: innerBg,
                          innerBorder: innerBorder,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Section header
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Row(
              children: [
                Icon(
                  Icons.calendar_month_rounded,
                  size: 17,
                  color: palette.link,
                ),
                const SizedBox(width: 7),
                Text(
                  'Daily records',
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: palette.link.withValues(alpha: dark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${days.length}',
                    style: TextStyle(
                      color: palette.link,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.schedule_rounded,
                  size: 14,
                  color: palette.muted,
                ),
                const SizedBox(width: 4),
                Text(
                  'Malaysia time',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          // Daily Log Card (keeps NeomorphicPanel card background)
          NeomorphicPanel(
            palette: palette,
            padding: EdgeInsets.zero,
            child: days.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 34,
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: palette.link.withValues(
                              alpha: dark ? 0.2 : 0.12,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.event_available_outlined,
                            size: 26,
                            color: palette.link,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No attendance records this month.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.ink,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Clock-ins, absences, and approved leave days will be logged here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  )
                : _logList(context, palette),
          ),
        ],
      );
    },
  );

  Widget _statusSummaryTile({
    required _DayStatus status,
    required int count,
    required NeomorphicPalette palette,
    required Color innerBg,
    required Color innerBorder,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    decoration: BoxDecoration(
      color: innerBg,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: innerBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            status.badge(announce: false, size: 22),
            const Spacer(),
            Text(
              '$count',
              style: TextStyle(
                color: palette.ink,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Text(
          status.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.muted,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );

  Widget _logList(BuildContext context, NeomorphicPalette palette) {
    final dark = palette.dark;
    final headerBg = palette.link.withValues(alpha: dark ? 0.16 : 0.1);
    final dividerColor = palette.muted.withValues(alpha: dark ? 0.2 : 0.16);
    final headerStyle = TextStyle(
      color: palette.muted,
      fontSize: 11,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.7,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Column(
        children: [
          Container(
            color: headerBg,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                Expanded(child: Text('DATE & SHIFT TIME', style: headerStyle)),
                Text('STATUS', style: headerStyle),
              ],
            ),
          ),
          for (var i = 0; i < days.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: dividerColor),
            _dayRow(context, palette, days[i]),
          ],
        ],
      ),
    );
  }

  Widget _dayRow(
    BuildContext context,
    NeomorphicPalette palette,
    Map<String, dynamic> day,
  ) {
    final dark = palette.dark;
    final workDate = DateTime.parse(day['work_day'] as String);
    final status = _DayStatus.values.byName(day['status'] as String);
    final weekday = _weekdays[workDate.weekday - 1];
    final dayNumber = workDate.day.toString().padLeft(2, '0');
    final inTime = DateTime.tryParse(day['clock_in']?.toString() ?? '');
    final outTime = DateTime.tryParse(day['clock_out']?.toString() ?? '');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          // Calendar day tile
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: status.color.withValues(alpha: dark ? 0.18 : 0.12),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: status.color.withValues(alpha: dark ? 0.36 : 0.26),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  dayNumber,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  weekday.toUpperCase(),
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    height: 1.05,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          // Date + Clock-in/out times
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dateLabel(workDate),
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      inTime == null
                          ? Icons.remove_circle_outline_rounded
                          : (outTime == null
                                ? Icons.timelapse_rounded
                                : Icons.access_time_rounded),
                      size: 13.5,
                      color: inTime != null && outTime == null
                          ? (dark
                                ? const Color(0xFFFCD34D)
                                : const Color(0xFFB45309))
                          : palette.muted,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: _times(
                        context,
                        day,
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),

          // Status badge
          status.badge(size: 28),
        ],
      ),
    );
  }

  Widget _times(
    BuildContext context,
    Map<String, dynamic> day, {
    TextStyle? style,
  }) {
    final inTime = DateTime.tryParse(day['clock_in']?.toString() ?? '');
    final outTime = DateTime.tryParse(day['clock_out']?.toString() ?? '');
    if (inTime == null) return Text('—', style: style);
    final start = attendanceTime(context, inTime);
    final end = outTime == null ? '—' : attendanceTime(context, outTime);
    return Semantics(
      label: 'Clock in $start, clock out ${outTime == null ? 'pending' : end}',
      excludeSemantics: true,
      child: Text(
        '$start – $end',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
  }
}

enum _DayStatus {
  present('P', 'Present', Color(0xFF23824D)),
  absent('A', 'Absent', Color(0xFFB43132)),
  leave('L', 'Leave', Color(0xFFFFD365));

  const _DayStatus(this.code, this.label, this.color);

  final String code, label;
  final Color color;

  Widget badge({bool announce = true, double size = 24}) => Semantics(
    label: announce ? label : null,
    excludeSemantics: true,
    child: Container(
      alignment: Alignment.center,
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size >= 26 ? 8 : 6),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.28),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        code,
        style: TextStyle(
          color: this == leave ? const Color(0xFF332600) : Colors.white,
          fontSize: size >= 26 ? 13 : 11.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}
