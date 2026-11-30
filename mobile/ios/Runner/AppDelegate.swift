import AVFoundation
import CryptoKit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let thumbnailQueue = DispatchQueue(
    label: "com.geters.mobile.videoThumbnail",
    qos: .userInitiated,
    attributes: .concurrent
  )

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    let thumbnailChannel = FlutterMethodChannel(
      name: "com.geters.mobile/video_thumbnail",
      binaryMessenger: messenger
    )
    thumbnailChannel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "getThumbnail" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let args = call.arguments as? [String: Any],
        let rawUrl = args["url"] as? String
      else {
        result(nil)
        return
      }
      let urlString = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
      let maxWidth = min(max((args["maxWidth"] as? Int) ?? 720, 120), 1440)
      guard !urlString.isEmpty, let url = URL(string: urlString) else {
        result(nil)
        return
      }
      self?.thumbnailQueue.async {
        let data = Self.loadOrExtractThumbnail(url: url, urlString: urlString, maxWidth: maxWidth)
        DispatchQueue.main.async {
          result(data.map { FlutterStandardTypedData(bytes: $0) })
        }
      }
    }

    let shareChannel = FlutterMethodChannel(
      name: "com.geters.mobile/share",
      binaryMessenger: messenger
    )
    shareChannel.setMethodCallHandler { call, result in
      guard call.method == "shareText" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let args = call.arguments as? [String: Any],
        let text = (args["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
        !text.isEmpty
      else {
        result(false)
        return
      }
      let subject = (args["subject"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
      DispatchQueue.main.async {
        guard let presenter = Self.topViewController() else {
          result(false)
          return
        }
        let activityVC = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        if let subject = subject, !subject.isEmpty {
          activityVC.setValue(subject, forKey: "subject")
        }
        if let popover = activityVC.popoverPresentationController {
          popover.sourceView = presenter.view
          popover.sourceRect = CGRect(
            x: presenter.view.bounds.midX,
            y: presenter.view.bounds.midY,
            width: 0,
            height: 0
          )
          popover.permittedArrowDirections = []
        }
        presenter.present(activityVC, animated: true) {
          result(true)
        }
      }
    }
  }

  private static func loadOrExtractThumbnail(url: URL, urlString: String, maxWidth: Int) -> Data? {
    let fm = FileManager.default
    let cachesRoot = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
    let cacheDir = cachesRoot?.appendingPathComponent("video_thumbs", isDirectory: true)
    if let cacheDir = cacheDir {
      if !fm.fileExists(atPath: cacheDir.path) {
        try? fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
      }
      let key = sha256Hex("\(urlString)_\(maxWidth)")
      let cacheFile = cacheDir.appendingPathComponent("\(key).jpg")
      if let cached = try? Data(contentsOf: cacheFile), !cached.isEmpty {
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: cacheFile.path)
        return cached
      }
      guard let data = extractJpegFrame(url: url, maxWidth: maxWidth) else { return nil }
      try? data.write(to: cacheFile, options: .atomic)
      pruneThumbCache(dir: cacheDir)
      return data
    }
    return extractJpegFrame(url: url, maxWidth: maxWidth)
  }

  private static func extractJpegFrame(url: URL, maxWidth: Int) -> Data? {
    let asset = AVURLAsset(url: url)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: maxWidth, height: maxWidth)
    let time = CMTime(seconds: 0, preferredTimescale: 600)
    guard let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) else {
      return nil
    }
    return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.82)
  }

  private static func pruneThumbCache(dir: URL) {
    let fm = FileManager.default
    guard let urls = try? fm.contentsOfDirectory(
      at: dir,
      includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
      options: [.skipsHiddenFiles]
    ) else { return }
    let jpgs = urls.filter { $0.pathExtension == "jpg" }
    guard jpgs.count > 60 else { return }
    let sorted = jpgs.sorted { lhs, rhs in
      let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      return lDate < rDate
    }
    for file in sorted.prefix(jpgs.count - 60) {
      try? fm.removeItem(at: file)
    }
  }

  private static func sha256Hex(_ input: String) -> String {
    let digest = SHA256.hash(data: Data(input.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
  }

  private static func topViewController() -> UIViewController? {
    let window = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
}
