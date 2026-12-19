import AppKit
import ApplicationServices
import Combine
import CryptoKit
import Darwin
import Foundation
import Network
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct MailNativePanel: View {
    @EnvironmentObject var model: DesktopAgentModel

    @Environment(\.desktopTheme) var theme

    @State var searchText = ""; @State var showAccountSetup = false; @State var now = Date(); @State var quickFilter = MailQuickFilter.all; @FocusState var searchFocused: Bool
    @State var messageReputation: MailMessageReputationEnvelope?
    @State var messageReputationError = ""
    @State var messageReputationPending = false
    @State var approvedRemoteImageMessageID: String?
    @State var inlineImageContents: [String: MailInlineImageContent] = [:]
    @State var inlineImageTokensByCID: [String: String] = [:]
    @State var showsMailReminders = false
    var showsMessageReader: Bool {
        get { model.mailReaderVisible }
        nonmutating set { model.mailReaderVisible = newValue }
    }
    @State var showsMailboxNavigation = false
    @State var mailReactions: MailReactionsEnvelope?
    @State var mailReactionsPending = false
    @State var mailReactionSendingEmoji: String?
    @State var mailReactionNotice = ""
    @State var mailReactionError = ""
    @State var mailReactionSendGuard = MailReactionSendGuard()
}
