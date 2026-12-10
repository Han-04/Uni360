import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/facility_qr_painter.dart';
import '../../data/assigned_work_repository.dart' show malaysiaTime;
import '../../data/patrol_route.dart';

class PatrolFacilityOption {
  const PatrolFacilityOption({
    required this.id,
    required this.name,
    this.qrCode,
    this.radiusM,
    this.hasQr = false,
  });

  final String id;
  final String name;
  final String? qrCode;
  final int? radiusM;
  final bool hasQr;

  factory PatrolFacilityOption.fromJson(Map<String, dynamic> row) =>
      PatrolFacilityOption(
        id: row['id'].toString(),
        name: (row['name'] ?? '').toString(),
        qrCode: row['qr_code']?.toString(),
        radiusM: (row['radius_m'] as num?)?.toInt(),
        hasQr: row['has_qr'] == true || row['qr_code'] != null,
      );
}

Future<List<PatrolFacilityOption>> loadPatrolFacilityOptions() async {
  try {
    final raw = await Supabase.instance.client.rpc<dynamic>(
      'patrol_checkpoint_facilities',
    );
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map)
          PatrolFacilityOption.fromJson(item.cast<String, dynamic>()),
    ];
  } catch (_) {
    return const [];
  }
}

List<PatrolCheckpoint> linkPatrolCheckpointsToFacilities(
  List<PatrolCheckpoint> checkpoints,
  List<PatrolFacilityOption> facilities,
) {
  if (checkpoints.isEmpty || facilities.isEmpty) return checkpoints;
  final byId = {for (final f in facilities) f.id: f};
  final byName = {
    for (final f in facilities) f.name.trim().toLowerCase(): f,
  };
  return [
    for (final cp in checkpoints)
      () {
        final match =
            (cp.facilityId != null ? byId[cp.facilityId!] : null) ??
            byName[cp.label.trim().toLowerCase()];
        if (match == null) return cp;
        return cp.copyWith(
          facilityId: match.id,
          qrCode: match.qrCode ?? cp.qrCode,
        );
      }(),
  ];
}

const tarumtCampusMapAsset = 'assets/tasks/tar-umt-campus-location-map.png';
const tarumtCampusMapAspectRatio = 2992 / 1926;

/// Maps a WGS84 GPS coordinate `(latitude, longitude)` onto the illustrated
/// TAR UMT Kuala Lumpur campus map (`tar-umt-campus-location-map.png`).
/// Calibrated via least-squares affine fit across 12 campus landmarks.
Offset projectTarumtCampusMap(double latitude, double longitude, Size size) {
  const lat0 = 3.2165;
  const lng0 = 101.7295;
  final dLng = longitude - lng0;
  final dLat = latitude - lat0;
  final x = 0.454154 + 89.3994 * dLng - 1.9016 * dLat;
  final y = 0.446025 - 0.4056 * dLng - 145.1792 * dLat;
  return Offset(x * size.width, y * size.height);
}

class PatrolCheckpoint {
  const PatrolCheckpoint({
    required this.id,
    required this.order,
    required this.label,
    required this.x,
    required this.y,
    this.facilityId,
    required this.qrCode,
    this.scannedAt,
    this.scanOrder,
    this.outOfOrder = false,
  });

  final String id;
  final int order;
  final String label;
  final double x;
  final double y;
  final String? facilityId;
  final String qrCode;
  final DateTime? scannedAt;
  final int? scanOrder;
  final bool outOfOrder;

  bool get isScanned => scannedAt != null;

  PatrolCheckpoint copyWith({
    int? order,
    String? label,
    double? x,
    double? y,
    String? facilityId,
    String? qrCode,
  }) => PatrolCheckpoint(
    id: id,
    order: order ?? this.order,
    label: label ?? this.label,
    x: x ?? this.x,
    y: y ?? this.y,
    facilityId: facilityId ?? this.facilityId,
    qrCode: qrCode ?? this.qrCode,
    scannedAt: scannedAt,
    scanOrder: scanOrder,
    outOfOrder: outOfOrder,
  );

  Map<String, dynamic> toTemplateJson() => {
    'id': id,
    'order': order,
    'label': label,
    'x': double.parse(x.toStringAsFixed(4)),
    'y': double.parse(y.toStringAsFixed(4)),
    'facility_id': facilityId,
    'qr_code': qrCode,
  };

  factory PatrolCheckpoint.fromTemplateJson(
    Map<String, dynamic> row, [
    int fallbackOrder = 1,
  ]) {
    final id = (row['id'] ?? row['checkpoint_key'] ?? 'cp-$fallbackOrder')
        .toString();
    return PatrolCheckpoint(
      id: id,
      order: (row['order'] ?? row['sort_order'] ?? fallbackOrder) as int,
      label: (row['label'] ?? 'Checkpoint $fallbackOrder').toString(),
      x: ((row['x'] ?? row['map_x'] ?? 0.5) as num).toDouble().clamp(0.0, 1.0),
      y: ((row['y'] ?? row['map_y'] ?? 0.5) as num).toDouble().clamp(0.0, 1.0),
      facilityId: row['facility_id']?.toString(),
      qrCode:
          (row['qr_code'] ?? 'uni360:patrol-checkpoint:$id').toString(),
      scannedAt: row['scanned_at'] == null
          ? null
          : DateTime.tryParse(row['scanned_at'].toString()),
      scanOrder: row['scan_order'] as int?,
      outOfOrder: row['out_of_order'] == true,
    );
  }
}

List<PatrolCheckpoint> parsePatrolCheckpoints(Object? raw) {
  if (raw is! List) return const [];
  final list = <PatrolCheckpoint>[];
  for (var i = 0; i < raw.length; i++) {
    final item = raw[i];
    if (item is Map) {
      list.add(
        PatrolCheckpoint.fromTemplateJson(
          item.cast<String, dynamic>(),
          i + 1,
        ),
      );
    }
  }
  list.sort((a, b) => a.order.compareTo(b.order));
  return list;
}

List<PatrolCheckpoint> defaultTarumtPatrolCheckpoints() => const [
  PatrolCheckpoint(
    id: 'cp-arena',
    order: 1,
    label: 'TARUMT Arena',
    x: 0.375,
    y: 0.520,
    qrCode: 'uni360:patrol-checkpoint:cp-arena',
  ),
  PatrolCheckpoint(
    id: 'cp-block-a',
    order: 2,
    label: 'Block A',
    x: 0.205,
    y: 0.595,
    qrCode: 'uni360:patrol-checkpoint:cp-block-a',
  ),
  PatrolCheckpoint(
    id: 'cp-block-b',
    order: 3,
    label: 'Block B',
    x: 0.225,
    y: 0.655,
    qrCode: 'uni360:patrol-checkpoint:cp-block-b',
  ),
  PatrolCheckpoint(
    id: 'cp-red-bricks',
    order: 4,
    label: 'Red Bricks Cafeteria',
    x: 0.095,
    y: 0.515,
    qrCode: 'uni360:patrol-checkpoint:cp-red-bricks',
  ),
  PatrolCheckpoint(
    id: 'cp-block-d',
    order: 5,
    label: 'Block D',
    x: 0.195,
    y: 0.365,
    qrCode: 'uni360:patrol-checkpoint:cp-block-d',
  ),
  PatrolCheckpoint(
    id: 'cp-block-p',
    order: 6,
    label: 'Block P',
    x: 0.195,
    y: 0.305,
    qrCode: 'uni360:patrol-checkpoint:cp-block-p',
  ),
  PatrolCheckpoint(
    id: 'cp-block-q',
    order: 7,
    label: 'Block Q',
    x: 0.265,
    y: 0.220,
    qrCode: 'uni360:patrol-checkpoint:cp-block-q',
  ),
  PatrolCheckpoint(
    id: 'cp-library',
    order: 8,
    label: 'Library',
    x: 0.295,
    y: 0.340,
    qrCode: 'uni360:patrol-checkpoint:cp-library',
  ),
  PatrolCheckpoint(
    id: 'cp-sports-complex',
    order: 9,
    label: 'Block UA (Sports Complex)',
    x: 0.495,
    y: 0.285,
    qrCode: 'uni360:patrol-checkpoint:cp-sports-complex',
  ),
  PatrolCheckpoint(
    id: 'cp-hostel-courtyard',
    order: 10,
    label: 'Hostel Courtyard',
    x: 0.745,
    y: 0.195,
    qrCode: 'uni360:patrol-checkpoint:cp-hostel-courtyard',
  ),
  PatrolCheckpoint(
    id: 'cp-block-sa',
    order: 11,
    label: 'Block SA',
    x: 0.840,
    y: 0.460,
    qrCode: 'uni360:patrol-checkpoint:cp-block-sa',
  ),
  PatrolCheckpoint(
    id: 'cp-tan-siew-sin',
    order: 12,
    label: 'Bangunan Tan Siew Sin',
    x: 0.465,
    y: 0.440,
    qrCode: 'uni360:patrol-checkpoint:cp-tan-siew-sin',
  ),
];

/// Interactive TAR UMT campus map displaying patrol checkpoints, route lines,
/// optional tap-to-place pins, and optional animated replay progress.
class TarumtPatrolMapCanvas extends StatelessWidget {
  const TarumtPatrolMapCanvas({
    super.key,
    required this.checkpoints,
    this.onTapMap,
    this.nextExpectedOrder,
    this.replayProgress,
    this.replayOrderedScanned,
    this.gpsRoute,
    this.replayTime,
  });

  final List<PatrolCheckpoint> checkpoints;
  final void Function(double x, double y)? onTapMap;
  final int? nextExpectedOrder;

  /// When non-null (0.0 .. 1.0), renders the animated guard replay along
  /// [replayOrderedScanned] (sorted chronologically by scan time).
  final double? replayProgress;
  final List<PatrolCheckpoint>? replayOrderedScanned;

  /// Optional recorded GPS route overlaid directly onto the campus map.
  final PatrolRoute? gpsRoute;

  /// Optional current replay timestamp when replaying a [gpsRoute].
  final DateTime? replayTime;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFD5DCE4)),
          borderRadius: BorderRadius.circular(12),
          color: Colors.white,
        ),
        child: AspectRatio(
          aspectRatio: tarumtCampusMapAspectRatio,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final height = constraints.maxHeight;
              return GestureDetector(
                onTapUp: onTapMap == null
                    ? null
                    : (details) {
                        final x = (details.localPosition.dx / width).clamp(
                          0.02,
                          0.98,
                        );
                        final y = (details.localPosition.dy / height).clamp(
                          0.02,
                          0.98,
                        );
                        onTapMap!(x, y);
                      },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      tarumtCampusMapAsset,
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.medium,
                    ),
                    CustomPaint(
                      painter: _PatrolOverlayPainter(
                        checkpoints: checkpoints,
                        nextExpectedOrder: nextExpectedOrder,
                        replayProgress: replayProgress,
                        replayOrderedScanned: replayOrderedScanned,
                        gpsRoute: gpsRoute,
                        replayTime: replayTime,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PatrolOverlayPainter extends CustomPainter {
  const _PatrolOverlayPainter({
    required this.checkpoints,
    this.nextExpectedOrder,
    this.replayProgress,
    this.replayOrderedScanned,
    this.gpsRoute,
    this.replayTime,
  });

  final List<PatrolCheckpoint> checkpoints;
  final int? nextExpectedOrder;
  final double? replayProgress;
  final List<PatrolCheckpoint>? replayOrderedScanned;
  final PatrolRoute? gpsRoute;
  final DateTime? replayTime;

  static const _gpsBlue = Color(0xFF215BCD);
  static const _gpsUpcomingBlue = Color(0xFF9EB8E8);
  static const _gpsStartGreen = Color(0xFF267450);

  @override
  void paint(Canvas canvas, Size size) {
    final hasGpsRoute = gpsRoute != null && gpsRoute!.points.isNotEmpty;
    if (checkpoints.isEmpty && !hasGpsRoute) return;

    Offset pointOf(PatrolCheckpoint cp) =>
        Offset(cp.x * size.width, cp.y * size.height);

    // 1. Planned route line connecting checkpoints in defined order
    //    (hidden when an actual recorded GPS route is overlaid).
    if (!hasGpsRoute && checkpoints.length > 1) {
      final plannedPaint = Paint()
        ..color = replayProgress == null
            ? const Color(0xFF1D4ED8).withValues(alpha: 0.85)
            : const Color(0xFF64748B).withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.2, size.width * 0.0032)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      final path = Path()
        ..moveTo(pointOf(checkpoints.first).dx, pointOf(checkpoints.first).dy);
      for (var i = 1; i < checkpoints.length; i++) {
        final p = pointOf(checkpoints[i]);
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, plannedPaint);

      // Subtle dashed return segment back to checkpoint 1.
      final lastPt = pointOf(checkpoints.last);
      final firstPt = pointOf(checkpoints.first);
      _drawDashedLine(
        canvas,
        lastPt,
        firstPt,
        plannedPaint..color = plannedPaint.color.withValues(alpha: 0.45),
      );
    }

    // 2. Recorded GPS route trail (Picture 1 effect) OR checkpoint-only replay.
    Offset? guardPosition;
    var guardIsGps = false;
    final reachedIds = <String>{};

    if (hasGpsRoute) {
      final route = gpsRoute!;
      final gpsPoints = route.points;
      final projected = [
        for (final p in gpsPoints)
          projectTarumtCampusMap(p.latitude, p.longitude, size),
      ];
      final effectiveTime = replayTime ?? route.finishedAt;
      final fixIndex = gpsPoints.lastIndexWhere(
        (point) => !point.time.isAfter(effectiveTime),
      );
      final lastFix = fixIndex < 0 ? null : gpsPoints[fixIndex];
      final inGap =
          lastFix == null ||
          effectiveTime.difference(lastFix.time) >= PatrolRoute.gap ||
          (effectiveTime.isAfter(lastFix.time) &&
              fixIndex + 1 < gpsPoints.length &&
              gpsPoints[fixIndex + 1].time.difference(lastFix.time) >=
                  PatrolRoute.gap);

      final completed = Path();
      final upcoming = Path();
      for (var i = 1; i < projected.length; i++) {
        if (gpsPoints[i].time.difference(gpsPoints[i - 1].time) >=
            PatrolRoute.gap) {
          continue;
        }
        final path = i <= fixIndex ? completed : upcoming;
        path.moveTo(projected[i - 1].dx, projected[i - 1].dy);
        path.lineTo(projected[i].dx, projected[i].dy);
      }

      canvas.save();
      canvas.clipRect(Offset.zero & size);
      final strokeWidth = math.max(3.2, size.width * 0.0042);
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = strokeWidth;
      canvas.drawPath(upcoming, stroke..color = _gpsUpcomingBlue);
      canvas.drawPath(
        completed,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = strokeWidth * 2.2
          ..color = _gpsBlue.withValues(alpha: 0.20),
      );
      canvas.drawPath(completed, stroke..color = _gpsBlue);

      void drawGpsDot(Offset pos, Color color, double r) {
        canvas.drawCircle(pos, r + 1.8, Paint()..color = Colors.white);
        canvas.drawCircle(pos, r, Paint()..color = color);
      }

      drawGpsDot(projected.first, _gpsStartGreen, 5.0);
      drawGpsDot(projected.last, _gpsBlue, 5.0);
      if (!inGap && fixIndex >= 0) {
        guardPosition = projected[fixIndex];
        guardIsGps = true;
      }
      canvas.restore();

      for (final cp in checkpoints) {
        if (cp.scannedAt != null && !cp.scannedAt!.isAfter(effectiveTime)) {
          reachedIds.add(cp.id);
        }
      }
    } else if (replayProgress != null &&
        replayOrderedScanned != null &&
        replayOrderedScanned!.isNotEmpty) {
      final scanned = replayOrderedScanned!;
      final progress = replayProgress!.clamp(0.0, 1.0);
      if (scanned.length == 1) {
        guardPosition = pointOf(scanned.first);
        reachedIds.add(scanned.first.id);
      } else {
        final segLengths = <double>[];
        var totalLen = 0.0;
        for (var i = 0; i < scanned.length - 1; i++) {
          final len = (pointOf(scanned[i + 1]) - pointOf(scanned[i])).distance;
          segLengths.add(len);
          totalLen += len;
        }
        final targetDist = totalLen * progress;
        var walked = 0.0;
        final trailPath = Path()
          ..moveTo(pointOf(scanned.first).dx, pointOf(scanned.first).dy);
        reachedIds.add(scanned.first.id);

        for (var i = 0; i < segLengths.length; i++) {
          final segLen = segLengths[i];
          final a = pointOf(scanned[i]);
          final b = pointOf(scanned[i + 1]);
          if (walked + segLen <= targetDist || i == segLengths.length - 1 && progress >= 0.999) {
            trailPath.lineTo(b.dx, b.dy);
            reachedIds.add(scanned[i + 1].id);
            guardPosition = b;
            walked += segLen;
          } else {
            final t = segLen == 0 ? 0.0 : (targetDist - walked) / segLen;
            final current = Offset.lerp(a, b, t.clamp(0.0, 1.0))!;
            trailPath.lineTo(current.dx, current.dy);
            guardPosition = current;
            break;
          }
        }

        final glowPaint = Paint()
          ..color = const Color(0xFF16A34A).withValues(alpha: 0.30)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(7.0, size.width * 0.011)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        final trailPaint = Paint()
          ..color = const Color(0xFF16A34A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(3.4, size.width * 0.0048)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawPath(trailPath, glowPaint);
        canvas.drawPath(trailPath, trailPaint);
      }
    }

    // 3. Draw numbered checkpoint pins.
    final radius = (size.width * 0.015).clamp(10.0, 16.0);
    for (final cp in checkpoints) {
      final center = pointOf(cp);
      final isNext = nextExpectedOrder != null && cp.order == nextExpectedOrder;
      final isReplayReached = replayProgress != null && reachedIds.contains(cp.id);

      Color fill;
      if (replayProgress != null) {
        if (!cp.isScanned) {
          fill = const Color(0xFFDC2626); // Missed checkpoint
        } else if (isReplayReached) {
          fill = cp.outOfOrder
              ? const Color(0xFFD97706)
              : const Color(0xFF16A34A);
        } else {
          fill = const Color(0xFF64748B);
        }
      } else if (cp.isScanned) {
        fill = cp.outOfOrder
            ? const Color(0xFFD97706)
            : const Color(0xFF16A34A);
      } else if (isNext) {
        fill = const Color(0xFF2563EB);
      } else {
        fill = const Color(0xFF1E293B);
      }

      if (isNext) {
        canvas.drawCircle(
          center,
          radius + 5,
          Paint()..color = const Color(0xFF2563EB).withValues(alpha: 0.28),
        );
      }
      canvas.drawCircle(center, radius + 2, Paint()..color = Colors.white);
      canvas.drawCircle(center, radius, Paint()..color = fill);

      final textPainter = TextPainter(
        text: TextSpan(
          text: '${cp.order}',
          style: TextStyle(
            color: Colors.white,
            fontSize: radius * 0.95,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(
        canvas,
        center - Offset(textPainter.width / 2, textPainter.height / 2),
      );

      // Show scan timestamp pill when reached during replay.
      if (isReplayReached && cp.scannedAt != null) {
        final stamp = timeLabel(malaysiaTime(cp.scannedAt!));
        _drawBadge(
          canvas,
          center + Offset(0, -radius - 13),
          stamp,
          cp.outOfOrder ? const Color(0xFFD97706) : const Color(0xFF0F172A),
        );
      }
    }

    // 4. Draw animated guard marker on top.
    if (guardPosition != null) {
      final guardColor = guardIsGps ? _gpsBlue : const Color(0xFF15803D);
      final guardHalo = guardIsGps ? _gpsBlue : const Color(0xFF16A34A);
      final guardRadius = guardIsGps
          ? 6.5
          : (size.width * 0.012).clamp(8.0, 12.0);
      canvas.drawCircle(
        guardPosition,
        guardRadius + 5.5,
        Paint()..color = guardHalo.withValues(alpha: 0.26),
      );
      canvas.drawCircle(
        guardPosition,
        guardRadius + 2.2,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        guardPosition,
        guardRadius,
        Paint()..color = guardColor,
      );
    }
  }

  void _drawBadge(Canvas canvas, Offset center, String text, Color bg) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: center,
        width: tp.width + 10,
        height: tp.height + 4,
      ),
      const Radius.circular(6),
    );
    canvas.drawRRect(rect, Paint()..color = bg.withValues(alpha: 0.92));
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  void _drawDashedLine(Canvas canvas, Offset start, Offset end, Paint paint) {
    final total = (end - start).distance;
    const dash = 8.0;
    const gap = 6.0;
    var dist = 0.0;
    while (dist < total) {
      final from = Offset.lerp(start, end, dist / total)!;
      final to = Offset.lerp(start, end, math.min(1.0, (dist + dash) / total))!;
      canvas.drawLine(from, to, paint);
      dist += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _PatrolOverlayPainter oldDelegate) =>
      oldDelegate.checkpoints != checkpoints ||
      oldDelegate.nextExpectedOrder != nextExpectedOrder ||
      oldDelegate.replayProgress != replayProgress ||
      oldDelegate.replayOrderedScanned != replayOrderedScanned ||
      oldDelegate.gpsRoute != gpsRoute ||
      oldDelegate.replayTime != replayTime;
}

/// Dialog displaying printable / scannable QR codes for every patrol checkpoint,
/// resolving live Facility QR codes and check-in radii for linked facilities.
Future<void> showPatrolQrCodesDialog(
  BuildContext context,
  List<PatrolCheckpoint> checkpoints, {
  String title = 'Patrol Checkpoint QR Codes',
}) {
  final facilitiesFuture = loadPatrolFacilityOptions();
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 700),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 16, 16),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: const Color(0xFFC7D2FE)),
                    ),
                    child: const Icon(
                      Icons.qr_code_2_rounded,
                      color: Color(0xFF4F46E5),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${checkpoints.length} patrol checkpoint${checkpoints.length == 1 ? '' : 's'} linked 1-to-1 with Facility QR codes & check-in radii.',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            Flexible(
              child: ColoredBox(
                color: const Color(0xFFF8FAFC),
                child: FutureBuilder<List<PatrolFacilityOption>>(
                  future: facilitiesFuture,
                  builder: (context, snapshot) {
                    final byId = <String, PatrolFacilityOption>{
                      for (final f in snapshot.data ?? const []) f.id: f,
                    };
                    final byName = <String, PatrolFacilityOption>{
                      for (final f in snapshot.data ?? const [])
                        f.name.trim().toLowerCase(): f,
                    };
                    if (checkpoints.isEmpty) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Text(
                            'No checkpoints configured yet.',
                            style: TextStyle(
                              fontSize: 14,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ),
                      );
                    }
                    return GridView.builder(
                      padding: const EdgeInsets.all(20),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 245,
                            mainAxisSpacing: 14,
                            crossAxisSpacing: 14,
                            childAspectRatio: 0.72,
                          ),
                      itemCount: checkpoints.length,
                      itemBuilder: (context, index) {
                        final cp = checkpoints[index];
                        final facility =
                            (cp.facilityId != null
                                ? byId[cp.facilityId!]
                                : null) ??
                            byName[cp.label.trim().toLowerCase()];
                        final liveQr = facility?.qrCode ?? cp.qrCode;
                        final hasFacilityQr =
                            facility?.hasQr == true ||
                            (liveQr.startsWith('uni360:') &&
                                !liveQr.startsWith('uni360:patrol-checkpoint:'));
                        final radiusM = facility?.radiusM;
                        return Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(
                              color: const Color(0xFFE2E8F0),
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x0A0F172A),
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEEF2FF),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '#${cp.order}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF4338CA),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      facility?.name ?? cp.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: hasFacilityQr
                                      ? const Color(0xFFECFDF5)
                                      : const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: hasFacilityQr
                                        ? const Color(0xFFA7F3D0)
                                        : const Color(0xFFFDE68A),
                                  ),
                                ),
                                child: Text(
                                  hasFacilityQr
                                      ? (radiusM != null
                                            ? 'Facility QR · $radiusM m radius'
                                            : 'Facility QR linked')
                                      : 'Set up in Facility QR',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: hasFacilityQr
                                        ? const Color(0xFF047857)
                                        : const Color(0xFFB45309),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: SizedBox(
                                  width: 118,
                                  height: 118,
                                  child: CustomPaint(
                                    painter: FacilityQrPainter(liveQr),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: SelectableText(
                                  liveQr,
                                  maxLines: 2,
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w500,
                                    color: Color(0xFF475569),
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 13,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text(
                      'Close',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Interactive patrol route & checkpoint editor embedded in Task Template form.
class PatrolCheckpointEditor extends StatelessWidget {
  const PatrolCheckpointEditor({
    super.key,
    required this.checkpoints,
    required this.onChanged,
    this.facilities = const [],
  });

  final List<PatrolCheckpoint> checkpoints;
  final ValueChanged<List<PatrolCheckpoint>> onChanged;
  final List<PatrolFacilityOption> facilities;

  List<PatrolCheckpoint> _renumber(List<PatrolCheckpoint> list) => [
    for (var i = 0; i < list.length; i++) list[i].copyWith(order: i + 1),
  ];

  InputDecoration _pinFieldDecoration(String label, {String? hint}) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFF64748B),
        ),
        hintStyle: const TextStyle(
          fontSize: 13.5,
          color: Color(0xFF94A3B8),
        ),
        prefixIcon: const Icon(
          Icons.push_pin_outlined,
          size: 19,
          color: Color(0xFF64748B),
        ),
        filled: true,
        fillColor: const Color(0xFFF1F5F9),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF4F46E5), width: 1.5),
        ),
      );

  Future<({String label, PatrolFacilityOption? facility})?> _showPinDialog(
    BuildContext context, {
    required String title,
    required String subtitle,
    required String actionLabel,
    String initialValue = '',
    String? initialFacilityId,
    String? hint,
  }) {
    final controller = TextEditingController(text: initialValue);
    PatrolFacilityOption? selectedFacility = initialFacilityId == null
        ? null
        : facilities.where((f) => f.id == initialFacilityId).firstOrNull;
    return showDialog<({String label, PatrolFacilityOption? facility})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: const Color(0xFFC7D2FE)),
                        ),
                        child: const Icon(
                          Icons.add_location_alt_outlined,
                          color: Color(0xFF4F46E5),
                          size: 20,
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
                                fontSize: 17.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (facilities.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: selectedFacility?.id,
                      isExpanded: true,
                      decoration: _pinFieldDecoration(
                        'Linked facility (1 facility per QR)',
                      ).copyWith(
                        prefixIcon: const Icon(
                          Icons.apartment_rounded,
                          size: 19,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      items: [
                        for (final f in facilities)
                          DropdownMenuItem<String>(
                            value: f.id,
                            child: Text(
                              f.hasQr
                                  ? '${f.name}  ·  ${f.radiusM ?? 60} m QR'
                                  : '${f.name}  (No Facility QR yet)',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        final match = facilities
                            .where((f) => f.id == value)
                            .firstOrNull;
                        setDialogState(() {
                          selectedFacility = match;
                          if (match != null) {
                            controller.text = match.name;
                          }
                        });
                      },
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextField(
                    controller: controller,
                    autofocus: facilities.isEmpty,
                    maxLength: 80,
                    decoration: _pinFieldDecoration(
                      'Checkpoint name',
                      hint: hint,
                    ).copyWith(counterText: ''),
                    onSubmitted: (_) {
                      final text = controller.text.trim();
                      if (text.isNotEmpty) {
                        Navigator.pop(dialogContext, (
                          label: text,
                          facility: selectedFacility,
                        ));
                      }
                    },
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF64748B),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          final text = controller.text.trim();
                          if (text.isNotEmpty) {
                            Navigator.pop(dialogContext, (
                              label: text,
                              facility: selectedFacility,
                            ));
                          }
                        },
                        child: Text(
                          actionLabel,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _addAt(BuildContext context, double x, double y) async {
    final result = await _showPinDialog(
      context,
      title: 'Add checkpoint #${checkpoints.length + 1}',
      subtitle: 'Link a single campus facility to this patrol checkpoint.',
      actionLabel: 'Add pin',
      hint: 'e.g. Block A',
    );
    if (result == null || result.label.isEmpty) return;
    final label = result.label;
    final facility = result.facility;
    final slug = label
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    final id =
        'cp-${slug.isEmpty ? 'stop' : slug}-${DateTime.now().millisecondsSinceEpoch % 10000}';
    onChanged(
      _renumber([
        ...checkpoints,
        PatrolCheckpoint(
          id: id,
          order: checkpoints.length + 1,
          label: label,
          x: x,
          y: y,
          facilityId: facility?.id,
          qrCode: facility?.qrCode ?? 'uni360:patrol-checkpoint:$id',
        ),
      ]),
    );
  }

  Future<void> _rename(BuildContext context, int index) async {
    final cp = checkpoints[index];
    final result = await _showPinDialog(
      context,
      title: 'Edit checkpoint #${cp.order}',
      subtitle: 'Link a facility or update the display label for this pin.',
      actionLabel: 'Save checkpoint',
      initialValue: cp.label,
      initialFacilityId: cp.facilityId,
    );
    if (result == null || result.label.isEmpty) return;
    final next = [...checkpoints];
    final facility = result.facility;
    next[index] = cp.copyWith(
      label: result.label,
      facilityId: facility?.id ?? cp.facilityId,
      qrCode: facility?.qrCode ?? cp.qrCode,
    );
    onChanged(next);
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= checkpoints.length) return;
    final next = [...checkpoints];
    final item = next.removeAt(index);
    next.insert(target, item);
    onChanged(_renumber(next));
  }

  void _remove(int index) {
    final next = [...checkpoints]..removeAt(index);
    onChanged(_renumber(next));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Soft Slate Header
          Container(
            color: const Color(0xFFF8FAFC),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                const Icon(
                  Icons.route_rounded,
                  size: 17,
                  color: Color(0xFF4F46E5),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'PATROL ROUTE & CHECKPOINTS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFC7D2FE)),
                  ),
                  child: Text(
                    '${checkpoints.length} ${checkpoints.length == 1 ? 'stop' : 'stops'}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF4338CA),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFEEF2FF),
                        foregroundColor: const Color(0xFF4338CA),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => onChanged(
                        linkPatrolCheckpointsToFacilities(
                          defaultTarumtPatrolCheckpoints(),
                          facilities,
                        ),
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                      label: const Text(
                        'Load recommended TAR UMT route',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (checkpoints.isNotEmpty)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF334155),
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () =>
                            showPatrolQrCodesDialog(context, checkpoints),
                        icon: const Icon(
                          Icons.qr_code_2_rounded,
                          size: 17,
                          color: Color(0xFF4F46E5),
                        ),
                        label: const Text(
                          'View QR codes',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    if (checkpoints.isNotEmpty)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFB91C1C),
                          backgroundColor: const Color(0xFFFEF2F2),
                          side: const BorderSide(color: Color(0xFFFECACA)),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () => onChanged(const []),
                        icon: const Icon(
                          Icons.delete_sweep_outlined,
                          size: 17,
                        ),
                        label: const Text(
                          'Clear route',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.touch_app_outlined,
                        size: 16,
                        color: Color(0xFF4F46E5),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Tap anywhere on the TAR UMT map to place a numbered checkpoint pin.',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: TarumtPatrolMapCanvas(
                    checkpoints: checkpoints,
                    onTapMap: (x, y) => _addAt(context, x, y),
                  ),
                ),
                if (checkpoints.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < checkpoints.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, color: Color(0xFFE2E8F0)),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 28,
                                  height: 28,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEEF2FF),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: const Color(0xFFC7D2FE),
                                    ),
                                  ),
                                  child: Text(
                                    '${checkpoints[i].order}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF4338CA),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        checkpoints[i].label,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF0F172A),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        checkpoints[i].qrCode,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Move up',
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.arrow_upward_rounded,
                                    size: 17,
                                    color: i == 0
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFF475569),
                                  ),
                                  onPressed: i == 0 ? null : () => _move(i, -1),
                                ),
                                IconButton(
                                  tooltip: 'Move down',
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.arrow_downward_rounded,
                                    size: 17,
                                    color: i == checkpoints.length - 1
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFF475569),
                                  ),
                                  onPressed: i == checkpoints.length - 1
                                      ? null
                                      : () => _move(i, 1),
                                ),
                                IconButton(
                                  tooltip: 'Rename',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 17,
                                    color: Color(0xFF4F46E5),
                                  ),
                                  onPressed: () => _rename(context, i),
                                ),
                                IconButton(
                                  tooltip: 'Remove',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 17,
                                    color: Color(0xFFEF4444),
                                  ),
                                  onPressed: () => _remove(i),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Animated video-style route playback player for Admin Task Approval.
class PatrolRouteReplayPlayer extends StatefulWidget {
  const PatrolRouteReplayPlayer({
    super.key,
    required this.checkpoints,
    this.route,
  });

  final List<PatrolCheckpoint> checkpoints;
  final PatrolRoute? route;

  @override
  State<PatrolRouteReplayPlayer> createState() =>
      _PatrolRouteReplayPlayerState();
}

class _PatrolRouteReplayPlayerState extends State<PatrolRouteReplayPlayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 10),
  )..addListener(() => setState(() {}));

  double _speed = 1.0;

  bool get _hasGpsRoute =>
      widget.route != null && widget.route!.points.isNotEmpty;

  List<PatrolCheckpoint> get _scannedChronological {
    final scanned = widget.checkpoints.where((c) => c.isScanned).toList()
      ..sort((a, b) => a.scannedAt!.compareTo(b.scannedAt!));
    return scanned;
  }

  DateTime? get _replayTime {
    final route = widget.route;
    if (route == null || route.points.isEmpty) return null;
    if (_controller.value >= 0.999) return route.finishedAt;
    final totalMs = math.max(
      1,
      route.finishedAt.difference(route.startedAt).inMilliseconds,
    );
    return route.startedAt.add(
      Duration(milliseconds: (totalMs * _controller.value).round()),
    );
  }

  bool get _isInGpsGap {
    final route = widget.route;
    final time = _replayTime;
    if (route == null || route.points.isEmpty || time == null) return false;
    final fixIndex = route.points.lastIndexWhere(
      (point) => !point.time.isAfter(time),
    );
    final lastFix = fixIndex < 0 ? null : route.points[fixIndex];
    return lastFix == null ||
        time.difference(lastFix.time) >= PatrolRoute.gap ||
        (time.isAfter(lastFix.time) &&
            fixIndex + 1 < route.points.length &&
            route.points[fixIndex + 1].time.difference(lastFix.time) >=
                PatrolRoute.gap);
  }

  @override
  void initState() {
    super.initState();
    _controller.value = 1.0;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _togglePlay() {
    if (_controller.isAnimating) {
      _controller.stop();
      setState(() {});
      return;
    }
    if (_controller.value >= 0.999) {
      _controller.value = 0.0;
    }
    _controller.duration = Duration(
      milliseconds: (10000 / _speed).round(),
    );
    _controller.forward();
    setState(() {});
  }

  void _setSpeed(double speed) {
    final wasPlaying = _controller.isAnimating;
    _speed = speed;
    _controller.duration = Duration(
      milliseconds: (10000 / _speed).round(),
    );
    if (wasPlaying) _controller.forward();
    setState(() {});
  }

  String _currentTimestampLabel(List<PatrolCheckpoint> scanned) {
    if (_hasGpsRoute) {
      final time = _replayTime!;
      return '${_stamp(time)}${_isInGpsGap ? ' · GPS gap' : ''}';
    }
    if (scanned.isEmpty) return 'No checkpoints scanned';
    if (scanned.length == 1) {
      return _stamp(scanned.first.scannedAt!);
    }
    final start = scanned.first.scannedAt!;
    final end = scanned.last.scannedAt!;
    final totalSecs = math.max(1, end.difference(start).inSeconds);
    final current = start.add(
      Duration(seconds: (totalSecs * _controller.value).round()),
    );
    return _stamp(current);
  }

  String _stamp(DateTime value) {
    final t = malaysiaTime(value);
    return timeLabel(t, includeSeconds: true);
  }

  @override
  Widget build(BuildContext context) {
    final scanned = _scannedChronological;
    final total = widget.checkpoints.length;
    final outOfOrderCount = scanned.where((c) => c.outOfOrder).length;
    final missedCount = total - scanned.length;
    final canPlay = _hasGpsRoute || scanned.isNotEmpty;
    final route = widget.route;

    final subtitleParts = <String>[
      if (total > 0) '${scanned.length} of $total checkpoints scanned',
      if (route != null) '${route.points.length} GPS points recorded',
    ];

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D0F172A),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: const Color(0xFFF8FAFC),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFC7D2FE)),
                      ),
                      child: const Icon(
                        Icons.play_circle_outline_rounded,
                        color: Color(0xFF4F46E5),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Patrol route video replay',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          subtitleParts.isEmpty
                              ? 'TAR UMT Kuala Lumpur Campus · Malaysia time'
                              : subtitleParts.join(' · '),
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (total > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFA7F3D0)),
                        ),
                        child: Text(
                          '${scanned.length}/$total scanned',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF047857),
                          ),
                        ),
                      ),
                    if (_hasGpsRoute)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFBFDBFE)),
                        ),
                        child: Text(
                          '${route!.points.length} GPS pts',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1D4ED8),
                          ),
                        ),
                      ),
                    if (outOfOrderCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: Text(
                          '$outOfOrderCount out of order',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      ),
                    if (missedCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: Text(
                          '$missedCount missed',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFB91C1C),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: TarumtPatrolMapCanvas(
                    checkpoints: widget.checkpoints,
                    replayProgress: _controller.value,
                    replayOrderedScanned: scanned,
                    gpsRoute: route,
                    replayTime: _replayTime,
                  ),
                ),
                if (_hasGpsRoute) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 16,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const _ReplayLegendItem(
                        color: Color(0xFF215BCD),
                        label: 'Blue line · Recorded route',
                        isLine: true,
                      ),
                      const _ReplayLegendItem(
                        color: Color(0xFF267450),
                        label: 'Green dot · Start',
                      ),
                      const _ReplayLegendItem(
                        color: Color(0xFF94A3B8),
                        label: 'Break in line · GPS gap',
                        isLine: true,
                      ),
                      Text(
                        'Started ${_stamp(route!.startedAt)} · Finished ${_stamp(route.finishedAt)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: _controller.isAnimating
                            ? 'Pause'
                            : 'Play replay',
                        onPressed: canPlay ? _togglePlay : null,
                        icon: Icon(
                          _controller.isAnimating
                              ? Icons.pause_circle_filled_rounded
                              : Icons.play_circle_filled_rounded,
                          color: Colors.white,
                          size: 32,
                        ),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: _hasGpsRoute
                                ? const Color(0xFF3B82F6)
                                : const Color(0xFF10B981),
                            inactiveTrackColor: Colors.white24,
                            thumbColor: Colors.white,
                          ),
                          child: Slider(
                            value: _controller.value,
                            onChanged: canPlay
                                ? (value) {
                                    _controller.stop();
                                    _controller.value = value;
                                    setState(() {});
                                  }
                                : null,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white10,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          _currentTimestampLabel(scanned),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      for (final speed in const [1.0, 2.0, 4.0])
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(38, 30),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            foregroundColor: _speed == speed
                                ? const Color(0xFF34D399)
                                : Colors.white70,
                          ),
                          onPressed: () => _setSpeed(speed),
                          child: Text(
                            '${speed.toInt()}x',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                    ],
                  ),
                ),
                if (widget.checkpoints.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const Text(
                    'CHECKPOINT SCAN LOG · MALAYSIA TIME',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < widget.checkpoints.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, color: Color(0xFFE2E8F0)),
                          Builder(
                            builder: (_) {
                              final cp = widget.checkpoints[i];
                              final statusColor = !cp.isScanned
                                  ? const Color(0xFFEF4444)
                                  : cp.outOfOrder
                                  ? const Color(0xFFF59E0B)
                                  : const Color(0xFF10B981);
                              final statusSoft = !cp.isScanned
                                  ? const Color(0xFFFEF2F2)
                                  : cp.outOfOrder
                                  ? const Color(0xFFFFFBEB)
                                  : const Color(0xFFECFDF5);
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 28,
                                      height: 28,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: statusSoft,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: statusColor.withValues(
                                            alpha: 0.35,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        '${cp.order}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: statusColor,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            cp.label,
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF0F172A),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            !cp.isScanned
                                                ? 'Not scanned'
                                                : 'Scanned at ${_stamp(cp.scannedAt!)} (Scan #${cp.scanOrder}${cp.outOfOrder ? ' · Out of order' : ''})',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF64748B),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      !cp.isScanned
                                          ? Icons.cancel_outlined
                                          : cp.outOfOrder
                                          ? Icons.warning_amber_rounded
                                          : Icons.check_circle_rounded,
                                      color: statusColor,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReplayLegendItem extends StatelessWidget {
  const _ReplayLegendItem({
    required this.color,
    required this.label,
    this.isLine = false,
  });

  final Color color;
  final String label;
  final bool isLine;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: isLine ? 14 : 9,
          height: isLine ? 3.5 : 9,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(isLine ? 2 : 5),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Color(0xFF475569),
          ),
        ),
      ],
    );
  }
}
