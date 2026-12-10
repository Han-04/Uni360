import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/campus_position.dart';

class CampusMap extends StatelessWidget {
  const CampusMap({
    super.key,
    required this.label,
    required this.aspectRatio,
    this.overlay,
    this.position,
    this.fitPosition = true,
    this.showVerificationBoundary = false,
    this.dark = false,
    this.panMargin = 0,
  });

  final String label;
  final double aspectRatio;
  final double panMargin;
  final CustomPainter? overlay;
  final CampusPosition? position;
  final bool fitPosition, showVerificationBoundary, dark;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<_CampusFeature>>(
    future: DefaultAssetBundle.of(context)
        .loadStructuredData('assets/tasks/tar-umt-campus.geojson', _readCampus),
    builder: (context, snapshot) {
      final geometry = snapshot.data;
      return AspectRatio(
        aspectRatio: aspectRatio,
        child: geometry == null
            ? Center(
                child: Text(
                  snapshot.hasError
                      ? 'The campus map could not be loaded.'
                      : 'Loading campus map…',
                ),
              )
            : Semantics(
                image: true,
                label: label,
                child: InteractiveViewer(
                  key: ValueKey((fitPosition, position)),
                  boundaryMargin: EdgeInsets.all(panMargin),
                  maxScale: showVerificationBoundary ? 7 : 5,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        child: CustomPaint(
                          painter: _CampusPainter(
                            geometry,
                            position: position,
                            fitPosition: fitPosition,
                            showVerificationBoundary: showVerificationBoundary,
                            dark: dark,
                          ),
                        ),
                      ),
                      if (overlay != null) CustomPaint(painter: overlay),
                    ],
                  ),
                ),
              ),
      );
    },
  );
}

class _CampusFeature {
  const _CampusFeature(this.kind, this.name, this.coordinates, this.polygon);

  final String kind;
  final String? name;
  final List<Offset> coordinates;
  final bool polygon;
}

Future<List<_CampusFeature>> _readCampus(String source) async {
  final json = jsonDecode(source) as Map;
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
class CampusProjection {
  CampusProjection(
    this.size, {
    CampusPosition? include,
    bool preserveAspectRatio = false,
  }) {
    if (include != null && !covers(include.latitude, include.longitude)) {
      final x = include.longitude;
      final y = _mercator(include.latitude.clamp(-85.05, 85.05).toDouble());
      final horizontalPadding = (math.max(east, x) - math.min(west, x)) * .06;
      final verticalPadding =
          (math.max(_northY, y) - math.min(_southY, y)) * .06;
      _left = math.min(west, x - horizontalPadding);
      _right = math.max(east, x + horizontalPadding);
      _top = math.max(_northY, y + verticalPadding);
      _bottom = math.min(_southY, y - verticalPadding);
    }
    if (preserveAspectRatio && !size.isEmpty) {
      final width = (_right - _left) * math.pi / 180;
      final height = _top - _bottom;
      final paddingX =
          math.max(0, height * size.aspectRatio - width) * 90 / math.pi;
      final paddingY = math.max(0, width / size.aspectRatio - height) / 2;
      _left -= paddingX;
      _right += paddingX;
      _top += paddingY;
      _bottom -= paddingY;
    }
  }

  final Size size;
  static const south = 3.21290, north = 3.21890;
  static const west = 101.72445, east = 101.73630;
  static final _northY = _mercator(north);
  static final _southY = _mercator(south);
  double _left = west, _right = east;
  double _top = _northY, _bottom = _southY;

  static bool covers(double latitude, double longitude) =>
      latitude >= south &&
      latitude <= north &&
      longitude >= west &&
      longitude <= east;

  static double _mercator(double latitude) =>
      math.log(math.tan(math.pi / 4 + latitude * math.pi / 360));

  Offset project(double latitude, double longitude) => Offset(
    (longitude - _left) / (_right - _left) * size.width,
    (_top - _mercator(latitude.clamp(-85.05, 85.05).toDouble())) /
        (_top - _bottom) *
        size.height,
  );

  ({double latitude, double longitude}) unproject(Offset point) {
    final y = _top - point.dy / size.height * (_top - _bottom);
    return (
      latitude: (2 * math.atan(math.exp(y)) - math.pi / 2) * 180 / math.pi,
      longitude: _left + point.dx / size.width * (_right - _left),
    );
  }
}

class CampusPinPicker extends StatelessWidget {
  const CampusPinPicker({
    super.key,
    required this.pin,
    required this.radius,
    required this.onPick,
    this.height = 250,
  });

  final ({double latitude, double longitude})? pin;
  final double? radius;
  final double height;
  final void Function(({double latitude, double longitude}) point)? onPick;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<_CampusFeature>>(
    future: DefaultAssetBundle.of(context)
        .loadStructuredData('assets/tasks/tar-umt-campus.geojson', _readCampus),
    builder: (context, snapshot) {
      final geometry = snapshot.data;
      return SizedBox(
        height: height,
        child: geometry == null
            ? Center(
                child: Text(
                  snapshot.hasError
                      ? 'Could not load campus map.'
                      : 'Loading campus map…',
                ),
              )
            : ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: InteractiveViewer(
                  boundaryMargin: const EdgeInsets.all(180),
                  minScale: 0.6,
                  maxScale: 8,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final projection = CampusProjection(
                        constraints.biggest,
                        preserveAspectRatio: true,
                      );
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: onPick == null
                            ? null
                            : (details) => onPick!(
                                projection.unproject(details.localPosition),
                              ),
                        child: CustomPaint(
                          painter: _CampusPainter(
                            geometry,
                            position: null,
                            fitPosition: false,
                            showVerificationBoundary: false,
                            dark: false,
                            preserveAspectRatio: true,
                          ),
                          foregroundPainter: _PinRadiusPainter(
                            projection,
                            pin,
                            radius,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      );
                    },
                  ),
                ),
              ),
      );
    },
  );
}

class _PinRadiusPainter extends CustomPainter {
  const _PinRadiusPainter(this.projection, this.pin, this.radius);
  final CampusProjection projection;
  final ({double latitude, double longitude})? pin;
  final double? radius;

  @override
  void paint(Canvas canvas, Size size) {
    final point = pin;
    if (point == null) return;
    const color = Color(0xFF4F46E5);
    final center = projection.project(point.latitude, point.longitude);
    if (radius case final metres?) {
      final north = projection.project(
        point.latitude + metres / 111195,
        point.longitude,
      );
      final east = projection.project(
        point.latitude,
        point.longitude +
            metres / (111195 * math.cos(point.latitude * math.pi / 180)),
      );
      final area = Rect.fromCenter(
        center: center,
        width: 2 * (east.dx - center.dx).abs(),
        height: 2 * (center.dy - north.dy).abs(),
      );
      canvas.drawOval(area, Paint()..color = color.withValues(alpha: .18));
      canvas.drawOval(
        area,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    canvas.drawCircle(center, 6, Paint()..color = Colors.white);
    canvas.drawCircle(center, 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PinRadiusPainter oldDelegate) =>
      oldDelegate.pin != pin ||
      oldDelegate.radius != radius ||
      oldDelegate.projection.size != projection.size;
}

class _CampusPainter extends CustomPainter {
  const _CampusPainter(
    this.geometry, {
    required this.position,
    required this.fitPosition,
    required this.showVerificationBoundary,
    required this.dark,
    this.preserveAspectRatio = false,
  });

  final List<_CampusFeature> geometry;
  final CampusPosition? position;
  final bool fitPosition, showVerificationBoundary, dark;
  final bool preserveAspectRatio;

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
  static const _darkLayers = {
    'campus': Color(0xFF253F3A),
    'green': Color(0xFF314D42),
    'water': Color(0xFF254765),
    'road': Color(0xFF57647B),
    'path': Color(0xFF889183),
    'building': Color(0xFF49566C),
  };

  @override
  void paint(Canvas canvas, Size size) {
    final projection = CampusProjection(
      size,
      include: fitPosition ? position : null,
      preserveAspectRatio: showVerificationBoundary || preserveAspectRatio,
    );
    final bounds = Offset.zero & size;
    final layers = dark ? _darkLayers : _layers;
    Path? campusBoundary;
    canvas.save();
    canvas.clipRect(bounds);
    canvas.drawRect(
      bounds,
      Paint()..color = dark ? const Color(0xFF1D2A40) : const Color(0xFFF1EEE7),
    );
    for (final layer in layers.entries) {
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
              ..color = dark ? const Color(0xFF35445A) : const Color(0xFFCFC5B6)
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
          campusBoundary = shape;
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
    final campusBounds = campusBoundary?.getBounds();
    if (showVerificationBoundary &&
        campusBoundary != null &&
        campusBounds != null) {
      final boundaryInk = dark
          ? const Color(0xFF83DDBA)
          : const Color(0xFF157455);
      if (campusBounds.width < 12) {
        canvas.drawCircle(campusBounds.center, 4, Paint()..color = boundaryInk);
      } else {
        canvas.drawPath(
          campusBoundary,
          Paint()
            ..color = boundaryInk
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }
    for (final feature in geometry) {
      final label = _labels[feature.name];
      if (label == null ||
          (campusBounds?.width ?? 0) < size.width * .45 ||
          (size.width < 440 && label != 'TAR UMT Arena')) {
        continue;
      }
      final center =
          feature.coordinates.reduce((a, b) => a + b) /
          feature.coordinates.length.toDouble();
      final anchor = projection.project(center.dy, center.dx);
      final text = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            backgroundColor: dark
                ? const Color(0xCE152336)
                : const Color(0xCCFFFFFF),
            color: dark ? Colors.white : const Color(0xFF172B46),
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, anchor - Offset(text.width / 2, text.height / 2));
      text.dispose();
    }
    if (position case final fix?) {
      final marker = projection.project(fix.latitude, fix.longitude);
      if (bounds.contains(marker)) {
        const blue = Color(0xFF2563EB);
        if (fix.accuracy.isFinite && fix.accuracy > 0) {
          final latitudeRadius = fix.accuracy / 111320;
          final longitudeScale = math.max(
            .01,
            math.cos(fix.latitude * math.pi / 180),
          );
          final edge = projection.project(
            fix.latitude + latitudeRadius,
            fix.longitude + latitudeRadius / longitudeScale,
          );
          canvas.drawOval(
            Rect.fromCenter(
              center: marker,
              width: (edge.dx - marker.dx).abs() * 2,
              height: (edge.dy - marker.dy).abs() * 2,
            ),
            Paint()..color = blue.withValues(alpha: .19),
          );
        }
        canvas.drawCircle(marker, 8, Paint()..color = Colors.white);
        canvas.drawCircle(marker, 5.5, Paint()..color = blue);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CampusPainter oldDelegate) =>
      oldDelegate.geometry != geometry ||
      oldDelegate.position != position ||
      oldDelegate.fitPosition != fitPosition ||
      oldDelegate.showVerificationBoundary != showVerificationBoundary ||
      oldDelegate.dark != dark;
}
