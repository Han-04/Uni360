import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';

import 'admin_data.dart';
import 'admin_location_picker.dart';
import 'admin_widgets.dart';

class AdminEventSchedule extends StatefulWidget {
  const AdminEventSchedule({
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
  State<AdminEventSchedule> createState() => _AdminEventScheduleState();
}

class _AdminEventScheduleState extends State<AdminEventSchedule> {
  late Future<AdminRow?>? savedEvent = widget.saved == null
      ? null
      : widget.data.publishedEventSchedule(widget.saved!['id'] as String);
  late Future<List<AdminRow>> temporaryTemplates = widget.data
      .templatesByFrequency('temporary');

  String eventName = '';
  final selectedDates = <DateTime>{};
  late DateTime calendarMonth = DateTime(adminToday().year, adminToday().month);
  final selectedLocations = <String, PickedLocation>{};
  final selectedTemplateTimes = <String, List<TimeOfDay>>{};

  AdminRow? preview;
  bool allowOverlapUsed = false;
  bool busy = false;
  String? error;

  List<DateTime> get sortedDates => selectedDates.toList()..sort();

  int _minutes(TimeOfDay value) => value.hour * 60 + value.minute;

  String _clockValue(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  void _toggleDate(DateTime day) {
    final normalized = DateTime(day.year, day.month, day.day);
    if (normalized.isBefore(DateUtils.dateOnly(adminToday()))) return;
    setState(() {
      if (!selectedDates.remove(normalized)) {
        if (selectedDates.length >= 31) {
          error = 'You can select up to 31 dates per event.';
          return;
        }
        selectedDates.add(normalized);
      }
      preview = null;
      error = null;
    });
  }

  void _toggleTemplate(AdminRow row, bool checked) {
    final id = row['id'] as String;
    setState(() {
      if (checked) {
        selectedTemplateTimes[id] = [const TimeOfDay(hour: 8, minute: 0)];
      } else {
        selectedTemplateTimes.remove(id);
      }
      preview = null;
      error = null;
    });
  }

  Future<void> _pickTime(String templateId, {int? index}) async {
    final times = selectedTemplateTimes[templateId]!;
    final initial = index == null
        ? times.last.replacing(hour: (times.last.hour + 1) % 24)
        : times[index];
    final value = await showTimePicker(
      context: context,
      initialTime: initial,
      initialEntryMode: TimePickerEntryMode.input,
      helpText: index == null ? 'Add start time' : 'Edit start time',
    );
    if (value == null || !mounted) return;
    if (index != null && times[index] == value) return;
    if (times.contains(value)) {
      adminMessage(context, 'This task already has that start time.');
      return;
    }
    setState(() {
      if (index == null) {
        times.add(value);
      } else {
        times[index] = value;
      }
      times.sort((a, b) => _minutes(a).compareTo(_minutes(b)));
      preview = null;
      error = null;
    });
  }

  bool get _canGenerate =>
      !busy &&
      eventName.trim().isNotEmpty &&
      selectedDates.isNotEmpty &&
      selectedLocations.isNotEmpty &&
      selectedTemplateTimes.isNotEmpty;

  Future<bool> _confirmConflicts(List<AdminRow> conflicts) async {
    String formatClock(Object? value) {
      final parts = value.toString().split(':');
      if (parts.length < 2) return value.toString();
      return clockLabel(int.parse(parts[0]), int.parse(parts[1]));
    }

    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => Dialog(
            backgroundColor: ModernAdminPalette.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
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
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Task conflict detected',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: ModernAdminPalette.ink,
                                ),
                              ),
                              Text(
                                '${conflicts.length} conflict(s) with existing scheduled tasks',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: ModernAdminPalette.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 280),
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            for (final conflict in conflicts.take(25))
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
                                      '${conflict['date']} · ${conflict['location_path']}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                        color: ModernAdminPalette.amberDark,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'New: ${conflict['event_task']} (${formatClock(conflict['event_start'])}–${formatClock(conflict['event_end'])})',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: ModernAdminPalette.ink,
                                      ),
                                    ),
                                    Text(
                                      'Existing: ${conflict['existing_task']} (${formatClock(conflict['existing_start'])}–${formatClock(conflict['existing_end'])}) · ${conflict['worker_name']}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: ModernAdminPalette.inkSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (conflicts.length > 25)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(
                                  '…and ${conflicts.length - 25} more conflict(s).',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'You can edit times or choose "Schedule Anyway" to allow another worker at the same place and time.',
                      style: TextStyle(
                        fontSize: 13,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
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
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const Text('Cancel / Edit'),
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
  }

  Future<void> _generate({bool allowOverlap = false}) async {
    if (!_canGenerate) return;
    setState(() {
      busy = true;
      error = null;
      preview = null;
    });
    try {
      final scope = <String, dynamic>{
        'event_dates': [for (final d in sortedDates) isoDate(d)],
        'location_ids': selectedLocations.keys.toList(),
        'task_specs': [
          for (final entry in selectedTemplateTimes.entries)
            {
              'template_id': entry.key,
              'start_times': entry.value.map(_clockValue).toList(),
            },
        ],
        'allow_overlap': allowOverlap,
      };
      var result = await widget.data.generateEventDraft(scope);
      if (!mounted) return;
      final conflicts = adminRows(result['conflicts']);
      if (conflicts.isNotEmpty && !allowOverlap) {
        setState(() => busy = false);
        final proceed = await _confirmConflicts(conflicts);
        if (!mounted || !proceed) return;
        setState(() => busy = true);
        result = await widget.data.generateEventDraft({
          ...scope,
          'allow_overlap': true,
        });
        if (!mounted) return;
        setState(() {
          allowOverlapUsed = true;
          preview = result;
        });
      } else {
        setState(() {
          allowOverlapUsed = allowOverlap;
          preview = result;
        });
      }
    } catch (failure) {
      if (mounted) setState(() => error = adminError(failure));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _publish(AdminRow result) async {
    final assigned = AdminDraftDaysView.assignedCount(result);
    final unassigned = AdminDraftDaysView.unassignedCount(result);
    final publishedCount = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PublishEventDialog(
        eventName: eventName.trim(),
        assignedCount: assigned,
        unassignedCount: unassigned,
        dayCount: sortedDates.length,
        onPublish: () async {
          final response = await widget.data.publishEventScheduleDraft(
            eventName: eventName.trim(),
            eventDates: sortedDates,
            templateIds: selectedTemplateTimes.keys.toList(),
            allowOverlap: allowOverlapUsed,
            draft: result,
          );
          return response['count'] as int;
        },
      ),
    );
    if (publishedCount != null && mounted) {
      adminMessage(context, '$publishedCount event work orders published.');
      (widget.onPublished ?? widget.back)();
    }
  }

  void _cancelDraft() {
    setState(() {
      preview = null;
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
        if (widget.saved case final row?)
          _buildPublishedView(row)
        else
          ..._builderWidgets(),
      ],
    ),
  );

  Widget _buildPublishedView(AdminRow row) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row['name'] as String,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: ModernAdminPalette.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${(row['template_titles'] as List).join(', ')} · ${(row['event_dates'] as List).join(', ')} · Malaysia time',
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
        savedEvent!,
        (value) => value == null
            ? const Text('This published event schedule could not be found.')
            : AdminDraftDaysView(result: value['payload'] as AdminRow),
        retry: () => setState(
          () => savedEvent = widget.data.publishedEventSchedule(
            row['id'] as String,
          ),
        ),
      ),
    ],
  );

  List<Widget> _builderWidgets() => [
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add Event Schedule',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: ModernAdminPalette.ink,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Schedule temporary tasks across one or more upcoming dates with automatic conflict detection.',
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
            color: ModernAdminPalette.amberSoft,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: ModernAdminPalette.amberBorder),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.shield_outlined,
                size: 14,
                color: ModernAdminPalette.amberDark,
              ),
              SizedBox(width: 6),
              Text(
                'Conflict Check Active',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: ModernAdminPalette.amberDark,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
    const SizedBox(height: 20),

    // Step 01: Event Details & Calendar
    _EventStepCard(
      stepNumber: '01',
      title: 'Event Details & Dates',
      subtitle: 'Name the event and tap one or more dates on the calendar',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _EventLabel('EVENT NAME'),
          const SizedBox(height: 8),
          SizedBox(
            width: 420,
            child: TextField(
              enabled: !busy,
              maxLength: 120,
              decoration: InputDecoration(
                hintText: 'e.g. TARUMT Convocation or Open Day',
                hintStyle: const TextStyle(
                  color: ModernAdminPalette.inkFaint,
                  fontSize: 13.5,
                ),
                prefixIcon: const Icon(
                  Icons.celebration_outlined,
                  color: ModernAdminPalette.indigo,
                  size: 19,
                ),
                filled: true,
                fillColor: ModernAdminPalette.subtle,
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
              onChanged: (value) => setState(() {
                eventName = value;
                preview = null;
              }),
            ),
          ),
          const SizedBox(height: 10),
          const _EventLabel('EVENT DATES (MULTI-SELECT)'),
          const SizedBox(height: 10),
          _multiDateCalendar(),
        ],
      ),
    ),
    const SizedBox(height: 18),

    // Step 02: Locations
    _EventStepCard(
      stepNumber: '02',
      title: 'Target Locations',
      subtitle: 'Search by building, apply space categories, and select all matching',
      child: AdminLocationPicker(
        data: widget.data,
        selected: selectedLocations,
        disabled: busy,
        embedded: true,
        title: 'Locations',
        onChanged: () => setState(() {
          preview = null;
          error = null;
        }),
      ),
    ),
    const SizedBox(height: 18),

    // Step 03: Temporary Tasks & Start Times
    _EventStepCard(
      stepNumber: '03',
      title: 'Temporary Tasks & Start Times',
      subtitle: 'Select one or more Temporary templates and pick exact start times',
      child: AdminLoad(
        temporaryTemplates,
        (rows) {
          if (rows.isEmpty) {
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: ModernAdminPalette.subtle,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'No active Temporary task templates found. Create a Temporary task template in Task Template first.',
                style: TextStyle(color: ModernAdminPalette.inkMuted),
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final row in rows)
                    _EventTemplateChip(
                      title: row['title'] as String,
                      duration: '${row['duration_minutes']} min',
                      selected: selectedTemplateTimes.containsKey(row['id']),
                      disabled: busy,
                      onTap: () => _toggleTemplate(
                        row,
                        !selectedTemplateTimes.containsKey(row['id']),
                      ),
                    ),
                ],
              ),
              for (final row in rows)
                if (selectedTemplateTimes[row['id']] case final times?) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.canvas,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: ModernAdminPalette.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Start times for ${row['title']} (Malaysia time)',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (final (index, time) in times.indexed)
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
                                          : () => _pickTime(
                                              row['id'] as String,
                                              index: index,
                                            ),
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
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color:
                                                  ModernAdminPalette.indigoDark,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (times.length > 1) ...[
                                      const SizedBox(width: 6),
                                      InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: busy
                                            ? null
                                            : () => setState(() {
                                                times.removeAt(index);
                                                preview = null;
                                              }),
                                        child: const Icon(
                                          Icons.close_rounded,
                                          size: 15,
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
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: busy
                                  ? null
                                  : () => _pickTime(row['id'] as String),
                              icon: const Icon(Icons.add_rounded, size: 17),
                              label: const Text(
                                'Add time',
                                style: TextStyle(fontWeight: FontWeight.w600),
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
        },
        retry: () => setState(
          () => temporaryTemplates = widget.data.templatesByFrequency(
            'temporary',
          ),
        ),
      ),
    ),
    const SizedBox(height: 18),

    // Dark Slate Action Bar
    Container(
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
                      Text(
                        eventName.trim().isEmpty
                            ? 'Configure event schedule'
                            : eventName.trim(),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        '${selectedDates.length} day(s) · ${selectedLocations.length} location(s) · ${selectedTemplateTimes.length} task(s)',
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
                onPressed: _canGenerate ? () => _generate() : null,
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
    ),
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
                      'Event Draft Ready',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    Text(
                      'Unsaved preview — click Publish to dispatch tasks, or Cancel to discard.',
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
                  onPressed: _cancelDraft,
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
                  onPressed:
                      AdminDraftDaysView.assignedCount(result) +
                              AdminDraftDaysView.unassignedCount(result) >
                          0
                      ? () => _publish(result)
                      : null,
                  icon: const Icon(Icons.publish_rounded, size: 18),
                  label: const Text(
                    'Publish event',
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
  ];

  Widget _multiDateCalendar() {
    final today = DateUtils.dateOnly(adminToday());
    final firstOfMonth = DateTime(calendarMonth.year, calendarMonth.month, 1);
    final daysInMonth = DateUtils.getDaysInMonth(
      calendarMonth.year,
      calendarMonth.month,
    );
    final leadingBlanks = firstOfMonth.weekday - 1;
    final localizations = MaterialLocalizations.of(context);
    const weekdayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    return Wrap(
      spacing: 20,
      runSpacing: 16,
      crossAxisAlignment: WrapCrossAlignment.start,
      children: [
        Container(
          width: 340,
          padding: const EdgeInsets.all(14),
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
                    tooltip: 'Previous month',
                    onPressed: busy
                        ? null
                        : () => setState(
                            () => calendarMonth = DateTime(
                              calendarMonth.year,
                              calendarMonth.month - 1,
                            ),
                          ),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Text(
                    localizations.formatMonthYear(calendarMonth),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next month',
                    onPressed: busy
                        ? null
                        : () => setState(
                            () => calendarMonth = DateTime(
                              calendarMonth.year,
                              calendarMonth.month + 1,
                            ),
                          ),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final label in weekdayLabels)
                    Expanded(
                      child: Center(
                        child: Text(
                          label,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: leadingBlanks + daysInMonth,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                ),
                itemBuilder: (context, index) {
                  if (index < leadingBlanks) return const SizedBox.shrink();
                  final dayNum = index - leadingBlanks + 1;
                  final date = DateTime(
                    calendarMonth.year,
                    calendarMonth.month,
                    dayNum,
                  );
                  final isPast = date.isBefore(today);
                  final isSelected = selectedDates.contains(date);
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: busy || isPast ? null : () => _toggleDate(date),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: isSelected
                            ? ModernAdminPalette.indigo
                            : date == today
                            ? ModernAdminPalette.indigoSoft
                            : null,
                        border: date == today && !isSelected
                            ? Border.all(
                                color: ModernAdminPalette.indigoBorder,
                              )
                            : null,
                      ),
                      child: Text(
                        '$dayNum',
                        style: TextStyle(
                          fontSize: 13,
                          color: isSelected
                              ? Colors.white
                              : isPast
                              ? ModernAdminPalette.inkFaint
                              : ModernAdminPalette.ink,
                          fontWeight: isSelected || date == today
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 220, maxWidth: 360),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                selectedDates.isEmpty
                    ? 'No dates selected yet'
                    : '${selectedDates.length} date(s) selected',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: ModernAdminPalette.ink,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Tap 1, 2, 3, or more days on the calendar (consecutive or non-consecutive).',
                style: TextStyle(
                  fontSize: 12.5,
                  color: ModernAdminPalette.inkMuted,
                ),
              ),
              if (selectedDates.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final date in sortedDates)
                      Container(
                        padding: const EdgeInsets.only(
                          left: 10,
                          right: 6,
                          top: 5,
                          bottom: 5,
                        ),
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.indigoSoft,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: ModernAdminPalette.indigoBorder,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isoDate(date),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: ModernAdminPalette.indigoDark,
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: busy ? null : () => _toggleDate(date),
                              child: const Icon(
                                Icons.close_rounded,
                                size: 14,
                                color: ModernAdminPalette.indigo,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _EventStepCard extends StatelessWidget {
  const _EventStepCard({
    required this.stepNumber,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String stepNumber;
  final String title;
  final String subtitle;
  final Widget child;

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

class _EventLabel extends StatelessWidget {
  const _EventLabel(this.text);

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

class _EventTemplateChip extends StatelessWidget {
  const _EventTemplateChip({
    required this.title,
    required this.duration,
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  final String title;
  final String duration;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: disabled ? null : onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: selected
            ? ModernAdminPalette.indigoSoft
            : ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected
              ? ModernAdminPalette.indigo
              : ModernAdminPalette.border,
          width: selected ? 1.7 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            selected ? Icons.check_circle_rounded : Icons.circle_outlined,
            size: 18,
            color: selected
                ? ModernAdminPalette.indigo
                : ModernAdminPalette.inkFaint,
          ),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: selected
                  ? ModernAdminPalette.indigoDark
                  : ModernAdminPalette.ink,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: selected ? Colors.white : ModernAdminPalette.subtle,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              duration,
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
  );
}

class _PublishEventDialog extends StatefulWidget {
  const _PublishEventDialog({
    required this.eventName,
    required this.assignedCount,
    required this.unassignedCount,
    required this.dayCount,
    required this.onPublish,
  });

  final String eventName;
  final int assignedCount;
  final int unassignedCount;
  final int dayCount;
  final Future<int> Function() onPublish;

  @override
  State<_PublishEventDialog> createState() => _PublishEventDialogState();
}

class _PublishEventDialogState extends State<_PublishEventDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final count = await widget.onPublish();
      if (mounted) Navigator.pop(context, count);
    } catch (failure) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = adminError(failure);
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
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.emeraldSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ModernAdminPalette.emeraldBorder),
                  ),
                  child: const Icon(
                    Icons.publish_rounded,
                    color: ModernAdminPalette.emerald,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Publish event schedule?',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      Text(
                        'Dispatch assigned tasks to workers immediately.',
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
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: ModernAdminPalette.canvas,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: ModernAdminPalette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.eventName,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.unassignedCount > 0
                        ? '${widget.assignedCount} assigned · ${widget.unassignedCount} to Needs coverage · ${widget.dayCount} ${widget.dayCount == 1 ? 'day' : 'days'}'
                        : '${widget.assignedCount} work ${widget.assignedCount == 1 ? 'order' : 'orders'} · ${widget.dayCount} ${widget.dayCount == 1 ? 'day' : 'days'}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: ModernAdminPalette.indigoDark,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              widget.unassignedCount > 0
                  ? 'Publish ${widget.assignedCount} assigned work order(s) to workers’ My tasks and send ${widget.unassignedCount} unassigned task(s) to Needs coverage for manual assignment.'
                  : 'Create ${widget.assignedCount} work orders for "${widget.eventName}" across ${widget.dayCount} day(s). Published tasks will appear in workers’ My tasks and the Event Schedule table.',
              style: const TextStyle(
                fontSize: 13.5,
                color: ModernAdminPalette.inkSecondary,
                height: 1.45,
              ),
            ),
            if (_error case final msg?) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.roseSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: ModernAdminPalette.roseBorder),
                ),
                child: Text(
                  msg,
                  style: const TextStyle(
                    fontSize: 13,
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
                      horizontal: 18,
                      vertical: 13,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: const Text(
                    'Cancel',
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
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: _busy ? null : _confirm,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.publish_rounded, size: 18),
                  label: Text(
                    _busy ? 'Publishing…' : 'Publish',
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
  );
}
