import 'package:flutter/services.dart';

bool get browserDictationAvailable => false;

Future<String?> dictateCorrectiveDescription(String? locale) =>
    const MethodChannel('uni360/speech').invokeMethod<String>('listen', locale);
