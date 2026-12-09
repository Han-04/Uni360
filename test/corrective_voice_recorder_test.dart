import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uni360/features/corrective/corrective_voice_recorder.dart';

class _VoiceBackend implements CorrectiveVoiceBackend {
  double? amplitude = 0;

  @override
  Future<void> start() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<Uint8List?> stop() async => Uint8List.fromList([1]);

  @override
  Future<double?> level() async => amplitude;

  @override
  Future<void> play(Uint8List bytes) async {}

  @override
  Future<void> close() async {}
}

void main() {
  testWidgets('Voice waveform responds to quiet speech after silence', (
    tester,
  ) async {
    final backend = _VoiceBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCorrectiveVoiceRecorder(context, backend),
              child: const Text('Open recorder'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open recorder'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Start recording'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    expect(find.text('Recording · Sound detected'), findsNothing);

    backend.amplitude = .02;
    await tester.pump(const Duration(milliseconds: 75));
    await tester.pump();
    expect(find.text('Recording · Sound detected'), findsOneWidget);
    await tester.tap(find.byTooltip('Stop recording'));
    await tester.pumpAndSettle();
    expect(find.text('Attach'), findsOneWidget);
  });
}
