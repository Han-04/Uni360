import 'package:flutter/material.dart';

import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
import 'admin_patrol_roster_fields.dart' show patrolWeekdays;

bool isSecurityGuardRole(String? role) =>
    (role ?? '').trim().toLowerCase() == 'security guard';

const workerStandardShiftLabels = {
  'morning': 'Morning · 8:00 AM–4:00 PM',
  'afternoon': 'Afternoon · 2:00 PM–10:00 PM',
};

const securityGuardShiftLabels = {
  'overnight': 'Overnight · 12:00 AM–8:00 AM',
  'morning': 'Morning · 8:00 AM–4:00 PM',
  'afternoon': 'Evening · 4:00 PM–12:00 AM',
};

int securityStartHourForShift(String shift) => switch (shift) {
  'overnight' => 0,
  'afternoon' => 16,
  _ => 8,
};

String? formatWorkerFixedShift(String? shift, {String? jobRole}) {
  if (shift == null || shift.trim().isEmpty) return null;
  final key = shift.trim().toLowerCase();
  if (isSecurityGuardRole(jobRole)) {
    return securityGuardShiftLabels[key] ?? workerStandardShiftLabels[key];
  }
  return workerStandardShiftLabels[key] ?? securityGuardShiftLabels[key];
}

String formatWorkdaysMask(int? mask) {
  if (mask == null || mask <= 0) return '—';
  if (mask == 31) return 'Mon–Fri';
  final names = [
    for (var i = 0; i < patrolWeekdays.length; i++)
      if ((mask & (1 << i)) != 0) patrolWeekdays[i],
  ];
  return names.isEmpty ? '—' : names.join(', ');
}

/// Shared selector for Job Role (manageable list with Add/Delete), Fixed Shift
/// (3 shifts for Security Guard, 2 shifts for all other roles), and Repeating
/// Workdays (Mon–Sun, max 5 days).
class AdminWorkerScheduleFields extends StatefulWidget {
  const AdminWorkerScheduleFields({
    super.key,
    required this.data,
    required this.selectedRole,
    required this.selectedShift,
    required this.selectedWorkdays,
    required this.enabled,
    required this.onRoleChanged,
    required this.onShiftChanged,
    required this.onWorkdaysChanged,
  });

  final AdminData data;
  final String? selectedRole;
  final String selectedShift;
  final int selectedWorkdays;
  final bool enabled;
  final ValueChanged<String?> onRoleChanged;
  final ValueChanged<String> onShiftChanged;
  final ValueChanged<int> onWorkdaysChanged;

  @override
  State<AdminWorkerScheduleFields> createState() =>
      _AdminWorkerScheduleFieldsState();
}

class _AdminWorkerScheduleFieldsState extends State<AdminWorkerScheduleFields> {
  List<({String name, int workerCount})> _roles = const [];
  bool _loadingRoles = true;
  bool _mutatingRole = false;
  String? _roleError;

  @override
  void initState() {
    super.initState();
    _loadRoles();
  }

  Future<void> _loadRoles() async {
    setState(() {
      _loadingRoles = true;
      _roleError = null;
    });
    try {
      final list = await widget.data.listWorkerJobRoles();
      if (!mounted) return;
      setState(() {
        _roles = list;
        _loadingRoles = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingRoles = false;
        _roleError = adminError(e);
      });
    }
  }

  Future<void> _addRole() async {
    final added = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddJobRoleDialog(
        onSave: (name) => widget.data.addWorkerJobRole(name),
      ),
    );
    if (added != null && mounted) {
      await _loadRoles();
      if (!mounted) return;
      _selectRole(added);
    }
  }

  Future<void> _deleteRole(String roleName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteJobRoleDialog(roleName: roleName),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _mutatingRole = true;
      _roleError = null;
    });
    try {
      await widget.data.deleteWorkerJobRole(roleName);
      if (!mounted) return;
      if ((widget.selectedRole ?? '').trim().toLowerCase() ==
          roleName.trim().toLowerCase()) {
        widget.onRoleChanged(null);
      }
      await _loadRoles();
    } catch (e) {
      if (!mounted) return;
      setState(() => _roleError = adminError(e));
    } finally {
      if (mounted) setState(() => _mutatingRole = false);
    }
  }

  void _selectRole(String roleName) {
    widget.onRoleChanged(roleName);
    if (!isSecurityGuardRole(roleName) && widget.selectedShift == 'overnight') {
      widget.onShiftChanged('morning');
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedRole = (widget.selectedRole ?? '').trim();
    final hasRole = selectedRole.isNotEmpty;
    final isSecurity = isSecurityGuardRole(selectedRole);
    final shiftMap = isSecurity
        ? securityGuardShiftLabels
        : workerStandardShiftLabels;
    final effectiveShift = shiftMap.containsKey(widget.selectedShift)
        ? widget.selectedShift
        : 'morning';
    final selectedDayCount = [
      for (var i = 0; i < patrolWeekdays.length; i++)
        if ((widget.selectedWorkdays & (1 << i)) != 0) i,
    ].length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Job role list card with top-right "+ Add" button
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: ModernAdminPalette.canvas,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ModernAdminPalette.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                child: Row(
                  children: [
                    const Icon(
                      Icons.work_outline_rounded,
                      size: 16,
                      color: ModernAdminPalette.inkMuted,
                    ),
                    const SizedBox(width: 7),
                    const Text(
                      'JOB ROLE',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                    const Spacer(),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigoSoft,
                        foregroundColor: ModernAdminPalette.indigoDark,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      onPressed: widget.enabled && !_mutatingRole
                          ? _addRole
                          : null,
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text(
                        'Add',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: ModernAdminPalette.border),
              if (_loadingRoles)
                const Padding(
                  padding: EdgeInsets.all(18),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else if (_roles.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'No job roles yet. Click Add to create one.',
                    style: TextStyle(
                      fontSize: 13,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(8),
                    itemCount: _roles.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 4),
                    itemBuilder: (_, index) {
                      final item = _roles[index];
                      final isSelected =
                          selectedRole.toLowerCase() ==
                          item.name.toLowerCase();
                      final canDelete = item.workerCount == 0;
                      return Material(
                        color: isSelected
                            ? ModernAdminPalette.indigoSoft
                            : ModernAdminPalette.surface,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: widget.enabled && !_mutatingRole
                              ? () => _selectRole(item.name)
                              : null,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? ModernAdminPalette.indigo
                                    : ModernAdminPalette.border,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isSelected
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  size: 18,
                                  color: isSelected
                                      ? ModernAdminPalette.indigo
                                      : ModernAdminPalette.inkFaint,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          item.name,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: isSelected
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                            color: isSelected
                                                ? ModernAdminPalette.indigoDark
                                                : ModernAdminPalette.ink,
                                          ),
                                        ),
                                      ),
                                      if (isSecurityGuardRole(item.name)) ...[
                                        const SizedBox(width: 7),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF5F3FF),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                            border: Border.all(
                                              color: const Color(0xFFDDD6FE),
                                            ),
                                          ),
                                          child: const Text(
                                            '3 shifts',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF6D28D9),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                if (canDelete)
                                  IconButton(
                                    tooltip: 'Delete job role',
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                      minHeight: 32,
                                    ),
                                    padding: EdgeInsets.zero,
                                    onPressed: widget.enabled && !_mutatingRole
                                        ? () => _deleteRole(item.name)
                                        : null,
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: ModernAdminPalette.roseDark,
                                    ),
                                  )
                                else
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: ModernAdminPalette.subtle,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      '${item.workerCount} ${item.workerCount == 1 ? 'worker' : 'workers'}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: ModernAdminPalette.inkMuted,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              if (_roleError case final err?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Text(
                    err,
                    style: const TextStyle(
                      fontSize: 12,
                      color: ModernAdminPalette.roseDark,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),

        // Fixed shift + repeating workdays (shown once a job role is selected)
        if (hasRole) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: ModernAdminPalette.canvas,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ModernAdminPalette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isSecurity ? 'SECURITY PATROL SHIFT' : 'FIXED SHIFT',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  key: ValueKey('$isSecurity-$effectiveShift'),
                  initialValue: effectiveShift,
                  decoration: InputDecoration(
                    labelText: 'Shift window',
                    labelStyle: const TextStyle(
                      fontSize: 13,
                      color: ModernAdminPalette.inkMuted,
                    ),
                    prefixIcon: const Icon(
                      Icons.schedule_rounded,
                      size: 19,
                      color: ModernAdminPalette.inkMuted,
                    ),
                    filled: true,
                    fillColor: ModernAdminPalette.surface,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 13,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: ModernAdminPalette.border,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: ModernAdminPalette.border,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: ModernAdminPalette.indigo,
                        width: 1.5,
                      ),
                    ),
                  ),
                  items: [
                    for (final entry in shiftMap.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: widget.enabled
                      ? (v) {
                          if (v != null) widget.onShiftChanged(v);
                        }
                      : null,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Text(
                      'REPEATING WORKDAYS',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.indigoSoft,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${selectedDayCount * 7} / 35 hrs',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.indigoDark,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < patrolWeekdays.length; i++)
                      _WorkdayTogglePill(
                        label: patrolWeekdays[i],
                        selected: (widget.selectedWorkdays & (1 << i)) != 0,
                        enabled:
                            widget.enabled &&
                            ((widget.selectedWorkdays & (1 << i)) != 0 ||
                                selectedDayCount < 5),
                        onTap: () => widget.onWorkdaysChanged(
                          widget.selectedWorkdays ^ (1 << i),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _WorkdayTogglePill extends StatelessWidget {
  const _WorkdayTogglePill({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(9),
    onTap: enabled ? onTap : null,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 130),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: selected
            ? ModernAdminPalette.indigo
            : enabled
            ? ModernAdminPalette.surface
            : ModernAdminPalette.subtle,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: selected
              ? ModernAdminPalette.indigo
              : ModernAdminPalette.border,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: selected
              ? Colors.white
              : enabled
              ? ModernAdminPalette.inkSecondary
              : ModernAdminPalette.inkFaint,
        ),
      ),
    ),
  );
}

class _AddJobRoleDialog extends StatefulWidget {
  const _AddJobRoleDialog({required this.onSave});

  final Future<String> Function(String name) onSave;

  @override
  State<_AddJobRoleDialog> createState() => _AddJobRoleDialogState();
}

class _AddJobRoleDialogState extends State<_AddJobRoleDialog> {
  final _form = GlobalKey<FormState>();
  final _controller = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.onSave(_controller.text.trim());
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = adminError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: ModernAdminPalette.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: const Icon(
                      Icons.work_outline_rounded,
                      color: ModernAdminPalette.indigo,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Add job role',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        Text(
                          'Create a new worker job role for Uni360.',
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
              const SizedBox(height: 18),
              TextFormField(
                controller: _controller,
                enabled: !_saving,
                autofocus: true,
                maxLength: 120,
                textCapitalization: TextCapitalization.words,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Job role name',
                  hintText: 'e.g. Electrician, Plumber, Technician',
                  prefixIcon: const Icon(
                    Icons.badge_outlined,
                    size: 19,
                    color: ModernAdminPalette.inkMuted,
                  ),
                  filled: true,
                  fillColor: ModernAdminPalette.subtle,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 13,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: ModernAdminPalette.border,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: ModernAdminPalette.border,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: ModernAdminPalette.indigo,
                      width: 1.5,
                    ),
                  ),
                ),
                validator: (v) {
                  final text = (v ?? '').trim();
                  if (text.length < 2) return 'Enter at least 2 characters.';
                  return null;
                },
              ),
              if (_error case final msg?) ...[
                const SizedBox(height: 10),
                Container(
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
              const SizedBox(height: 18),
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
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.indigo,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: _saving ? null : _submit,
                    icon: _saving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.add_rounded, size: 18),
                    label: Text(
                      _saving ? 'Adding…' : 'Add role',
                      style: const TextStyle(fontWeight: FontWeight.w700),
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

class _DeleteJobRoleDialog extends StatelessWidget {
  const _DeleteJobRoleDialog({required this.roleName});

  final String roleName;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: ModernAdminPalette.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: Padding(
        padding: const EdgeInsets.all(22),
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
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: ModernAdminPalette.roseBorder),
                  ),
                  child: const Icon(
                    Icons.delete_outline_rounded,
                    color: ModernAdminPalette.rose,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Delete job role?',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Remove "$roleName" from the job role list? No workers are currently assigned to this role.',
              style: const TextStyle(
                fontSize: 13.5,
                color: ModernAdminPalette.inkSecondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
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
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: ModernAdminPalette.rose,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: const Text(
                    'Delete',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
