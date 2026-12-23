import AppKit
import ImageIO
import SwiftUI

struct MailAttachmentStrip: View {
    typealias File = MailOverviewEnvelope.Attachment
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    let files: [File]
    let mailboxUser: String
    let reputation: MailMessageReputationEnvelope?
    let pending: Bool
    let safetyLabel: (MailResourceReputation?) -> String
    @State private var collapsed = false
    @State private var selecting = false
    @State private var selected: Set<String> = []
    @State private var index = 0
    @State private var preview = false
    @State private var saving = false
    @State private var notice = ""

    private func status(_ file: File) -> MailResourceReputation? {
        reputation?.attachments.first { $0.blobId == file.blobId }?.reputation
    }

    private func allowed(_ file: File) -> Bool {
        !pending && status(file)?.isKnownClear == true && !mailboxUser.isEmpty
    }

    private var savable: [File] {
        files.filter { allowed($0) && (!selecting || selected.contains($0.id)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { collapsed.toggle() } label: {
                    Label("Attachments (\(files.count))", systemImage: collapsed ? "chevron.right" : "chevron.down")
                }
                Spacer()
                Button(LocalizedStringKey(selecting ? "Cancel" : "Select")) {
                    selected.removeAll()
                    selecting.toggle()
                    collapsed = false
                }
                Button(LocalizedStringKey(selecting ? "Save selected" : "Save all")) { save(savable) }
                    .disabled(saving || savable.isEmpty)
            }
            if !notice.isEmpty { Text(LocalizedStringKey(notice)).font(.caption) }
            if !collapsed {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(Array(files.enumerated()), id: \.offset) { offset, file in
                            Button {
                                if selecting {
                                    if selected.contains(file.id) { selected.remove(file.id) }
                                    else { selected.insert(file.id) }
                                } else {
                                    index = offset
                                    preview = true
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    thumbnail(file, size: 320).frame(width: 166, height: 88)
                                    HStack {
                                        if selecting { Image(systemName: selected.contains(file.id) ? "checkmark.circle.fill" : "circle") }
                                        Text(file.name).font(.headline).lineLimit(1)
                                    }
                                    Text(pending ? "Checking VirusTotal…" : safetyLabel(status(file)))
                                        .font(.caption).foregroundStyle(theme.textSecondary).lineLimit(2)
                                }.frame(width: 166, alignment: .leading).padding(10)
                                    .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(.plain).disabled(selecting && !allowed(file))
                        }
                    }
                }.fixedSize(horizontal: false, vertical: true)
            }
        }
        .sheet(isPresented: $preview) {
            if files.indices.contains(index) { detail(files[index]) }
        }
    }

    @ViewBuilder
    private func thumbnail(_ file: File, size: Int) -> some View {
        if allowed(file), file.type?.lowercased().hasPrefix("image/") == true {
            MailImagePreview(file: file, mailboxUser: mailboxUser, size: size)
                .id(file.blobId)
        } else {
            Image(systemName: allowed(file) ? "doc" : "lock.shield").font(.largeTitle)
        }
    }

    private func detail(_ file: File) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text(file.name).font(.headline).lineLimit(1)
                Spacer()
                if let report = status(file)?.reportUrl, let url = URL(string: report),
                   url.scheme == "https", url.host == "www.virustotal.com", url.user == nil, url.password == nil {
                    Button("VirusTotal report") { model.openURL(report, label: "Mail attachment report") }
                }
                Button("Download") { save([file]) }.disabled(saving || !allowed(file))
                Button("Close") { preview = false }.keyboardShortcut(.cancelAction)
            }
            thumbnail(file, size: 1600).frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 32).onEnded { drag in
                    if abs(drag.translation.width) > abs(drag.translation.height) {
                        index = min(files.count - 1, max(0, index + (drag.translation.width < 0 ? 1 : -1)))
                    }
                })
            Text(safetyLabel(status(file))).font(.caption)
            if !notice.isEmpty { Text(LocalizedStringKey(notice)) }
            HStack {
                Button { index -= 1 } label: { Image(systemName: "chevron.left") }
                    .keyboardShortcut(.leftArrow, modifiers: []).disabled(index == 0)
                Text("\(index + 1) / \(files.count)")
                Button { index += 1 } label: { Image(systemName: "chevron.right") }
                    .keyboardShortcut(.rightArrow, modifiers: []).disabled(index + 1 >= files.count)
            }
        }.padding(18).frame(width: 680, height: 470).background(theme.card).foregroundStyle(theme.text)
    }

    private func save(_ requested: [File]) {
        guard !saving, !requested.isEmpty, requested.allSatisfy(allowed) else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save here"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        saving = true
        notice = ""
        Task {
            defer { saving = false }
            var saved = 0
            do {
                for file in requested {
                    guard model.mailOverview?.mailboxUser == mailboxUser else { throw URLError(.userAuthenticationRequired) }
                    let url = try MailMessageSafety.makeAttachmentURL(baseURL: model.settings.apiBaseURL.normalizedBaseURL,
                                                                     mailboxUser: mailboxUser, blobID: file.blobId, name: file.name)
                    let request = model.request(url, authenticated: true)
                    let (temporary, response) = try await URLSession.shared.download(for: request)
                    try model.validateHTTP(response)
                    let name = (file.name as NSString).lastPathComponent.replacingOccurrences(of: ":", with: "-")
                    guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/") else { throw CocoaError(.fileWriteInvalidFileName) }
                    try FileManager.default.moveItem(at: temporary, to: folder.appendingPathComponent(name))
                    saved += 1
                }
                notice = "Saved \(saved) attachment(s)."
            } catch { notice = "Saved \(saved) of \(requested.count). \(error.localizedDescription)" }
        }
    }
}

private struct MailImagePreview: View {
    @EnvironmentObject private var model: DesktopAgentModel
    let file: MailOverviewEnvelope.Attachment
    let mailboxUser: String
    let size: Int
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFit() }
            else if failed { Text("Preview unavailable").font(.caption) }
            else { ProgressView().controlSize(.small) }
        }
        .task {
            guard let bytes = try? await model.loadMailInlineImage(file, mailboxUser: mailboxUser),
                  !Task.isCancelled,
                  let source = CGImageSourceCreateWithData(bytes.data as CFData, nil),
                  let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: size
                  ] as CFDictionary) else { failed = true; return }
            image = NSImage(cgImage: thumb, size: .zero)
        }
    }
}
