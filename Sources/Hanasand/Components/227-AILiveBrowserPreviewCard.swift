import AppKit
import SwiftUI

struct AILiveBrowserPreviewCard: View {
    @Environment(\.desktopTheme) private var theme
    @EnvironmentObject private var model: DesktopAgentModel
    let preview: AILiveBrowserPreview
    let activityTitle: String
    @State private var textInput = ""
    @State private var isExpanded = false

    private var frame: AISocketBrowser.Frame? { preview.browser.frame }
    private var image: NSImage? {
        guard let frame, let data = Data(base64Encoded: frame.image) else { return nil }
        return NSImage(data: data)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let frame, let image {
                previewFrame(frame, image: image, interactive: false)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading preview")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 100, alignment: .center)
                .background(Color.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
        .padding(11)
        .frame(width: 324, alignment: .leading)
        .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(theme.divider, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture { isExpanded = true }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(DesktopCopy.text("openBrowserPreview", language: model.selectedLanguage))
        .sheet(isPresented: $isExpanded) { expandedBrowser }
    }

    private var header: some View {
        HStack(spacing: 7) {
            if let icon = browserFavicon() {
                Image(nsImage: icon).resizable().scaledToFit().frame(width: 18, height: 18)
            } else {
                Image(systemName: "globe").frame(width: 18, height: 18)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(activityTitle).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(DesktopCopy.text("usingBrowser", language: model.selectedLanguage) + " · " + preview.browser.host)
                    .font(.system(size: 10, weight: .medium)).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private func browserFavicon() -> NSImage? {
        guard let raw = preview.browser.favicon,
              let encoded = raw.split(separator: ",", maxSplits: 1).last,
              let data = Data(base64Encoded: String(encoded)) else { return nil }
        return NSImage(data: data)
    }

    private var expandedBrowser: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                header
                Button { isExpanded = false } label: { Image(systemName: "xmark.circle.fill") }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(Text("Close"))
            }
            if let frame, let image {
                previewFrame(frame, image: image, interactive: true)
                    .frame(maxHeight: .infinity)
            }
            if preview.browser.state == "live" { expandedControls }
        }
        .padding(16)
        .frame(minWidth: 760, minHeight: 520)
        .background(theme.background.ignoresSafeArea())
    }

    @ViewBuilder
    private func previewFrame(_ frame: AISocketBrowser.Frame, image: NSImage, interactive: Bool) -> some View {
        GeometryReader { proxy in
            if interactive && preview.browser.state == "live" {
                frameImage(frame, image: image, size: proxy.size, expanded: true)
                    .contentShape(Rectangle())
                    .gesture(clickGesture(frame: frame, size: proxy.size))
                    .simultaneousGesture(DragGesture(minimumDistance: 18).onEnded { value in
                        guard abs(value.translation.height) >= 18 else { return }
                        model.sendLiveBrowserInput(preview, input: [
                            "type": "scroll", "deltaY": Int((-value.translation.height * 2).rounded()),
                        ])
                    })
                    .onContinuousHover { phase in
                        guard case .active(let point) = phase else { return }
                        sendPointerMove(point, frame: frame, size: proxy.size)
                    }
            } else {
                frameImage(frame, image: image, size: proxy.size, expanded: interactive)
            }
        }
        .aspectRatio(CGFloat(frame.width) / CGFloat(frame.height), contentMode: .fit)
        .frame(maxWidth: interactive ? .infinity : 302)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(theme.divider, lineWidth: 1))
    }

    private func frameImage(_ frame: AISocketBrowser.Frame, image: NSImage, size: CGSize, expanded: Bool = false) -> some View {
        Image(nsImage: image)
            .resizable()
            .scaledToFit()
            .frame(width: size.width, height: size.height)
            .overlay {
                if let cursor = preview.browser.cursor {
                    cursorMarker(cursor, frame: frame, size: size, expanded: expanded)
                }
            }
    }

    private func clickGesture(frame: AISocketBrowser.Frame, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0).onEnded { value in
            guard abs(value.translation.width) < 5, abs(value.translation.height) < 5,
                  let point = viewportPoint(value.location, frame: frame, size: size) else { return }
            model.sendLiveBrowserInput(preview, input: ["type": "click", "x": point.x, "y": point.y])
        }
    }

    private func cursorMarker(_ cursor: AISocketBrowser.Cursor, frame: AISocketBrowser.Frame, size: CGSize, expanded: Bool) -> some View {
        let x = CGFloat(cursor.x) / CGFloat(max(frame.width, 1)) * size.width
        let y = CGFloat(cursor.y) / CGFloat(max(frame.height, 1)) * size.height
        let offsetX: CGFloat = expanded ? 10 : 10 * 20.0 / 24
        let offsetY: CGFloat = expanded ? 10 : 10 * 22.0 / 26
        let edge = theme.cursorEdge
        return ZStack {
            Circle()
                .fill(RadialGradient(stops: [
                    .init(color: theme.cursorGlow.opacity(0.32), location: 0),
                    .init(color: theme.cursorGlow.opacity(0.11), location: 0.45),
                    .init(color: theme.cursorGlow.opacity(0), location: 0.71)
                ], center: .center, startRadius: 0, endRadius: 36))
                .frame(width: 72, height: 72)
            if cursor.clicked {
                Circle().stroke(edge, lineWidth: 1.5)
                    .frame(width: 28, height: 28)
                    .offset(x: -offsetX, y: -offsetY)
            }
            IlluminatedPointer()
                .fill(LinearGradient(colors: [theme.cursorStart, theme.cursorEnd],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(IlluminatedPointer().stroke(edge, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round)))
                .frame(width: expanded ? 24 : 20, height: expanded ? 26 : 22)
                .shadow(color: theme.shadow, radius: 2, y: 2)
        }
        .position(x: x + offsetX, y: y + offsetY)
        .allowsHitTesting(false)
    }

    private func viewportPoint(_ point: CGPoint, frame: AISocketBrowser.Frame, size: CGSize) -> (x: Int, y: Int)? {
        guard size.width > 0, size.height > 0,
              point.x >= 0, point.y >= 0, point.x < size.width, point.y < size.height else { return nil }
        return (Int((point.x / size.width * CGFloat(frame.width)).rounded(.down)),
                Int((point.y / size.height * CGFloat(frame.height)).rounded(.down)))
    }

    private func sendPointerMove(_ point: CGPoint, frame: AISocketBrowser.Frame, size: CGSize) {
        guard let position = viewportPoint(point, frame: frame, size: size) else { return }
        model.sendLiveBrowserInput(preview, input: ["type": "move", "x": position.x, "y": position.y])
    }

    private var expandedControls: some View {
        VStack(spacing: 7) {
            HStack(spacing: 5) {
                browserKey("↵", key: "Enter")
                browserKey("Tab", key: "Tab")
                browserKey("Esc", key: "Escape")
                browserKey("⌫", key: "Backspace")
                browserKey("↑", key: "ArrowUp")
                browserKey("↓", key: "ArrowDown")
                browserKey("←", key: "ArrowLeft")
                browserKey("→", key: "ArrowRight")
                Spacer()
                Button("Scroll up") { sendScroll(-500) }.buttonStyle(.bordered).controlSize(.small)
                Button("Scroll down") { sendScroll(500) }.buttonStyle(.bordered).controlSize(.small)
            }
            HStack(spacing: 6) {
                TextField("Type into the page", text: $textInput).textFieldStyle(.roundedBorder).onSubmit(sendText)
                Button("Send") { sendText() }.buttonStyle(.borderedProminent).disabled(textInput.isEmpty || textInput.utf16.count > 1024)
            }
        }
    }

    private func browserKey(_ title: String, key: String) -> some View {
        Button(title) { model.sendLiveBrowserInput(preview, input: ["type": "key", "key": key]) }
            .buttonStyle(.bordered)
            .controlSize(.small)
    }

    private func sendScroll(_ deltaY: Int) {
        model.sendLiveBrowserInput(preview, input: ["type": "scroll", "deltaY": deltaY])
    }

    private func sendText() {
        guard !textInput.isEmpty, textInput.utf16.count <= 1024 else { return }
        model.sendLiveBrowserInput(preview, input: ["type": "text", "text": textInput])
        textInput = ""
    }
}

private struct IlluminatedPointer: Shape {
    func path(in rect: CGRect) -> Path {
        var pointer = Path()
        pointer.move(to: CGPoint(x: 2, y: 3))
        pointer.addQuadCurve(to: CGPoint(x: 3.5, y: 1.6), control: CGPoint(x: 1, y: 0.7))
        pointer.addLine(to: CGPoint(x: 21, y: 9.2))
        pointer.addQuadCurve(to: CGPoint(x: 20.8, y: 11.7), control: CGPoint(x: 23.6, y: 10.4))
        pointer.addLine(to: CGPoint(x: 13, y: 14.6))
        pointer.addLine(to: CGPoint(x: 9.7, y: 23))
        pointer.addQuadCurve(to: CGPoint(x: 7.6, y: 22.8), control: CGPoint(x: 8.6, y: 25.5))
        pointer.closeSubpath()
        return pointer.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 26))
    }
}
