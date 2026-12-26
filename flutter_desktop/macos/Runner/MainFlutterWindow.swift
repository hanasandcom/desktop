import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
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
  }
}

// Render on the Mac only. No SF Symbols are bundled or sent to other platforms.
func desktopSymbol(_ name: String) -> Data? {
  let theme = ["moon.fill", "circle.lefthalf.filled", "sun.max"].contains(name)
  guard #available(macOS 11.0, *),
        let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
          .withSymbolConfiguration(.init(pointSize: theme ? 14 : 13, weight: theme ? .semibold : .regular)),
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
