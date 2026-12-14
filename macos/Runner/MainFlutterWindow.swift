import Cocoa
import FlutterMacOS
import NetFS
import Quartz
import Security
import UniformTypeIdentifiers

class MainFlutterWindow: NSWindow,
  QLPreviewPanelDataSource,
  QLPreviewPanelDelegate,
  NSDraggingSource,
  NSDraggingDestination
{
  private var previewURL: URL?
  private var isConfigured = false
  private var nativeChannel: FlutterMethodChannel?
  private var mouseEventMonitor: Any?
  private var lastLeftMouseEvent: NSEvent?

  private var activeInternalDragPaths: [String] = []
  private var isInternalDragActive = false
  private var didDropInsideSelf = false
  private var dragUpdateSeq: Int = 0
  private var hasDartDragEvaluation = false
  private var lastResolvedDragOp: NSDragOperation = []

  private static let ferroOpPasteboardType = NSPasteboard.PasteboardType(
    "com.domosi.ferropane.operation"
  )
  private static let keychainServiceName = "com.domosi.ferropane.vfs"

  deinit {
    if let monitor = mouseEventMonitor {
      NSEvent.removeMonitor(monitor)
    }
  }

  override func awakeFromNib() {
    configureFlutterWindow()
    super.awakeFromNib()
  }

  func configureFlutterWindow() {
    guard !isConfigured else { return }
    isConfigured = true

    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.minSize = NSSize(width: 960, height: 580)
    self.setFrame(NSRect(x: 120, y: 120, width: 1380, height: 840), display: true)
    self.center()
    self.title = "FerroPane"
    self.registerForDraggedTypes([.fileURL])

    mouseEventMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
    ) { [weak self] event in
      guard let self = self else { return event }
      if event.window === self {
        switch event.type {
        case .leftMouseDown, .leftMouseDragged:
          self.lastLeftMouseEvent = event
        case .leftMouseUp:
          self.lastLeftMouseEvent = nil
        default:
          break
        }
      }
      return event
    }

    let channel = FlutterMethodChannel(
      name: "com.domosi.ferropane/native",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    self.nativeChannel = channel

    channel.setMethodCallHandler { [weak self] (call, result) in
      guard let self = self else {
        result(false)
        return
      }
      let args = call.arguments as? [String: Any]
      let path = args?["path"] as? String ?? ""

      switch call.method {
      case "openFile":
        let url = URL(fileURLWithPath: path)
        let ok = NSWorkspace.shared.open(url)
        result(ok)

      case "getOpenWithApps":
        let fileUrl = URL(fileURLWithPath: path)
        let defaultAppUrl = NSWorkspace.shared.urlForApplication(toOpen: fileUrl)?.standardizedFileURL
        var appUrls = NSWorkspace.shared.urlsForApplications(toOpen: fileUrl)

        // Ensure common editors are available for text/dotfiles even if LaunchServices doesn't list them
        let fallbackPaths = [
          "/Applications/Cursor.app",
          "/Applications/Visual Studio Code.app",
          "/Applications/Zed.app",
          "/Applications/Sublime Text.app",
          "/Applications/Xcode.app",
          "/System/Applications/TextEdit.app"
        ]
        for fp in fallbackPaths where FileManager.default.fileExists(atPath: fp) {
          let u = URL(fileURLWithPath: fp)
          if !appUrls.contains(where: { $0.standardizedFileURL == u.standardizedFileURL }) {
            appUrls.append(u)
          }
        }

        var items: [[String: Any]] = []
        var seen = Set<String>()
        for u in appUrls {
          let stdPath = u.standardizedFileURL.path
          if seen.contains(stdPath) { continue }
          seen.insert(stdPath)
          let name = FileManager.default.displayName(atPath: stdPath)
            .replacingOccurrences(of: ".app", with: "")
          let isDef = (defaultAppUrl != nil && u.standardizedFileURL == defaultAppUrl!)
          items.append([
            "name": name,
            "path": stdPath,
            "isDefault": isDef
          ])
        }

        items.sort { a, b in
          let aDef = a["isDefault"] as? Bool ?? false
          let bDef = b["isDefault"] as? Bool ?? false
          if aDef != bDef { return aDef }
          let aName = a["name"] as? String ?? ""
          let bName = b["name"] as? String ?? ""
          return aName.localizedCaseInsensitiveCompare(bName) == .orderedAscending
        }
        result(items)

      case "openFileWithApp":
        let appPath = args?["appPath"] as? String ?? ""
        let fileUrl = URL(fileURLWithPath: path)
        let appUrl = URL(fileURLWithPath: appPath)
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open(
          [fileUrl],
          withApplicationAt: appUrl,
          configuration: config
        ) { _, err in
          DispatchQueue.main.async {
            result(err == nil)
          }
        }

      case "pickOtherAppAndOpen":
        let fileUrl = URL(fileURLWithPath: path)
        let panel = NSOpenPanel()
        panel.title = "Choose Application to Open \(fileUrl.lastPathComponent)"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.applicationBundle]
        if panel.runModal() == .OK, let chosenAppUrl = panel.url {
          let config = NSWorkspace.OpenConfiguration()
          NSWorkspace.shared.open(
            [fileUrl],
            withApplicationAt: chosenAppUrl,
            configuration: config,
            completionHandler: nil
          )
          result(chosenAppUrl.path)
        } else {
          result(nil)
        }

      case "pickApplicationBundle":
        let title = args?["title"] as? String ?? "Choose Application"
        let panel = NSOpenPanel()
        panel.title = title
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.applicationBundle]
        if panel.runModal() == .OK, let chosenAppUrl = panel.url {
          result(chosenAppUrl.path)
        } else {
          result(nil)
        }

      case "setSystemDefaultApp":
        let appPath = args?["appPath"] as? String ?? ""
        let extArg = args?["ext"] as? String ?? ""
        let appUrl = URL(fileURLWithPath: appPath)
        var resolvedType: UTType?
        if !path.isEmpty {
          let fileUrl = URL(fileURLWithPath: path)
          resolvedType = (try? fileUrl.resourceValues(forKeys: [.contentTypeKey]).contentType)
            ?? UTType(filenameExtension: fileUrl.pathExtension)
        } else if !extArg.isEmpty {
          resolvedType = UTType(filenameExtension: extArg)
        }
        guard let utType = resolvedType else {
          result(false)
          return
        }
        NSWorkspace.shared.setDefaultApplication(at: appUrl, toOpen: utType) { err in
          DispatchQueue.main.async {
            result(err == nil)
          }
        }

      case "copyFilesToPasteboard":
        let paths = args?["paths"] as? [String] ?? []
        let isCut = args?["isCut"] as? Bool ?? false
        if paths.isEmpty {
          result(false)
          return
        }
        let urls: [NSURL] = paths.map { URL(fileURLWithPath: $0) as NSURL }
        let pb = NSPasteboard.general
        pb.clearContents()
        let ok = pb.writeObjects(urls)
        pb.setString(isCut ? "cut" : "copy", forType: Self.ferroOpPasteboardType)
        result(ok)

      case "readFilesFromPasteboard":
        let pb = NSPasteboard.general
        let urls = pb.readObjects(
          forClasses: [NSURL.self],
          options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
        let mode = pb.string(forType: Self.ferroOpPasteboardType) ?? "copy"
        result([
          "paths": urls.map { $0.path },
          "isCut": mode == "cut"
        ])

      case "clearPasteboardCutFlag":
        let pb = NSPasteboard.general
        if pb.string(forType: Self.ferroOpPasteboardType) == "cut" {
          pb.clearContents()
        }
        result(true)

      case "revealInFinder":
        let rawPaths = args?["paths"] as? [String] ?? []
        let urls: [URL]
        if !rawPaths.isEmpty {
          urls = rawPaths.filter { !$0.isEmpty }.map { URL(fileURLWithPath: $0) }
        } else if !path.isEmpty {
          urls = [URL(fileURLWithPath: path)]
        } else {
          urls = []
        }
        if !urls.isEmpty {
          NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
        result(!urls.isEmpty)

      case "openTerminal":
        let dirUrl = URL(fileURLWithPath: path)
        let customAppPath = args?["appPath"] as? String ?? ""
        if !customAppPath.isEmpty && FileManager.default.fileExists(atPath: customAppPath) {
          let customAppUrl = URL(fileURLWithPath: customAppPath)
          let config = NSWorkspace.OpenConfiguration()
          NSWorkspace.shared.open(
            [dirUrl],
            withApplicationAt: customAppUrl,
            configuration: config,
            completionHandler: nil
          )
          result(true)
        } else if let terminalUrl = NSWorkspace.shared.urlForApplication(
          withBundleIdentifier: "com.apple.Terminal"
        ) {
          let config = NSWorkspace.OpenConfiguration()
          NSWorkspace.shared.open(
            [dirUrl],
            withApplicationAt: terminalUrl,
            configuration: config,
            completionHandler: nil
          )
          result(true)
        } else {
          result(false)
        }

      case "quickLook":
        self.previewURL = URL(fileURLWithPath: path)
        if let panel = QLPreviewPanel.shared() {
          if QLPreviewPanel.sharedPreviewPanelExists() && panel.isVisible {
            panel.reloadData()
            panel.orderOut(nil)
          } else {
            panel.dataSource = self
            panel.delegate = self
            panel.makeKeyAndOrderFront(nil)
            panel.reloadData()
          }
        }
        result(true)

      case "updateQuickLookIfVisible":
        if QLPreviewPanel.sharedPreviewPanelExists(),
           let panel = QLPreviewPanel.shared(),
           panel.isVisible,
           !path.isEmpty
        {
          self.previewURL = URL(fileURLWithPath: path)
          panel.reloadData()
        }
        result(true)

      case "startFileDrag":
        let rawPaths = args?["paths"] as? [String] ?? []
        let originX = CGFloat((args?["x"] as? NSNumber)?.doubleValue ?? 0.0)
        let originY = CGFloat((args?["y"] as? NSNumber)?.doubleValue ?? 0.0)
        let started = self.startNativeFileDrag(
          paths: rawPaths,
          originX: originX,
          originY: originY
        )
        result(started ? "native_drag_started" : "unavailable")

      case "keychainSetSecret":
        let account = args?["account"] as? String ?? ""
        let secret = args?["secret"] as? String ?? ""
        if account.isEmpty {
          result(false)
          return
        }
        result(self.saveKeychainSecret(account: account, secret: secret))

      case "keychainGetSecret":
        let account = args?["account"] as? String ?? ""
        if account.isEmpty {
          result(nil)
          return
        }
        result(self.readKeychainSecret(account: account))

      case "keychainDeleteSecret":
        let account = args?["account"] as? String ?? ""
        if account.isEmpty {
          result(false)
          return
        }
        result(self.deleteKeychainSecret(account: account))

      case "mountSmbShare":
        let host = args?["host"] as? String ?? ""
        let port = (args?["port"] as? NSNumber)?.intValue ?? 0
        let share = args?["share"] as? String ?? ""
        let username = args?["username"] as? String ?? ""
        let password = args?["password"] as? String ?? ""
        self.mountSmbVolumeAsync(
          host: host,
          port: port,
          share: share,
          username: username,
          password: password,
          completion: result
        )

      case "quitApp":
        result(true)
        DispatchQueue.main.async {
          NSApp.terminate(nil)
        }

      default:
        result(FlutterMethodNotImplemented)
      }
    }

    RegisterGeneratedPlugins(registry: flutterViewController)
  }

  // MARK: - Native Outgoing & Incoming Drag-and-Drop (NSDraggingSource + NSDraggingDestination)

  private func startNativeFileDrag(
    paths: [String],
    originX: CGFloat,
    originY: CGFloat
  ) -> Bool {
    guard let flutterView = self.contentViewController?.view else {
      return false
    }

    let fm = FileManager.default
    let validPaths = paths.filter { p in
      !p.isEmpty && (fm.fileExists(atPath: p) || (try? fm.attributesOfItem(atPath: p)) != nil)
    }
    guard !validPaths.isEmpty else {
      return false
    }

    let sharedOverflowIcon: NSImage = {
      let base = NSWorkspace.shared.icon(forFile: validPaths[0])
      return NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
        base.draw(in: rect)
        return true
      }
    }()

    var draggingItems: [NSDraggingItem] = []
    draggingItems.reserveCapacity(validPaths.count)

    for (idx, filePath) in validPaths.enumerated() {
      let fileUrl = URL(fileURLWithPath: filePath)
      let item = NSDraggingItem(pasteboardWriter: fileUrl as NSURL)

      let previewImg: NSImage
      let offsetStep = CGFloat(min(idx, 5)) * 3.0
      if idx < 6 {
        previewImg = makeDragPreviewImage(forPath: filePath)
      } else {
        previewImg = sharedOverflowIcon
      }

      let imgSize = previewImg.size
      let viewX = originX - 16.0 + offsetStep
      let viewY: CGFloat
      if flutterView.isFlipped {
        viewY = originY - (imgSize.height / 2.0) + offsetStep
      } else {
        viewY = flutterView.bounds.height - originY - (imgSize.height / 2.0) - offsetStep
      }
      let frame = NSRect(x: viewX, y: viewY, width: imgSize.width, height: imgSize.height)
      item.setDraggingFrame(frame, contents: previewImg)
      draggingItems.append(item)
    }

    let viewOrigin = NSPoint(
      x: originX,
      y: flutterView.isFlipped ? originY : (flutterView.bounds.height - originY)
    )
    let windowOrigin = flutterView.convert(viewOrigin, to: nil)

    let triggerEvent: NSEvent
    if let captured = self.lastLeftMouseEvent, captured.window === self {
      triggerEvent = captured
    } else if let synth = NSEvent.mouseEvent(
      with: .leftMouseDragged,
      location: windowOrigin,
      modifierFlags: NSEvent.modifierFlags,
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: self.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1.0
    ) {
      triggerEvent = synth
    } else {
      return false
    }

    let hadMouseDown = (self.lastLeftMouseEvent != nil)
    self.lastLeftMouseEvent = nil
    self.activeInternalDragPaths = validPaths
    self.isInternalDragActive = true
    self.didDropInsideSelf = false
    self.hasDartDragEvaluation = false
    self.lastResolvedDragOp = []

    if hadMouseDown {
      releaseFlutterPointerState(on: flutterView)
    }

    let session = flutterView.beginDraggingSession(
      with: draggingItems,
      event: triggerEvent,
      source: self
    )
    session.animatesToStartingPositionsOnCancelOrFail = true
    return true
  }

  private func releaseFlutterPointerState(on flutterView: NSView) {
    let offscreen = NSPoint(x: -500, y: -500)
    let now = ProcessInfo.processInfo.systemUptime
    if let dragCancel = NSEvent.mouseEvent(
      with: .leftMouseDragged,
      location: offscreen,
      modifierFlags: [],
      timestamp: now,
      windowNumber: self.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1.0
    ) {
      flutterView.mouseDragged(with: dragCancel)
    }
    if let upCancel = NSEvent.mouseEvent(
      with: .leftMouseUp,
      location: offscreen,
      modifierFlags: [],
      timestamp: now + 0.001,
      windowNumber: self.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 0,
      pressure: 0.0
    ) {
      flutterView.mouseUp(with: upCancel)
    }
  }

  private func makeDragPreviewImage(forPath path: String) -> NSImage {
    let fileName = FileManager.default.displayName(atPath: path)
    let icon = NSWorkspace.shared.icon(forFile: path)
    let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
    let textAttrs: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: NSColor.white,
    ]

    let maxChars = 30
    let label: String
    if fileName.count > maxChars {
      label = "\(fileName.prefix(18))…\(fileName.suffix(9))"
    } else {
      label = fileName
    }

    let textSize = (label as NSString).size(withAttributes: textAttrs)
    let width = min(max(ceil(textSize.width) + 42.0, 92.0), 265.0)
    let height: CGFloat = 28.0

    return NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
      let pill = NSBezierPath(
        roundedRect: rect.insetBy(dx: 0.5, dy: 0.5),
        xRadius: 7.0,
        yRadius: 7.0
      )
      NSColor(calibratedRed: 0.10, green: 0.13, blue: 0.19, alpha: 0.93).setFill()
      pill.fill()
      NSColor(calibratedRed: 0.28, green: 0.68, blue: 0.97, alpha: 0.88).setStroke()
      pill.lineWidth = 1.1
      pill.stroke()

      let iconRect = NSRect(x: 7.0, y: (height - 18.0) / 2.0, width: 18.0, height: 18.0)
      icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1.0)

      let textY = (height - textSize.height) / 2.0
      let textRect = NSRect(x: 30.0, y: textY, width: width - 38.0, height: textSize.height)
      (label as NSString).draw(in: textRect, withAttributes: textAttrs)
      return true
    }
  }

  // MARK: NSDraggingSource

  @objc func draggingSession(
    _ session: NSDraggingSession,
    sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation {
    switch context {
    case .withinApplication:
      return [.copy, .move]
    case .outsideApplication:
      return [.copy, .move, .generic, .link, .delete]
    @unknown default:
      return [.copy, .move]
    }
  }

  @objc func ignoreModifierKeys(for session: NSDraggingSession) -> Bool {
    return false
  }

  @objc func draggingSession(
    _ session: NSDraggingSession,
    endedAt screenPoint: NSPoint,
    operation: NSDragOperation
  ) {
    let draggedPaths = self.activeInternalDragPaths
    let droppedInSelf = self.didDropInsideSelf

    self.activeInternalDragPaths = []
    self.isInternalDragActive = false
    self.didDropInsideSelf = false
    self.hasDartDragEvaluation = false
    self.lastResolvedDragOp = []

    // If dropped onto Dock Trash (.delete) and items still exist at source, trash them safely
    if operation == .delete && !droppedInSelf {
      let fm = FileManager.default
      for p in draggedPaths where !p.contains("/ferropane_vfs/") {
        if (try? fm.attributesOfItem(atPath: p)) != nil {
          try? fm.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: nil)
        }
      }
    }

    let opName: String
    if operation == .delete {
      opName = "delete"
    } else if operation.contains(.move) {
      opName = "move"
    } else if operation.contains(.copy) {
      opName = "copy"
    } else if operation != [] {
      opName = "external"
    } else {
      opName = "none"
    }

    self.nativeChannel?.invokeMethod(
      "dragSessionEnded",
      arguments: [
        "operation": opName,
        "paths": draggedPaths,
        "droppedInsideApp": droppedInSelf,
      ]
    )
  }

  // MARK: NSDraggingDestination

  @objc func wantsPeriodicDraggingUpdates() -> Bool {
    return true
  }

  private func extractDraggedFilePaths(from sender: NSDraggingInfo) -> [String] {
    let pb = sender.draggingPasteboard
    let urls = pb.readObjects(
      forClasses: [NSURL.self],
      options: [.urlReadingFileURLsOnly: true]
    ) as? [URL] ?? []
    return urls.map { $0.path }.filter { !$0.isEmpty }
  }

  private func flutterCoordinates(for sender: NSDraggingInfo) -> NSPoint {
    guard let flutterView = self.contentViewController?.view else {
      return sender.draggingLocation
    }
    let pt = flutterView.convert(sender.draggingLocation, from: nil)
    let y = flutterView.isFlipped ? pt.y : (flutterView.bounds.height - pt.y)
    return NSPoint(x: pt.x, y: y)
  }

  private func areAllSourceParentsWritable(_ paths: [String]) -> Bool {
    let fm = FileManager.default
    for p in paths {
      if p.contains("/ferropane_vfs/") { return false }
      let parent = URL(fileURLWithPath: p).deletingLastPathComponent().path
      if !fm.isWritableFile(atPath: parent) {
        return false
      }
    }
    return true
  }

  private func forwardDragHover(_ sender: NSDraggingInfo) -> NSDragOperation {
    let paths = extractDraggedFilePaths(from: sender)
    guard !paths.isEmpty else { return [] }

    let pt = flutterCoordinates(for: sender)
    let flags = NSEvent.modifierFlags
    let isOption = flags.contains(.option)
    let isCommand = flags.contains(.command)
    let allWritable = areAllSourceParentsWritable(paths)

    self.dragUpdateSeq &+= 1
    let seq = self.dragUpdateSeq

    self.nativeChannel?.invokeMethod(
      "dragUpdated",
      arguments: [
        "x": Double(pt.x),
        "y": Double(pt.y),
        "paths": paths,
        "alt": isOption,
        "meta": isCommand,
        "isInternal": self.isInternalDragActive,
        "allSourcesWritable": allWritable,
      ]
    ) { [weak self] response in
      guard let self = self, seq == self.dragUpdateSeq else { return }
      self.hasDartDragEvaluation = true
      let opStr = response as? String ?? "none"
      switch opStr {
      case "copy":
        self.lastResolvedDragOp = .copy
      case "move":
        self.lastResolvedDragOp = .move
      default:
        self.lastResolvedDragOp = []
      }
    }

    let sourceMask = sender.draggingSourceOperationMask
    if self.hasDartDragEvaluation {
      guard self.lastResolvedDragOp != [] else { return [] }
      if isOption && sourceMask.contains(.copy) {
        return .copy
      }
      if isCommand && allWritable && sourceMask.contains(.move) {
        return .move
      }
      let masked = self.lastResolvedDragOp.intersection(sourceMask)
      if masked != [] {
        return masked
      }
      return sourceMask.contains(.copy) ? .copy : []
    }

    let fallbackOp: NSDragOperation = (isOption || !allWritable) ? .copy : .move
    let maskedFallback = fallbackOp.intersection(sourceMask)
    if maskedFallback != [] {
      return maskedFallback
    }
    return sourceMask.contains(.copy) ? .copy : []
  }

  @objc func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    self.hasDartDragEvaluation = false
    self.lastResolvedDragOp = []
    return forwardDragHover(sender)
  }

  @objc func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    return forwardDragHover(sender)
  }

  @objc func draggingExited(_ sender: NSDraggingInfo?) {
    self.dragUpdateSeq &+= 1
    self.hasDartDragEvaluation = false
    self.lastResolvedDragOp = []
    self.nativeChannel?.invokeMethod("dragExited", arguments: nil)
  }

  @objc func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let paths = extractDraggedFilePaths(from: sender)
    if paths.isEmpty { return false }
    if self.hasDartDragEvaluation && self.lastResolvedDragOp == [] {
      return false
    }
    return true
  }

  @objc func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let paths = extractDraggedFilePaths(from: sender)
    guard !paths.isEmpty else { return false }
    if self.hasDartDragEvaluation && self.lastResolvedDragOp == [] {
      return false
    }

    let pt = flutterCoordinates(for: sender)
    let flags = NSEvent.modifierFlags
    let isOption = flags.contains(.option)
    let isCommand = flags.contains(.command)
    let allWritable = areAllSourceParentsWritable(paths)

    self.didDropInsideSelf = true
    self.dragUpdateSeq &+= 1
    self.hasDartDragEvaluation = false
    self.lastResolvedDragOp = []

    self.nativeChannel?.invokeMethod(
      "performDrop",
      arguments: [
        "x": Double(pt.x),
        "y": Double(pt.y),
        "paths": paths,
        "alt": isOption,
        "meta": isCommand,
        "isInternal": self.isInternalDragActive,
        "allSourcesWritable": allWritable,
      ]
    )
    return true
  }

  @objc func draggingEnded(_ sender: NSDraggingInfo) {
    self.dragUpdateSeq &+= 1
    self.hasDartDragEvaluation = false
    self.lastResolvedDragOp = []
  }

  override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
    return true
  }

  override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
    panel.dataSource = self
    panel.delegate = self
  }

  override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
    panel.dataSource = nil
    panel.delegate = nil
  }

  func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
    return previewURL != nil ? 1 : 0
  }

  func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
    return previewURL as NSURL?
  }

  // MARK: - macOS Keychain Services & NetFS SMB Mounting

  private func saveKeychainSecret(account: String, secret: String) -> Bool {
    if secret.isEmpty {
      return deleteKeychainSecret(account: account)
    }
    guard let secretData = secret.data(using: .utf8) else {
      return false
    }
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainServiceName,
      kSecAttrAccount as String: account,
    ]
    let updateAttrs: [String: Any] = [
      kSecValueData as String: secretData,
    ]
    let updateStatus = SecItemUpdate(query as CFDictionary, updateAttrs as CFDictionary)
    if updateStatus == errSecSuccess {
      return true
    }
    var addQuery = query
    addQuery[kSecValueData as String] = secretData
    addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
    return addStatus == errSecSuccess
  }

  private func readKeychainSecret(account: String) -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainServiceName,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else {
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  private func deleteKeychainSecret(account: String) -> Bool {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainServiceName,
      kSecAttrAccount as String: account,
    ]
    let status = SecItemDelete(query as CFDictionary)
    return status == errSecSuccess || status == errSecItemNotFound
  }

  private func mountSmbVolumeAsync(
    host: String,
    port: Int,
    share: String,
    username: String,
    password: String,
    completion: @escaping FlutterResult
  ) {
    let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanShare = share.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    guard !cleanHost.isEmpty, !cleanShare.isEmpty else {
      completion(nil)
      return
    }
    let existingVol = "/Volumes/\(cleanShare)"
    if FileManager.default.fileExists(atPath: existingVol) {
      completion(existingVol)
      return
    }
    let hostPort = port > 0 ? "\(cleanHost):\(port)" : cleanHost
    let encodedShare = cleanShare.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanShare
    guard let smbUrl = URL(string: "smb://\(hostPort)/\(encodedShare)") else {
      completion(nil)
      return
    }

    DispatchQueue.global(qos: .userInitiated).async {
      var mountPoints: Unmanaged<CFArray>? = nil
      let openOpts = NSMutableDictionary()
      if !username.isEmpty || !password.isEmpty {
        openOpts[kNAUIOptionKey] = kNAUIOptionNoUI
      }
      let mountOpts = NSMutableDictionary()
      let cfUser: CFString? = username.isEmpty ? nil : (username as CFString)
      let cfPass: CFString? = password.isEmpty ? nil : (password as CFString)

      let rc = NetFSMountURLSync(
        smbUrl as CFURL,
        nil,
        cfUser,
        cfPass,
        openOpts,
        mountOpts,
        &mountPoints
      )
      var mountedPath: String? = nil
      if rc == 0,
         let arr = mountPoints?.takeRetainedValue() as? [String],
         let first = arr.first
      {
        mountedPath = first
      } else if FileManager.default.fileExists(atPath: existingVol) {
        mountedPath = existingVol
      }
      DispatchQueue.main.async {
        completion(mountedPath)
      }
    }
  }
}
