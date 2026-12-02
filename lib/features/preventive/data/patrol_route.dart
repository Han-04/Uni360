import 'package:supabase_flutter/supabase_flutter.dart';

class PatrolPoint {
  const PatrolPoint(this.time, this.latitude, this.longitude, this.accuracy);

  factory PatrolPoint.fromJson(List<Object?> point) => PatrolPoint(
    DateTime.fromMillisecondsSinceEpoch((point[0] as num).toInt(), isUtc: true),
    (point[1] as num).toDouble(),
    (point[2] as num).toDouble(),
    (point[3] as num).toDouble(),
  );

  final DateTime time;
  final double latitude, longitude, accuracy;

  List<num> toJson() => [
    time.millisecondsSinceEpoch,
    latitude,
    longitude,
    accuracy,
  ];
}

class PatrolRoute {
  const PatrolRoute(this.startedAt, this.finishedAt, this.points);

  factory PatrolRoute.fromJson(Map<String, dynamic> row) => PatrolRoute(
    DateTime.parse(row['started_at'] as String),
    DateTime.parse(row['finished_at'] as String),
    decodePatrolPoints(row['points'] as List),
  );

  final DateTime startedAt, finishedAt;
  final List<PatrolPoint> points;

  static const gap = Duration(seconds: 35);
}

List<PatrolPoint> decodePatrolPoints(List<dynamic> points) => points
    .map((point) => PatrolPoint.fromJson((point as List).cast<Object?>()))
    .toList();

class PatrolRouteRepository {
  const PatrolRouteRepository(this._client);

  final SupabaseClient _client;

  SupabaseQueryBuilder get _table =>
      _client.schema('maintenance_api').from('preventive_patrol_route');

  Future<PatrolRoute?> load(String orderId, String workerId) async {
    final row = await _table
        .select('started_at,finished_at,points')
        .eq('work_order_id', orderId)
        .eq('worker_id', workerId)
        .maybeSingle()
        .timeout(const Duration(seconds: 20));
    return row == null ? null : PatrolRoute.fromJson(row);
  }

  Future<void> save(String orderId, String workerId, PatrolRoute route) async {
    if (_client.auth.currentUser?.id != workerId) {
      throw const FormatException('Sign in again to sync your patrol route.');
    }
    await _table
        .upsert(
          {
            'work_order_id': orderId,
            'worker_id': workerId,
            'started_at': route.startedAt.toUtc().toIso8601String(),
            'finished_at': route.finishedAt.toUtc().toIso8601String(),
            'points': route.points.map((point) => point.toJson()).toList(),
          },
          onConflict: 'work_order_id,worker_id',
          ignoreDuplicates: true,
        )
        .timeout(const Duration(seconds: 20));
  }
}
