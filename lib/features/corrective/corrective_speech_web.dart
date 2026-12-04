import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

bool get browserDictationAvailable =>
    globalContext.has('SpeechRecognition') ||
    globalContext.has('webkitSpeechRecognition');

Future<String?> dictateCorrectiveDescription(String? locale) async {
  final constructor = globalContext.getProperty<JSFunction?>(
    (globalContext.has('SpeechRecognition')
            ? 'SpeechRecognition'
            : 'webkitSpeechRecognition')
        .toJS,
  );
  if (constructor == null) {
    throw const FormatException('This browser does not support dictation.');
  }
  final recognition = constructor.callAsConstructor<JSObject>();
  final result = Completer<String?>();
  if (locale != null) recognition.setProperty('lang'.toJS, locale.toJS);
  recognition.setProperty(
    'onresult'.toJS,
    ((JSObject event) {
      final results = event.getProperty<JSObject>('results'.toJS);
      final first = results.getProperty<JSObject>('0'.toJS);
      final choice = first.getProperty<JSObject>('0'.toJS);
      if (!result.isCompleted) {
        result.complete(choice.getProperty<JSString>('transcript'.toJS).toDart);
      }
    }).toJS,
  );
  recognition.setProperty(
    'onerror'.toJS,
    ((JSObject error) {
      if (!result.isCompleted) {
        result.completeError(
          const FormatException('Voice input was interrupted.'),
        );
      }
    }).toJS,
  );
  recognition.setProperty(
    'onend'.toJS,
    (() {
      if (!result.isCompleted) result.complete();
    }).toJS,
  );
  recognition.callMethod<JSAny?>('start'.toJS);
  try {
    return await result.future.timeout(const Duration(seconds: 45));
  } finally {
    recognition.callMethod<JSAny?>('abort'.toJS);
  }
}
