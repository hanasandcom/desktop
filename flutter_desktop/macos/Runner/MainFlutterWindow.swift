import Carbon
import Cocoa
import FlutterMacOS
import ScreenCaptureKit

private final class CaptureOverlayWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

class MainFlutterWindow: NSWindow {
  private var captureOverlay: CaptureOverlayWindow?
  private var capturedDisplay: NSNumber?
  private var captureHotKey: CaptureHotKey?
  private let restoration = WindowFrameRestorer.Coordinator(storageKey: "hanasand.desktop.windowFrame")

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let symbols = FlutterMethodChannel(name: "com.hanasand.desktop/symbols",
                                       binaryMessenger: flutterViewController.engine.binaryMessenger)
    symbols.setMethodCallHandler { call, result in
      guard call.method == "render", let names = call.arguments as? [String], names.count <= 256 else {
        result(FlutterMethodNotImplemented)
        return
      }
      var images: [String: FlutterStandardTypedData] = [:]
      for name in names where name.count <= 80 {
        if let bytes = desktopSymbol(name) {
          images[name] = FlutterStandardTypedData(bytes: bytes)
        }
      }
      result(images)
    }

    let photos = FlutterMethodChannel(name: "com.hanasand.desktop/photo-review",
                                      binaryMessenger: flutterViewController.engine.binaryMessenger)
    photos.setMethodCallHandler { call, result in
      guard call.method == "recycle" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let path = call.arguments as? String, path.hasPrefix("/"), !path.utf8.contains(0) else {
        result(false)
        return
      }
      do {
        let url = URL(fileURLWithPath: path)
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink == false else {
          result(false)
          return
        }
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        result(true)
      } catch {
        result(false)
      }
    }

    let capture = FlutterMethodChannel(name: "com.hanasand.desktop/capture",
                                       binaryMessenger: flutterViewController.engine.binaryMessenger)
    capture.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "captureScreen":
        guard let self else {
          result(FlutterError(code: "capture_unavailable", message: nil, details: nil))
          return
        }
        self.captureDisplay { value in
          if value is FlutterError {
            NSApp.activate(ignoringOtherApps: true)
            self.makeKeyAndOrderFront(nil)
          }
          result(value)
        }
      case "enterCaptureOverlay":
        result(self?.enterCaptureOverlay() ?? false)
      case "exitCaptureOverlay":
        result(self?.exitCaptureOverlay() ?? false)
      case "copyPng":
        guard let bytes = call.arguments as? FlutterStandardTypedData,
              bytes.data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else {
          result(FlutterError(code: "invalid_png", message: nil, details: nil))
          return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        result(pasteboard.setData(bytes.data, forType: .png))
      case "printPng":
        guard let bytes = call.arguments as? FlutterStandardTypedData,
              bytes.data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
              let image = NSImage(data: bytes.data), image.isValid else {
          result(false)
          return
        }
        let printInfo = NSPrintInfo.shared.copy() as! NSPrintInfo
        let printable = printInfo.imageablePageBounds
        guard printable.width > 0, printable.height > 0 else {
          result(false)
          return
        }
        let imageView = NSImageView(frame: NSRect(origin: .zero, size: printable.size))
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .fit
        let operation = NSPrintOperation(view: imageView, printInfo: printInfo)
        operation.jobTitle = "Hanasand Screenshot"
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        result(operation.run())
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    captureHotKey = CaptureHotKey {
      capture.invokeMethod("globalCaptureRequested", arguments: nil)
    }

    super.awakeFromNib()
    title = "Hanasand"
    // Match Swift's `.windowStyle(.hiddenTitleBar)`: the content view extends
    // through the transparent titlebar region instead of losing a 75pt band.
    styleMask.insert(.fullSizeContentView)
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.restoration.attach(to: self, enterFullScreen: !CommandLine.arguments.contains("--windowed"))
      // The native review matrix launches a windowed app at a declared logical
      // size. Apply it after frame restoration so a prior user window frame
      // cannot silently shrink the capture viewport. Runtime launches do not
      // pass this argument and keep the normal restored frame.
      if let sizeArgument = CommandLine.arguments.first(where: {
        $0.hasPrefix("--hanasand-review-window-size=")
      }) {
        let value = String(sizeArgument.dropFirst("--hanasand-review-window-size=".count))
        let dimensions = value.split(separator: "x", maxSplits: 1).compactMap { Double($0) }
        if dimensions.count == 2, dimensions[0] >= 320, dimensions[1] >= 240,
           dimensions[0] <= 4096, dimensions[1] <= 4096 {
          self.setFrame(
            NSRect(origin: self.frame.origin,
                   size: NSSize(width: dimensions[0], height: dimensions[1])),
            display: true
          )
        }
      }
    }
  }
  private func enterCaptureOverlay() -> Bool {
    guard captureOverlay == nil, let controller = contentViewController,
          let display = capturedDisplay,
          let screen = NSScreen.screens.first(where: {
            $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber == display
          }) else { return false }
    capturedDisplay = nil
    let overlay = CaptureOverlayWindow(contentRect: screen.frame, styleMask: [.borderless],
                                       backing: .buffered, defer: false, screen: screen)
    overlay.isReleasedWhenClosed = false
    overlay.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    overlay.level = .screenSaver
    overlay.backgroundColor = .black
    overlay.isOpaque = true
    overlay.hasShadow = false
    contentViewController = nil
    overlay.contentViewController = controller
    overlay.setFrame(screen.frame, display: true)
    captureOverlay = overlay
    NSApp.activate(ignoringOtherApps: true)
    overlay.makeKeyAndOrderFront(nil)
    return true
  }

  private func exitCaptureOverlay() -> Bool {
    guard let overlay = captureOverlay else { return true }
    let controller = overlay.contentViewController
    overlay.contentViewController = nil
    contentViewController = controller
    makeKeyAndOrderFront(nil)
    overlay.orderOut(nil)
    captureOverlay = nil
    return true
  }

  private func captureDisplay(_ result: @escaping FlutterResult) {
    capturedDisplay = nil
    guard #available(macOS 14.0, *) else {
      result(FlutterError(code: "capture_unsupported", message: "Screen capture requires macOS 14 or later.", details: nil))
      return
    }
    let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
      ?? self.screen ?? NSScreen.main
    guard let screen,
          let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
      result(FlutterError(code: "display_unavailable", message: nil, details: nil))
      return
    }
    // Request access only after the user invokes capture.
    guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
      result(FlutterError(code: "screen_permission_required",
                          message: "Allow Hanasand in Screen Recording settings, then try again.",
                          details: nil))
      return
    }

    Task { @MainActor in
      do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID.uint32Value }) else {
          result(FlutterError(code: "display_unavailable", message: nil, details: nil))
          return
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = Int((filter.contentRect.width * CGFloat(filter.pointPixelScale)).rounded())
        configuration.height = Int((filter.contentRect.height * CGFloat(filter.pointPixelScale)).rounded())
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
          result(FlutterError(code: "png_encoding_failed", message: nil, details: nil))
          return
        }
        capturedDisplay = displayID
        result(FlutterStandardTypedData(bytes: png))
      } catch {
        result(FlutterError(code: "capture_failed", message: "Could not capture this display.", details: nil))
      }
    }
  }
}

/// Registration uses the system hotkey API without listening to other keystrokes.
private final class CaptureHotKey {
  private static let signature: OSType = 0x48414E41 // HANA
  private var handler: EventHandlerRef?
  private var hotKey: EventHotKeyRef?
  private let onPressed: () -> Void

  init?(_ onPressed: @escaping () -> Void) {
    self.onPressed = onPressed
    var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                              eventKind: UInt32(kEventHotKeyPressed))
    let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
      guard let event, let context else { return OSStatus(eventNotHandledErr) }
      var id = EventHotKeyID()
      let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                     EventParamType(typeEventHotKeyID), nil,
                                     MemoryLayout<EventHotKeyID>.size, nil, &id)
      guard status == noErr, id.signature == CaptureHotKey.signature, id.id == 1 else {
        return OSStatus(eventNotHandledErr)
      }
      Unmanaged<CaptureHotKey>.fromOpaque(context).takeUnretainedValue().onPressed()
      return noErr
    }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    guard installed == noErr else { return nil }
    let id = EventHotKeyID(signature: Self.signature, id: 1)
    guard RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(cmdKey | shiftKey), id,
                              GetApplicationEventTarget(), 0, &hotKey) == noErr else {
      return nil
    }
  }

  deinit {
    if let hotKey { UnregisterEventHotKey(hotKey) }
    if let handler { RemoveEventHandler(handler) }
  }
}

// Render on the Mac only. No SF Symbols are bundled or sent to other platforms.
func desktopSymbol(_ key: String) -> Data? {
  let parts = key.split(separator: ":", maxSplits: 1)
  guard let last = parts.last else { return nil }
  let name = String(last)
  let variant = parts.count == 2 ? String(parts[0]) : ""
  let theme = ["moon.fill", "circle.lefthalf.filled", "sun.max"].contains(name)
  let pointSize: CGFloat
  let weight: NSFont.Weight
  switch variant {
  case "title2":
    if #available(macOS 11.0, *) {
      pointSize = NSFont.preferredFont(forTextStyle: .title2).pointSize
      weight = .regular
    } else { return nil }
  case "13b": (pointSize,weight) = (13,.bold)
  case "13s": (pointSize,weight) = (13,.semibold)
  case "16black": (pointSize,weight) = (16,.black)
  case "11m": (pointSize,weight) = (11,.medium)
  case "22m": (pointSize,weight) = (22,.medium)
  case "16m": (pointSize,weight) = (16,.medium)
  case "11b": (pointSize,weight) = (11,.bold)
  case "10s": (pointSize,weight) = (10,.semibold)
  case "9b": (pointSize,weight) = (9,.bold)
  case "14r": (pointSize,weight) = (14,.regular)
  case "15r": (pointSize,weight) = (15,.regular)
  case "15s": (pointSize,weight) = (15,.semibold)
  case "14m": (pointSize,weight) = (14,.medium)
  case "10m": (pointSize,weight) = (10,.medium)
  case "17m": (pointSize,weight) = (17,.medium)
  case "12m": (pointSize,weight) = (12,.medium)
  case "12s": (pointSize,weight) = (12,.semibold)
  case "": (pointSize,weight) = theme ? (14,.semibold) : (13,.regular)
  default: return nil
  }
  guard #available(macOS 11.0, *),
        let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
          .withSymbolConfiguration(.init(pointSize: pointSize, weight: weight)),
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 54, pixelsHigh: 54,
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
  bitmap.size = NSSize(width: 18, height: 18)
  guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
  NSGraphicsContext.saveGraphicsState()
  defer { NSGraphicsContext.restoreGraphicsState() }
  NSGraphicsContext.current = context
  let scale = min(1, 18 / max(symbol.size.width, symbol.size.height))
  let w = symbol.size.width * scale
  let h = symbol.size.height * scale
  symbol.draw(in: NSRect(x: (18-w)/2, y: (18-h)/2, width: w, height: h))
  context.flushGraphics()
  return bitmap.representation(using: .png, properties: [:])
}
