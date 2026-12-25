import AVFoundation
import Flutter
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIImagePickerControllerDelegate,
  UINavigationControllerDelegate
{
  private let synthesizer = AVSpeechSynthesizer()
  private var ocrResult: FlutterResult?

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
    synthesizer.stopSpeaking(at: .immediate)
    let utterance = AVSpeechUtterance(string: trimmed)
    utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
    synthesizer.speak(utterance)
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
