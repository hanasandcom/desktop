import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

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
