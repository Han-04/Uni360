import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/neomorphic_theme.dart';

class WorkerCalendarDialog extends StatefulWidget {
  const WorkerCalendarDialog({
    super.key,
    required this.title,
    required this.today,
    required this.selected,
    required this.firstDate,
    required this.lastDate,
    this.markers = const {},
    this.footer,
    this.initialDate,
    this.selectableDay,
    this.accentColor = WorkerColors.blue,
    this.backgroundColor = Colors.white,
    this.palette,
  });

  final String title;
  final DateTime today, firstDate, lastDate;
  final DateTime? selected;
  final Map<DateTime, ({Color color, String label})> markers;
  final Widget? footer;
  final DateTime? initialDate;
  final bool Function(DateTime)? selectableDay;
  final Color accentColor;
  final Color backgroundColor;
  final NeomorphicPalette? palette;

  @override
  State<WorkerCalendarDialog> createState() => _WorkerCalendarDialogState();
}

class _WorkerCalendarDialogState extends State<WorkerCalendarDialog> {
  late DateTime month = DateUtils.addMonthsToMonthDate(
    widget.selected ?? widget.initialDate ?? widget.today,
    0,
  );

  void move(int offset) => setState(() {
    month = DateUtils.addMonthsToMonthDate(month, offset);
  });

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final offset = month.weekday - 1;
    final count = DateUtils.getDaysInMonth(month.year, month.month);
    final palette = widget.palette;
    final dark = palette?.dark ?? false;
    final ink = palette?.ink ?? AppColors.navy;
    final muted = palette?.muted ?? AppColors.muted;
    final accent = palette?.link ?? widget.accentColor;
    final innerBg = palette != null
        ? (dark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.white.withValues(alpha: 0.58))
        : const Color(0xFFF8FAFC);
    final innerBorder = palette != null
        ? (dark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.white.withValues(alpha: 0.88))
        : const Color(0xFFE2E8F0);
    final canPrev = month.isAfter(
      DateUtils.addMonthsToMonthDate(widget.firstDate, 0),
    );
    final canNext = month.isBefore(
      DateUtils.addMonthsToMonthDate(widget.lastDate, 0),
    );

    return Dialog(
      backgroundColor: palette == null
          ? widget.backgroundColor
          : Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: palette == null ? null : 0,
      shape: palette == null
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))
          : null,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: DecoratedBox(
          decoration:
              palette?.raised(26, prominent: true) ?? const BoxDecoration(),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: dark ? 0.22 : 0.12),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: accent.withValues(alpha: dark ? 0.4 : 0.25),
                        ),
                      ),
                      child: Icon(
                        Icons.calendar_month_rounded,
                        size: 20,
                        color: accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            style: TextStyle(
                              color: ink,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            widget.selected == null
                                ? 'Select a date'
                                : localizations.formatMediumDate(
                                    widget.selected!,
                                  ),
                            style: TextStyle(
                              color: muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Material(
                      color: innerBg,
                      shape: CircleBorder(side: BorderSide(color: innerBorder)),
                      child: IconButton(
                        tooltip: 'Close calendar',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.close_rounded, size: 19, color: muted),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Frosted month switcher bar
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: innerBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: innerBorder),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Previous month',
                        onPressed: canPrev ? () => move(-1) : null,
                        icon: Icon(
                          Icons.chevron_left_rounded,
                          color: canPrev ? accent : muted.withValues(alpha: 0.35),
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: Text(
                            localizations.formatMonthYear(month),
                            style: TextStyle(
                              color: ink,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next month',
                        onPressed: canNext ? () => move(1) : null,
                        icon: Icon(
                          Icons.chevron_right_rounded,
                          color: canNext ? accent : muted.withValues(alpha: 0.35),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Frosted calendar grid container
                Container(
                  padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
                  decoration: BoxDecoration(
                    color: innerBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: innerBorder),
                  ),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            for (final day in const [
                              'MON',
                              'TUE',
                              'WED',
                              'THU',
                              'FRI',
                              'SAT',
                              'SUN',
                            ])
                              Expanded(
                                child: Center(
                                  child: Text(
                                    day,
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Divider(
                        height: 1,
                        color: muted.withValues(alpha: dark ? 0.2 : 0.14),
                      ),
                      const SizedBox(height: 6),
                      Table(
                        children: [
                          for (
                            var row = 0;
                            row < (offset + count + 6) ~/ 7;
                            row++
                          )
                            TableRow(
                              children: [
                                for (var column = 0; column < 7; column++)
                                  if (row * 7 + column - offset + 1
                                      case final day
                                      when day >= 1 && day <= count)
                                    _dayButton(
                                      context,
                                      DateTime(month.year, month.month, day),
                                    )
                                  else
                                    const SizedBox(height: 44),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
                ),

                if (widget.footer case final footer?) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: innerBg,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: innerBorder),
                    ),
                    child: footer,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dayButton(BuildContext context, DateTime date) {
    final palette = widget.palette;
    final dark = palette?.dark ?? false;
    final ink = palette?.ink ?? AppColors.navy;
    final muted = palette?.muted ?? AppColors.muted;
    final accent = palette?.link ?? widget.accentColor;
    final selected = DateUtils.isSameDay(date, widget.selected);
    final isToday = DateUtils.isSameDay(date, widget.today);
    final selectable =
        !date.isBefore(widget.firstDate) &&
        !date.isAfter(widget.lastDate) &&
        (widget.selectableDay?.call(date) ?? true);
    final marker = widget.markers[date];
    final label = MaterialLocalizations.of(context).formatFullDate(date);
    final radius = BorderRadius.circular(12);

    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        selected: selected,
        child: Tooltip(
          message: marker == null ? label : '$label · ${marker.label}',
          child: DecoratedBox(
            decoration: selected
                ? BoxDecoration(
                    borderRadius: radius,
                    gradient: palette != null
                        ? NeomorphicPalette.blueGradient
                        : null,
                    color: palette == null ? widget.accentColor : null,
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x401D4ED8),
                        blurRadius: 8,
                        offset: Offset(0, 3),
                      ),
                    ],
                  )
                : isToday
                ? BoxDecoration(
                    borderRadius: radius,
                    color: accent.withValues(alpha: dark ? 0.2 : 0.12),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.7),
                      width: 1.3,
                    ),
                  )
                : const BoxDecoration(),
            child: TextButton(
              onPressed: selectable ? () => Navigator.pop(context, date) : null,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(borderRadius: radius),
                foregroundColor: selected
                    ? Colors.white
                    : (isToday ? accent : ink),
                disabledForegroundColor: muted.withValues(alpha: 0.35),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${date.day}',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected || isToday
                          ? FontWeight.w800
                          : FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (marker != null)
                    Container(
                      width: 5.5,
                      height: 5.5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected ? Colors.white : marker.color,
                      ),
                    )
                  else
                    const SizedBox(height: 5.5),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
