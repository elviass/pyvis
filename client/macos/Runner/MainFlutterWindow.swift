import Cocoa
import FlutterMacOS
import WebKit
import Security
import ObjectiveC

class MainFlutterWindow: NSWindow {
  override func layoutIfNeeded() {
    super.layoutIfNeeded()
    alignWindowButtons()
  }

  // Match the fixed center of Flutter's 42-point toolbar. Convert from
  // content coordinates each time so repeated layouts never accumulate offsets.
  private func alignWindowButtons() {
    guard !styleMask.contains(.fullScreen), let content = contentView else { return }
    let y = content.isFlipped ? content.bounds.minY + 21 : content.bounds.maxY - 21
    for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      guard let button = standardWindowButton(kind), let parent = button.superview,
            button.window === self else { continue }
      let center = parent.convert(NSPoint(x: 0, y: y), from: content).y
      let delta = center - button.frame.midY
      if abs(delta) > 0.01 {
        button.setFrameOrigin(NSPoint(x: button.frame.minX, y: button.frame.minY + delta))
      }
    }
  }

  override func awakeFromNib() {
    let journal = NativeSessionJournal.shared
    let windowStart = ProcessInfo.processInfo.systemUptime
    installFlutterAccessibilityWorkaround()
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    self.backgroundColor = NSColor(calibratedRed: 0.145, green: 0.149, blue: 0.157, alpha: 1)
    self.setContentSize(NSSize(width: 1400, height: 784))
    self.minSize = NSSize(width: 1000, height: 700)

    (NSApp.delegate as? AppDelegate)?.bindEditorCommands(flutterViewController.engine.binaryMessenger, window: self)
    bindAiCredentials(flutterViewController.engine.binaryMessenger)
    bindSourceFile(flutterViewController.engine.binaryMessenger)
    journal.record("window_created")
    journal.record("window_creation_timing", durationSince: windowStart, deepOnly: true)
    let pluginStart = ProcessInfo.processInfo.systemUptime
    RegisterGeneratedPlugins(registry: flutterViewController)
    journal.record("plugins_registered", durationSince: pluginStart, deepOnly: true)
    let logChannel = FlutterMethodChannel(
      name: "dev.pyvis/session_log", binaryMessenger: flutterViewController.engine.binaryMessenger)
    logChannel.setMethodCallHandler { call, result in
      if call.method == "sessionPath" { result(journal.directory?.path) }
      else { result(FlutterMethodNotImplemented) }
    }
    let graphRegistrar = flutterViewController.registrar(forPlugin: "PyvisComfyCanvas")
    graphRegistrar.register(GraphCanvasFactory(messenger: graphRegistrar.messenger), withId: "dev.pyvis.comfy")

    super.awakeFromNib()
    for event in [NSWindow.didResizeNotification, NSWindow.didExitFullScreenNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(restoreWindowButtons(_:)),
                                             name: event, object: self)
    }
    layoutIfNeeded()
  }

  @objc private func restoreWindowButtons(_ notification: Notification) {
    alignWindowButtons()
  }
}

final class NativeSessionJournal {
  static let shared = NativeSessionJournal()
  let directory: URL?
  private let deep: Bool
  private var sequence = 0
  private let formatter = ISO8601DateFormatter()

  private init() {
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let support = FileManager.default.urls(for: .applicationSupportDirectory,
                                           in: .userDomainMask).first?
      .appendingPathComponent("Pyvis", isDirectory: true)
    let preferences = support?.appendingPathComponent("editor-settings.json")
    if let preferences, let bytes = try? Data(contentsOf: preferences),
       let settings = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any] {
      deep = settings["deep_logging"] as? Bool ?? false
    } else {
      deep = false
    }
    let candidate = support?.appendingPathComponent("logs/s-\(UUID().uuidString)", isDirectory: true)
    if let candidate,
       (try? FileManager.default.createDirectory(at: candidate,
                                                 withIntermediateDirectories: true)) != nil {
      directory = candidate
    } else {
      directory = nil
    }
    record("native_start", fields: [
      "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
      "build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown",
      "system_version": ProcessInfo.processInfo.operatingSystemVersionString,
      "pid": ProcessInfo.processInfo.processIdentifier
    ])
  }

  func record(_ event: String, durationSince start: TimeInterval? = nil,
              deepOnly: Bool = false, fields: [String: Any] = [:]) {
    guard let directory, !deepOnly || deep else { return }
    var entry = fields
    sequence += 1
    entry["seq"] = sequence
    entry["time"] = formatter.string(from: Date())
    entry["event"] = event
    entry["level"] = deepOnly ? "deep" : "normal"
    if deep, let start {
      entry["duration_ms"] = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
    }
    guard var data = try? JSONSerialization.data(withJSONObject: entry) else { return }
    data.append(0x0A)
    let url = directory.appendingPathComponent("native.jsonl")
    if !FileManager.default.fileExists(atPath: url.path) {
      FileManager.default.createFile(atPath: url.path, contents: nil)
    }
    guard let handle = try? FileHandle(forWritingTo: url) else { return }
    defer { try? handle.close() }
    do {
      try handle.seekToEnd()
      try handle.write(contentsOf: data)
      try handle.synchronize()
    } catch {}
  }

  func markNormalExit() {
    guard let directory else { return }
    try? formatter.string(from: Date()).write(
      to: directory.appendingPathComponent("normal-exit"), atomically: true, encoding: .utf8)
  }
}

// Flutter 3.50 sends startEditing to generic accessibility nodes for
// read-only or disabled text fields. See flutter/flutter#196761.
private func installFlutterAccessibilityWorkaround() {
  let selector = NSSelectorFromString("startEditing")
  guard let nodeClass = NSClassFromString("AXPlatformNodeCocoa"),
        class_getInstanceMethod(nodeClass, selector) == nil else { return }
  let notify: @convention(block) (AnyObject) -> Void = { node in
    NSAccessibility.post(element: node, notification: .valueChanged)
  }
  class_addMethod(nodeClass, selector, imp_implementationWithBlock(notify), "v@:")
}

private func bindSourceFile(_ messenger: FlutterBinaryMessenger) {
  let channel = FlutterMethodChannel(name: "dev.pyvis/source_file", binaryMessenger: messenger)
  channel.setMethodCallHandler { call, result in
    guard call.method == "write" else { result(FlutterMethodNotImplemented); return }
    guard let arguments = call.arguments as? [String: Any],
          let path = arguments["path"] as? String,
          let data = arguments["data"] as? FlutterStandardTypedData else {
      result(FlutterError(code: "invalid_source_file", message: "无效的源文件数据", details: nil))
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try data.data.write(to: URL(fileURLWithPath: path), options: .atomic)
        DispatchQueue.main.async { result(nil) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "source_file_write", message: error.localizedDescription, details: nil))
        }
      }
    }
  }
}

/// A small, explicit WKWebView bridge. The native view does not execute Python.
/// The channel is installed before loading, independent of platform-view callbacks.
private final class GraphCanvasFactory: NSObject, FlutterPlatformViewFactory {
  let messenger: FlutterBinaryMessenger
  init(messenger: FlutterBinaryMessenger) { self.messenger = messenger }
  func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? { FlutterStandardMessageCodec.sharedInstance() }
  func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
    let values = args as? [String: Any] ?? [:]
    return GraphCanvasHost(messenger: messenger, channelName: values["channel"] as? String ?? "", html: values["html"] as? String ?? "", size: NSSize(width: values["width"] as? Double ?? 1, height: values["height"] as? Double ?? 1))
  }
}

private final class GraphMessageHandler: NSObject, WKScriptMessageHandler {
  weak var host: GraphCanvasHost?
  func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
    if let event = message.body as? [String: Any] { host?.emit(event) }
  }
}

private final class GraphWebView: WKWebView {
  private var magnifyMonitor: Any?

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    removeMagnifyMonitor()
    if window != nil {
      // Route trackpad magnification before Flutter or WebKit claim the event.
      magnifyMonitor = NSEvent.addLocalMonitorForEvents(matching: .magnify) { [weak self] event in
        return self?.handleMagnify(event) == true ? nil : event
      }
    }
  }

  private func removeMagnifyMonitor() {
    if let monitor = magnifyMonitor {
      NSEvent.removeMonitor(monitor)
      magnifyMonitor = nil
    }
  }

  deinit { removeMagnifyMonitor() }

  func graphPoint(_ point: NSPoint) -> NSPoint {
    NSPoint(x: point.x - bounds.minX,
            y: isFlipped ? point.y - bounds.minY : bounds.maxY - point.y)
  }

  override func magnify(with event: NSEvent) {
    if !handleMagnify(event) { super.magnify(with: event) }
  }

  private func handleMagnify(_ event: NSEvent) -> Bool {
    guard let window, !isHiddenOrHasHiddenAncestor,
          event.window === window || (event.window == nil && window.isKeyWindow) else { return false }
    let location = event.window == nil
      ? window.convertPoint(fromScreen: event.locationInWindow)
      : event.locationInWindow
    let localPoint = convert(location, from: nil)
    guard visibleRect.contains(localPoint) else { return false }

    // NSEvent magnification is the change from the preceding event.
    let factor = 1 + event.magnification
    if factor.isFinite && factor > 0 && factor != 1 {
      let point = graphPoint(localPoint)
      callAsyncJavaScript("window.PyvisCanvas?.zoomTrackpad(x, y, factor);",
                          arguments: ["x": point.x, "y": point.y, "factor": factor],
                          in: nil, in: .page, completionHandler: nil)
    }
    return true
  }

  override func scrollWheel(with event: NSEvent) {
    guard event.hasPreciseScrollingDeltas,
          !event.phase.isEmpty || !event.momentumPhase.isEmpty else {
      super.scrollWheel(with: event)
      return
    }
    let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
    guard dx != 0 || dy != 0 else { return }
    let point = graphPoint(convert(event.locationInWindow, from: nil))
    callAsyncJavaScript("window.PyvisCanvas?.panTrackpad(x, y, dx, dy);",
                        arguments: ["x": point.x, "y": point.y, "dx": dx, "dy": dy],
                        in: nil, in: .page, completionHandler: nil)
  }
}

private final class GraphCanvasHost: NSView, WKNavigationDelegate {
  let webView: GraphWebView
  let channel: FlutterMethodChannel
  let handler = GraphMessageHandler()
  init(messenger: FlutterBinaryMessenger, channelName: String, html: String, size: NSSize) {
    channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    let config = WKWebViewConfiguration()
    config.userContentController.add(handler, name: "graph")
    config.userContentController.addUserScript(WKUserScript(source: "window.flutter_inappwebview={callHandler:function(name,event){window.webkit.messageHandlers.graph.postMessage(event);return Promise.resolve(null);}};", injectionTime: .atDocumentStart, forMainFrameOnly: true))
    webView = GraphWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
    super.init(frame: NSRect(origin: .zero, size: size))
    wantsLayer = true
    handler.host = self
    // Give WebKit a nonzero initial viewport before its offline document loads.
    // Flutter owns the host frame; the child follows it without Auto Layout
    // resetting the viewport to zero during platform-view attachment.
    webView.autoresizingMask = [.width, .height]
    webView.navigationDelegate = self
    webView.allowsMagnification = false
    webView.setValue(false, forKey: "drawsBackground")
    addSubview(webView)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      if call.method == "render", let json = call.arguments as? String {
        self.webView.evaluateJavaScript("window.PyvisCanvas.receive(\(json));") { _, error in
          if let error = error { result(FlutterError(code: "canvas", message: error.localizedDescription, details: nil)) }
          else { result(nil) }
        }
      } else { result(FlutterMethodNotImplemented) }
    }
    webView.loadHTMLString(html, baseURL: nil)
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  override func layout() {
    super.layout()
    webView.frame = bounds
  }
  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    webView.frame = bounds
  }
  override func setBoundsSize(_ newSize: NSSize) {
    super.setBoundsSize(newSize)
    webView.frame = NSRect(origin: .zero, size: newSize)
  }
  func emit(_ event: [String: Any]) { channel.invokeMethod("event", arguments: event) }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    webView.evaluateJavaScript("Boolean(window.PyvisCanvas)") { [weak self] ready, _ in
      if ready as? Bool == true { self?.emit(["action": "ready"]) }
      else { self?.emit(["action": "error", "message": "节点画布脚本加载失败。"] ) }
    }
  }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    emit(["action": "error", "message": error.localizedDescription])
  }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    emit(["action": "error", "message": "节点画布进程已退出。"])
  }
  deinit {
    channel.setMethodCallHandler(nil)
    webView.configuration.userContentController.removeScriptMessageHandler(forName: "graph")
    webView.stopLoading()
  }
}

// Model credentials are plaintext inside an owner-only app support directory.
private struct LocalModelCredentials {
  let directory: URL

  private var file: URL { directory.appendingPathComponent("credentials.json") }

  private func fileError(_ code: Int32 = errno) -> NSError {
    NSError(domain: NSPOSIXErrorDomain, code: Int(code))
  }

  private func ensurePrivateDirectory() throws {
    if mkdir(directory.path, 0o700) != 0 && errno != EEXIST { throw fileError() }
    var info = stat()
    if lstat(directory.path, &info) != 0 { throw fileError() }
    guard info.st_uid == geteuid(),
          (info.st_mode & S_IFMT) == S_IFDIR,
          (info.st_mode & 0o7777) == 0o700 else { throw fileError(EACCES) }
  }

  func load() throws -> String? {
    try ensurePrivateDirectory()
    let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
    if fd < 0 {
      if errno == ENOENT { return nil }
      throw fileError()
    }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    if fstat(fd, &info) != 0 { throw fileError() }
    guard info.st_uid == geteuid(), info.st_nlink == 1,
          (info.st_mode & S_IFMT) == S_IFREG,
          (info.st_mode & 0o7777) == 0o600 else { throw fileError(EACCES) }
    guard let data = try handle.readToEnd(),
          let value = String(data: data, encoding: .utf8) else { throw fileError(EINVAL) }
    return value
  }

  func save(_ data: Data) throws {
    try ensurePrivateDirectory()
    let temporary = directory.appendingPathComponent(UUID().uuidString)
    let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
    if fd < 0 { throw fileError() }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer {
      try? handle.close()
      _ = unlink(temporary.path)
    }
    if fchmod(fd, 0o600) != 0 { throw fileError() }
    try handle.write(contentsOf: data)
    try handle.synchronize()
    try handle.close()
    if rename(temporary.path, file.path) != 0 { throw fileError() }
  }

  static func appStore() throws -> LocalModelCredentials {
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask,
      appropriateFor: nil, create: true)
    return LocalModelCredentials(directory: support.appendingPathComponent("PyvisCredentials"))
  }
}

private func bindAiCredentials(_ messenger: FlutterBinaryMessenger) {
  let channel = FlutterMethodChannel(name: "dev.pyvis.ai.credentials", binaryMessenger: messenger)
  channel.setMethodCallHandler { call, result in
    if call.method == "load" {
      do {
        let store = try LocalModelCredentials.appStore()
        if let value = try store.load() {
          result(value)
          return
        }
        migrateLegacyModelCredentials(store, allowInteraction: call.arguments as? Bool ?? true, result: result)
      } catch {
        result(FlutterError(code: "secure_storage", message: "无法读取本地模型凭据", details: nil))
      }
    } else if call.method == "save", let value = call.arguments as? String {
      do {
        try LocalModelCredentials.appStore().save(Data(value.utf8))
        result(nil)
      } catch {
        result(FlutterError(code: "secure_storage", message: "无法保存本地模型凭据", details: nil))
      }
    } else {
      result(FlutterMethodNotImplemented)
    }
  }
}

private func migrateLegacyModelCredentials(
  _ store: LocalModelCredentials, allowInteraction: Bool, result: FlutterResult
) {
  let itemQuery: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "dev.pyvis.model-api",
    kSecAttrAccount as String: "configuration",
  ]
  var lookup = itemQuery
  lookup[kSecReturnData as String] = true
  lookup[kSecMatchLimit as String] = kSecMatchLimitOne
  var previousInteraction = DarwinBoolean(true)
  if !allowInteraction {
    guard SecKeychainGetUserInteractionAllowed(&previousInteraction) == errSecSuccess,
          SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {
      result(FlutterError(code: "keychain_locked", message: nil, details: nil))
      return
    }
  }
  var item: CFTypeRef?
  let status = SecItemCopyMatching(lookup as CFDictionary, &item)
  if !allowInteraction {
    _ = SecKeychainSetUserInteractionAllowed(previousInteraction.boolValue)
  }
  switch status {
  case errSecItemNotFound:
    result(nil)
  case errSecSuccess:
    guard let data = item as? Data, let value = String(data: data, encoding: .utf8) else {
      result(FlutterError(code: "secure_storage", message: "无法读取旧版模型配置", details: nil))
      return
    }
    do {
      try store.save(data)
      guard try store.load() == value else {
        result(FlutterError(code: "secure_storage", message: "无法确认本地凭据副本", details: nil))
        return
      }
      // Remove the legacy item only after verifying the new copy. Cleanup must
      // not prompt for a second Keychain authorization.
      var previousCleanupInteraction = DarwinBoolean(true)
      if SecKeychainGetUserInteractionAllowed(&previousCleanupInteraction) == errSecSuccess,
         SecKeychainSetUserInteractionAllowed(false) == errSecSuccess {
        _ = SecItemDelete(itemQuery as CFDictionary)
        _ = SecKeychainSetUserInteractionAllowed(previousCleanupInteraction.boolValue)
      }
      result(value)
    } catch {
      result(FlutterError(code: "secure_storage", message: "无法迁移旧版模型配置", details: nil))
    }
  case errSecInteractionNotAllowed, errSecInteractionRequired, errSecAuthFailed, errSecUserCanceled:
    result(FlutterError(code: "keychain_locked", message: nil, details: nil))
  default:
    result(FlutterError(code: "secure_storage", message: "无法读取旧版模型配置", details: nil))
  }
}
