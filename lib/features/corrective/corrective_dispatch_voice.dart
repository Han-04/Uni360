import 'package:flutter/material.dart';

import 'corrective_voice_recorder.dart' show CorrectiveVoiceButton;
import 'corrective_voice_stub.dart'
    if (dart.library.js_interop) 'corrective_voice_web.dart';

Future<({String note, List<CorrectiveVoice> voices})?> showDispatchVoiceDialog(
  BuildContext context, {
  required String title,
  bool allowWrittenNote = false,
}) {
  final voices = <CorrectiveVoice>[];
  var note = '';
  return showDialog(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (allowWrittenNote)
                TextField(
                  maxLength: 2000,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Written instructions (optional)',
                  ),
                  onChanged: (value) => update(() => note = value.trim()),
                ),
              Text(
                allowWrittenNote
                    ? 'Leave written or voice instructions for the worker.'
                    : 'Explain what help you need in a voice message.',
              ),
              const Text('Up to 5 recordings, 60 seconds each.'),
              for (final (index, voice) in voices.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.play_circle_outline),
                  title: Text('Voice message ${index + 1}'),
                  onTap: () => previewCorrectiveVoice(context, voice.bytes),
                  trailing: IconButton(
                    tooltip: 'Remove voice message ${index + 1}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => update(() => voices.removeAt(index)),
                  ),
                ),
              if (voices.length < 5 && correctiveVoiceAvailable)
                CorrectiveVoiceButton(
                  onPressed: () async {
                    final voice = await recordCorrectiveVoice(context);
                    if (context.mounted && voice != null && voices.length < 5) {
                      update(() => voices.add(voice));
                    }
                  },
                ),
              if (!correctiveVoiceAvailable)
                const Text('Recording is unavailable on this device.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: voices.isEmpty && (!allowWrittenNote || note.length < 3)
                ? null
                : () => Navigator.pop(dialog, (note: note, voices: voices)),
            child: Text(allowWrittenNote ? 'Resume repair' : 'Send request'),
          ),
        ],
      ),
    ),
  );
}
