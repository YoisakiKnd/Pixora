import CFNetwork
import Flutter
import Network
import Photos
import UIKit
import UniformTypeIdentifiers
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private static let webViewProxyChannelName = "io.github.yoisakiknd.pixora/oauth_webview_proxy"
  private static let systemProxyChannelName = "io.github.yoisakiknd.pixora/system_proxy"
  private static let downloadChannelName = "io.github.yoisakiknd.pixora/downloads"

  private var pendingDirectoryResult: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      registerPlatformChannels(messenger: controller.binaryMessenger)
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func registerPlatformChannels(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(
      name: Self.systemProxyChannelName,
      binaryMessenger: messenger
    ).setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "getSystemProxy":
        result(self?.systemProxy())
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    FlutterMethodChannel(
      name: Self.webViewProxyChannelName,
      binaryMessenger: messenger
    ).setMethodCallHandler { [weak self] call, result in
      self?.handleWebViewProxyCall(call, result: result)
    }

    FlutterMethodChannel(
      name: Self.downloadChannelName,
      binaryMessenger: messenger
    ).setMethodCallHandler { [weak self] call, result in
      self?.handleDownloadCall(call, result: result)
    }
  }

  // MARK: - System Proxy

  /// 读取当前 iOS 网络的手动 HTTP / HTTPS 代理配置。
  ///
  /// Dart 的 HttpClient 不会自动读取 CFNetwork 系统代理，PAC 自动配置和仅 SOCKS
  /// 代理无法直接转成固定的 HTTP host:port，按无代理处理（VPN / TUN 模式直连即可）。
  private func systemProxy() -> [String: Any]? {
    guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any]
    else {
      return nil
    }

    if let httpProxy = extractProxy(
      from: settings,
      enableKey: kCFNetworkProxiesHTTPEnable as String,
      hostKey: kCFNetworkProxiesHTTPProxy as String,
      portKey: kCFNetworkProxiesHTTPPort as String
    ) {
      return httpProxy
    }

    if let httpsProxy = extractProxy(
      from: settings,
      enableKey: "HTTPSEnable",
      hostKey: "HTTPSProxy",
      portKey: "HTTPSPort"
    ) {
      return httpsProxy
    }

    return nil
  }

  private func extractProxy(
    from settings: [String: Any],
    enableKey: String,
    hostKey: String,
    portKey: String
  ) -> [String: Any]? {
    let enabled = (settings[enableKey] as? NSNumber)?.boolValue ?? false
    guard enabled else { return nil }
    guard let rawHost = settings[hostKey] as? String else { return nil }
    let host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
    let port = (settings[portKey] as? NSNumber)?.intValue ?? 0
    guard !host.isEmpty, (1...65535).contains(port) else { return nil }
    return ["host": host, "port": port]
  }

  // MARK: - In-App WebView Proxy (iOS 17+)

  private func handleWebViewProxyCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "clearProxy":
      if #available(iOS 17.0, *) {
        WKWebsiteDataStore.default().proxyConfigurations = []
      }
      result(nil)

    case "setProxy":
      guard #available(iOS 17.0, *) else {
        result(
          FlutterError(
            code: "unsupported",
            message: "iOS 17 以下不支持为应用内登录页单独设置 HTTP 代理，请使用系统代理 / VPN 或系统浏览器登录",
            details: nil
          )
        )
        return
      }
      guard
        let args = call.arguments as? [String: Any],
        let authority = args["authority"] as? String,
        let parsed = parseProxyAuthority(authority),
        let nwPort = NWEndpoint.Port(rawValue: parsed.port)
      else {
        result(FlutterError(code: "invalid_proxy", message: "代理地址无效", details: nil))
        return
      }
      let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(parsed.host), port: nwPort)
      let config = ProxyConfiguration(httpCONNECTProxy: endpoint)
      WKWebsiteDataStore.default().proxyConfigurations = [config]
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func parseProxyAuthority(_ raw: String) -> (host: String, port: UInt16)? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    guard let components = URLComponents(string: "http://\(trimmed)"),
          let host = components.host,
          !host.isEmpty,
          let port = components.port,
          (1...65535).contains(port)
    else {
      return nil
    }
    return (host, UInt16(port))
  }

  // MARK: - Downloads (Photos & Security-Scoped Folder Bookmark)

  private func handleDownloadCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getDefaultLocation":
      result([
        "kind": "iosPhotos",
        "value": "Photos/Pixora",
        "label": "系统相册",
      ])

    case "pickDirectory":
      pickDirectory(result: result)

    case "commitFile":
      guard let arguments = call.arguments as? [String: Any] else {
        result(FlutterError(code: "invalid_arguments", message: "下载目标参数无效", details: nil))
        return
      }
      commitFile(arguments: arguments, result: result)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func pickDirectory(result: @escaping FlutterResult) {
    guard pendingDirectoryResult == nil else {
      result(FlutterError(code: "picker_busy", message: "文件夹选择器正在使用", details: nil))
      return
    }
    guard let presenter = topViewController() else {
      result(FlutterError(code: "no_presenter", message: "无法打开文件夹选择器", details: nil))
      return
    }

    pendingDirectoryResult = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
    picker.delegate = self
    picker.allowsMultipleSelection = false
    presenter.present(picker, animated: true)
  }

  private func commitFile(arguments: [String: Any], result: @escaping FlutterResult) {
    guard
      let sourcePath = arguments["sourcePath"] as? String, !sourcePath.isEmpty,
      let kind = arguments["kind"] as? String, !kind.isEmpty,
      let root = arguments["root"] as? String, !root.isEmpty,
      let fileName = arguments["fileName"] as? String, !fileName.isEmpty
    else {
      result(FlutterError(code: "invalid_arguments", message: "下载目标参数不完整", details: nil))
      return
    }
    let relativeSegments = (arguments["relativeSegments"] as? [String]) ?? []
    let sourceURL = URL(fileURLWithPath: sourcePath)

    switch kind {
    case "iosPhotos":
      commitToPhotos(sourceURL: sourceURL, fileName: fileName, result: result)
    case "iosBookmark":
      commitToBookmarkFolder(
        sourceURL: sourceURL,
        bookmarkBase64: root,
        relativeSegments: relativeSegments,
        fileName: fileName,
        result: result
      )
    default:
      result(FlutterError(code: "unsupported", message: "不支持的 iOS 下载目标", details: nil))
    }
  }

  private func commitToPhotos(
    sourceURL: URL,
    fileName: String,
    result: @escaping FlutterResult
  ) {
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "storage_permission_denied",
              message: "未授予系统相册写入权限，请在系统设置中允许访问照片",
              details: nil
            )
          )
        }
        return
      }

      PHPhotoLibrary.shared().performChanges({
        let request = PHAssetCreationRequest.forAsset()
        let options = PHAssetResourceCreationOptions()
        options.originalFilename = fileName
        options.shouldMoveFile = false
        request.addResource(with: .photo, fileURL: sourceURL, options: options)
      }) { success, error in
        DispatchQueue.main.async {
          if success {
            result(["fileName": fileName])
          } else {
            result(
              FlutterError(
                code: "commit_failed",
                message: error?.localizedDescription ?? "保存到系统相册失败",
                details: nil
              )
            )
          }
        }
      }
    }
  }

  private func commitToBookmarkFolder(
    sourceURL: URL,
    bookmarkBase64: String,
    relativeSegments: [String],
    fileName: String,
    result: @escaping FlutterResult
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        guard let bookmarkData = Data(base64Encoded: bookmarkBase64) else {
          throw NSError(
            domain: "PixoraDownload",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "自定义文件夹授权数据无效，请重新选择文件夹"]
          )
        }
        var isStale = false
        let rootURL = try URL(
          resolvingBookmarkData: bookmarkData,
          options: [],
          relativeTo: nil,
          bookmarkDataIsStale: &isStale
        )
        let accessed = rootURL.startAccessingSecurityScopedResource()
        defer {
          if accessed { rootURL.stopAccessingSecurityScopedResource() }
        }
        guard accessed else {
          throw NSError(
            domain: "PixoraDownload",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "自定义文件夹权限已失效，请重新选择文件夹"]
          )
        }

        var targetDir = rootURL
        for segment in relativeSegments where !segment.isEmpty {
          targetDir.appendPathComponent(segment, isDirectory: true)
        }
        try FileManager.default.createDirectory(
          at: targetDir,
          withIntermediateDirectories: true
        )

        let targetURL = Self.uniqueFileURL(in: targetDir, requestedName: fileName)
        try FileManager.default.copyItem(at: sourceURL, to: targetURL)
        let actualName = targetURL.lastPathComponent
        DispatchQueue.main.async {
          result(["fileName": actualName])
        }
      } catch {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "commit_failed",
              message: error.localizedDescription,
              details: nil
            )
          )
        }
      }
    }
  }

  private static func uniqueFileURL(in directory: URL, requestedName: String) -> URL {
    let fm = FileManager.default
    var candidate = directory.appendingPathComponent(requestedName)
    if !fm.fileExists(atPath: candidate.path) {
      return candidate
    }
    let nsName = requestedName as NSString
    let ext = nsName.pathExtension
    let base = ext.isEmpty ? requestedName : nsName.deletingPathExtension
    var index = 1
    while true {
      let nextName = ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
      candidate = directory.appendingPathComponent(nextName)
      if !fm.fileExists(atPath: candidate.path) {
        return candidate
      }
      index += 1
    }
  }

  private func topViewController() -> UIViewController? {
    var current = window?.rootViewController
    while let presented = current?.presentedViewController {
      current = presented
    }
    return current
  }
}

extension AppDelegate: UIDocumentPickerDelegate {
  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    guard let result = pendingDirectoryResult else { return }
    pendingDirectoryResult = nil
    guard let url = urls.first else {
      result(nil)
      return
    }
    let accessed = url.startAccessingSecurityScopedResource()
    defer {
      if accessed { url.stopAccessingSecurityScopedResource() }
    }
    do {
      let bookmarkData = try url.bookmarkData(
        options: .minimalBookmark,
        includingResourceValuesForKeys: nil,
        relativeTo: nil
      )
      let label = url.lastPathComponent.isEmpty ? "自定义文件夹" : url.lastPathComponent
      result([
        "value": bookmarkData.base64EncodedString(),
        "label": label,
      ])
    } catch {
      result(
        FlutterError(
          code: "directory_permission",
          message: error.localizedDescription,
          details: nil
        )
      )
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    guard let result = pendingDirectoryResult else { return }
    pendingDirectoryResult = nil
    result(nil)
  }
}
