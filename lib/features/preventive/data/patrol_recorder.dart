import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';

import 'campus_position.dart';
import 'patrol_route.dart';

class PatrolRecorder extends ChangeNotifier {
  PatrolRecorder({
    required this.repository,
    required this.orderId,
    required this.workerId,
    required this.plannedDuration,
    required this.mayRecord,
    required this.onRecordingChanged,
  });

  final PatrolRouteRepository repository;
  final String orderId, workerId;
  final Duration plannedDuration;
  final bool Function() mayRecord;
  final ValueChanged<bool> onRecordingChanged;

  static const _samplePeriod = Duration(seconds: 5);
  static const _maxPoints = 3600;

  File? _file;
  DateTime? _startedAt, _finishedAt;
  final _points = <PatrolPoint>[];
  StreamSubscription<Position>? _subscription;
  Timer? _stopTimer;
  Future<void> _diskWrites = Future.value();
  Future<void> _stopStream = Future.value();
  bool _closed = false;

  bool loading = true;
  bool busy = false;
  bool saved = false;
  String? error;

  bool get recording => _subscription != null;
  bool get hasDraft => _startedAt != null;
  bool get finished => _finishedAt != null;
  int get pointCount => _points.length;
  DateTime get _deadline => _startedAt!.add(plannedDuration);

  Future<void> load() async {
    loading = true;
    error = null;
    _notify();
    try {
      if (supportsCampusCapture) {
        final directory = await getApplicationSupportDirectory();
        _file = File(
          '${directory.path}${Platform.pathSeparator}patrol-$workerId-$orderId.json',
        );
        if (await _file!.exists()) {
          final draft = jsonDecode(await _file!.readAsString()) as Map;
          _startedAt = DateTime.parse(draft['started_at'] as String);
          if (draft['finished_at'] case final String end) {
            _finishedAt = DateTime.parse(end);
          }
          _points
            ..clear()
            ..addAll(decodePatrolPoints(draft['points'] as List));
          if (!finished && !DateTime.now().isBefore(_deadline)) {
            _finishedAt = _deadline;
            await _persist();
          }
          return;
        }
      }
      saved = await repository.load(orderId, workerId) != null;
    } catch (_) {
      error = 'Could not load the patrol recording. Try again.';
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<void> start() async {
    if (recording || busy || saved || finished || _file == null) return;
    busy = true;
    error = null;
    _notify();
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const FormatException(
          'Turn on location services to record a patrol.',
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        throw const FormatException(
          'Allow precise location in device settings to record a patrol.',
        );
      }
      if (await Geolocator.getLocationAccuracy() ==
          LocationAccuracyStatus.reduced) {
        throw const FormatException(
          'Enable precise location to record a patrol.',
        );
      }
      if (_closed || !mayRecord()) return;
      _startedAt ??= DateTime.now().toUtc();
      await _persist();
      if (_closed || !mayRecord()) return;
      if (!DateTime.now().isBefore(_deadline)) {
        await _stopAtDeadline();
        return;
      }
      await _stopStream;
      if (_closed || !mayRecord()) return;
      final settings = defaultTargetPlatform == TargetPlatform.android
          ? AndroidSettings(
              accuracy: LocationAccuracy.high,
              intervalDuration: const Duration(seconds: 8),
              foregroundNotificationConfig: const ForegroundNotificationConfig(
                notificationTitle: 'Uni360 patrol recording',
                notificationText: 'Open the patrol task to finish recording.',
                notificationChannelName: 'Patrol recording',
                enableWakeLock: true,
                setOngoing: true,
              ),
            )
          : AppleSettings(
              accuracy: LocationAccuracy.best,
              activityType: ActivityType.fitness,
              showBackgroundLocationIndicator: true,
              allowBackgroundLocationUpdates: true,
            );
      _subscription = Geolocator.getPositionStream(locationSettings: settings)
          .listen(_accept, onError: _streamStopped, onDone: _streamStopped);
      onRecordingChanged(true);
      _stopTimer = Timer(
        _deadline.difference(DateTime.now()),
        () => unawaited(_stopAtDeadline()),
      );
    } on FormatException catch (failure) {
      error = failure.message;
    } catch (_) {
      error = 'Could not start GPS recording. Try again.';
    } finally {
      busy = false;
      _notify();
    }
  }

  void _accept(Position position) {
    if (!recording || _closed || !mayRecord()) return;
    final time = position.timestamp.toUtc();
    if (!DateTime.now().isBefore(_deadline) || !time.isBefore(_deadline)) {
      unawaited(_stopAtDeadline());
      return;
    }
    if (position.isMocked ||
        !position.accuracy.isFinite ||
        position.accuracy < 0.01 ||
        position.accuracy > 50 ||
        !position.latitude.isFinite ||
        position.latitude.abs() > 90 ||
        !position.longitude.isFinite ||
        position.longitude.abs() > 180 ||
        time.isBefore(_startedAt!) ||
        time.isAfter(DateTime.now()) ||
        (_points.isNotEmpty &&
            time.difference(_points.last.time) < _samplePeriod)) {
      return;
    }
    _points.add(
      PatrolPoint(
        time,
        position.latitude,
        position.longitude,
        position.accuracy,
      ),
    );
    if (_points.length == _maxPoints) {
      unawaited(_stopAt(time));
    } else {
      unawaited(
        _persist().catchError((Object _) {
          error = 'Could not save GPS points on this device.';
          _notify();
        }),
      );
      _notify();
    }
  }

  void _streamStopped([Object? failure]) {
    if (!recording || _closed) return;
    error = 'GPS recording was interrupted. Resume when location is available.';
    pause();
  }

  void pause() {
    _stopTimer?.cancel();
    _stopTimer = null;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) {
      _stopStream = subscription.cancel().catchError((Object _) {});
      onRecordingChanged(false);
    }
    _notify();
  }

  Future<void> _stopAtDeadline() => _stopAt(_deadline);

  Future<void> _stopAt(DateTime time) async {
    if (finished || _closed) return;
    _finishedAt = time;
    pause();
    try {
      await _persist();
    } catch (_) {
      error = 'Could not save GPS points on this device.';
      _notify();
    }
  }

  Future<void> finishAndSync() async {
    if (saved || busy || _points.length < 2 || _closed) return;
    busy = true;
    error = null;
    _notify();
    var storedOnDevice = false;
    try {
      final now = DateTime.now().toUtc();
      await _stopAt(now.isAfter(_deadline) ? _deadline : now);
      await _persist();
      storedOnDevice = true;
      if (_closed) return;
      await repository.save(
        orderId,
        workerId,
        PatrolRoute(_startedAt!, _finishedAt!, _points),
      );
      saved = true;
      try {
        await _file!.delete();
      } on FileSystemException {
        // A retry can safely sync the same route again.
      }
    } catch (_) {
      error = storedOnDevice
          ? 'Could not sync the route. It is saved on this device. Try again when connected.'
          : 'Could not save the route on this device. Retry before closing the task.';
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> resetIncompleteRecording() async {
    if (!finished || _points.length >= 2 || busy || _closed) return;
    busy = true;
    error = null;
    _notify();
    try {
      await _diskWrites;
      if (await _file!.exists()) await _file!.delete();
      _startedAt = _finishedAt = null;
      _points.clear();
    } catch (_) {
      error = 'Could not reset the incomplete GPS recording. Try again.';
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> _persist() {
    final snapshot = jsonEncode({
      'started_at': _startedAt!.toIso8601String(),
      'finished_at': _finishedAt?.toIso8601String(),
      'points': _points.map((point) => point.toJson()).toList(),
    });
    final next = _diskWrites.then((_) async {
      final target = _file!;
      final staging = File('${target.path}.tmp');
      await staging.writeAsString(snapshot, flush: true);
      await staging.rename(target.path);
    });
    _diskWrites = next.catchError((Object _) {});
    return next;
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    pause();
    super.dispose();
  }
}
