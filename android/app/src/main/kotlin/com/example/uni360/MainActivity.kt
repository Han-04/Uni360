package com.example.uni360

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.Manifest
import android.content.pm.PackageManager
import android.media.MediaRecorder
import android.os.Build
import java.io.File
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var speechResult: MethodChannel.Result? = null
    private val speechRequest = 360
    private var recorder: MediaRecorder? = null
    private var voiceFile: File? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "uni360/repair_voice")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "start" -> {
                            if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                                requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 361)
                                result.error("permission", "Allow microphone access and tap Record again.", null)
                                return@setMethodCallHandler
                            }
                            check(recorder == null)
                            val file = File.createTempFile("repair-voice-", ".m4a", cacheDir)
                            voiceFile = file
                            @Suppress("DEPRECATION")
                            val recording = MediaRecorder()
                            recorder = recording
                            recording.setAudioSource(MediaRecorder.AudioSource.MIC)
                            recording.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                            recording.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                            recording.setOutputFile(file.absolutePath)
                            recording.prepare()
                            recording.start()
                            result.success(null)
                        }
                        "pause", "resume" -> {
                            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
                                result.error("unsupported", "This device cannot pause voice recording.", null)
                                return@setMethodCallHandler
                            }
                            val recording = checkNotNull(recorder)
                            if (call.method == "pause") recording.pause() else recording.resume()
                            result.success(null)
                        }
                        "level" -> result.success((recorder?.maxAmplitude ?: 0) / 32767.0)
                        "stop", "cancel" -> {
                            val file = voiceFile
                            try {
                                recorder?.stop()
                                result.success(if (call.method == "stop") file?.readBytes() else null)
                            } finally {
                                releaseVoice()
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    releaseVoice()
                    result.error("recording", "Could not record your voice. Try again.", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "uni360/speech")
            .setMethodCallHandler { call, result ->
                if (call.method != "listen") {
                    result.notImplemented()
                } else if (speechResult != null) {
                    result.error("busy", "Voice input is already open.", null)
                } else {
                    speechResult = result
                    val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                        .putExtra(RecognizerIntent.EXTRA_PROMPT, "Describe the facility fault")
                        .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                    (call.arguments as? String)?.let {
                        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, it)
                    }
                    try {
                        startActivityForResult(intent, speechRequest)
                    } catch (_: ActivityNotFoundException) {
                        speechResult = null
                        result.error("unavailable", "This phone has no speech recognizer.", null)
                    }
                }
            }
    }

    private fun releaseVoice() {
        recorder?.release()
        recorder = null
        voiceFile?.delete()
        voiceFile = null
    }

    override fun onDestroy() {
        releaseVoice()
        super.onDestroy()
    }

    @Deprecated("Required for the system speech recognition activity result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != speechRequest) return
        val text = if (resultCode == Activity.RESULT_OK)
            data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
        else null
        speechResult?.success(text)
        speechResult = null
    }
}
