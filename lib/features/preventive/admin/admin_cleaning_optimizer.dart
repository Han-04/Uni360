import 'package:flutter/material.dart';

import 'admin_data.dart';
import 'admin_event_schedule.dart';
import 'admin_location_picker.dart';
import 'admin_routine_optimizer.dart';
import 'admin_widgets.dart';

class AdminCleaningOptimizer extends StatefulWidget {
  const AdminCleaningOptimizer({super.key, required this.data});

  final AdminData data;

  @override
  State<AdminCleaningOptimizer> createState() => _AdminCleaningOptimizerState();
}

class _AdminCleaningOptimizerState extends State<AdminCleaningOptimizer> {
  late var eventSchedules = widget.data.publishedEventSchedules(0);
  late var routineDrafts = widget.data.routineDrafts(0);
  AdminRow? selectedRoutine;
  AdminRow? selectedEvent;
  bool creatingEvent = false;
  bool previewingRoutine = false;
  int routinePage = 0;
  int page = 0;

  void listSchedules([int? nextPage]) {
    setState(() {
      selectedEvent = null;
      creatingEvent = false;
      page = nextPage ?? page;
      eventSchedules = widget.data.publishedEventSchedules(page);
    });
    Scrollable.maybeOf(context)?.position.jumpTo(0);
  }

  void showRoutineDrafts([int nextPage = 0]) {
    setState(() {
      selectedRoutine = null;
      previewingRoutine = false;
      routinePage = nextPage;
      routineDrafts = widget.data.routineDrafts(nextPage);
    });
    Scrollable.maybeOf(context)?.position.jumpTo(0);
  }

  void openRoutineDraft(AdminRow row) {
    setState(() => selectedRoutine = row);
    Scrollable.maybeOf(context)?.position.jumpTo(0);
  }

  void openEventSchedule([AdminRow? row]) {
    setState(() {
      creatingEvent = row == null;
      selectedEvent = row;
    });
    Scrollable.maybeOf(context)?.position.jumpTo(0);
  }

  ({Color fg, Color bg, Color border}) _kindStyle(Object? kind) =>
      switch (kind?.toString()) {
        'monthly' => (
          fg: const Color(0xFF6D28D9),
          bg: const Color(0xFFF5F3FF),
          border: const Color(0xFFDDD6FE),
        ),
        'weekly' => (
          fg: const Color(0xFF0369A1),
          bg: const Color(0xFFF0F9FF),
          border: const Color(0xFFBAE6FD),
        ),
        _ => (
          fg: ModernAdminPalette.indigoDark,
          bg: ModernAdminPalette.indigoSoft,
          border: ModernAdminPalette.indigoBorder,
        ),
      };

  IconData _taskIcon(List<dynamic> titles) {
    final joined = titles.join(' ').toLowerCase();
    if (joined.contains('patrol')) return Icons.shield_outlined;
    if (joined.contains('toilet')) return Icons.wc_rounded;
    if (joined.contains('mop') || joined.contains('sweep')) {
      return Icons.cleaning_services_outlined;
    }
    if (joined.contains('air-cond') || joined.contains('aircond')) {
      return Icons.ac_unit_rounded;
    }
    if (joined.contains('lift') || joined.contains('escalator')) {
      return Icons.elevator_outlined;
    }
    return Icons.task_alt_rounded;
  }

  @override
  Widget build(BuildContext context) {
    if (creatingEvent || selectedEvent != null) {
      return AdminEventSchedule(
        data: widget.data,
        saved: selectedEvent,
        back: () => listSchedules(creatingEvent ? 0 : page),
        onPublished: () => listSchedules(0),
      );
    }
    if (previewingRoutine || selectedRoutine != null) {
      return AdminRoutineOptimizer(
        data: widget.data,
        saved: selectedRoutine,
        back: () => showRoutineDrafts(previewingRoutine ? 0 : routinePage),
        onPublished: () => showRoutineDrafts(0),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Modern Hero Header
          Wrap(
            spacing: 16,
            runSpacing: 14,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Auto Schedule Task',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Generate and manage OR-Tools optimized campus routines and special event schedules.',
                    style: TextStyle(
                      fontSize: 14,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ModernAdminPalette.indigoDark,
                      backgroundColor: ModernAdminPalette.surface,
                      side: const BorderSide(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => openEventSchedule(),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text(
                      'Add event schedule',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.indigo,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => setState(() => previewingRoutine = true),
                    icon: const Icon(Icons.bolt_rounded, size: 19),
                    label: const Text(
                      'Generate routine schedule',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Routine Task Card
          _buildRoutineSection(),
          const SizedBox(height: 24),

          // Event Schedule Card
          _buildEventSection(),
        ],
      ),
    );
  }

  Widget _buildRoutineSection() {
    return Container(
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
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.indigoSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.repeat_rounded,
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
                        'Routine Task',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      Text(
                        'Published daily, weekly, and monthly schedules',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh routine schedules',
                  onPressed: () => showRoutineDrafts(routinePage),
                  icon: const Icon(
                    Icons.refresh_rounded,
                    size: 20,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: ModernAdminPalette.border),
          AdminLoad(
            routineDrafts,
            (rows) {
              final visible = rows.take(15).toList();
              if (visible.isEmpty) {
                return _EmptyTableState(
                  icon: Icons.event_repeat_rounded,
                  title: 'No published routine schedules yet',
                  subtitle:
                      'Click "Generate routine schedule" above to create and publish a daily, weekly, or monthly schedule.',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    color: ModernAdminPalette.canvas,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    child: const Row(
                      children: [
                        Expanded(flex: 4, child: _HeaderCell('SCHEDULE')),
                        Expanded(flex: 2, child: _HeaderCell('DATES')),
                        Expanded(flex: 2, child: _HeaderCell('PUBLISHED')),
                        Expanded(flex: 2, child: _HeaderCell('STATUS')),
                        SizedBox(
                          width: 116,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: _HeaderCell('ACTIONS'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: ModernAdminPalette.border),
                  for (var i = 0; i < visible.length; i++) ...[
                    _buildRoutineRow(visible[i]),
                    if (i < visible.length - 1)
                      const Divider(height: 1, color: ModernAdminPalette.subtle),
                  ],
                  if (routinePage > 0 || rows.length > 15) ...[
                    const Divider(height: 1, color: ModernAdminPalette.border),
                    _ModernPagerBar(
                      page: routinePage,
                      hasNext: rows.length > 15,
                      onChange: showRoutineDrafts,
                    ),
                  ],
                ],
              );
            },
            retry: () => showRoutineDrafts(routinePage),
          ),
        ],
      ),
    );
  }

  Widget _buildRoutineRow(AdminRow row) {
    final titles = row['template_titles'] as List;
    final style = _kindStyle(row['schedule_kind']);
    final dateText = row['first_date'] == row['last_date']
        ? row['first_date'].toString()
        : '${row['first_date']} – ${row['last_date']}';

    return InkWell(
      onTap: () => openRoutineDraft(row),
      hoverColor: ModernAdminPalette.canvas,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: style.bg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: style.border),
                    ),
                    child: Icon(_taskIcon(titles), size: 18, color: style.fg),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titles.join(', '),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: style.bg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            routineKindLabel(row['schedule_kind']),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: style.fg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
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
                    color: ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    dateText,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: ModernAdminPalette.inkSecondary,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                malaysiaStamp(row['published_at']),
                style: const TextStyle(
                  fontSize: 13,
                  color: ModernAdminPalette.inkMuted,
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
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.emeraldSoft,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: ModernAdminPalette.emeraldBorder,
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.circle,
                        size: 7,
                        color: ModernAdminPalette.emerald,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Published',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.emeraldDark,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 116,
              child: Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ModernAdminPalette.inkSecondary,
                    backgroundColor: ModernAdminPalette.surface,
                    side: const BorderSide(color: ModernAdminPalette.border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => openRoutineDraft(row),
                  icon: const Icon(
                    Icons.visibility_outlined,
                    size: 17,
                    color: ModernAdminPalette.indigo,
                  ),
                  label: const Text(
                    'View',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEventSection() {
    return Container(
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
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.amberSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.event_available_rounded,
                    color: ModernAdminPalette.amber,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Event Schedule',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      Text(
                        'Published ad-hoc and multi-day special campus event tasks',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh event schedules',
                  onPressed: () => listSchedules(page),
                  icon: const Icon(
                    Icons.refresh_rounded,
                    size: 20,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ),
                const SizedBox(width: 6),
                FilledButton.tonalIcon(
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
                  onPressed: () => openEventSchedule(),
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text(
                    'Add event schedule',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: ModernAdminPalette.border),
          AdminLoad(
            eventSchedules,
            (rows) {
              final visible = rows.take(15).toList();
              if (visible.isEmpty) {
                return const _EmptyTableState(
                  icon: Icons.celebration_outlined,
                  title: 'No published event schedules yet',
                  subtitle:
                      'Click "Add event schedule" to schedule temporary tasks for upcoming campus events.',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    color: ModernAdminPalette.canvas,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    child: const Row(
                      children: [
                        Expanded(flex: 3, child: _HeaderCell('EVENT')),
                        Expanded(flex: 2, child: _HeaderCell('DATES')),
                        Expanded(flex: 3, child: _HeaderCell('TASKS')),
                        Expanded(flex: 2, child: _HeaderCell('PUBLISHED')),
                        SizedBox(
                          width: 116,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: _HeaderCell('ACTIONS'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: ModernAdminPalette.border),
                  for (var i = 0; i < visible.length; i++) ...[
                    _buildEventRow(visible[i]),
                    if (i < visible.length - 1)
                      const Divider(height: 1, color: ModernAdminPalette.subtle),
                  ],
                  if (page > 0 || rows.length > 15) ...[
                    const Divider(height: 1, color: ModernAdminPalette.border),
                    _ModernPagerBar(
                      page: page,
                      hasNext: rows.length > 15,
                      onChange: listSchedules,
                    ),
                  ],
                ],
              );
            },
            retry: () => listSchedules(),
          ),
        ],
      ),
    );
  }

  Widget _buildEventRow(AdminRow row) {
    final dates = (row['event_dates'] as List).cast<Object?>();
    final tasks = (row['template_titles'] as List).cast<Object?>();
    return InkWell(
      onTap: () => openEventSchedule(row),
      hoverColor: ModernAdminPalette.canvas,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.amberSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: ModernAdminPalette.amberBorder,
                      ),
                    ),
                    child: const Icon(
                      Icons.event_note_rounded,
                      size: 18,
                      color: ModernAdminPalette.amberDark,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      row['name'].toString(),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 2,
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final d in dates.take(2))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.subtle,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        d.toString(),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: ModernAdminPalette.inkSecondary,
                        ),
                      ),
                    ),
                  if (dates.length > 2)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.indigoSoft,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        '+${dates.length - 2}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.indigoDark,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  tasks.join(', '),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: ModernAdminPalette.inkSecondary,
                  ),
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                malaysiaStamp(row['published_at']),
                style: const TextStyle(
                  fontSize: 13,
                  color: ModernAdminPalette.inkMuted,
                ),
              ),
            ),
            SizedBox(
              width: 116,
              child: Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ModernAdminPalette.inkSecondary,
                    backgroundColor: ModernAdminPalette.surface,
                    side: const BorderSide(color: ModernAdminPalette.border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => openEventSchedule(row),
                  icon: const Icon(
                    Icons.visibility_outlined,
                    size: 17,
                    color: ModernAdminPalette.indigo,
                  ),
                  label: const Text(
                    'View',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell(this.text);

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

class _EmptyTableState extends StatelessWidget {
  const _EmptyTableState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
    child: Center(
      child: Column(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: ModernAdminPalette.subtle,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: ModernAdminPalette.inkFaint, size: 24),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: ModernAdminPalette.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: ModernAdminPalette.inkMuted,
            ),
          ),
        ],
      ),
    ),
  );
}

class _ModernPagerBar extends StatelessWidget {
  const _ModernPagerBar({
    required this.page,
    required this.hasNext,
    required this.onChange,
  });

  final int page;
  final bool hasNext;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) => Container(
    color: ModernAdminPalette.canvas,
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
    child: Row(
      children: [
        Text(
          'Page ${page + 1}',
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: ModernAdminPalette.inkMuted,
          ),
        ),
        const Spacer(),
        IconButton(
          tooltip: 'Previous page',
          onPressed: page > 0 ? () => onChange(page - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded, size: 20),
        ),
        IconButton(
          tooltip: 'Next page',
          onPressed: hasNext ? () => onChange(page + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded, size: 20),
        ),
      ],
    ),
  );
}
