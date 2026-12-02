import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/utils/formatters.dart';
import '../data/assigned_work_repository.dart';
import '../data/patrol_route.dart';
import 'admin_widgets.dart';

class AdminPatrolMap extends StatefulWidget {
  const AdminPatrolMap({super.key, required this.route});

  final PatrolRoute route;

  @override
  State<AdminPatrolMap> createState() => _AdminPatrolMapState();
}

class _AdminPatrolMapState extends State<AdminPatrolMap> {
  static final _geometry = _loadCampus();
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
      (point) => !_CampusProjection.covers(point.latitude, point.longitude),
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
            FutureBuilder<List<_CampusFeature>>(
              future: _geometry,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Text('The campus map could not be loaded.');
                }
                final geometry = snapshot.data;
                if (geometry == null) return const LinearProgressIndicator();
                return Semantics(
                  image: true,
                  label: 'TAR UMT campus map showing the recorded patrol route',
                  child: AspectRatio(
                    aspectRatio: 1.95,
                    child: InteractiveViewer(
                      maxScale: 5,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          RepaintBoundary(
                            child: CustomPaint(
                              painter: _CampusPainter(geometry),
                            ),
                          ),
                          CustomPaint(
                            painter: _RoutePainter(route, fixIndex, !inGap),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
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

class _CampusFeature {
  const _CampusFeature(this.kind, this.name, this.coordinates, this.polygon);

  final String kind;
  final String? name;
  final List<Offset> coordinates;
  final bool polygon;
}

Future<List<_CampusFeature>> _loadCampus() async {
  final json = jsonDecode(
    await rootBundle.loadString('assets/tasks/tar-umt-campus.geojson'),
  ) as Map;
  return [
    for (final feature in json['features'] as List)
      _readFeature(feature as Map),
  ];
}

_CampusFeature _readFeature(Map feature) {
  final properties = feature['properties'] as Map;
  final geometry = feature['geometry'] as Map;
  final polygon = geometry['type'] == 'Polygon';
  final coordinates = geometry['coordinates'] as List;
  return _CampusFeature(
    properties['kind'] as String,
    properties['name'] as String?,
    [
      for (final List position
          in polygon ? coordinates.first as List : coordinates)
        Offset(
          (position[0] as num).toDouble(),
          (position[1] as num).toDouble(),
        ),
    ],
    polygon,
  );
}

// Bounds of the bundled OpenStreetMap extract, padded around way 421754739.
class _CampusProjection {
  _CampusProjection(this.size);

  final Size size;
  static const south = 3.21290, north = 3.21890;
  static const west = 101.72445, east = 101.73630;
  static final _northY = _mercator(north);
  static final _southY = _mercator(south);

  static bool covers(double latitude, double longitude) =>
      latitude >= south &&
      latitude <= north &&
      longitude >= west &&
      longitude <= east;

  static double _mercator(double latitude) =>
      math.log(math.tan(math.pi / 4 + latitude * math.pi / 360));

  Offset project(double latitude, double longitude) => Offset(
    (longitude - west) / (east - west) * size.width,
    (_northY - _mercator(latitude.clamp(-85.05, 85.05).toDouble())) /
        (_northY - _southY) *
        size.height,
  );
}

class _CampusPainter extends CustomPainter {
  const _CampusPainter(this.geometry);

  final List<_CampusFeature> geometry;

  static const _layers = {
    'campus': Color(0xFFF1F8E8),
    'green': Color(0xFFD7E7C5),
    'water': Color(0xFFC0DDEA),
    'road': Color(0xFFFFFFFF),
    'path': Color(0xFFAC9B87),
    'building': Color(0xFFD2C7B8),
  };
  static const _labels = {
    'TARUMT ARENA / Student Centre': 'TAR UMT Arena',
    'Woodland Park': 'Woodland Park',
    'Library': 'Library',
    'Sport Complex': 'Sport Complex',
  };

  @override
  void paint(Canvas canvas, Size size) {
    final projection = _CampusProjection(size);
    final bounds = Offset.zero & size;
    canvas.save();
    canvas.clipRect(bounds);
    canvas.drawRect(bounds, Paint()..color = const Color(0xFFF1EEE7));
    for (final layer in _layers.entries) {
      for (final feature in geometry.where(
        (feature) => feature.kind == layer.key,
      )) {
        final points = [
          for (final point in feature.coordinates)
            projection.project(point.dy, point.dx),
        ];
        final shape = Path()..addPolygon(points, feature.polygon);
        if (layer.key == 'road') {
          canvas.drawPath(
            shape,
            Paint()
              ..color = const Color(0xFFCFC5B6)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3.2,
          );
        }
        canvas.drawPath(
          shape,
          Paint()
            ..color = layer.value
            ..style = feature.polygon
                ? PaintingStyle.fill
                : PaintingStyle.stroke
            ..strokeWidth = layer.key == 'road' ? 2.1 : 0.8,
        );
        if (layer.key == 'campus') {
          canvas.drawPath(
            shape,
            Paint()
              ..color = const Color(0xFF598769)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4,
          );
        }
      }
    }
    for (final feature in geometry) {
      final label = _labels[feature.name];
      if (label == null || (size.width < 440 && label != 'TAR UMT Arena')) {
        continue;
      }
      final center =
          feature.coordinates.reduce((a, b) => a + b) /
          feature.coordinates.length.toDouble();
      final anchor = projection.project(center.dy, center.dx);
      final text = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            backgroundColor: Color(0xCCFFFFFF),
            color: Color(0xFF172B46),
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, anchor - Offset(text.width / 2, text.height / 2));
      text.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CampusPainter oldDelegate) =>
      oldDelegate.geometry != geometry;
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
    final projection = _CampusProjection(size);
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
