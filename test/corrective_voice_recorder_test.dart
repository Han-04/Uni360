import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uni360/features/corrective/corrective_voice_recorder.dart';

class _VoiceBackend implements CorrectiveVoiceBackend {
  double? amplitude = 0;
  var closed = false;

  @override
  final ValueNotifier<bool> previewPlaying = ValueNotifier(false);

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
  Future<void> play(Uint8List bytes) async => previewPlaying.value = true;

  @override
  Future<void> pausePreview() async => previewPlaying.value = false;

  @override
  Future<void> close() async {
    previewPlaying.value = false;
    closed = true;
  }
}

void main() {
  testWidgets('Voice preview can pause, resume, and close while playing', (
    tester,
  ) async {
    final backend = _VoiceBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCorrectiveVoicePreview(
                context,
                backend,
                Uint8List.fromList([1]),
              ),
              child: const Text('Preview recording'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Preview recording'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play voice message'));
    await tester.pumpAndSettle();
    expect(backend.previewPlaying.value, isTrue);
    await tester.tap(find.text('Pause voice message'));
    await tester.pumpAndSettle();
    expect(backend.previewPlaying.value, isFalse);
    await tester.tap(find.text('Play voice message'));
    await tester.pumpAndSettle();
    expect(backend.previewPlaying.value, isTrue);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(backend.closed, isTrue);
    expect(backend.previewPlaying.value, isFalse);
  });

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
