import AVFoundation
import Flutter
import Speech
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIImagePickerControllerDelegate,
  UINavigationControllerDelegate
{
  private let synthesizer = AVSpeechSynthesizer()
  private var ocrResult: FlutterResult?

  private let speechAudioEngine = AVAudioEngine()
  private var speechRecognizer: SFSpeechRecognizer?
  private var speechRequest: SFSpeechAudioBufferRecognitionRequest?
  private var speechTask: SFSpeechRecognitionTask?
  private var speechTapInstalled = false
  private var speechLatestText = ""
  private var speechSilenceTimer: Timer?
  private var speechTimeoutTimer: Timer?
  private var voiceResult: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "renqing/native",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "UNAVAILABLE", message: "应用未就绪", details: nil))
        return
      }
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "speak":
        let text = (args?["text"] as? String) ?? ""
        self.speak(text)
        result(nil)
      case "recognizeText":
        let source = (args?["source"] as? String) ?? "camera"
        self.pickAndRecognize(source: source, result: result)
      case "stopSpeak":
        self.synthesizer.stopSpeaking(at: .immediate)
        self.abortVoiceRecognitionSilently()
        result(nil)
      case "voiceSearch":
        self.startVoiceSearch(result: result)
      case "exitApp":
        result(nil)
        DispatchQueue.main.async {
          exit(0)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func speak(_ text: String) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return }
    // 如果语音搜索还占着麦克风/音频会话，先结束并恢复播放模式，避免朗读没有声音
    if voiceResult != nil {
      abortVoiceRecognitionSilently()
    }
    configurePlaybackAudio()
    synthesizer.stopSpeaking(at: .immediate)
    let utterance = AVSpeechUtterance(string: trimmed)
    utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
    synthesizer.speak(utterance)
  }

  private func configurePlaybackAudio() {
    let session = AVAudioSession.sharedInstance()
    try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
    try? session.setActive(true)
  }

  private func startVoiceSearch(result: @escaping FlutterResult) {
    if voiceResult != nil {
      result(FlutterError(code: "BUSY", message: "正在语音识别中，请稍候", details: nil))
      return
    }
    voiceResult = result
    SFSpeechRecognizer.requestAuthorization { [weak self] status in
      DispatchQueue.main.async {
        guard let self = self, self.voiceResult != nil else { return }
        guard status == .authorized else {
          self.finishVoice(nil, error: "没有语音识别权限，请到系统设置允许人情簿使用语音识别")
          return
        }
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
          DispatchQueue.main.async {
            guard self.voiceResult != nil else { return }
            guard granted else {
              self.finishVoice(nil, error: "没有麦克风权限，请到系统设置允许人情簿使用麦克风")
              return
            }
            self.beginVoiceRecognition()
          }
        }
      }
    }
  }

  private func beginVoiceRecognition() {
    guard voiceResult != nil else { return }
    guard
      let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")),
      recognizer.isAvailable
    else {
      finishVoice(nil, error: "当前手机不能使用中文语音识别，请手动输入姓名")
      return
    }
    speechRecognizer = recognizer
    speechLatestText = ""

    // 先把音频会话切到录音模式，再读取麦克风格式并安装 tap；
    // 顺序反了或格式无效时，AVAudioEngine 可能直接抛异常导致闪退。
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.record, mode: .measurement, options: [])
      try session.setActive(true, options: .notifyOthersOnDeactivation)
    } catch {
      finishVoice(nil, error: "语音识别启动失败，请手动输入姓名")
      return
    }

    let request = SFSpeechAudioBufferRecognitionRequest()
    request.shouldReportPartialResults = true
    request.taskHint = .search
    // 不强制 on-device 识别：部分 iOS 16 设备上强制本机会抛异常闪退，
    // 交给系统自行选择本机或在线识别更稳。
    speechRequest = request

    let inputNode = speechAudioEngine.inputNode
    let format = inputNode.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
      finishVoice(nil, error: "麦克风暂时不可用，请稍后再试或直接输入姓名")
      return
    }
    if speechTapInstalled {
      inputNode.removeTap(onBus: 0)
      speechTapInstalled = false
    }
    inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
      request?.append(buffer)
    }
    speechTapInstalled = true

    do {
      speechAudioEngine.prepare()
      try speechAudioEngine.start()
    } catch {
      finishVoice(nil, error: "语音识别启动失败，请手动输入姓名")
      return
    }

    // 最长等 7 秒；期间只要听到文字，就在停顿 1.3 秒后自动结束，避免一直转圈
    speechTimeoutTimer?.invalidate()
    speechTimeoutTimer = Timer.scheduledTimer(withTimeInterval: 7.0, repeats: false) { [weak self] _ in
      DispatchQueue.main.async {
        guard let self = self, self.voiceResult != nil else { return }
        if !self.speechLatestText.isEmpty {
          self.finishVoice(self.speechLatestText, error: nil)
        } else {
          self.finishVoice(nil, error: "没有听到声音，请再试一次或直接输入姓名")
        }
      }
    }

    speechTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
      DispatchQueue.main.async {
        guard let self = self, self.voiceResult != nil else { return }
        if let result = result {
          let text = result.bestTranscription.formattedString
            .trimmingCharacters(in: .whitespacesAndNewlines)
          if !text.isEmpty {
            self.speechLatestText = text
            self.scheduleSilenceFinish()
          }
          if result.isFinal {
            if text.isEmpty {
              self.finishVoice(nil, error: "没有听清，请再试一次或直接输入姓名")
            } else {
              self.finishVoice(text, error: nil)
            }
          }
        } else if error != nil {
          if !self.speechLatestText.isEmpty {
            self.finishVoice(self.speechLatestText, error: nil)
          } else {
            self.finishVoice(nil, error: "没有听清，请再试一次或直接输入姓名")
          }
        }
      }
    }
  }

  private func scheduleSilenceFinish() {
    speechSilenceTimer?.invalidate()
    speechSilenceTimer = Timer.scheduledTimer(withTimeInterval: 1.3, repeats: false) { [weak self] _ in
      DispatchQueue.main.async {
        guard let self = self, self.voiceResult != nil, !self.speechLatestText.isEmpty else { return }
        self.finishVoice(self.speechLatestText, error: nil)
      }
    }
  }

  private func cleanupVoice() {
    speechSilenceTimer?.invalidate()
    speechSilenceTimer = nil
    speechTimeoutTimer?.invalidate()
    speechTimeoutTimer = nil
    speechTask?.cancel()
    speechTask = nil
    speechRequest?.endAudio()
    speechRequest = nil
    speechRecognizer = nil
    speechLatestText = ""
    if speechAudioEngine.isRunning {
      speechAudioEngine.stop()
    }
    if speechTapInstalled {
      speechAudioEngine.inputNode.removeTap(onBus: 0)
      speechTapInstalled = false
    }
    speechAudioEngine.reset()
    let session = AVAudioSession.sharedInstance()
    try? session.setActive(false, options: .notifyOthersOnDeactivation)
    try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
  }

  private func abortVoiceRecognitionSilently() {
    cleanupVoice()
    guard let result = voiceResult else { return }
    voiceResult = nil
    result(nil)
  }

  private func finishVoice(_ text: String?, error: String?) {
    cleanupVoice()
    guard let result = voiceResult else { return }
    voiceResult = nil
    if let error = error {
      result(FlutterError(code: "VOICE_FAIL", message: error, details: nil))
    } else {
      result(text ?? "")
    }
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first
    var vc = window?.rootViewController
    while let presented = vc?.presentedViewController {
      vc = presented
    }
    return vc
  }

  private func pickAndRecognize(source: String, result: @escaping FlutterResult) {
    if ocrResult != nil {
      result(FlutterError(code: "BUSY", message: "正在识别中，请稍候", details: nil))
      return
    }
    let picker = UIImagePickerController()
    picker.delegate = self
    picker.allowsEditing = false
    if source == "gallery" {
      picker.sourceType = .photoLibrary
    } else {
      if UIImagePickerController.isSourceTypeAvailable(.camera) {
        picker.sourceType = .camera
      } else {
        result(FlutterError(code: "NO_CAMERA", message: "没有找到可用的相机", details: nil))
        return
      }
    }
    guard let host = topViewController() else {
      result(FlutterError(code: "NO_VC", message: "无法打开相机或相册", details: nil))
      return
    }
    ocrResult = result
    host.present(picker, animated: true)
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true)
    ocrResult?(nil)
    ocrResult = nil
  }

  func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
  ) {
    let image = info[.originalImage] as? UIImage
    picker.dismiss(animated: true) { [weak self] in
      guard let self = self else { return }
      guard let normalized = image.flatMap({ self.normalizedImage($0) }),
        let cgImage = normalized.cgImage
      else {
        self.ocrResult?(FlutterError(code: "READ_FAIL", message: "读取照片失败，请重试", details: nil))
        self.ocrResult = nil
        return
      }
      self.recognize(cgImage: cgImage)
    }
  }

  private func normalizedImage(_ image: UIImage) -> UIImage? {
    if image.imageOrientation == .up { return image }
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
    return renderer.image { _ in
      image.draw(in: CGRect(origin: .zero, size: image.size))
    }
  }

  private func recognize(cgImage: CGImage) {
    let request = VNRecognizeTextRequest { [weak self] req, error in
      DispatchQueue.main.async {
        guard let self = self else { return }
        if let error = error {
          self.ocrResult?(FlutterError(code: "OCR_FAIL", message: error.localizedDescription, details: nil))
          self.ocrResult = nil
          return
        }
        let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        self.ocrResult?(lines.joined(separator: "\n"))
        self.ocrResult = nil
      }
    }
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.recognitionLanguages = ["zh-Hans", "en-US"]
    DispatchQueue.global(qos: .userInitiated).async {
      let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
      do {
        try handler.perform([request])
      } catch {
        DispatchQueue.main.async { [weak self] in
          self?.ocrResult?(FlutterError(code: "OCR_FAIL", message: error.localizedDescription, details: nil))
          self?.ocrResult = nil
        }
      }
    }
  }
}
