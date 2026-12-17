import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';

import 'admin_data.dart';
import 'admin_day_timetable.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
import 'admin_widgets.dart';
import 'admin_worker_attendance.dart';

class AdminAvailability extends StatefulWidget {
  const AdminAvailability({
    super.key,
    required this.data,
    required this.workerId,
    required this.workerName,
  });
  final AdminData data;
  final String workerId;
  final String workerName;

  @override
  State<AdminAvailability> createState() => _AdminAvailabilityState();
}

class _AdminAvailabilityState extends State<AdminAvailability> {
  static const _noAssignedTasksMessage = 'No assigned task for this date';

  AdminData get data => widget.data;
  String get workerId => widget.workerId;
  late DateTime month = DateTime.utc(adminToday().year, adminToday().month);
  late DateTime performanceMonth = DateTime.utc(
    adminToday().year,
    adminToday().month,
  );
  DateTime? day;
  late var listing = load();
  late var performance = loadPerformance();
  late var monthlyScore = data.workerMonthlyPerformance(
    workerId,
    performanceMonth,
  );
  Future<List<AdminRow>>? tasks;

  Future<List<AdminRow>> load() async {
    final first = month;
    final end = DateTime.utc(first.year, first.month + 1);
    final results = await Future.wait<List<AdminRow>>([
      data
          .table('worker_availability')
          .select(
            'availability_id,availability,shift_start,shift_end,availability_status,leave_status',
          )
          .eq('worker_id', workerId)
          .lt('shift_start', midnight(end))
          .gt('shift_end', midnight(first))
          .order('shift_start', ascending: true),
      if (end.isAfter(adminToday()))
        data.plannedWorkerAvailability(workerId, first, end),
    ]);
    return results.expand((rows) => rows).toList()..sort(
      (a, b) => DateTime.parse(
        a['shift_start'] as String,
      ).compareTo(DateTime.parse(b['shift_start'] as String)),
    );
  }

  Future<List<AdminRow>> loadTasks(DateTime date) => data
      .table('preventive_work_order')
      .select(
        '$orderFields,review_note,preventive_work_completion(work_order_id,actual_minutes)',
      )
      .eq('worker_id', workerId)
      .isFilter('cancelled_at', null)
      .gt('due_at', midnight(date))
      .lt('scheduled_for', midnight(date.add(const Duration(days: 1))))
      .order('scheduled_for', ascending: true);

  Future<List<AdminRow>> loadPerformance() => data.all(
    data
        .table('preventive_work_completion')
        .select('work_order_id,completed_at,actual_minutes')
        .eq('worker_id', workerId)
        .gte('completed_at', midnight(performanceMonth))
        .lt(
          'completed_at',
          midnight(
            DateTime.utc(performanceMonth.year, performanceMonth.month + 1),
          ),
        ),
    'completed_at',
    'work_order_id',
  );

  void showDay(DateTime date) => setState(() {
    day = date;
    tasks = loadTasks(date);
  });

  void move(int months) => setState(() {
    month = DateTime.utc(month.year, month.month + months);
    day = null;
    tasks = null;
    listing = load();
  });

  List<AdminRow> dayRows(DateTime date, List<AdminRow> records) {
    final start = DateTime.parse(midnight(date));
    final end = start.add(const Duration(days: 1));
    return [
      for (final row in records)
        if (DateTime.parse(row['shift_start'] as String).isBefore(end) &&
            DateTime.parse(row['shift_end'] as String).isAfter(start))
          row,
    ];
  }

  bool onLeave(DateTime date, List<AdminRow> records) =>
      dayRows(date, records).any(
        (row) =>
            row['leave_status']?.toString().trim().toLowerCase() == 'approved',
      );

  bool isAvailable(DateTime date, List<AdminRow> rows) {
    final savedOrPlanned = dayRows(date, rows);
    if (date.isBefore(adminToday())) {
      return savedOrPlanned.any(
        (row) => row['availability_status'] == 'available',
      );
    }

    final startOfDay = DateTime.parse(midnight(date));
    final endOfDay = startOfDay.add(const Duration(days: 1));
    final blocked = savedOrPlanned.where(
      (row) =>
          row['availability_status']?.toString().trim().toLowerCase() ==
          'unavailable',
    );
    for (final row in savedOrPlanned) {
      final status = row['availability_status']
          ?.toString()
          .trim()
          .toLowerCase();
      final leaveStatus = row['leave_status']?.toString().trim().toLowerCase();
      if (status != 'available' ||
          (leaveStatus != 'none' && leaveStatus != 'rejected')) {
        continue;
      }

      final starts = DateTime.parse(row['shift_start'] as String);
      final ends = DateTime.parse(row['shift_end'] as String);
      var cursor = starts.isBefore(startOfDay) ? startOfDay : starts;
      final end = ends.isAfter(endOfDay) ? endOfDay : ends;
      for (final block in blocked) {
        final blockStart = DateTime.parse(block['shift_start'] as String);
        final blockEnd = DateTime.parse(block['shift_end'] as String);
        if (blockStart.isAfter(cursor)) break;
        if (blockEnd.isAfter(cursor)) cursor = blockEnd;
      }
      if (cursor.isBefore(end)) return true;
    }
    return false;
  }

  Widget calendar(List<AdminRow> rows) {
    final count = DateTime.utc(month.year, month.month + 1, 0).day;
    return Container(
      width: 500,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ModernAdminPalette.canvas,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ModernAdminPalette.border),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: () => move(-1),
                icon: const Icon(Icons.chevron_left_rounded),
                tooltip: 'Previous month',
              ),
              Text(
                MaterialLocalizations.of(context).formatMonthYear(month),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: ModernAdminPalette.ink,
                ),
              ),
              IconButton(
                onPressed: () => move(1),
                icon: const Icon(Icons.chevron_right_rounded),
                tooltip: 'Next month',
              ),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, size) {
              final width = size.maxWidth / 7;
              return Wrap(
                children: [
                  for (final name in const [
                    'Mon',
                    'Tue',
                    'Wed',
                    'Thu',
                    'Fri',
                    'Sat',
                    'Sun',
                  ])
                    SizedBox(
                      width: width,
                      height: 30,
                      child: Center(
                        child: Text(
                          name,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ),
                    ),
                  for (var index = 1; index < month.weekday; index++)
                    SizedBox(width: width, height: 44),
                  for (var index = 1; index <= count; index++)
                    dateButton(
                      DateTime.utc(month.year, month.month, index),
                      rows,
                      width,
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              _LegendDot(
                color: ModernAdminPalette.emerald,
                bg: ModernAdminPalette.emeraldSoft,
                label: 'Available',
              ),
              _LegendDot(
                color: ModernAdminPalette.amber,
                bg: ModernAdminPalette.amberSoft,
                label: 'Approved leave',
              ),
              _LegendDot(
                color: ModernAdminPalette.indigo,
                bg: ModernAdminPalette.indigoSoft,
                label: 'Selected date',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget dateButton(DateTime date, List<AdminRow> rows, double width) {
    final leave = onLeave(date, rows);
    final available = !leave && isAvailable(date, rows);
    final isSelected = day == date;
    final label = MaterialLocalizations.of(context).formatFullDate(date);

    final bg = isSelected
        ? ModernAdminPalette.indigo
        : leave
        ? ModernAdminPalette.amberSoft
        : available
        ? ModernAdminPalette.emeraldSoft
        : Colors.transparent;
    final fg = isSelected
        ? Colors.white
        : leave
        ? ModernAdminPalette.amberDark
        : available
        ? ModernAdminPalette.emeraldDark
        : ModernAdminPalette.inkSecondary;
    final border = isSelected
        ? ModernAdminPalette.indigo
        : leave
        ? ModernAdminPalette.amberBorder
        : available
        ? ModernAdminPalette.emeraldBorder
        : Colors.transparent;

    return SizedBox(
      width: width,
      height: 44,
      child: Padding(
        padding: const EdgeInsets.all(2.5),
        child: Tooltip(
          message:
              '$label${leave
                  ? " · Approved leave"
                  : available
                  ? " · Available"
                  : ""}',
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => showDay(date),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: border),
              ),
              child: Text(
                '${date.day}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected || available || leave
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: fg,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget timestamp(
    AdminRow values,
    String key,
    String label,
    VoidCallback refresh,
  ) {
    final current = values[key] as DateTime;
    final date = DateTime.utc(current.year, current.month, current.day);
    final time = TimeOfDay.fromDateTime(current);
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        OutlinedButton(
          onPressed: () async {
            final selected = await pickAdminDate(context, date);
            if (selected != null) {
              values[key] = DateTime.utc(
                selected.year,
                selected.month,
                selected.day,
                time.hour,
                time.minute,
              );
              refresh();
            }
          },
          child: Text(isoDate(current)),
        ),
        OutlinedButton(
          onPressed: () async {
            final selected = await showTimePicker(
              context: context,
              initialTime: time,
              builder: (context, child) => Theme(
                data: Theme.of(context).copyWith(
                  timePickerTheme: TimePickerTheme.of(
                    context,
                  ).copyWith(cancelButtonStyle: AdminCommandButton.pickerStyle),
                ),
                child: child!,
              ),
            );
            if (selected != null) {
              values[key] = DateTime.utc(
                current.year,
                current.month,
                current.day,
                selected.hour,
                selected.minute,
              );
              refresh();
            }
          },
          child: Text(timeLabel(current)),
        ),
      ],
    );
  }

  Future<void> workedTime(AdminRow row, AdminRow completion) async {
    final saved = await adminForm(
      context,
      'Record worked time',
      {'minutes': completion['actual_minutes']},
      (values, _) => [
        adminText(
          values,
          'minutes',
          'Minutes worked',
          required: true,
          minimumNumber: 1,
          maximumNumber: 1440,
        ),
      ],
      (values) => data.write(
        data
            .table('preventive_work_completion')
            .update({'actual_minutes': int.parse(fieldText(values, 'minutes'))})
            .eq('work_order_id', row['id']),
        'work_order_id',
      ),
    );
    if (saved && mounted) {
      movePerformance(0);
      if (day != null) showDay(day!);
    }
  }

  void movePerformance(int offset) => setState(() {
    performanceMonth = DateTime.utc(
      performanceMonth.year,
      performanceMonth.month + offset,
    );
    performance = loadPerformance();
    monthlyScore = data.workerMonthlyPerformance(workerId, performanceMonth);
  });

  Widget scoreSummary(AdminRow row) {
    final score = row['score'] as int;
    final penalties = adminRows(row['penalties']);
    final deductions = adminRows(row['deductions']);
    final (accent, soft, dark) = score >= 80
        ? (
            ModernAdminPalette.emerald,
            ModernAdminPalette.emeraldSoft,
            ModernAdminPalette.emeraldDark,
          )
        : score >= 60
        ? (
            ModernAdminPalette.amber,
            ModernAdminPalette.amberSoft,
            ModernAdminPalette.amberDark,
          )
        : (
            ModernAdminPalette.rose,
            ModernAdminPalette.roseSoft,
            ModernAdminPalette.roseDark,
          );

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$score',
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                  color: accent,
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 5, left: 4),
                child: Text(
                  '/ 100',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  score >= 80
                      ? 'Strong performance'
                      : score >= 60
                      ? 'Needs review'
                      : 'At risk',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: dark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: (score / 100).clamp(0.0, 1.0),
              minHeight: 10,
              backgroundColor: ModernAdminPalette.subtle,
              valueColor: AlwaysStoppedAnimation(accent),
              semanticsLabel: 'Monthly performance score',
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _DeductionPill(
                label: 'Overdue tasks',
                count: '${row['late']}',
                deduction: '−5 each',
                hasPenalty: (row['late'] as int? ?? 0) > 0,
              ),
              _DeductionPill(
                label: 'Absences',
                count: '${row['absences']}',
                deduction: '−5 each',
                hasPenalty: (row['absences'] as int? ?? 0) > 0,
              ),
              _DeductionPill(
                label: 'Late clock-ins (≤1h)',
                count: '${row['late_clock_ins']}',
                deduction: '−2 each',
                hasPenalty: (row['late_clock_ins'] as int? ?? 0) > 0,
              ),
              _DeductionPill(
                label: 'Attitude penalties',
                count: '${row['attitude_penalties']}',
                deduction: '−2 each',
                hasPenalty: (row['attitude_penalties'] as int? ?? 0) > 0,
              ),
            ],
          ),
          if (deductions.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Divider(height: 1, color: ModernAdminPalette.border),
            const SizedBox(height: 14),
            Row(
              children: [
                const Text(
                  'DEDUCTION BREAKDOWN',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${deductions.length}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: ModernAdminPalette.roseDark,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final item in deductions) _buildDeductionRow(item),
          ] else if (penalties.isEmpty) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: ModernAdminPalette.emeraldSoft,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: ModernAdminPalette.emeraldBorder),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                    color: ModernAdminPalette.emerald,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'No performance deductions recorded for this month.',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ModernAdminPalette.emeraldDark,
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            const SizedBox(height: 18),
            const Divider(height: 1, color: ModernAdminPalette.border),
            const SizedBox(height: 14),
            const Text(
              'RECORDED ATTITUDE PENALTIES',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: ModernAdminPalette.inkMuted,
              ),
            ),
            const SizedBox(height: 10),
            for (final penalty in penalties)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.roseSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: ModernAdminPalette.roseBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            penalty['reason'] as String,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.roseDark,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            "${penalty['task']} · ${malaysiaStamp(penalty['recorded_at'])}",
                            style: const TextStyle(
                              fontSize: 12,
                              color: ModernAdminPalette.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.rose,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        '−2',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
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
  }

  Widget _buildDeductionRow(AdminRow item) {
    final kind = (item['kind'] ?? '').toString().toLowerCase();
    final label = (item['label'] ?? '').toString().trim();
    final detail = (item['detail'] ?? '').toString().trim();
    final points = (item['points'] as num?)?.toInt() ?? 0;
    final isAmber = kind == 'late_clock_in';
    final bg = isAmber
        ? ModernAdminPalette.amberSoft
        : ModernAdminPalette.roseSoft;
    final border = isAmber
        ? ModernAdminPalette.amberBorder
        : ModernAdminPalette.roseBorder;
    final fg = isAmber
        ? ModernAdminPalette.amberDark
        : ModernAdminPalette.roseDark;
    final badgeBg = isAmber
        ? ModernAdminPalette.amber
        : ModernAdminPalette.rose;
    final icon = switch (kind) {
      'absence' => Icons.event_busy_rounded,
      'overdue' => Icons.schedule_rounded,
      'late_clock_in' => Icons.access_time_rounded,
      _ => Icons.report_problem_outlined,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.isEmpty ? 'Performance deduction' : label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
                if (detail.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: const TextStyle(
                      fontSize: 12,
                      color: ModernAdminPalette.inkSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              points < 0 ? '−${points.abs()}' : '$points',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget performanceSummary(List<AdminRow> completed) {
    final recorded = completed
        .map((row) => row['actual_minutes'])
        .whereType<int>();
    final minutes = recorded.fold(0, (total, value) => total + value);
    final worked = minutes < 60
        ? '$minutes min'
        : '${minutes ~/ 60} h ${minutes % 60} min';
    final missing = completed.length - recorded.length;

    return Container(
      decoration: const BoxDecoration(
        color: ModernAdminPalette.canvas,
        border: Border(top: BorderSide(color: ModernAdminPalette.border)),
      ),
      padding: const EdgeInsets.all(18),
      child: Wrap(
        spacing: 14,
        runSpacing: 12,
        children: [
          _PerfStatBox(
            icon: Icons.check_circle_outline_rounded,
            iconColor: ModernAdminPalette.emerald,
            iconBg: ModernAdminPalette.emeraldSoft,
            label: 'Completed tasks',
            value: '${completed.length}',
          ),
          _PerfStatBox(
            icon: Icons.timer_outlined,
            iconColor: ModernAdminPalette.indigo,
            iconBg: ModernAdminPalette.indigoSoft,
            label: 'Recorded worked time',
            value: worked,
          ),
          _PerfStatBox(
            icon: Icons.pending_actions_outlined,
            iconColor: missing > 0
                ? ModernAdminPalette.amber
                : ModernAdminPalette.inkMuted,
            iconBg: missing > 0
                ? ModernAdminPalette.amberSoft
                : ModernAdminPalette.subtle,
            label: 'Missing worked time',
            value: '$missing',
          ),
        ],
      ),
    );
  }

  Widget _assignedTasksTable(List<AdminRow> orders) {
    if (orders.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        decoration: BoxDecoration(
          color: ModernAdminPalette.canvas,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: ModernAdminPalette.border),
        ),
        child: const Center(
          child: Column(
            children: [
              Icon(
                Icons.event_available_outlined,
                size: 28,
                color: ModernAdminPalette.inkFaint,
              ),
              SizedBox(height: 8),
              Text(
                _noAssignedTasksMessage,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: ModernAdminPalette.inkMuted,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ModernAdminPalette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: ModernAdminPalette.canvas,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: const Row(
              children: [
                Expanded(flex: 2, child: _AvailHeader('TASK')),
                Expanded(flex: 3, child: _AvailHeader('LOCATION')),
                Expanded(flex: 2, child: _AvailHeader('TIME')),
                Expanded(flex: 3, child: _AvailHeader('STATUS')),
                Expanded(flex: 2, child: _AvailHeader('WORKED TIME')),
              ],
            ),
          ),
          const Divider(height: 1, color: ModernAdminPalette.border),
          for (var i = 0; i < orders.length; i++) ...[
            _buildTaskOrderRow(orders[i]),
            if (i < orders.length - 1)
              const Divider(height: 1, color: ModernAdminPalette.subtle),
          ],
        ],
      ),
    );
  }

  Future<void> _editTaskStatus(AdminRow row) async {
    final orderId = row['id'] as String;
    final currentStatus = (row['status'] ?? 'assigned').toString();
    final existingRemark = (row['review_note'] ?? '').toString().trim();

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EditTaskStatusDialog(
        taskTitle: (row['title'] ?? '').toString(),
        location: orderLocation(row),
        timeLabel: scheduleTime(row),
        workerName: widget.workerName,
        initialStatus: currentStatus,
        initialRemark: existingRemark,
        onSave: (nextStatus, remark) => data.updateWorkOrderStatus(
          orderId,
          status: nextStatus,
          remark: remark,
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        if (day case final selectedDay?) {
          tasks = loadTasks(selectedDay);
        }
        performance = loadPerformance();
        monthlyScore = data.workerMonthlyPerformance(
          workerId,
          performanceMonth,
        );
      });
      adminMessage(context, 'Task status updated.');
    }
  }

  Widget _buildTaskOrderRow(AdminRow row) {
    final status = orderStatus(row);
    final remark = (row['review_note'] ?? '').toString().trim();
    final (fg, bg, border) = switch (status) {
      'Completed' => (
        ModernAdminPalette.emeraldDark,
        ModernAdminPalette.emeraldSoft,
        ModernAdminPalette.emeraldBorder,
      ),
      'Overdue' => (
        ModernAdminPalette.roseDark,
        ModernAdminPalette.roseSoft,
        ModernAdminPalette.roseBorder,
      ),
      'Awaiting approval' => (
        ModernAdminPalette.amberDark,
        ModernAdminPalette.amberSoft,
        ModernAdminPalette.amberBorder,
      ),
      _ => (
        ModernAdminPalette.indigoDark,
        ModernAdminPalette.indigoSoft,
        ModernAdminPalette.indigoBorder,
      ),
    };

    final completion = row['preventive_work_completion'] is AdminRow
        ? row['preventive_work_completion'] as AdminRow
        : null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                (row['title'] ?? '').toString(),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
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
                orderLocation(row),
                style: const TextStyle(
                  fontSize: 13,
                  color: ModernAdminPalette.inkSecondary,
                ),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                scheduleTime(row),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: ModernAdminPalette.inkSecondary,
                ),
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: border),
                        ),
                        child: Text(
                          status,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: fg,
                          ),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: ModernAdminPalette.indigoSoft,
                          foregroundColor: ModernAdminPalette.indigoDark,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        onPressed: () => _editTaskStatus(row),
                        icon: const Icon(Icons.edit_outlined, size: 15),
                        label: const Text(
                          'Edit',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (remark.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Tooltip(
                      message: remark,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.comment_outlined,
                            size: 13,
                            color: ModernAdminPalette.inkMuted,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              remark,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: ModernAdminPalette.inkMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: completion != null
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigoSoft,
                        foregroundColor: ModernAdminPalette.indigoDark,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      onPressed: () => workedTime(row, completion),
                      child: Text(
                        completion['actual_minutes'] == null
                            ? 'Record time'
                            : '${completion['actual_minutes']} min · Edit',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  )
                : const Text(
                    '—',
                    style: TextStyle(color: ModernAdminPalette.inkFaint),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // Modern Date Availability Card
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
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.calendar_month_rounded,
                      color: ModernAdminPalette.indigo,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Date availability',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        Text(
                          'Malaysia time · Select a date to inspect shifts and assigned tasks',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: ModernAdminPalette.border),
            Padding(
              padding: const EdgeInsets.all(20),
              child: AdminLoad(
                listing,
                (rows) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(child: calendar(rows)),
                    const SizedBox(height: 18),
                    if (day case final selected?) ...[
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: ModernAdminPalette.indigoSoft,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'Assigned tasks · ${isoDate(selected)}',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: ModernAdminPalette.indigoDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      AdminLoad(
                        tasks!,
                        (orders) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _assignedTasksTable(orders),
                            const SizedBox(height: 14),
                            AdminDayTimetable(
                              key: ValueKey(selected),
                              date: selected,
                              workerName: widget.workerName,
                              orders: orders,
                              onLeave: onLeave(selected, rows),
                            ),
                          ],
                        ),
                        retry: () => showDay(selected),
                      ),
                      if (dayRows(selected, rows) case final selectedRecords
                          when selectedRecords.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const Text(
                          'SHIFTS FOR SELECTED DATE',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final row in selectedRecords)
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: ModernAdminPalette.canvas,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: ModernAdminPalette.border,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${row['availability']}',
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: ModernAdminPalette.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${malaysiaStamp(row['shift_start'])} – ${malaysiaStamp(row['shift_end'])} · ${row['availability_status']} · Leave ${row['leave_status']}',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: ModernAdminPalette.inkMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (row['availability'] == 'Approved leave' &&
                                    row['leave_status'] == 'approved')
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: ModernAdminPalette.amberSoft,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: const Text(
                                      'Leave request',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: ModernAdminPalette.amberDark,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ] else
                      const Center(
                        child: Text(
                          'Select a date on the calendar to inspect this worker’s schedule and tasks.',
                          style: TextStyle(
                            fontSize: 13,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ),
                  ],
                ),
                retry: () => move(0),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),

      // Attendance Card
      AdminWorkerAttendance(
        key: ValueKey(workerId),
        data: data,
        workerId: workerId,
      ),
      const SizedBox(height: 18),

      // Modern Worker Performance Card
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
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.analytics_outlined,
                      color: ModernAdminPalette.indigo,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Worker performance',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        Text(
                          MaterialLocalizations.of(
                            context,
                          ).formatMonthYear(performanceMonth),
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.subtle,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: ModernAdminPalette.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Previous performance month',
                          onPressed: () => movePerformance(-1),
                          icon: const Icon(
                            Icons.chevron_left_rounded,
                            size: 20,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Next performance month',
                          onPressed:
                              performanceMonth.year == adminToday().year &&
                                  performanceMonth.month == adminToday().month
                              ? null
                              : () => movePerformance(1),
                          icon: const Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: ModernAdminPalette.border),
            AdminLoad(
              monthlyScore,
              scoreSummary,
              retry: () => movePerformance(0),
            ),
            AdminLoad(
              performance,
              performanceSummary,
              retry: () => movePerformance(0),
            ),
          ],
        ),
      ),
    ],
  );
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({
    required this.color,
    required this.bg,
    required this.label,
  });

  final Color color;
  final Color bg;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 8, color: color),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: ModernAdminPalette.inkSecondary,
          ),
        ),
      ],
    ),
  );
}

class _DeductionPill extends StatelessWidget {
  const _DeductionPill({
    required this.label,
    required this.count,
    required this.deduction,
    required this.hasPenalty,
  });

  final String label;
  final String count;
  final String deduction;
  final bool hasPenalty;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: hasPenalty
          ? ModernAdminPalette.roseSoft
          : ModernAdminPalette.canvas,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: hasPenalty
            ? ModernAdminPalette.roseBorder
            : ModernAdminPalette.border,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: hasPenalty
                ? ModernAdminPalette.roseDark
                : ModernAdminPalette.inkSecondary,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: hasPenalty
                ? ModernAdminPalette.rose
                : ModernAdminPalette.subtle,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '$count · $deduction',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: hasPenalty ? Colors.white : ModernAdminPalette.inkMuted,
            ),
          ),
        ),
      ],
    ),
  );
}

class _PerfStatBox extends StatelessWidget {
  const _PerfStatBox({
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 190),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: ModernAdminPalette.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: ModernAdminPalette.border),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, size: 18, color: iconColor),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: ModernAdminPalette.ink,
              ),
            ),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: ModernAdminPalette.inkMuted,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _AvailHeader extends StatelessWidget {
  const _AvailHeader(this.text);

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

class _EditTaskStatusDialog extends StatefulWidget {
  const _EditTaskStatusDialog({
    required this.taskTitle,
    required this.location,
    required this.timeLabel,
    required this.workerName,
    required this.initialStatus,
    required this.initialRemark,
    required this.onSave,
  });

  final String taskTitle;
  final String location;
  final String timeLabel;
  final String workerName;
  final String initialStatus;
  final String initialRemark;
  final Future<void> Function(String status, String remark) onSave;

  @override
  State<_EditTaskStatusDialog> createState() => _EditTaskStatusDialogState();
}

class _EditTaskStatusDialogState extends State<_EditTaskStatusDialog> {
  static const _statusOptions = [
    ('assigned', 'Assigned', ModernAdminPalette.indigo),
    ('in_progress', 'In progress', ModernAdminPalette.indigoDark),
    ('submitted', 'Awaiting approval', ModernAdminPalette.amber),
    ('completed', 'Completed', ModernAdminPalette.emerald),
    ('cancelled', 'Cancelled', ModernAdminPalette.rose),
  ];

  final _formKey = GlobalKey<FormState>();
  late String _selectedStatus;
  late final TextEditingController _remarkController;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedStatus = _statusOptions.any((s) => s.$1 == widget.initialStatus)
        ? widget.initialStatus
        : 'assigned';
    _remarkController = TextEditingController(text: widget.initialRemark);
  }

  @override
  void dispose() {
    _remarkController.dispose();
    super.dispose();
  }

  InputDecoration _fieldDecoration(
    String label, {
    String? hint,
    IconData? icon,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    labelStyle: const TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w600,
      color: ModernAdminPalette.inkMuted,
    ),
    hintStyle: const TextStyle(
      fontSize: 13.5,
      color: ModernAdminPalette.inkFaint,
    ),
    prefixIcon: icon != null
        ? Icon(icon, size: 19, color: ModernAdminPalette.inkMuted)
        : null,
    filled: true,
    fillColor: ModernAdminPalette.subtle,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(
        color: ModernAdminPalette.indigo,
        width: 1.5,
      ),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.rose),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.rose, width: 1.5),
    ),
  );

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(_selectedStatus, _remarkController.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = adminError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: ModernAdminPalette.surface,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 490),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: const Icon(
                      Icons.edit_note_rounded,
                      color: ModernAdminPalette.indigo,
                      size: 23,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Edit task status',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Update the assigned task status and record an admin remark.',
                          style: TextStyle(
                            fontSize: 13,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _busy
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

              // Task Summary Card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.canvas,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: ModernAdminPalette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.taskTitle,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.indigoSoft,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            widget.timeLabel,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.indigoDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${widget.workerName} · ${widget.location}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Status Dropdown
              DropdownButtonFormField<String>(
                initialValue: _selectedStatus,
                decoration: _fieldDecoration(
                  'Task status',
                  icon: Icons.flag_outlined,
                ),
                dropdownColor: ModernAdminPalette.surface,
                borderRadius: BorderRadius.circular(12),
                items: [
                  for (final (value, label, dotColor) in _statusOptions)
                    DropdownMenuItem(
                      value: value,
                      child: Row(
                        children: [
                          Icon(Icons.circle, size: 9, color: dotColor),
                          const SizedBox(width: 9),
                          Text(
                            label,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() => _selectedStatus = value);
                        }
                      },
              ),
              if (_selectedStatus == 'cancelled') ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.amberSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ModernAdminPalette.amberBorder),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 17,
                        color: ModernAdminPalette.amberDark,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Cancelling removes this task from the worker’s active schedule for this date.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ModernAdminPalette.amberDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),

              // Remark Field
              TextFormField(
                controller: _remarkController,
                enabled: !_busy,
                minLines: 3,
                maxLines: 5,
                maxLength: 2000,
                decoration: _fieldDecoration(
                  'Remark',
                  hint: 'Enter the reason or remark for updating this task status…',
                ).copyWith(counterText: ''),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Please enter a remark.'
                    : null,
              ),

              if (_error case final msg?) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: ModernAdminPalette.roseBorder),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: ModernAdminPalette.rose,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          msg,
                          style: const TextStyle(
                            fontSize: 13,
                            color: ModernAdminPalette.roseDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 22),

              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: ModernAdminPalette.inkMuted,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 13,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => Navigator.pop(context, false),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _selectedStatus == 'cancelled'
                          ? ModernAdminPalette.rose
                          : ModernAdminPalette.indigo,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: _busy ? null : _submit,
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_rounded, size: 18),
                    label: Text(
                      _busy ? 'Saving…' : 'Save status',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
