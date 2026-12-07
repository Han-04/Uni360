import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/formatters.dart';
import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;

const _scheduledColor = Color(0xFFF59E0B);
const _completedColor = Color(0xFF4F46E5);

class AdminOverviewChart extends StatefulWidget {
  const AdminOverviewChart({super.key, required this.days});

  final List<AdminOverviewDay> days;

  @override
  State<AdminOverviewChart> createState() => _AdminOverviewChartState();
}

class _AdminOverviewChartState extends State<AdminOverviewChart> {
  final _focus = FocusNode();
  int? _selected;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    if (days.isEmpty) return const Text('No work orders in this period.');
    final selected = _selected;
    final checked = selected == null ? null : days[selected];
    final scheduled = days.fold(0, (total, day) => total + day.scheduled);
    final completed = days.fold(0, (total, day) => total + day.completed);
    String describeDay(AdminOverviewDay day) =>
        '${dateLabel(day.day)} · ${day.scheduled} scheduled · ${day.completed} completed';
    final summary = '$completed of $scheduled completed';
    final pct = scheduled == 0 ? 0 : ((completed / scheduled) * 100).round();
    final dateFormat = MaterialLocalizations.of(context).formatShortMonthDay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              summary,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: ModernAdminPalette.ink,
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: ModernAdminPalette.indigoSoft,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '$pct% rate',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: ModernAdminPalette.indigoDark,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, 220);
            final plot = _Plot(size, days);
            void select(int? index) {
              if (_selected != index) setState(() => _selected = index);
            }

            int step(int amount) {
              final index = _selected ?? (amount > 0 ? -1 : days.length);
              return (index + amount).clamp(0, days.length - 1);
            }

            final next = step(1);
            final previous = step(-1);
            return Semantics(
              label: 'Work orders by scheduled date',
              value: checked == null ? summary : describeDay(checked),
              increasedValue: describeDay(days[next]),
              decreasedValue: describeDay(days[previous]),
              onIncrease: next == _selected ? null : () => select(next),
              onDecrease: previous == _selected ? null : () => select(previous),
              child: Focus(
                focusNode: _focus,
                onKeyEvent: (_, event) {
                  if (event is KeyUpEvent) return KeyEventResult.ignored;
                  if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                    select(previous);
                  } else if (event.logicalKey ==
                      LogicalKeyboardKey.arrowRight) {
                    select(next);
                  } else {
                    return KeyEventResult.ignored;
                  }
                  return KeyEventResult.handled;
                },
                child: MouseRegion(
                  onHover: (event) =>
                      select(plot.indexAt(event.localPosition.dx)),
                  onExit: (_) => select(null),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) {
                      _focus.requestFocus();
                      select(plot.indexAt(details.localPosition.dx));
                    },
                    onHorizontalDragUpdate: (details) =>
                        select(plot.indexAt(details.localPosition.dx)),
                    child: SizedBox.fromSize(
                      size: size,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CustomPaint(
                            painter: _CompletionPainter(
                              plot: plot,
                              selected: selected,
                              dateFormat: dateFormat,
                              gridColor: ModernAdminPalette.border,
                              guideColor: ModernAdminPalette.indigoBorder,
                              labelColor: ModernAdminPalette.inkMuted,
                              surface: ModernAdminPalette.surface,
                            ),
                          ),
                          if (selected != null && checked != null)
                            IgnorePointer(
                              child: ExcludeSemantics(
                                child: CustomSingleChildLayout(
                                  delegate: _TooltipPosition(
                                    Offset(
                                      plot.x(selected),
                                      plot.y(checked.scheduled),
                                    ),
                                  ),
                                  child: _ChartTooltip(day: checked),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            _legend(_scheduledColor, 'Scheduled'),
            _legend(_completedColor, 'Completed'),
          ],
        ),
      ],
    );
  }

  Widget _legend(Color color, String name) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: ModernAdminPalette.canvas,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: ModernAdminPalette.border),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          name,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: ModernAdminPalette.inkSecondary,
          ),
        ),
      ],
    ),
  );
}

class _ChartTooltip extends StatelessWidget {
  const _ChartTooltip({required this.day});

  final AdminOverviewDay day;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: ModernAdminPalette.ink,
      elevation: 8,
      shadowColor: const Color(0x330F172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              dateLabel(day.day),
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 6),
            for (final (name, count, color) in [
              ('Scheduled', day.scheduled, _scheduledColor),
              ('Completed', day.completed, _completedColor),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        name,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFCBD5E1),
                        ),
                      ),
                    ),
                    Text(
                      '$count',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TooltipPosition extends SingleChildLayoutDelegate {
  const _TooltipPosition(this.point);

  final Offset point;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tightFor(width: math.min(176, constraints.maxWidth))
          .enforce(constraints.loosen());

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const gap = 12.0;
    final maxX = size.width - childSize.width;
    final maxY = size.height - childSize.height;
    final right = point.dx + gap;
    final below = point.dy + gap;
    final left = right <= maxX ? right : point.dx - gap - childSize.width;
    final top = below <= maxY ? below : point.dy - gap - childSize.height;
    return Offset(left.clamp(0.0, maxX), top.clamp(0.0, math.max(0, maxY)));
  }

  @override
  bool shouldRelayout(_TooltipPosition oldDelegate) =>
      point != oldDelegate.point;
}

class _Plot {
  _Plot(Size size, this.days)
    : bounds = Rect.fromLTRB(
        56,
        9,
        math.max(57, size.width - 16),
        size.height - 28,
      ),
      step = math.max(
        1,
        (days.fold(
                  0,
                  (peak, day) =>
                      math.max(peak, math.max(day.scheduled, day.completed)),
                ) /
                4)
            .ceil(),
      );

  final Rect bounds;
  final List<AdminOverviewDay> days;
  final int step;

  double x(int index) =>
      bounds.left +
      bounds.width * (days.length == 1 ? .5 : index / (days.length - 1));

  double y(int count) => bounds.bottom - bounds.height * count / (step * 4);

  int indexAt(double x) =>
      ((x - bounds.left) / bounds.width * (days.length - 1)).round().clamp(
        0,
        days.length - 1,
      );
}

class _CompletionPainter extends CustomPainter {
  const _CompletionPainter({
    required this.plot,
    required this.selected,
    required this.dateFormat,
    required this.gridColor,
    required this.guideColor,
    required this.labelColor,
    required this.surface,
  });

  final _Plot plot;
  final int? selected;
  final String Function(DateTime) dateFormat;
  final Color gridColor, guideColor, labelColor, surface;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = gridColor;
    final bounds = plot.bounds;
    canvas.save();
    canvas.translate(9, bounds.center.dy);
    canvas.rotate(-math.pi / 2);
    _label(canvas, 'Work orders', 0, 0, centerOnX: true);
    canvas.restore();
    for (var tick = 0; tick <= 4; tick++) {
      final value = tick * plot.step;
      final y = plot.y(value);
      canvas.drawLine(Offset(bounds.left, y), Offset(bounds.right, y), grid);
      _label(canvas, '$value', bounds.left - 6, y, rightAligned: true);
    }
    final labelCount = math.min(
      plot.days.length,
      math.max(2, (bounds.width / 64).floor()),
    );
    for (var tick = 0; tick < labelCount; tick++) {
      final index = labelCount == 1
          ? 0
          : (tick * (plot.days.length - 1) / (labelCount - 1)).round();
      _label(
        canvas,
        dateFormat(plot.days[index].day),
        plot.x(index),
        bounds.bottom + 14,
      );
    }

    final completed = _line((day) => day.completed);
    if (plot.days.length > 1) {
      final area = Path.from(completed)
        ..lineTo(bounds.right, bounds.bottom)
        ..lineTo(bounds.left, bounds.bottom)
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _completedColor.withValues(alpha: 0.16),
              _completedColor.withValues(alpha: 0.0),
            ],
          ).createShader(bounds),
      );
    }
    if (selected case final index?) {
      final x = plot.x(index);
      canvas.drawLine(
        Offset(x, bounds.top),
        Offset(x, bounds.bottom),
        Paint()..color = guideColor,
      );
    }
    _stroke(canvas, _line((day) => day.scheduled), _scheduledColor);
    _stroke(canvas, completed, _completedColor);

    final radius = plot.days.length > 7 ? 2.8 : 4.5;
    final scheduledDot = Paint()..color = _scheduledColor;
    final completedDot = Paint()..color = _completedColor;
    final halo = Paint()..color = surface;
    for (final (index, day) in plot.days.indexed) {
      final x = plot.x(index);
      final scheduledPoint = Offset(x, plot.y(day.scheduled));
      final completedPoint = Offset(x, plot.y(day.completed));
      final dotRadius = index == selected ? 5.0 : radius;
      final coincident = day.scheduled == day.completed;
      if (index == selected) {
        canvas.drawCircle(scheduledPoint, dotRadius + 2, halo);
        canvas.drawCircle(completedPoint, dotRadius + 2, halo);
      }
      canvas.drawCircle(scheduledPoint, dotRadius, scheduledDot);
      canvas.drawCircle(
        completedPoint,
        coincident ? dotRadius * .57 : dotRadius,
        completedDot,
      );
    }
  }

  Path _line(int Function(AdminOverviewDay) value) {
    final path = Path()..moveTo(plot.x(0), plot.y(value(plot.days.first)));
    for (var index = 1; index < plot.days.length; index++) {
      final startX = plot.x(index - 1);
      final endX = plot.x(index);
      final third = (endX - startX) / 3;
      final startY = plot.y(value(plot.days[index - 1]));
      final endY = plot.y(value(plot.days[index]));
      // Applying the same easing to both series keeps the curves within
      // their measured endpoints and preserves their order between dates.
      path.cubicTo(startX + third, startY, endX - third, endY, endX, endY);
    }
    return path;
  }

  void _stroke(Canvas canvas, Path path, Color color) => canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = color,
  );

  void _label(
    Canvas canvas,
    String label,
    double x,
    double y, {
    bool rightAligned = false,
    bool centerOnX = false,
  }) {
    final text = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(color: labelColor, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final left = rightAligned
        ? x - text.width
        : centerOnX
        ? x - text.width / 2
        : (x - text.width / 2).clamp(0.0, plot.bounds.right + 16 - text.width);
    text.paint(canvas, Offset(left, y - text.height / 2));
    text.dispose();
  }

  @override
  bool shouldRepaint(_CompletionPainter oldDelegate) =>
      oldDelegate.plot.days != plot.days ||
      oldDelegate.plot.bounds != plot.bounds ||
      oldDelegate.selected != selected ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.guideColor != guideColor ||
      oldDelegate.labelColor != labelColor ||
      oldDelegate.surface != surface ||
      oldDelegate.dateFormat != dateFormat;
}
