import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/utils/formatters.dart';
import '../data/assigned_work_repository.dart';
import '../data/patrol_route.dart';
import '../presentation/widgets/campus_map.dart';
import 'admin_widgets.dart';

class AdminPatrolMap extends StatefulWidget {
  const AdminPatrolMap({super.key, required this.route});

  final PatrolRoute route;

  @override
  State<AdminPatrolMap> createState() => _AdminPatrolMapState();
}

class _AdminPatrolMapState extends State<AdminPatrolMap> {
  late int _elapsed = _duration;

  int get _duration => math.max(
    1,
    widget.route.finishedAt.difference(widget.route.startedAt).inSeconds,
  );

  @override
  void didUpdateWidget(AdminPatrolMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.route != widget.route) _elapsed = _duration;
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final replayTime = _elapsed == _duration
        ? route.finishedAt
        : route.startedAt.add(Duration(seconds: _elapsed));
    final fixIndex = route.points.lastIndexWhere(
      (point) => !point.time.isAfter(replayTime),
    );
    final lastFix = fixIndex < 0 ? null : route.points[fixIndex];
    final inGap =
        lastFix == null ||
        replayTime.difference(lastFix.time) >= PatrolRoute.gap ||
        (replayTime.isAfter(lastFix.time) &&
            fixIndex + 1 < route.points.length &&
            route.points[fixIndex + 1].time.difference(lastFix.time) >=
                PatrolRoute.gap);
    final outside = route.points.any(
      (point) => !CampusProjection.covers(point.latitude, point.longitude),
    );
    return AdminSectionCard(
      'Patrol route',
      subtitle: 'TAR UMT Kuala Lumpur Campus · Malaysia time',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                Text('Started ${_stamp(route.startedAt)}'),
                Text('Finished ${_stamp(route.finishedAt)}'),
                Text('${route.points.length} GPS points'),
              ],
            ),
            const SizedBox(height: 12),
            CampusMap(
              aspectRatio: 1.95,
              label: 'TAR UMT campus map showing the recorded patrol route',
              overlay: _RoutePainter(route, fixIndex, !inGap),
            ),
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 14,
              runSpacing: 6,
              children: [
                const Text('Blue line · Recorded route'),
                const Text('Green dot · Start'),
                const Text('Break in line · GPS gap'),
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.https('www.openstreetmap.org', '/copyright'),
                  ),
                  child: const Text('© OpenStreetMap contributors'),
                ),
              ],
            ),
            if (outside)
              const Text(
                'Some recorded points fall outside the campus map area.',
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('Replay'),
                const Spacer(),
                Text('${_stamp(replayTime)}${inGap ? ' · GPS gap' : ''}'),
              ],
            ),
            Slider(
              value: _elapsed.toDouble(),
              max: _duration.toDouble(),
              semanticFormatterCallback: (value) =>
                  _stamp(route.startedAt.add(Duration(seconds: value.round()))),
              onChanged: (value) => setState(() => _elapsed = value.round()),
            ),
          ],
        ),
      ),
    );
  }
}

String _stamp(DateTime value) {
  final time = malaysiaTime(value);
  return '${dateLabel(time)} ${timeLabel(time)}:${time.second.toString().padLeft(2, '0')}';
}

class _RoutePainter extends CustomPainter {
  const _RoutePainter(this.route, this.fixIndex, this.showFix);

  final PatrolRoute route;
  final int fixIndex;
  final bool showFix;

  static const _blue = Color(0xFF215BCD);

  @override
  void paint(Canvas canvas, Size size) {
    if (route.points.isEmpty) return;
    final projection = CampusProjection(size);
    final points = [
      for (final point in route.points)
        projection.project(point.latitude, point.longitude),
    ];
    final completed = Path();
    final upcoming = Path();
    for (var index = 1; index < points.length; index++) {
      if (route.points[index].time.difference(route.points[index - 1].time) >=
          PatrolRoute.gap) {
        continue;
      }
      final path = index <= fixIndex ? completed : upcoming;
      path.moveTo(points[index - 1].dx, points[index - 1].dy);
      path.lineTo(points[index].dx, points[index].dy);
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3;
    canvas.drawPath(upcoming, stroke..color = const Color(0xFF9EB8E8));
    canvas.drawPath(completed, stroke..color = _blue);
    _dot(canvas, points.first, const Color(0xFF267450), 4.5);
    _dot(canvas, points.last, _blue, 4.5);
    if (showFix && fixIndex >= 0) {
      _dot(canvas, points[fixIndex], _blue, 5.5);
    }
    canvas.restore();
  }

  void _dot(Canvas canvas, Offset position, Color color, double radius) {
    canvas.drawCircle(position, radius + 1.5, Paint()..color = Colors.white);
    canvas.drawCircle(position, radius, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_RoutePainter oldDelegate) =>
      oldDelegate.route != route ||
      oldDelegate.fixIndex != fixIndex ||
      oldDelegate.showFix != showFix;
}
