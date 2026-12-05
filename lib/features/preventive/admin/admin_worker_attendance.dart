import 'package:flutter/material.dart';

import 'admin_data.dart';
import 'admin_widgets.dart';

class AdminWorkerAttendance extends StatefulWidget {
  const AdminWorkerAttendance({
    super.key,
    required this.data,
    required this.workerId,
  });

  final AdminData data;
  final String workerId;

  @override
  State<AdminWorkerAttendance> createState() => _AdminWorkerAttendanceState();
}

class _AdminWorkerAttendanceState extends State<AdminWorkerAttendance> {
  late DateTime _date = adminToday();
  late Future<AdminRow> _attendance = _load();

  Future<AdminRow> _load() =>
      widget.data.workerAttendance(widget.workerId, _date);

  void _refresh() {
    final next = _load();
    setState(() {
      _attendance = next;
    });
  }

  Future<void> _chooseDate() async {
    final picked = await pickAdminDate(context, _date, lastDate: adminToday());
    if (picked == null || !mounted) return;
    setState(() {
      _date = picked;
      _attendance = _load();
    });
  }

  Future<void> _edit(AdminRow original) async {
    final date = _date;
    final saved = await adminForm(
      context,
      'Edit attendance',
      original,
      (values, refresh) => [
        Text('${isoDate(date)} · Malaysia time'),
        const SizedBox(height: 12),
        _timeField(date, values, 'clock_in', 'Clock in', refresh),
        const SizedBox(height: 12),
        _timeField(date, values, 'clock_out', 'Clock out', refresh),
      ],
      (values) => widget.data.updateWorkerAttendance(
        widget.workerId,
        date,
        clockIn: values['clock_in'] as String,
        clockOut: values['clock_out'] as String?,
        original: original,
      ),
      dialogTheme: adminCatalogDialogTheme(context),
      useCommandButton: true,
    );
    if (saved && mounted) {
      _refresh();
      adminMessage(context, 'Attendance saved.');
    }
  }

  Widget _timeField(
    DateTime date,
    AdminRow values,
    String field,
    String label,
    VoidCallback refresh,
  ) {
    final current = values[field] as String?;
    return AdminCommandButton(
      label:
          '$label · ${current == null ? 'Choose time' : malaysiaClock(current)}',
      icon: Icons.schedule,
      onPressed: () async {
        final initial = current ?? values['clock_in'] as String;
        final picked = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.fromDateTime(malaysiaDateTime(initial)),
          initialEntryMode: TimePickerEntryMode.input,
          builder: (context, child) => Theme(
            data: Theme.of(context).copyWith(
              timePickerTheme: TimePickerTheme.of(context)
                  .copyWith(cancelButtonStyle: AdminCommandButton.pickerStyle),
            ),
            child: child!,
          ),
        );
        if (picked == null || !mounted) return;
        final local = DateTime.utc(
          date.year,
          date.month,
          date.day,
          picked.hour,
          picked.minute,
        );
        values[field] = local
            .subtract(const Duration(hours: 8))
            .toIso8601String();
        refresh();
      },
    );
  }

  @override
  Widget build(BuildContext context) => AdminSectionCard(
    'Attendance',
    subtitle: 'Malaysia time',
    actions: [
      AdminCommandButton(
        label: 'Date · ${isoDate(_date)}',
        icon: Icons.calendar_today_outlined,
        onPressed: _chooseDate,
      ),
      IconButton(
        tooltip: 'Refresh attendance',
        onPressed: _refresh,
        icon: const Icon(Icons.refresh),
      ),
    ],
    child: AdminLoad(
      _attendance,
      (row) => AdminTable(
        const ['Clock in', 'Clock out', 'Actions'],
        [
          if (row.isNotEmpty)
            [
              adminCell(malaysiaClock(row['clock_in']!)),
              adminCell(switch (row['clock_out']) {
                final String stamp => malaysiaClock(stamp),
                _ => 'Pending',
              }),
              AdminCommandButton(
                label: 'Edit attendance',
                icon: Icons.edit_outlined,
                onPressed: () => _edit(row),
              ),
            ],
        ],
        empty: 'No attendance recorded for this date.',
        framed: false,
        darkHeading: true,
      ),
      retry: _refresh,
    ),
  );
}
