import AVFoundation
import Flutter
import Speech
import UIKit
import UserNotifications
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIImagePickerControllerDelegate,
  UINavigationControllerDelegate, UIDocumentPickerDelegate
{
  private let synthesizer = AVSpeechSynthesizer()
  private var ocrResult: FlutterResult?
  private var photoResult: FlutterResult?
  private var videoResult: FlutterResult?
  private var pickFileResult: FlutterResult?
  private var speechRate: Double = 1.0
  private var speechPitch: Double = 1.0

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
        if let r = (args?["rate"] as? NSNumber)?.doubleValue { self.speechRate = min(1.4, max(0.6, r)) }
        if let p = (args?["pitch"] as? NSNumber)?.doubleValue { self.speechPitch = min(1.2, max(0.8, p)) }
        self.speak(text)
        result(nil)
      case "setSpeechStyle":
        if let r = (args?["rate"] as? NSNumber)?.doubleValue { self.speechRate = min(1.4, max(0.6, r)) }
        if let p = (args?["pitch"] as? NSNumber)?.doubleValue { self.speechPitch = min(1.2, max(0.8, p)) }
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
      case "scheduleReminder":
        let id = (args?["id"] as? String) ?? ""
        let title = (args?["title"] as? String) ?? "人情簿回礼提醒"
        let body = (args?["body"] as? String) ?? "记得回礼"
        let millis = (args?["millis"] as? NSNumber)?.doubleValue ?? 0
        self.scheduleReminder(id: id, title: title, body: body, millis: millis)
        result(nil)
      case "cancelReminder":
        let id = (args?["id"] as? String) ?? ""
        if !id.isEmpty {
          let identifier = "renqing_reminder_\(id)"
          UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
          UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
        }
        result(nil)
      case "pickPhoto":
        let source = (args?["source"] as? String) ?? "camera"
        self.pickPhoto(source: source, result: result)
      case "pickVideo":
        let source = (args?["source"] as? String) ?? "gallery"
        self.pickVideo(source: source, result: result)
      case "shareText":
        let text = (args?["text"] as? String) ?? ""
        self.shareText(text, result: result)
      case "shareFile":
        let fileName = (args?["fileName"] as? String) ?? "renqing.csv"
        let content = (args?["content"] as? String) ?? ""
        self.shareFile(fileName: fileName, content: content, result: result)
      case "shareBytes":
        let fileName = (args?["fileName"] as? String) ?? "renqing.bin"
        let data = (args?["bytes"] as? FlutterStandardTypedData)?.data ?? Data()
        self.shareBytes(fileName: fileName, data: data, result: result)
      case "pickFile":
        self.pickFile(result: result)
      case "installIosUpdate":
        let ipaUrl = (args?["ipaUrl"] as? String) ?? ""
        let pageUrl = (args?["pageUrl"] as? String) ?? ""
        self.installIosUpdate(ipaUrl: ipaUrl, pageUrl: pageUrl, result: result)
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
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(0.9 * speechRate)
    utterance.pitchMultiplier = Float(speechPitch)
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

  private func scheduleReminder(id: String, title: String, body: String, millis: Double) {
    if id.isEmpty || millis <= 0 { return }
    let identifier = "renqing_reminder_\(id)"
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [identifier])
    let date = Date(timeIntervalSince1970: millis / 1000.0)
    let interval = max(1.0, date.timeIntervalSinceNow)
    center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
      guard granted else { return }
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      content.sound = UNNotificationSound.default
      let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
      let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
      center.add(request, withCompletionHandler: nil)
    }
  }

  private func pickPhoto(source: String, result: @escaping FlutterResult) {
    if photoResult != nil || ocrResult != nil {
      result(FlutterError(code: "BUSY", message: "正在选择照片，请稍候", details: nil))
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
    photoResult = result
    host.present(picker, animated: true)
  }

  private func pickVideo(source: String, result: @escaping FlutterResult) {
    if videoResult != nil || photoResult != nil || ocrResult != nil {
      result(FlutterError(code: "BUSY", message: "正在选择照片或视频，请稍候", details: nil))
      return
    }
    let picker = UIImagePickerController()
    picker.delegate = self
    picker.allowsEditing = false
    picker.mediaTypes = ["public.movie"]
    picker.videoQuality = .typeMedium
    picker.videoMaximumDuration = 15
    if source == "camera" {
      if UIImagePickerController.isSourceTypeAvailable(.camera) {
        picker.sourceType = .camera
      } else {
        result(FlutterError(code: "NO_CAMERA", message: "没有找到可用的相机", details: nil))
        return
      }
    } else {
      picker.sourceType = .photoLibrary
    }
    guard let host = topViewController() else {
      result(FlutterError(code: "NO_VC", message: "无法打开相机或相册", details: nil))
      return
    }
    videoResult = result
    host.present(picker, animated: true)
  }

  private func shareText(_ text: String, result: @escaping FlutterResult) {
    guard let host = topViewController() else {
      result(FlutterError(code: "NO_VC", message: "暂时无法打开分享面板", details: nil))
      return
    }
    let vc = UIActivityViewController(activityItems: [text], applicationActivities: nil)
    if let pop = vc.popoverPresentationController {
      pop.sourceView = host.view
      pop.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.maxY - 80, width: 1, height: 1)
      pop.permittedArrowDirections = []
    }
    host.present(vc, animated: true) {
      result(nil)
    }
  }

  private func shareFile(fileName: String, content: String, result: @escaping FlutterResult) {
    guard let host = topViewController() else {
      result(FlutterError(code: "NO_VC", message: "暂时无法打开分享面板", details: nil))
      return
    }
    let safeName = fileName.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\\", with: "_")
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
    do {
      try content.write(to: url, atomically: true, encoding: .utf8)
    } catch {
      result(FlutterError(code: "SHARE_FAIL", message: "生成清单文件失败", details: error.localizedDescription))
      return
    }
    let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    if let pop = vc.popoverPresentationController {
      pop.sourceView = host.view
      pop.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.maxY - 80, width: 1, height: 1)
      pop.permittedArrowDirections = []
    }
    host.present(vc, animated: true) {
      result(nil)
    }
  }

  private func shareBytes(fileName: String, data: Data, result: @escaping FlutterResult) {
    guard let host = topViewController() else {
      result(FlutterError(code: "NO_VC", message: "暂时无法打开分享面板", details: nil))
      return
    }
    let safeName = fileName.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\\", with: "_")
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
    do {
      try data.write(to: url, options: .atomic)
    } catch {
      result(FlutterError(code: "SHARE_FAIL", message: "生成文件失败", details: error.localizedDescription))
      return
    }
    let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    if let pop = vc.popoverPresentationController {
      pop.sourceView = host.view
      pop.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.maxY - 80, width: 1, height: 1)
      pop.permittedArrowDirections = []
    }
    host.present(vc, animated: true) {
      result(nil)
    }
  }

  private func pickFile(result: @escaping FlutterResult) {
    guard let host = topViewController() else {
      result(FlutterError(code: "NO_VC", message: "暂时无法打开文件选择器", details: nil))
      return
    }
    pickFileResult = result
    let picker = UIDocumentPickerViewController(
      documentTypes: ["public.json", "public.text", "public.data"],
      in: .open
    )
    picker.delegate = self
    picker.allowsMultipleSelection = false
    host.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let pending = pickFileResult else { return }
    pickFileResult = nil
    guard let url = urls.first else {
      pending(nil)
      return
    }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    do {
      let data = try Data(contentsOf: url)
      let out = FileManager.default.temporaryDirectory
        .appendingPathComponent("renqing_restore_\(Int(Date().timeIntervalSince1970)).json")
      try data.write(to: out, options: .atomic)
      pending(out.path)
    } catch {
      pending(FlutterError(code: "PICK_FAIL", message: "读取文件失败", details: error.localizedDescription))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let pending = pickFileResult
    pickFileResult = nil
    pending?(nil)
  }

  private func installIosUpdate(ipaUrl: String, pageUrl: String, result: @escaping FlutterResult) {
    let trimmed = ipaUrl.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
      result(FlutterError(code: "NO_URL", message: "更新信息里没有 iPhone 安装包地址", details: nil))
      return
    }
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: ":#[]@!$&'()*+,;=?")
    if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: allowed),
      let schemeUrl = URL(string: "apple-magnifier://install?url=\(encoded)")
    {
      UIApplication.shared.open(schemeUrl, options: [:]) { [weak self] success in
        DispatchQueue.main.async {
          if success {
            result("trollstore")
            return
          }
          if let page = URL(string: pageUrl), !pageUrl.isEmpty {
            UIApplication.shared.open(page, options: [:]) { _ in
              result("browser")
            }
          } else {
            result(FlutterError(code: "NO_TROLLSTORE", message: "没能唤起 TrollStore。请打开 TrollStore，把新版 IPA 链接粘贴进去安装", details: nil))
          }
          _ = self
        }
      }
    } else {
      result(FlutterError(code: "BAD_URL", message: "更新地址格式不正确", details: nil))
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
    if let pending = videoResult {
      videoResult = nil
      pending(nil)
      return
    }
    if let pending = photoResult {
      photoResult = nil
      pending(nil)
      return
    }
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
      if let pending = self.videoResult {
        self.videoResult = nil
        guard let url = info[.mediaURL] as? URL else {
          pending(FlutterError(code: "READ_FAIL", message: "没有选中视频", details: nil))
          return
        }
        let ext = url.pathExtension.isEmpty ? "mp4" : url.pathExtension.lowercased()
        let out = FileManager.default.temporaryDirectory
          .appendingPathComponent("album_video_\(Int(Date().timeIntervalSince1970)).\(ext)")
        do {
          if FileManager.default.fileExists(atPath: out.path) {
            try FileManager.default.removeItem(at: out)
          }
          try FileManager.default.copyItem(at: url, to: out)
          pending(out.path)
        } catch {
          pending(FlutterError(code: "READ_FAIL", message: "读取视频失败", details: error.localizedDescription))
        }
        return
      }
      if let pending = self.photoResult {
        self.photoResult = nil
        guard let normalized = image.flatMap({ self.resizedImage($0, maxSide: 1000) }),
          let data = normalized.jpegData(compressionQuality: 0.58)
        else {
          pending(FlutterError(code: "READ_FAIL", message: "处理照片失败，请重试", details: nil))
          return
        }
        pending(data.base64EncodedString())
        return
      }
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

  private func resizedImage(_ image: UIImage, maxSide: CGFloat) -> UIImage? {
    let normalized = normalizedImage(image) ?? image
    let w = normalized.size.width
    let h = normalized.size.height
    let longest = max(w, h)
    if longest <= maxSide { return normalized }
    let scale = maxSide / longest
    let newSize = CGSize(width: max(1, w * scale), height: max(1, h * scale))
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
    return renderer.image { _ in
      normalized.draw(in: CGRect(origin: .zero, size: newSize))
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
