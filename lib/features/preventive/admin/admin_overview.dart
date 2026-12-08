import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';
import '../../workforce/worker_leave_repository.dart';
import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
import 'admin_overview_chart.dart';
import 'admin_widgets.dart';

enum AdminOverviewDestination {
  scheduledToday,
  overdue,
  approvals,
  coverage,
  leave,
}

class AdminOverview extends StatefulWidget {
  const AdminOverview({super.key, required this.data, required this.open});

  final AdminData data;
  final ValueChanged<AdminOverviewDestination> open;

  @override
  State<AdminOverview> createState() => _AdminOverviewState();
}

class _AdminOverviewState extends State<AdminOverview> {
  late var _snapshot = widget.data.overview();
  Future<AdminOverviewTrend>? _trendOptions;
  Future<AdminOverviewTrend>? _filteredTrend;
  String _building = '';
  String _taskType = '';
  int _days = 7;

  void _refresh() => setState(() {
    _snapshot = widget.data.overview();
    _trendOptions = null;
    _filteredTrend = null;
  });

  void _filter({required String building, required String taskType}) {
    if (building == _building && taskType == _taskType) return;
    setState(() {
      _building = building;
      _taskType = taskType;
      _filteredTrend = null;
    });
  }

  @override
  Widget build(BuildContext context) => AdminLoad(
    _snapshot,
    (snapshot) => Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Modern Hero Header
          Wrap(
            spacing: 16,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Campus Operations',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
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
                            const Icon(
                              Icons.calendar_today_rounded,
                              size: 13,
                              color: ModernAdminPalette.indigo,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${dateLabel(snapshot.today)} · Malaysia time',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: ModernAdminPalette.indigoDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: ModernAdminPalette.ink,
                  backgroundColor: ModernAdminPalette.surface,
                  side: const BorderSide(color: ModernAdminPalette.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 13,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _refresh,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text(
                  'Refresh overview',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          _summary(snapshot),
          const SizedBox(height: 22),
          LayoutBuilder(
            builder: (context, size) {
              final queue = _attention(snapshot);
              final trend = _trend();
              if (size.maxWidth < 780) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [queue, const SizedBox(height: 18), trend],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: queue),
                  const SizedBox(width: 18),
                  Expanded(flex: 6, child: trend),
                ],
              );
            },
          ),
        ],
      ),
    ),
    retry: _refresh,
  );

  Widget _summary(AdminOverviewSnapshot snapshot) => LayoutBuilder(
    builder: (context, size) {
      const gap = 14.0;
      final columns = size.maxWidth >= 820
          ? 4
          : size.maxWidth >= 440
          ? 2
          : 1;
      final width = (size.maxWidth - gap * (columns - 1)) / columns;

      final cards = [
        (
          key: 'scheduled_today',
          title: 'Scheduled today',
          subtitle: 'Preventive work orders',
          icon: Icons.calendar_today_rounded,
          accent: ModernAdminPalette.indigo,
          accentSoft: ModernAdminPalette.indigoSoft,
          accentBorder: ModernAdminPalette.indigoBorder,
          alertWhenNonZero: false,
          destination: AdminOverviewDestination.scheduledToday,
        ),
        (
          key: 'overdue',
          title: 'Overdue tasks',
          subtitle: 'Unfinished from earlier days',
          icon: Icons.running_with_errors_rounded,
          accent: ModernAdminPalette.rose,
          accentSoft: ModernAdminPalette.roseSoft,
          accentBorder: ModernAdminPalette.roseBorder,
          alertWhenNonZero: true,
          destination: AdminOverviewDestination.overdue,
        ),
        (
          key: 'awaiting_approval',
          title: 'Awaiting approval',
          subtitle: 'Submitted by workers',
          icon: Icons.fact_check_outlined,
          accent: const Color(0xFF0284C7),
          accentSoft: const Color(0xFFF0F9FF),
          accentBorder: const Color(0xFFBAE6FD),
          alertWhenNonZero: false,
          destination: AdminOverviewDestination.approvals,
        ),
        (
          key: 'needs_coverage',
          title: 'Needs coverage',
          subtitle: 'Upcoming unassigned work',
          icon: Icons.person_search_outlined,
          accent: ModernAdminPalette.amber,
          accentSoft: ModernAdminPalette.amberSoft,
          accentBorder: ModernAdminPalette.amberBorder,
          alertWhenNonZero: true,
          destination: AdminOverviewDestination.coverage,
        ),
      ];

      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final card in cards)
            SizedBox(
              width: width,
              child: _ModernKpiCard(
                title: card.title,
                subtitle: card.subtitle,
                count: snapshot.counts[card.key] ?? 0,
                icon: card.icon,
                accent: card.accent,
                accentSoft: card.accentSoft,
                accentBorder: card.accentBorder,
                highlightBorder:
                    card.alertWhenNonZero &&
                    (snapshot.counts[card.key] ?? 0) > 0,
                onTap: () => widget.open(card.destination),
              ),
            ),
        ],
      );
    },
  );

  Widget _attention(AdminOverviewSnapshot snapshot) {
    final tasks = {
      for (final row in snapshot.taskQueue) row['kind'] as String: row,
    };
    final leave = snapshot.leave;
    final rows = [
      for (final (kind, status, icon, destination) in [
        (
          'overdue',
          'Overdue',
          Icons.error_outline_rounded,
          AdminOverviewDestination.overdue,
        ),
        (
          'coverage',
          'Needs coverage',
          Icons.person_off_outlined,
          AdminOverviewDestination.coverage,
        ),
        (
          'approval',
          'Review evidence',
          Icons.fact_check_outlined,
          AdminOverviewDestination.approvals,
        ),
      ])
        if (tasks[kind] case final row?)
          _attentionRow(
            title: row['title'] as String,
            detail: [
              if (row['location'] case final String location) location,
              if (row['event_at'] case final String time) malaysiaStamp(time),
            ].join(' · '),
            status: status,
            icon: icon,
            destination: destination,
          ),
      if (leave != null)
        _attentionRow(
          title: leaveTypes[leave['leave_type']] ?? 'Leave request',
          detail: leavePeriod(
            DateTime.parse(leave['starts_on'] as String),
            DateTime.parse(leave['ends_on'] as String),
          ),
          status: 'Review leave',
          icon: Icons.event_busy_outlined,
          destination: AdminOverviewDestination.leave,
        ),
    ];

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
                    color: rows.isEmpty
                        ? ModernAdminPalette.emeraldSoft
                        : ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    rows.isEmpty
                        ? Icons.check_circle_outline_rounded
                        : Icons.notifications_active_outlined,
                    color: rows.isEmpty
                        ? ModernAdminPalette.emerald
                        : ModernAdminPalette.rose,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Needs attention',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      Text(
                        'Priority items awaiting action',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: rows.isEmpty
                        ? ModernAdminPalette.emeraldSoft
                        : ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    rows.isEmpty ? 'All clear' : '${rows.length} open',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: rows.isEmpty
                          ? ModernAdminPalette.emeraldDark
                          : ModernAdminPalette.roseDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: ModernAdminPalette.border),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 36),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.verified_outlined,
                      color: ModernAdminPalette.emerald,
                      size: 32,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'No items need attention',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'All preventive work orders and requests are up to date.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            Container(
              color: ModernAdminPalette.canvas,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: const Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      'ITEM',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: Text(
                      'STATUS',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: ModernAdminPalette.border),
            for (final (index, row) in rows.indexed) ...[
              if (index > 0)
                const Divider(height: 1, color: ModernAdminPalette.subtle),
              row,
            ],
          ],
        ],
      ),
    );
  }

  Widget _attentionRow({
    required String title,
    required String detail,
    required String status,
    required IconData icon,
    required AdminOverviewDestination destination,
  }) {
    final (fg, bg, border, dot) = switch (destination) {
      AdminOverviewDestination.overdue => (
        ModernAdminPalette.roseDark,
        ModernAdminPalette.roseSoft,
        ModernAdminPalette.roseBorder,
        ModernAdminPalette.rose,
      ),
      AdminOverviewDestination.coverage => (
        ModernAdminPalette.amberDark,
        ModernAdminPalette.amberSoft,
        ModernAdminPalette.amberBorder,
        ModernAdminPalette.amber,
      ),
      AdminOverviewDestination.leave => (
        const Color(0xFF6D28D9),
        const Color(0xFFF5F3FF),
        const Color(0xFFDDD6FE),
        const Color(0xFF7C3AED),
      ),
      _ => (
        ModernAdminPalette.indigoDark,
        ModernAdminPalette.indigoSoft,
        ModernAdminPalette.indigoBorder,
        ModernAdminPalette.indigo,
      ),
    };

    return InkWell(
      onTap: () => widget.open(destination),
      hoverColor: ModernAdminPalette.canvas,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(icon, size: 17, color: dot),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        if (detail.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            detail,
                            style: const TextStyle(
                              fontSize: 12,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.circle, size: 7, color: dot),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              status,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: fg,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: ModernAdminPalette.inkFaint,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _trend() {
    return Container(
      decoration: BoxDecoration(
        color: ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ModernAdminPalette.border),
        boxShadow: ModernAdminPalette.cardShadow,
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: ModernAdminPalette.indigoSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.insights_rounded,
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
                      'Task completion',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    Text(
                      'Work orders by scheduled date',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              // Modern 7D / 30D segmented toggle
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.subtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: ModernAdminPalette.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (days, label) in const [(7, '7D'), (30, '30D')])
                      InkWell(
                        borderRadius: BorderRadius.circular(7),
                        onTap: () => setState(() => _days = days),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: _days == days
                                ? ModernAdminPalette.surface
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                            boxShadow: _days == days
                                ? const [
                                    BoxShadow(
                                      color: Color(0x120F172A),
                                      blurRadius: 4,
                                      offset: Offset(0, 1),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _days == days
                                  ? ModernAdminPalette.indigoDark
                                  : ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, color: ModernAdminPalette.subtle),
          const SizedBox(height: 16),
          AdminLoad(
            _trendOptions ??= widget.data.overviewTrend(),
            (trend) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _trendFilters(trend),
                const SizedBox(height: 18),
                if (_building.isEmpty && _taskType.isEmpty)
                  _chart(trend)
                else
                  AdminLoad(
                    _filteredTrend ??= widget.data.overviewTrend(
                      buildingId: _building.isEmpty ? null : _building,
                      taskType: _taskType.isEmpty ? null : _taskType,
                    ),
                    _chart,
                    retry: () => setState(() => _filteredTrend = null),
                  ),
              ],
            ),
            retry: () => setState(() => _trendOptions = null),
          ),
        ],
      ),
    );
  }

  Widget _trendFilters(AdminOverviewTrend trend) {
    final buildings = {
      '': 'All locations',
      ...trend.buildings,
      if (_building.isNotEmpty && !trend.buildings.containsKey(_building))
        _building: 'Unavailable building',
    };
    final taskTypes = {
      '': 'All task types',
      for (final taskType in trend.taskTypes) taskType: taskType,
      if (_taskType.isNotEmpty && !trend.taskTypes.contains(_taskType))
        _taskType: _taskType,
    };

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _ModernFilterDropdown(
          icon: Icons.apartment_rounded,
          value: _building,
          options: buildings,
          onChanged: (value) => _filter(building: value, taskType: _taskType),
        ),
        _ModernFilterDropdown(
          icon: Icons.category_outlined,
          value: _taskType,
          options: taskTypes,
          onChanged: (value) => _filter(building: _building, taskType: value),
        ),
      ],
    );
  }

  Widget _chart(AdminOverviewTrend trend) {
    final days = trend.days;
    final visible = days.sublist((days.length - _days).clamp(0, days.length));
    return AdminOverviewChart(
      key: ValueKey((_days, _building, _taskType)),
      days: visible,
    );
  }
}

class _ModernKpiCard extends StatelessWidget {
  const _ModernKpiCard({
    required this.title,
    required this.subtitle,
    required this.count,
    required this.icon,
    required this.accent,
    required this.accentSoft,
    required this.accentBorder,
    required this.highlightBorder,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final int count;
  final IconData icon;
  final Color accent;
  final Color accentSoft;
  final Color accentBorder;
  final bool highlightBorder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: highlightBorder ? accentBorder : ModernAdminPalette.border,
          width: highlightBorder ? 1.5 : 1,
        ),
        boxShadow: ModernAdminPalette.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          hoverColor: ModernAdminPalette.canvas,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: accentSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(icon, color: accent, size: 19),
                    ),
                    const Spacer(),
                    const Icon(
                      Icons.arrow_outward_rounded,
                      color: ModernAdminPalette.inkFaint,
                      size: 18,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                    color: highlightBorder ? accent : ModernAdminPalette.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: ModernAdminPalette.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModernFilterDropdown extends StatelessWidget {
  const _ModernFilterDropdown({
    required this.icon,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final IconData icon;
  final String value;
  final Map<String, String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final active = value.isNotEmpty;
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: active
            ? ModernAdminPalette.indigoSoft
            : ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: active
              ? ModernAdminPalette.indigoBorder
              : ModernAdminPalette.border,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          dropdownColor: ModernAdminPalette.surface,
          borderRadius: BorderRadius.circular(12),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 18,
            color: ModernAdminPalette.inkMuted,
          ),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: active
                ? ModernAdminPalette.indigoDark
                : ModernAdminPalette.inkSecondary,
          ),
          items: [
            for (final entry in options.entries)
              DropdownMenuItem(
                value: entry.key,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (entry.key == '') ...[
                      Icon(
                        icon,
                        size: 15,
                        color: active
                            ? ModernAdminPalette.indigo
                            : ModernAdminPalette.inkMuted,
                      ),
                      const SizedBox(width: 7),
                    ],
                    Text(entry.value),
                  ],
                ),
              ),
          ],
          onChanged: (next) {
            if (next != null) onChanged(next);
          },
        ),
      ),
    );
  }
}
