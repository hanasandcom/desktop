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
    #if DEBUG
    enum ReviewSurface: String { case setup, compose, folders }
    var reviewSurface: ReviewSurface? = nil
    #endif

    @EnvironmentObject var model: DesktopAgentModel

    @Environment(\.desktopTheme) var theme

    @Environment(\.scenePhase) var scenePhase
    @State var searchText = ""
    #if DEBUG
    @State var showSearch = CommandLine.arguments.contains("--hanasand-review-route=mail-search")
    #else
    @State var showSearch = false
    #endif
    @State var confirmDiscard = false
    @State var sendError = ""
    @State var showAccountSetup = false
    #if DEBUG
    @State var quickFilter: MailQuickFilter = {
        if CommandLine.arguments.contains("--hanasand-review-route=mail-unread") { return .unread }
        if CommandLine.arguments.contains("--hanasand-review-route=mail-starred") { return .starred }
        return .all
    }()
    #else
    @State var quickFilter = MailQuickFilter.all
    #endif
    @FocusState var searchFocused: Bool
    @FocusState var listFocused: Bool
    @State var keyboardMessageID: String?
    @State var messageReputation: MailMessageReputationEnvelope?
    @State var messageReputationError = ""
    @State var messageReputationPending = false
    @State var approvedRemoteImageMessageID: String?
    @State var inlineImageContents: [String: MailInlineImageContent] = [:]
    @State var inlineImageTokensByCID: [String: String] = [:]
    @State var showsMailReminders = false
    var showsMessageReader: Bool {
        get { model.mailReaderVisible && overview != nil }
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
