import 'package:flutter/material.dart';

import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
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
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EditAttendanceDialog(
        date: date,
        original: original,
        onSave: (clockIn, clockOut) => widget.data.updateWorkerAttendance(
          widget.workerId,
          date,
          clockIn: clockIn,
          clockOut: clockOut,
          original: original,
        ),
      ),
    );
    if (saved == true && mounted) {
      _refresh();
      adminMessage(context, 'Attendance saved.');
    }
  }

  @override
  Widget build(BuildContext context) => Container(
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
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.emeraldSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.fingerprint_rounded,
                      color: ModernAdminPalette.emerald,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Attendance',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      Text(
                        'Malaysia time',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ModernAdminPalette.indigoDark,
                      backgroundColor: ModernAdminPalette.indigoSoft,
                      side: const BorderSide(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _chooseDate,
                    icon: const Icon(Icons.calendar_today_rounded, size: 16),
                    label: Text(
                      isoDate(_date),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'Refresh attendance',
                    onPressed: _refresh,
                    icon: const Icon(
                      Icons.refresh_rounded,
                      color: ModernAdminPalette.inkMuted,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: ModernAdminPalette.border),
        AdminLoad(_attendance, (row) {
          final clockIn = row['clock_in'] as String?;
          final clockOut = row['clock_out'] as String?;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: ModernAdminPalette.canvas,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                child: const Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text(
                        'CLOCK IN',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        'CLOCK OUT',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 170,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'ACTIONS',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: ModernAdminPalette.border),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: clockIn != null
                                ? ModernAdminPalette.emeraldSoft
                                : ModernAdminPalette.subtle,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            clockIn != null
                                ? malaysiaClock(clockIn)
                                : 'Not clocked in',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: clockIn != null
                                  ? ModernAdminPalette.emeraldDark
                                  : ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: clockOut != null
                                ? ModernAdminPalette.subtle
                                : clockIn != null
                                ? ModernAdminPalette.amberSoft
                                : ModernAdminPalette.subtle,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            clockOut != null
                                ? malaysiaClock(clockOut)
                                : clockIn != null
                                ? 'Pending'
                                : '—',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: clockOut != null
                                  ? ModernAdminPalette.inkSecondary
                                  : clockIn != null
                                  ? ModernAdminPalette.amberDark
                                  : ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 170,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            backgroundColor: ModernAdminPalette.indigoSoft,
                            foregroundColor: ModernAdminPalette.indigoDark,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () => _edit(row),
                          icon: const Icon(Icons.edit_outlined, size: 17),
                          label: const Text(
                            'Edit attendance',
                            style: TextStyle(
                              fontSize: 13,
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
          );
        }, retry: _refresh),
      ],
    ),
  );
}

class _EditAttendanceDialog extends StatefulWidget {
  const _EditAttendanceDialog({
    required this.date,
    required this.original,
    required this.onSave,
  });

  final DateTime date;
  final AdminRow original;
  final Future<void> Function(String clockIn, String? clockOut) onSave;

  @override
  State<_EditAttendanceDialog> createState() => _EditAttendanceDialogState();
}

class _EditAttendanceDialogState extends State<_EditAttendanceDialog> {
  late String? _clockIn = widget.original['clock_in'] as String?;
  late String? _clockOut = widget.original['clock_out'] as String?;
  bool _saving = false;
  String? _error;

  Future<void> _pick(bool isClockOut) async {
    final base = isClockOut ? (_clockOut ?? _clockIn) : _clockIn;
    final initialTime = base != null
        ? TimeOfDay.fromDateTime(malaysiaDateTime(base))
        : TimeOfDay(hour: isClockOut ? 17 : 8, minute: 0);
    final picked = await pickAdminTime(
      context,
      initialTime,
      title: isClockOut ? 'Select clock-out time' : 'Select clock-in time',
    );
    if (picked == null || !mounted) return;
    final local = DateTime.utc(
      widget.date.year,
      widget.date.month,
      widget.date.day,
      picked.hour,
      picked.minute,
    );
    final iso = local.subtract(const Duration(hours: 8)).toIso8601String();
    setState(() {
      if (isClockOut) {
        _clockOut = iso;
      } else {
        _clockIn = iso;
      }
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final clockIn = _clockIn;
    if (clockIn == null) {
      setState(() => _error = 'Choose a clock-in time first.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(clockIn, _clockOut);
      if (mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = adminError(failure);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: ModernAdminPalette.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.indigoSoft,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(
                    Icons.schedule_rounded,
                    color: ModernAdminPalette.indigo,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Edit attendance',
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w800,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    Text(
                      '${isoDate(widget.date)} · Malaysia time',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),
            _timeButton(
              label: 'Clock in',
              value: _clockIn == null
                  ? 'Choose time'
                  : malaysiaClock(_clockIn!),
              onTap: _saving ? null : () => _pick(false),
            ),
            const SizedBox(height: 12),
            _timeButton(
              label: 'Clock out',
              value: _clockOut == null
                  ? 'Choose time'
                  : malaysiaClock(_clockOut!),
              onTap: _saving ? null : () => _pick(true),
            ),
            if (_error case final msg?) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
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
            const SizedBox(height: 22),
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
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: ModernAdminPalette.indigo,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 13,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _saving ? null : _save,
                  child: Text(
                    _saving ? 'Saving…' : 'Save changes',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Widget _timeButton({
    required String label,
    required String value,
    required VoidCallback? onTap,
  }) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: ModernAdminPalette.subtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ModernAdminPalette.border),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.schedule_rounded,
            size: 18,
            color: ModernAdminPalette.indigo,
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: ModernAdminPalette.inkMuted,
            ),
          ),
          const Spacer(),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: ModernAdminPalette.ink,
            ),
          ),
        ],
      ),
    ),
  );
}
