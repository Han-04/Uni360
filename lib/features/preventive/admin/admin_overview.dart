import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../workforce/worker_leave_repository.dart';
import 'admin_data.dart';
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
    (snapshot) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminHeading(
          'Campus operations',
          subtitle: '${dateLabel(snapshot.today)} · Malaysia time',
          actions: [
            AdminCommandButton(
              onPressed: _refresh,
              icon: Icons.refresh,
              label: 'Refresh overview',
            ),
          ],
        ),
        _summary(snapshot),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, size) {
            final queue = _attention(snapshot);
            final trend = _trend();
            if (size.maxWidth < 720) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [queue, const SizedBox(height: 16), trend],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: queue),
                const SizedBox(width: 16),
                Expanded(flex: 6, child: trend),
              ],
            );
          },
        ),
      ],
    ),
    retry: _refresh,
  );

  Widget _summary(AdminOverviewSnapshot snapshot) => LayoutBuilder(
    builder: (context, size) {
      const gap = 12.0;
      final columns = size.maxWidth >= 770
          ? 4
          : size.maxWidth >= 400
          ? 2
          : 1;
      final width = (size.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final (key, title, subtitle, icon, destination) in [
            (
              'scheduled_today',
              'Scheduled today',
              'Preventive work orders',
              Icons.calendar_today_outlined,
              AdminOverviewDestination.scheduledToday,
            ),
            (
              'overdue',
              'Overdue tasks',
              'Unfinished from earlier days',
              Icons.running_with_errors_outlined,
              AdminOverviewDestination.overdue,
            ),
            (
              'awaiting_approval',
              'Awaiting approval',
              'Submitted by workers',
              Icons.fact_check_outlined,
              AdminOverviewDestination.approvals,
            ),
            (
              'needs_coverage',
              'Needs coverage',
              'Upcoming unassigned work',
              Icons.person_search_outlined,
              AdminOverviewDestination.coverage,
            ),
          ])
            SizedBox(
              width: width,
              child: _OverviewPanel(
                onTap: () => widget.open(destination),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          icon,
                          color: Theme.of(context).colorScheme.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(title)),
                        const Icon(
                          Icons.chevron_right,
                          color: AppColors.muted,
                          size: 18,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${snapshot.counts[key]}',
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _attention(AdminOverviewSnapshot snapshot) {
    final theme = Theme.of(context);
    final headerStyle = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    final tasks = {
      for (final row in snapshot.taskQueue) row['kind'] as String: row,
    };
    final leave = snapshot.leave;
    final rows = [
      for (final (kind, status, destination) in [
        ('overdue', 'Overdue', AdminOverviewDestination.overdue),
        ('coverage', 'Needs coverage', AdminOverviewDestination.coverage),
        ('approval', 'Review evidence', AdminOverviewDestination.approvals),
      ])
        if (tasks[kind] case final row?)
          _attentionRow(
            title: row['title'] as String,
            detail: [
              if (row['location'] case final String location) location,
              if (row['event_at'] case final String time) malaysiaStamp(time),
            ].join(' · '),
            status: status,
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
          destination: AdminOverviewDestination.leave,
        ),
    ];
    return _OverviewPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Needs attention', style: _panelTitle),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: _attentionColumns(
              Text('Item', style: headerStyle),
              Text('Status', style: headerStyle),
            ),
          ),
          const Divider(height: 1),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'No items need attention.',
                style: TextStyle(color: AppColors.muted),
              ),
            ),
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) const Divider(height: 1),
            row,
          ],
        ],
      ),
    );
  }

  Widget _attentionRow({
    required String title,
    required String detail,
    required String status,
    required AdminOverviewDestination destination,
  }) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final (foreground, background) = switch (destination) {
      AdminOverviewDestination.overdue =>
        dark
            ? (const Color(0xFFFFC0C6), const Color(0xFF552C39))
            : (const Color(0xFF943845), const Color(0xFFFBEAEC)),
      AdminOverviewDestination.coverage =>
        dark
            ? (const Color(0xFFFFE1A3), const Color(0xFF513D26))
            : (const Color(0xFF724A07), const Color(0xFFFEF1D8)),
      _ =>
        dark
            ? (const Color(0xFFC7DEFE), const Color(0xFF294263))
            : (const Color(0xFF244E8D), const Color(0xFFEAF2FF)),
    };
    return InkWell(
      onTap: () => widget.open(destination),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: _attentionColumns(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (detail.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  status,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _attentionColumns(Widget item, Widget status) => Row(
    children: [
      Expanded(flex: 3, child: item),
      const SizedBox(width: 12),
      Expanded(flex: 2, child: status),
    ],
  );

  TextStyle? get _panelTitle =>
      Theme.of(context).textTheme.titleLarge
          ?.copyWith(fontWeight: FontWeight.w700);

  Widget _trend() {
    return _OverviewPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Task completion', style: _panelTitle),
          const Text(
            'Work orders by scheduled date',
            style: TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 16),
          AdminLoad(
            _trendOptions ??= widget.data.overviewTrend(),
            (trend) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _trendFilters(trend),
                const SizedBox(height: 16),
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

  Widget _trendFilters(AdminOverviewTrend trend) => LayoutBuilder(
    builder: (context, size) {
      const gap = 10.0;
      final columns = size.maxWidth >= 510
          ? 3
          : size.maxWidth >= 370
          ? 2
          : 1;
      final width = (size.maxWidth - (columns - 1) * gap) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          SizedBox(
            width: width,
            child: AdminFilterMenu(
              label: 'Building',
              value: _building,
              options: {
                '': 'All locations',
                ...trend.buildings,
                if (_building.isNotEmpty &&
                    !trend.buildings.containsKey(_building))
                  _building: 'Unavailable building',
              },
              onChanged: (building) =>
                  _filter(building: building, taskType: _taskType),
            ),
          ),
          SizedBox(
            width: width,
            child: AdminFilterMenu(
              label: 'Task type',
              value: _taskType,
              options: {
                '': 'All task types',
                for (final taskType in trend.taskTypes) taskType: taskType,
                if (_taskType.isNotEmpty &&
                    !trend.taskTypes.contains(_taskType))
                  _taskType: _taskType,
              },
              onChanged: (taskType) =>
                  _filter(building: _building, taskType: taskType),
            ),
          ),
          SizedBox(
            width: width,
            child: AdminFilterMenu(
              label: 'Date range',
              value: '$_days',
              options: const {'7': 'Last 7 days', '30': 'Last 30 days'},
              onChanged: (days) => setState(() => _days = int.parse(days)),
            ),
          ),
        ],
      );
    },
  );

  Widget _chart(AdminOverviewTrend trend) {
    final days = trend.days;
    final visible = days.sublist((days.length - _days).clamp(0, days.length));
    return AdminOverviewChart(
      key: ValueKey((_days, _building, _taskType)),
      days: visible,
    );
  }
}

class _OverviewPanel extends StatelessWidget {
  const _OverviewPanel({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );
}
