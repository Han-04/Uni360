import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'admin_data.dart';
import 'admin_widgets.dart';

class AdminDayTimetable extends StatefulWidget {
  const AdminDayTimetable({
    super.key,
    required this.date,
    required this.workerName,
    required this.orders,
    required this.onLeave,
  });

  final DateTime date;
  final String workerName;
  final List<AdminRow> orders;
  final bool onLeave;

  @override
  State<AdminDayTimetable> createState() => _AdminDayTimetableState();
}

class _AdminDayTimetableState extends State<AdminDayTimetable> {
  static const _firstHour = 8;
  static const _lastHour = 20;
  static const _hours = _lastHour - _firstHour;
  static const _lunchHour = 12;
  static const _dayWidth = 104.0;
  static const _laneHeight = 108.0;
  static const _line = BorderSide(color: Color(0xFFD8E0E9));
  static const _leaveFill = Color(0xFFFFF2BD);
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  String _time(BuildContext context, DateTime time) =>
      MaterialLocalizations.of(context)
          .formatTimeOfDay(TimeOfDay(hour: time.hour, minute: time.minute));

  @override
  Widget build(BuildContext context) {
    final date = widget.date;
    final first = DateTime.utc(date.year, date.month, date.day, _firstHour);
    final last = first.add(const Duration(hours: _hours));
    final laneEnds = <DateTime>[];
    final tasks =
        <({AdminRow order, DateTime start, DateTime end, int lane})>[];
    for (final order in widget.orders) {
      final start = malaysiaDateTime(order['scheduled_for']);
      final end = malaysiaDateTime(order['due_at']);
      if (!start.isBefore(last) || !end.isAfter(first) || !end.isAfter(start)) {
        continue;
      }
      var lane = laneEnds.indexWhere(
        (previousEnd) => !previousEnd.isAfter(start),
      );
      if (lane == -1) {
        lane = laneEnds.length;
        laneEnds.add(end);
      } else {
        laneEnds[lane] = end;
      }
      tasks.add((order: order, start: start, end: end, lane: lane));
    }

    final theme = Theme.of(context).textTheme;
    final laneHeight = math.max(
      _laneHeight,
      MediaQuery.textScalerOf(context).scale(12) * 5 + 26,
    );
    final weekday = const [
      'Mon',
      'Tue',
      'Wed',
      'Thu',
      'Fri',
      'Sat',
      'Sun',
    ][date.weekday - 1];
    return AdminPanel('Timetable', [
      LayoutBuilder(
        builder: (context, constraints) {
          final width = math.max(constraints.maxWidth, _dayWidth + 88 * _hours);
          final gridWidth = width - _dayWidth;
          final hourWidth = gridWidth / _hours;
          final height = math.max(1, laneEnds.length) * laneHeight;
          double offset(DateTime time) =>
              time.difference(first).inMilliseconds /
              Duration.millisecondsPerHour *
              hourWidth;

          return Scrollbar(
            controller: _scroll,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(bottom: 12),
              child: SizedBox(
                width: width,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    border: Border.fromBorderSide(_line),
                  ),
                  child: Column(
                    children: [
                      ColoredBox(
                        color: const Color(0xFFF3F6F9),
                        child: Row(
                          children: [
                            SizedBox(
                              width: _dayWidth,
                              child: Center(
                                child: Text(
                                  'Day / Time',
                                  style: theme.labelMedium,
                                ),
                              ),
                            ),
                            for (
                              var hour = _firstHour;
                              hour < _lastHour;
                              hour++
                            )
                              Expanded(
                                child: DecoratedBox(
                                  decoration: const BoxDecoration(
                                    border: Border(left: _line),
                                  ),
                                  child: Column(
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 7,
                                        ),
                                        child: Text(
                                          _time(
                                            context,
                                            DateTime.utc(2000, 1, 1, hour),
                                          ),
                                          style: theme.labelMedium,
                                        ),
                                      ),
                                      const Divider(
                                        height: 1,
                                        color: Color(0xFFD8E0E9),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 7,
                                        ),
                                        child: Text(
                                          _time(
                                            context,
                                            DateTime.utc(2000, 1, 1, hour + 1),
                                          ),
                                          style: theme.labelMedium,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: height,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              width: _dayWidth,
                              decoration: BoxDecoration(
                                color: widget.onLeave
                                    ? _leaveFill
                                    : const Color(0xFFE5EDF4),
                                border: const Border(top: _line),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(weekday, style: theme.titleSmall),
                                  Text(isoDate(date), style: theme.labelMedium),
                                  if (widget.onLeave) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      'On leave',
                                      style: theme.labelMedium?.copyWith(
                                        color: const Color(0xFF6A4A00),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            Expanded(
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        for (
                                          var hour = _firstHour;
                                          hour < _lastHour;
                                          hour++
                                        )
                                          Expanded(child: _slot(hour)),
                                      ],
                                    ),
                                  ),
                                  for (final task in tasks)
                                    Positioned(
                                      left: math.max(0, offset(task.start)) + 1,
                                      right:
                                          math.max(
                                            0,
                                            gridWidth - offset(task.end),
                                          ) +
                                          1,
                                      top: task.lane * laneHeight + 5,
                                      height: laneHeight - 10,
                                      child: _taskTile(
                                        context,
                                        task.order,
                                        task.start,
                                        task.end,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ]);
  }

  Widget _slot(int hour) {
    final lunch = hour == _lunchHour;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: lunch
            ? widget.onLeave
                  ? const Color(0xFFF9E49E)
                  : const Color(0xFFE3E9F0)
            : widget.onLeave
            ? _leaveFill
            : Colors.white,
        border: const Border(left: _line, top: _line),
      ),
      child: lunch
          ? const Center(
              child: RotatedBox(
                quarterTurns: 3,
                child: Text(
                  'Lunch',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            )
          : const Center(
              child: VerticalDivider(width: 1, color: Color(0xFFD8E0E9)),
            ),
    );
  }

  Widget _taskTile(
    BuildContext context,
    AdminRow order,
    DateTime start,
    DateTime end,
  ) {
    final title = order['title'] as String;
    final location = adminRows(order['preventive_work_order_target'])
        .map((target) => (target['facility_path'] as String).split(' / ').last)
        .join(', ');
    final time = '${_time(context, start)} – ${_time(context, end)}';
    final fullLocation = orderLocation(order);
    final details = [
      title,
      widget.workerName,
      if (fullLocation.isNotEmpty) fullLocation,
      time,
    ].join('\n');
    return Tooltip(
      message: details,
      triggerMode: TooltipTriggerMode.tap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF1C58B3),
          borderRadius: BorderRadius.circular(6),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 74) {
                return constraints.maxWidth >= 18
                    ? const Icon(
                        Icons.event_outlined,
                        size: 14,
                        color: Colors.white,
                      )
                    : const SizedBox.expand();
              }
              final textStyle = Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: Colors.white, height: 1.2);
              return Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      for (final label in [
                        title,
                        widget.workerName,
                        if (location.isNotEmpty) location,
                        time,
                      ])
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: textStyle,
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
