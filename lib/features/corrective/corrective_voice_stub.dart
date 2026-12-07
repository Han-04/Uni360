import 'dart:typed_data';

import 'package:flutter/widgets.dart';

typedef CorrectiveVoice = ({Uint8List bytes, String? transcript});

bool get correctiveVoiceAvailable => false;

Future<CorrectiveVoice?> recordCorrectiveVoice(BuildContext context) async =>
    null;

Future<void> previewCorrectiveVoice(
  BuildContext context,
  Uint8List bytes,
) async {}
