import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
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

    super.awakeFromNib()
    title = "Hanasand"
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.restoration.attach(to: self, enterFullScreen: !CommandLine.arguments.contains("--windowed"))
    }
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
