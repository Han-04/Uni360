import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';

import '../presentation/widgets/tarumt_patrol_map.dart';
import 'admin_data.dart';
import 'admin_location_picker.dart';
import 'admin_widgets.dart';

const adminRoutineKinds = {
  'daily': 'Daily',
  'weekly': 'Weekly',
  'monthly': 'Monthly',
};

String routineKindLabel(Object? value) => switch (value?.toString()) {
  'daily' || 'campus_cleaning' => 'Daily',
  'weekly' => 'Weekly',
  'monthly' => 'Monthly',
  'patrol' => 'Security patrol',
  final other? => other,
  null => 'Routine',
};

typedef _RoutineTemplateOption = ({
  String key,
  String label,
  String subtitle,
  IconData icon,
  List<String> templateIds,
  List<String> allowedSpaceTypes,
  List<String> allowedCategories,
  List<PatrolCheckpoint> patrolCheckpoints,
});

IconData _templateIcon(String lower, bool isPatrol) {
  if (isPatrol) return Icons.shield_outlined;
  if (lower.contains('toilet')) return Icons.wc_rounded;
  if (lower.contains('mop') || lower.contains('sweep')) {
    return Icons.cleaning_services_outlined;
  }
  if (lower.contains('air-cond') || lower.contains('aircond')) {
    return Icons.ac_unit_rounded;
  }
  if (lower.contains('lift') || lower.contains('escalator')) {
    return Icons.elevator_outlined;
  }
  return Icons.handyman_outlined;
}

List<_RoutineTemplateOption> _buildRoutineOptions(List<AdminRow> rows) {
  AdminRow? sweep;
  AdminRow? mop;
  for (final row in rows) {
    final lower = row['title'].toString().trim().toLowerCase();
    if (lower == 'sweep floor') sweep = row;
    if (lower == 'mop floor') mop = row;
  }

  final options = <_RoutineTemplateOption>[];
  if (sweep != null && mop != null) {
    final sweepSpaces = (sweep['cleaning_space_types'] as List? ?? const [])
        .cast<String>()
        .toSet();
    final mopSpaces = (mop['cleaning_space_types'] as List? ?? const [])
        .cast<String>()
        .toSet();
    final combined = {...sweepSpaces, ...mopSpaces}..remove('toilet');
    options.add((
      key: 'sweep_and_mop',
      label: 'Sweep & Mop floor',
      subtitle: 'Rooms, corridors, stairs & halls',
      icon: Icons.cleaning_services_outlined,
      templateIds: [sweep['id'] as String, mop['id'] as String],
      allowedSpaceTypes: combined.isEmpty
          ? const ['room', 'corridor', 'stairs', 'lecture_hall']
          : (combined.toList()..sort()),
      allowedCategories: const [],
      patrolCheckpoints: const [],
    ));
  }

  for (final row in rows) {
    if (sweep != null && mop != null && (row == sweep || row == mop)) {
      continue;
    }
    final id = row['id'] as String;
    final title = row['title'] as String;
    final lower = title.trim().toLowerCase();
    final checkpoints = parsePatrolCheckpoints(row['patrol_checkpoints']);
    final savedSpaces = (row['cleaning_space_types'] as List? ?? const [])
        .cast<String>()
        .toList();
    final allowed = savedSpaces.isNotEmpty
        ? savedSpaces
        : lower.contains('toilet')
        ? const ['toilet']
        : (lower.contains('mop') || lower.contains('sweep'))
        ? const ['room', 'corridor', 'stairs', 'lecture_hall']
        : const <String>[];
    final allowedCategories =
        (lower.contains('air-cond') ||
            lower.contains('aircond') ||
            lower.contains('air cond'))
        ? const ['Air-Conditioner']
        : (lower.contains('lift') || lower.contains('escalator'))
        ? const ['Lift', 'Escalator']
        : const <String>[];
    final duration = row['duration_minutes'];
    final subtitle = checkpoints.isNotEmpty
        ? '${checkpoints.length} checkpoints · TAR UMT map'
        : allowedCategories.isNotEmpty
        ? '${allowedCategories.join(' & ')} · ${duration ?? 60} min'
        : lower.contains('toilet')
        ? 'Toilets only · ${duration ?? 45} min'
        : '${row['category'] ?? 'Task'} · ${duration ?? 30} min';
    options.add((
      key: id,
      label: title,
      subtitle: subtitle,
      icon: _templateIcon(lower, checkpoints.isNotEmpty),
      templateIds: [id],
      allowedSpaceTypes: allowed,
      allowedCategories: allowedCategories,
      patrolCheckpoints: checkpoints,
    ));
  }
  return options;
}

class AdminRoutineOptimizer extends StatefulWidget {
  const AdminRoutineOptimizer({
    super.key,
    required this.data,
    required this.back,
    this.saved,
    this.onPublished,
  });

  final AdminData data;
  final VoidCallback back;
  final AdminRow? saved;
  final VoidCallback? onPublished;

  @override
  State<AdminRoutineOptimizer> createState() => _AdminRoutineOptimizerState();
}

class _AdminRoutineOptimizerState extends State<AdminRoutineOptimizer> {
  late String kind = switch (widget.saved?['schedule_kind']?.toString()) {
    'daily' || 'weekly' || 'monthly' => widget.saved!['schedule_kind'] as String,
    _ => 'daily',
  };
  late Future<AdminRow?>? savedDraft = widget.saved == null
      ? null
      : widget.data.routineDraft(widget.saved!['id'] as String);
  late Future<List<AdminRow>> templates = widget.data.templatesByFrequency(kind);
  _RoutineTemplateOption? selectedOption;
  final selectedLocations = <String, PickedLocation>{};
  final patrolRoundTimes = <TimeOfDay>[
    const TimeOfDay(hour: 8, minute: 0),
    const TimeOfDay(hour: 10, minute: 0),
    const TimeOfDay(hour: 14, minute: 0),
    const TimeOfDay(hour: 16, minute: 0),
    const TimeOfDay(hour: 20, minute: 0),
  ];
  late DateTime first = adminToday().add(const Duration(days: 1));
  late DateTime last = adminToday().add(const Duration(days: 1));
  int monthlyCycles = 1;
  AdminRow? preview;
  String? error;
  bool busy = false;

  void selectKind(String value) {
    if (kind == value) return;
    setState(() {
      kind = value;
      templates = widget.data.templatesByFrequency(value);
      selectedOption = null;
      selectedLocations.clear();
      monthlyCycles = 1;
      first = adminToday().add(const Duration(days: 1));
      last = first.add(
        Duration(
          days: switch (kind) {
            'weekly' => 6,
            'monthly' => 29,
            _ => 0,
          },
        ),
      );
      error = null;
      preview = null;
    });
  }

  void _setMonthlyCycles(int count) {
    final clamped = count.clamp(1, 6);
    setState(() {
      monthlyCycles = clamped;
      last = first.add(Duration(days: monthlyCycles * 30 - 1));
      preview = null;
      error = null;
    });
  }

  void selectOption(_RoutineTemplateOption option) {
    if (selectedOption?.key == option.key) return;
    setState(() {
      selectedOption = option;
      selectedLocations.clear();
      preview = null;
      error = null;
    });
  }

  Future<void> pickDate({required bool end}) async {
    final min = end ? first : adminToday();
    final next = await showDatePicker(
      context: context,
      firstDate: min,
      lastDate: end ? first.add(const Duration(days: 30)) : DateTime(2200),
      initialDate: end ? last : first,
    );
    if (next == null || !mounted) return;
    setState(() {
      if (kind == 'monthly') {
        first = next;
        last = next.add(Duration(days: monthlyCycles * 30 - 1));
      } else if (end) {
        last = next;
      } else {
        final span = last.difference(first);
        first = next;
        last = next.add(span);
      }
      error = null;
      preview = null;
    });
  }

  String _clockValue(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  Future<void> _pickPatrolRoundTime({int? index}) async {
    final initial = index == null
        ? (patrolRoundTimes.isEmpty
              ? const TimeOfDay(hour: 8, minute: 0)
              : patrolRoundTimes.last.replacing(
                  hour: (patrolRoundTimes.last.hour + 2) % 24,
                ))
        : patrolRoundTimes[index];
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      initialEntryMode: TimePickerEntryMode.input,
      helpText: index == null ? 'Add patrol round time' : 'Edit round time',
    );
    if (picked == null || !mounted) return;
    if (patrolRoundTimes.contains(picked)) {
      adminMessage(context, 'That round time is already added.');
      return;
    }
    setState(() {
      if (index == null) {
        patrolRoundTimes.add(picked);
      } else {
        patrolRoundTimes[index] = picked;
      }
      patrolRoundTimes.sort(
        (a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
      );
      preview = null;
      error = null;
    });
  }

  Future<bool> _confirmDuplicates(List<AdminRow> duplicates) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => Dialog(
          backgroundColor: ModernAdminPalette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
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
                          color: ModernAdminPalette.amberSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.warning_amber_rounded,
                          color: ModernAdminPalette.amber,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Task already scheduled on these dates',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'A published routine schedule already exists for this task on overlapping dates:',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: ModernAdminPalette.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          for (final row in duplicates)
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: ModernAdminPalette.amberSoft,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: ModernAdminPalette.amberBorder,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${routineKindLabel(row['schedule_kind'])} · ${(row['template_titles'] as List).join(', ')}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                      color: ModernAdminPalette.amberDark,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Dates: ${row['first_date'] == row['last_date'] ? row['first_date'] : '${row['first_date']} – ${row['last_date']}'} · Published ${malaysiaStamp(row['published_at'])}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: ModernAdminPalette.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Do you still want to generate and schedule this task again?',
                    style: TextStyle(
                      fontSize: 13,
                      color: ModernAdminPalette.inkMuted,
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
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: ModernAdminPalette.indigo,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('Schedule Anyway'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ) ??
      false;

  Future<void> generate() async {
    final option = selectedOption;
    if (option == null) return;
    final isPatrol = option.patrolCheckpoints.isNotEmpty;
    setState(() {
      busy = true;
      error = null;
      preview = null;
    });
    try {
      final duplicates = await widget.data.checkRoutineScheduleDuplicates(
        scheduleKind: kind,
        templateIds: option.templateIds,
        firstDate: first,
        lastDate: last,
      );
      if (!mounted) return;
      if (duplicates.isNotEmpty) {
        setState(() => busy = false);
        final proceed = await _confirmDuplicates(duplicates);
        if (!mounted || !proceed) return;
        setState(() => busy = true);
      }
      final result = await widget.data.generateRoutineDraft({
        'schedule_kind': kind,
        'first_date': isoDate(first),
        'last_date': isoDate(last),
        'template_ids': option.templateIds,
        'location_ids': isPatrol ? const [] : selectedLocations.keys.toList(),
        if (isPatrol)
          'round_times': patrolRoundTimes.map(_clockValue).toList(),
      });
      if (mounted) {
        setState(() => preview = result);
      }
    } catch (failure) {
      if (mounted) setState(() => error = adminError(failure));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> publish(AdminRow result) async {
    final option = selectedOption;
    if (option == null) return;
    final total = AdminDraftDaysView.assignedCount(result);
    var count = 0;
    final confirmed = await adminForm(
      context,
      'Publish routine schedule?',
      {},
      (_, _) => [
        Text(
          'Create $total work orders for ${option.label} (${isoDate(first)} – ${isoDate(last)}). Published tasks will appear in workers’ My tasks and the Routine Task table.',
        ),
      ],
      (_) async {
        final response = await widget.data.publishAdhocRoutineSchedule(
          scheduleKind: kind,
          firstDate: first,
          lastDate: last,
          templateIds: option.templateIds,
          draft: result,
        );
        count = response['count'] as int;
      },
      action: 'Publish',
    );
    if (confirmed && mounted) {
      adminMessage(context, '$count routine assignments published.');
      (widget.onPublished ?? widget.back)();
    }
  }

  void cancelDraft() {
    setState(() {
      preview = null;
      error = null;
    });
  }

  bool get _canGenerate =>
      !busy &&
      selectedOption != null &&
      (selectedOption!.patrolCheckpoints.isEmpty
          ? selectedLocations.isNotEmpty
          : patrolRoundTimes.isNotEmpty);

  int get _dayCount => last.difference(first).inDays + 1;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top back breadcrumb pill
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: widget.back,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: ModernAdminPalette.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: ModernAdminPalette.border),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.arrow_back_rounded,
                    size: 16,
                    color: ModernAdminPalette.inkSecondary,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Auto Schedule Task',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ModernAdminPalette.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (widget.saved case final row?) ...[
            _buildPublishedView(row),
          ] else ...[
            _buildHeroHeader(),
            const SizedBox(height: 20),
            _buildStep1ConfigurationCard(),
            const SizedBox(height: 18),
            _buildStep2ScopeCard(),
            const SizedBox(height: 18),
            _buildActionBar(),
            if (error case final message?) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.roseSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ModernAdminPalette.roseBorder),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: ModernAdminPalette.rose,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        message,
                        style: const TextStyle(
                          color: ModernAdminPalette.roseDark,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (preview case final result?) ...[
              const SizedBox(height: 22),
              _buildDraftReviewSection(result),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildHeroHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Generate Routine Schedule',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: ModernAdminPalette.ink,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Configure recurrence, task checklist, and campus scope to build an OR-Tools optimized timetable.',
                style: TextStyle(
                  fontSize: 14,
                  color: ModernAdminPalette.inkMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: ModernAdminPalette.emeraldSoft,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: ModernAdminPalette.emeraldBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: ModernAdminPalette.emerald,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'OR-Tools Engine',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: ModernAdminPalette.emeraldDark,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep1ConfigurationCard() {
    const frequencyMeta = [
      (
        key: 'daily',
        label: 'Daily',
        icon: Icons.wb_sunny_outlined,
        hint: 'Every day in range',
      ),
      (
        key: 'weekly',
        label: 'Weekly',
        icon: Icons.date_range_outlined,
        hint: 'Once per week',
      ),
      (
        key: 'monthly',
        label: 'Monthly',
        icon: Icons.calendar_month_outlined,
        hint: '30-day cycles',
      ),
    ];

    return _ModernStepCard(
      stepNumber: '01',
      title: 'Schedule Configuration',
      subtitle: 'Pick frequency, task template, and target schedule window',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _FieldSectionLabel('SCHEDULE FREQUENCY'),
          const SizedBox(height: 10),
          // Modern Segmented Frequency Selector
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: ModernAdminPalette.subtle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ModernAdminPalette.border),
            ),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final item in frequencyMeta)
                  _FrequencySegmentButton(
                    label: item.label,
                    hint: item.hint,
                    icon: item.icon,
                    selected: kind == item.key,
                    disabled: busy,
                    onTap: () => selectKind(item.key),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const _FieldSectionLabel('TASK TEMPLATE (SELECT ONE)'),
          const SizedBox(height: 10),
          AdminLoad(
            templates,
            (rows) {
              final options = _buildRoutineOptions(rows);
              if (options.isEmpty) {
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'No active templates configured for this schedule type. Add one in Task Template first.',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                );
              }
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final option in options)
                    _TemplateOptionCard(
                      option: option,
                      selected: selectedOption?.key == option.key,
                      disabled: busy,
                      onTap: () => selectOption(option),
                    ),
                ],
              );
            },
            retry: () => setState(
              () => templates = widget.data.templatesByFrequency(kind),
            ),
          ),
          const SizedBox(height: 22),
          _FieldSectionLabel(
            kind == 'monthly'
                ? 'MONTHLY CYCLES (30 DAYS EACH)'
                : 'SCHEDULE DATE RANGE',
          ),
          const SizedBox(height: 10),
          if (kind == 'monthly')
            _buildMonthlyCycleControls()
          else
            Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _DateTileButton(
                  label: 'Start date',
                  value: isoDate(first),
                  icon: Icons.calendar_today_rounded,
                  disabled: busy,
                  onTap: () => pickDate(end: false),
                ),
                const Icon(
                  Icons.arrow_forward_rounded,
                  size: 18,
                  color: ModernAdminPalette.inkFaint,
                ),
                _DateTileButton(
                  label: 'End date',
                  value: isoDate(last),
                  icon: Icons.event_rounded,
                  disabled: busy,
                  onTap: () => pickDate(end: true),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.indigoSoft,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$_dayCount ${_dayCount == 1 ? 'day' : 'days'}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: ModernAdminPalette.indigoDark,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildMonthlyCycleControls() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ModernAdminPalette.canvas,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ModernAdminPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _DateTileButton(
                label: 'Cycle 1 starts',
                value: isoDate(first),
                icon: Icons.calendar_today_rounded,
                disabled: busy,
                onTap: () => pickDate(end: false),
              ),
              if (monthlyCycles < 6)
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    backgroundColor: ModernAdminPalette.indigoSoft,
                    foregroundColor: ModernAdminPalette.indigoDark,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: busy
                      ? null
                      : () => _setMonthlyCycles(monthlyCycles + 1),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text(
                    'Add month (+30 days)',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.emeraldSoft,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: ModernAdminPalette.emeraldBorder),
                ),
                child: Text(
                  '$monthlyCycles ${monthlyCycles == 1 ? 'service' : 'services'} / asset · ${monthlyCycles * 30} days',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: ModernAdminPalette.emeraldDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < monthlyCycles; i++)
                Container(
                  padding: const EdgeInsets.only(
                    left: 12,
                    right: 8,
                    top: 7,
                    bottom: 7,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ModernAdminPalette.indigoBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.indigo,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'M${i + 1}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${isoDate(first.add(Duration(days: i * 30)))} → ${isoDate(first.add(Duration(days: (i + 1) * 30 - 1)))}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      if (!busy &&
                          monthlyCycles > 1 &&
                          i == monthlyCycles - 1) ...[
                        const SizedBox(width: 6),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _setMonthlyCycles(monthlyCycles - 1),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStep2ScopeCard() {
    final option = selectedOption;
    if (option == null) {
      return _ModernStepCard(
        stepNumber: '02',
        title: 'Target Scope',
        subtitle: 'Select a task template in Step 01 to configure locations or patrol route',
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
          decoration: BoxDecoration(
            color: ModernAdminPalette.canvas,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ModernAdminPalette.border),
          ),
          child: const Column(
            children: [
              Icon(
                Icons.touch_app_outlined,
                color: ModernAdminPalette.inkFaint,
                size: 30,
              ),
              SizedBox(height: 8),
              Text(
                'Choose a task template above to load matching locations',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: ModernAdminPalette.inkMuted,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (option.patrolCheckpoints.isNotEmpty) {
      return _ModernStepCard(
        stepNumber: '02',
        title: 'Patrol Route & Round Times',
        subtitle:
            '${option.patrolCheckpoints.length} ordered QR checkpoints on the TAR UMT Campus Map',
        trailing: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: ModernAdminPalette.indigo,
            side: const BorderSide(color: ModernAdminPalette.indigoBorder),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: () => showPatrolQrCodesDialog(
            context,
            option.patrolCheckpoints,
            title: '${option.label} · Checkpoint QR Codes',
          ),
          icon: const Icon(Icons.qr_code_2_rounded, size: 18),
          label: const Text(
            'View / Print QR codes',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TarumtPatrolMapCanvas(checkpoints: option.patrolCheckpoints),
            const SizedBox(height: 18),
            const _FieldSectionLabel('PATROL ROUND TIMES (MALAYSIA TIME)'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final (index, time) in patrolRoundTimes.indexed)
                  Container(
                    padding: const EdgeInsets.only(
                      left: 12,
                      right: 6,
                      top: 6,
                      bottom: 6,
                    ),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: busy
                              ? null
                              : () => _pickPatrolRoundTime(index: index),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.schedule_rounded,
                                size: 16,
                                color: ModernAdminPalette.indigo,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                clockLabel(time.hour, time.minute),
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: ModernAdminPalette.indigoDark,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (patrolRoundTimes.length > 1) ...[
                          const SizedBox(width: 6),
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: busy
                                ? null
                                : () => setState(() {
                                    patrolRoundTimes.removeAt(index);
                                    preview = null;
                                  }),
                            child: const Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: ModernAdminPalette.indigo,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    backgroundColor: ModernAdminPalette.subtle,
                    foregroundColor: ModernAdminPalette.ink,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: busy ? null : () => _pickPatrolRoundTime(),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text(
                    'Add round',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return _ModernStepCard(
      stepNumber: '02',
      title: 'Locations for ${option.label}',
      subtitle: 'Search, filter by building or space category, and select targets',
      child: AdminLocationPicker(
        key: ValueKey(option.key),
        data: widget.data,
        selected: selectedLocations,
        disabled: busy,
        embedded: true,
        title: 'Locations for ${option.label}',
        allowedSpaceTypes: option.allowedSpaceTypes,
        allowedCategories: option.allowedCategories,
        onChanged: () => setState(() {
          preview = null;
          error = null;
        }),
      ),
    );
  }

  Widget _buildActionBar() {
    final option = selectedOption;
    final scopeSummary = option == null
        ? 'Select a template to continue'
        : option.patrolCheckpoints.isNotEmpty
        ? '${routineKindLabel(kind)} · ${option.label} · ${patrolRoundTimes.length} rounds/day'
        : '${routineKindLabel(kind)} · ${option.label} · ${selectedLocations.length} location(s)';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: ModernAdminPalette.ink,
        borderRadius: BorderRadius.circular(16),
        boxShadow: ModernAdminPalette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.auto_awesome_rounded,
                      color: Color(0xFFA5B4FC),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Ready to optimize',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        scopeSummary,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: ModernAdminPalette.indigo,
                  disabledBackgroundColor: Colors.white.withValues(alpha: 0.12),
                  foregroundColor: Colors.white,
                  disabledForegroundColor: Colors.white38,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 15,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _canGenerate ? generate : null,
                icon: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.bolt_rounded, size: 19),
                label: Text(
                  busy ? 'Running OR-Tools…' : 'Generate Draft',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          if (busy) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: const LinearProgressIndicator(
                backgroundColor: Color(0xFF1E293B),
                valueColor: AlwaysStoppedAnimation(Color(0xFF818CF8)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDraftReviewSection(AdminRow result) {
    final assigned = AdminDraftDaysView.assignedCount(result);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Publish action banner
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: ModernAdminPalette.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ModernAdminPalette.indigoBorder),
            boxShadow: ModernAdminPalette.cardShadow,
          ),
          child: Wrap(
            spacing: 14,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.preview_rounded,
                      color: ModernAdminPalette.indigo,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Draft Preview Ready',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      Text(
                        'Unsaved preview — click Publish to dispatch tasks, or Discard to cancel.',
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
                      foregroundColor: ModernAdminPalette.roseDark,
                      side: const BorderSide(
                        color: ModernAdminPalette.roseBorder,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: cancelDraft,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text(
                      'Cancel draft',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.emerald,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 13,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: assigned > 0 ? () => publish(result) : null,
                    icon: const Icon(Icons.publish_rounded, size: 18),
                    label: const Text(
                      'Publish schedule',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        AdminDraftDaysView(result: result),
      ],
    );
  }

  Widget _buildPublishedView(AdminRow row) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${routineKindLabel(row['schedule_kind'])} Routine Schedule',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${(row['template_titles'] as List).join(', ')} · ${row['first_date']} – ${row['last_date']} · Malaysia time',
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: ModernAdminPalette.emeraldSoft,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: ModernAdminPalette.emeraldBorder),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.check_circle_rounded,
                    size: 15,
                    color: ModernAdminPalette.emerald,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Published',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: ModernAdminPalette.emeraldDark,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        AdminLoad(
          savedDraft!,
          (value) => value == null
              ? const Text('This published routine schedule could not be found.')
              : row['schedule_kind'] == 'patrol'
              ? _legacyPatrolView(value['payload'] as AdminRow)
              : AdminDraftDaysView(result: value['payload'] as AdminRow),
          retry: () => setState(
            () => savedDraft = widget.data.routineDraft(row['id'] as String),
          ),
        ),
      ],
    );
  }

  Widget _legacyPatrolView(AdminRow result) {
    final assignments = adminRows(result['assignments']);
    final week = DateTime.parse(result['week'] as String);
    return AdminDraftDaysView(
      result: {
        'days': [
          for (var day = 0; day < 7; day++)
            {
              'date': isoDate(week.add(Duration(days: day))),
              'assignments': [
                for (final row in assignments)
                  if ((row['round'] as int) ~/ 24 == day)
                    {
                      'title': 'Security patrol',
                      'path': 'Campus patrol',
                      'starts': (row['round'] as int) % 24 * 60,
                      'ends': ((row['round'] as int) % 24 + 1) * 60,
                      'worker_name': row['worker_name'] ?? row['worker_id'],
                    },
              ],
              'unassigned': const [],
            },
        ],
      },
    );
  }
}

class _ModernStepCard extends StatelessWidget {
  const _ModernStepCard({
    required this.stepNumber,
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
  });

  final String stepNumber;
  final String title;
  final String subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ModernAdminPalette.border),
        boxShadow: ModernAdminPalette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: ModernAdminPalette.indigoSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: ModernAdminPalette.indigoBorder),
                ),
                child: Text(
                  stepNumber,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: ModernAdminPalette.indigo,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 13,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing case final widget?) ...[
                const SizedBox(width: 12),
                widget,
              ],
            ],
          ),
          const SizedBox(height: 18),
          const Divider(height: 1, color: ModernAdminPalette.subtle),
          const SizedBox(height: 18),
          child,
        ],
      ),
    );
  }
}

class _FieldSectionLabel extends StatelessWidget {
  const _FieldSectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.8,
      color: ModernAdminPalette.inkMuted,
    ),
  );
}

class _FrequencySegmentButton extends StatelessWidget {
  const _FrequencySegmentButton({
    required this.label,
    required this.hint,
    required this.icon,
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  final String label;
  final String hint;
  final IconData icon;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: disabled ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? ModernAdminPalette.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? ModernAdminPalette.indigoBorder
                : Colors.transparent,
          ),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x0F0F172A),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected
                  ? ModernAdminPalette.indigo
                  : ModernAdminPalette.inkMuted,
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: selected
                        ? ModernAdminPalette.indigoDark
                        : ModernAdminPalette.inkSecondary,
                  ),
                ),
                Text(
                  hint,
                  style: const TextStyle(
                    fontSize: 11,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TemplateOptionCard extends StatelessWidget {
  const _TemplateOptionCard({
    required this.option,
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  final _RoutineTemplateOption option;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: disabled ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        constraints: const BoxConstraints(minWidth: 230, maxWidth: 280),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected
              ? ModernAdminPalette.indigoSoft
              : ModernAdminPalette.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? ModernAdminPalette.indigo
                : ModernAdminPalette.border,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: selected
                    ? ModernAdminPalette.indigo
                    : ModernAdminPalette.subtle,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                option.icon,
                size: 19,
                color: selected
                    ? Colors.white
                    : ModernAdminPalette.inkSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? ModernAdminPalette.indigoDark
                          : ModernAdminPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    option.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 6),
              const Icon(
                Icons.check_circle_rounded,
                size: 18,
                color: ModernAdminPalette.indigo,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DateTileButton extends StatelessWidget {
  const _DateTileButton({
    required this.label,
    required this.value,
    required this.icon,
    required this.disabled,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: disabled ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: ModernAdminPalette.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: ModernAdminPalette.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: ModernAdminPalette.indigo),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: ModernAdminPalette.ink,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
