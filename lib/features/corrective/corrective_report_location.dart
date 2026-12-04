import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'corrective_repository.dart';

Future<CorrectiveRow> captureCorrectiveReportLocation() async {
  if (!kIsWeb &&
      await Geolocator.checkPermission() == LocationPermission.denied) {
    await Geolocator.requestPermission();
  }
  final point = await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(timeLimit: Duration(seconds: 15)),
  );
  return {
    'latitude': point.latitude,
    'longitude': point.longitude,
    'accuracy': point.accuracy,
    'fix_at': point.timestamp.toUtc().toIso8601String(),
  };
}
