import Flutter
import UIKit
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var repairRecorder: AVAudioRecorder?
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "Uni360RepairVoice") else { return }
    let channel = FlutterMethodChannel(name: "uni360/repair_voice", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "start":
        AVAudioSession.sharedInstance().requestRecordPermission { allowed in
          DispatchQueue.main.async {
            guard allowed else {
              result(FlutterError(code: "permission", message: "Allow microphone access in Settings.", details: nil))
              return
            }
            do {
              let session = AVAudioSession.sharedInstance()
              try session.setCategory(.playAndRecord, mode: .default)
              try session.setActive(true)
              let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
              let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 22050, AVNumberOfChannelsKey: 1
              ])
              recorder.isMeteringEnabled = true
              self.repairRecorder = recorder
              if recorder.record() { result(nil) }
              else {
                self.finishRepairVoice()
                result(FlutterError(code: "recording", message: "Could not start recording.", details: nil))
              }
            } catch {
              self.finishRepairVoice()
              result(FlutterError(code: "recording", message: "Could not start recording.", details: nil))
            }
          }
        }
      case "pause":
        self.repairRecorder?.pause()
        result(nil)
      case "resume":
        if self.repairRecorder?.record() == true {
          result(nil)
        } else {
          result(FlutterError(code: "recording", message: "Could not resume recording.", details: nil))
        }
      case "level":
        self.repairRecorder?.updateMeters()
        let decibels = Double(self.repairRecorder?.peakPower(forChannel: 0) ?? -160)
        result(pow(10.0, decibels / 20.0))
      case "stop", "cancel":
        let data = self.finishRepairVoice()
        result(call.method == "stop" ? data.map { FlutterStandardTypedData(bytes: $0) } : nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  @discardableResult
  private func finishRepairVoice() -> Data? {
    guard let recorder = repairRecorder else { return nil }
    repairRecorder = nil
    recorder.stop()
    defer { try? FileManager.default.removeItem(at: recorder.url) }
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    return try? Data(contentsOf: recorder.url)
  }
}
