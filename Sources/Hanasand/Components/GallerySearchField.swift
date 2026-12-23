import AppKit
import SwiftUI

struct GallerySearchField: View {
    @Binding var search: String
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Search photos", text: $search)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Search photos")
            .focused($focused)
            .background {
                if focused { OutsideClickMonitor() }
            }
    }
}

private struct OutsideClickMonitor: NSViewRepresentable {
    final class Anchor: NSView {
        var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Anchor {
        let anchor = Anchor()
        // Observe mouse-down before dispatch so the same click can activate another control.
        anchor.monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) {
            [weak anchor] event in
            guard let anchor, let window = anchor.window, event.window === window,
                  !anchor.bounds.contains(anchor.convert(event.locationInWindow, from: nil)) else { return event }
            window.makeFirstResponder(nil)
            return event
        }
        return anchor
    }

    func updateNSView(_ view: Anchor, context: Context) {}

    static func dismantleNSView(_ view: Anchor, coordinator: ()) {
        if let monitor = view.monitor { NSEvent.removeMonitor(monitor) }
        view.monitor = nil
    }
}
