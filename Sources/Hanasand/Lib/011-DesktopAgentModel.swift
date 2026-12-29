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

@MainActor
final class DesktopAgentModel: ObservableObject {
    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    @Published var prompt = ""; @Published var loginUsername = ""; @Published var loginPassword = ""; @Published var loginStatus = ""

    @Published var isLoggingIn = false; @Published var passwordResetUsername = ""; @Published var passwordResetCode = ""; @Published var passwordResetToken = ""
    @Published var isLinkingGoogleAccount = false; @Published var googleAccountLinkStatus = ""; @Published var googleAccountLinkRevision = 0

    @Published var passwordResetNewPassword = ""; @Published var passwordResetConfirmPassword = ""; @Published var passwordResetStatus = ""; @Published var passwordResetStep: PasswordResetStep = .idle

    @Published var pendingDeletionUserID = ""; @Published var pendingDeletionRestoreToken = ""; @Published var pendingDeletionScheduledAt = ""; @Published var pendingDeletionStatus = ""; @Published var isRestoringPendingDeletion = false

    @Published var isResettingPassword = false; @Published var promptQueue: [QueuedPrompt] = []; @Published var changedFileSummary: [ChangedFileSummary] = []; @Published var changedFileSummaryStatus = "Git not checked"

    @Published var events: [AgentEvent] = []; @Published var status = AgentStatus.ready(); @Published var selectedProject = "Hanasand Desktop"

    @Published var customProjectTitles: [String] = [] {
        didSet { UserDefaults.standard.set(customProjectTitles, forKey: Self.customProjectsKey) }
    }

    private(set) var previousMainSection: DesktopSection = .command
    @Published var selectedSection: DesktopSection = .control {
        didSet {
            if selectedSection == .dashboard && oldValue != .dashboard { previousMainSection = oldValue }
            if !isVisualFixture { UserDefaults.standard.set(selectedSection.rawValue, forKey: Self.selectedSectionKey) }
        }
    }

    @Published var settings: HanasandDesktopSettings {
        didSet {
            if !isVisualFixture { saveSettings() }
            if oldValue.userID != settings.userID || oldValue.authToken != settings.authToken ||
                oldValue.apiBaseURL != settings.apiBaseURL || oldValue.impersonationToken != settings.impersonationToken ||
                oldValue.impersonatingUserID != settings.impersonatingUserID {
                draftGeneration = UUID()
                draftSessions.removeAll()
                openChatDraft()
            }
        }
    }

    var selectedLanguage: DesktopLanguage {
        DesktopLanguage.saved(settings.languageCode)
    }

    func selectLanguage(_ language: DesktopLanguage) {
        guard settings.languageCode != language.rawValue else { return }
        settings.languageCode = language.rawValue
    }

    @Published var appearancePreference: AppearancePreference {
        didSet {
            UserDefaults.standard.set(appearancePreference.rawValue, forKey: Self.appearancePreferenceKey)
        }
    }

    @Published var focusCommand = false

    @Published var sidebarVisible = true {
        didSet { UserDefaults.standard.set(sidebarVisible, forKey: Self.sidebarVisibleKey) }
    }
    @Published var routeSearchPresented = false

    @Published var isRunning = false; @Published var currentTaskState = "Idle"

    @Published var runHistory: [ControlRun] = [] {
        didSet { saveRunHistory() }
    }

    @Published var pendingApproval: ControlApproval?; @Published var updateStatus = AppUpdateStatus.idle; @Published var updateManifest: AppUpdateManifest?; @Published var updateHistory: [AppUpdateRelease] = []; @Published var stagedUpdatePath: String?

    @Published var backgroundInstalledUpdateVersion = ""; @Published var mailSummary = "Ready to load inbox"; @Published var aiSummary = "Ready to connect"; @Published var aiMessages: [AIChatMessage] = []
    @Published var aiDraft = DesktopChatDraft()
    @Published var draftGeneration = UUID()
    var aiPromptImages: [AIChatImageDraft] {
        get { aiDraft.files }
        set { aiDraft.files = newValue }
    }
    private var draftSessions: [String: DesktopChatDraft] = [:]

    func chatDraft(for id: String?) -> DesktopChatDraft {
        guard !isVisualFixture, (try? DesktopAIWorkspaceClient(settings: settings)) != nil else {
            return DesktopChatDraft()
        }
        let key = DesktopChatDraft.scope(settings: settings, conversation: id)
        if let draft = draftSessions[key] { return draft }
        let draft = DesktopChatDraft(settings: settings, conversation: id)
        draftSessions[key] = draft
        return draft
    }

    func openChatDraft() {
        guard !isVisualFixture else { return }
        let draft = chatDraft(for: selectedAIWorkspaceConversationID)
        if draft !== aiDraft { aiDraft = draft }
    }
    @Published var aiImagePreviews: [String: [Int: String]] = [:]
    @Published var aiBrowserPreviews: [String: [AILiveBrowserPreview]] = [:]
    var aiBrowserLastPointerSentAt: [String: Date] = [:]
    @Published var aiWorkspaceConversations: [DesktopAIConversation] = []
    @Published var selectedAIWorkspaceConversationID: String? {
        didSet { if oldValue != selectedAIWorkspaceConversationID { openChatDraft() } }
    }
    @Published var isLoadingAIWorkspaceConversations = false
    @Published var aiWorkspaceConversationsError = ""
    var aiWorkspaceConversationLoadID = UUID()
    @Published var savingChatIDs = Set<String>()
    @Published var chatEditError = ""
    var aiWorkspacePersistenceTask: Task<Void, Never>?

    @Published var aiTrace: [AITraceEvent] = []; @Published var aiClients: [AIConnectedClient] = []; @Published var aiSocketConnected = false; @Published var aiRightRailMode: AIRightRailMode = .hidden

    @Published var aiInlineBrowserVisible = false; @Published var aiBrowserTab: BrowserTabState?; @Published var aiActiveConversationID: String?; @Published var aiRunStartedAt: Date?

    @Published var aiLastDuration = "No run yet"; @Published var browserOpenRequest: BrowserOpenRequest?; @Published var browserActiveAddress = "https://hanasand.com"; @Published var browserActiveTitle = "Hanasand"

    @Published var ideOpenRequest: IDEOpenRequest?; @Published var pendingIDEEdit: IDEPendingEdit?; @Published var serverSummary = "Not checked"; @Published var serverReachability: [ServerEndpointStatus] = []

    @Published var aiRateLimit: AIRateLimitSnapshot?; @Published var aiRateLimitClock = Date()

    @Published var isCheckingServerReachability = false; @Published var isRunningServerAction = false; @Published var serverActionStatus = "No server action running"; @Published var selectedDashboardPath: String?
    @Published var noteSaveConflict = false; @Published var noteConflictServerNote: DashboardNote?

    @Published var organizationDirectory: [DashboardDirectoryOrganization] = []; @Published var organizationMemberships: [DashboardOrganizationMembership] = []
    @Published var isLoadingOrganizationDirectory = false; @Published var organizationDirectoryError: String?; @Published var organizationDirectorySnapshotUserID = ""
    var organizationDirectoryLoadID = UUID()

    @Published var organizationMembersPage: DashboardOrganizationMembersEnvelope?
    @Published var organizationInvites: [DashboardOrganizationInvite] = []
    @Published var isLoadingOrganizationMembers = false
    @Published var isMutatingOrganizationMembers = false
    @Published var organizationMembersStatus = ""
    @Published var organizationInviteEmailDraft = ""
    @Published var organizationInviteRoleDraft = "reader"
    @Published var hostOverview: HostOverviewEnvelope?; @Published var hostOverviewIdentity = ""; @Published var hostOverviewStatus = "Select Hosts to load server access."; @Published var isLoadingHostOverview = false; @Published var hostAccessSearch = ""; @Published var expandedHostID = ""; @Published var hostUserSearch = ""; @Published var visibleHostUserLimit = 30
    @Published var infrastructureVMInventory: [DashboardVM]?; @Published var infrastructureVMInventoryIdentity = ""; @Published var infrastructureVMInventoryStatus = "Sign in to view accessible VMs."; @Published var isLoadingInfrastructureVMInventory = false
    @Published var infrastructureOtherWorkspaceVMCounts: [InfrastructureWorkspaceVMCount] = []; @Published var isLoadingOtherWorkspaceVMCounts = false
    @Published var hostUpdates: HostUpdateEnvelope?; @Published var hostUpdatesStatus = "Select Host Updates to load automatic package status."; @Published var isLoadingHostUpdates = false; @Published var selectedHostUpdatesHost: HostUpdateTarget = .inspur; @Published var selectedHostUpdatesView: HostUpdateView = .pending; @Published var hostUpdatesSearch = ""; @Published var visibleHostUpdateLimit = 30
    var hostOverviewLoadID = UUID(); var hostUpdatesLoadID = UUID(); var infrastructureVMInventoryLoadID = UUID()

    @Published var selectedDashboardTitle = "Dashboard"; @Published var selectedNativeDashboardDetailID = ""; @Published var selectedNativeDashboardQuery: [String: String] = [:]; @Published var nativeCaseHandoffContext: BrowserCaseHandoffContext?; @Published var nativeDashboardPayload = "Select a page in the sidebar."; @Published var nativeDashboardStatus = "Ready"; @Published var isLoadingNativeDashboard = false
    var isVisualFixture = false
    var visualFixtureScrolledAIResults = false
    var visualFixtureScrolledVMInventory = false
    var nativeDashboardLoadID = UUID()

    @Published var backupServices: [DashboardBackupService] = []; @Published var backupFiles: [DashboardBackupFile] = []; @Published var notes: [DashboardNote] = []; @Published var selectedNoteID = ""

    @Published var noteDraftTitle = ""; @Published var noteDraftContent = ""; @Published var mailOverview: MailOverviewEnvelope?; @Published var selectedMailAccountUser = ""

    @Published var mailReaderVisible = false
    @Published var selectedMailMessageID = ""; @Published var selectedMailboxID = ""; @Published var mailComposeTo = ""; @Published var mailComposeCc = ""

    @Published var mailComposeBcc = ""; @Published var mailComposeReplyTo = ""; @Published var mailComposeSubject = ""; @Published var mailComposeBody = ""

    @Published var mailComposerExpanded = false; @Published var mailDraftAttachments: [MailDraftAttachment] = []; @Published var selectedMailMessageIDs: Set<String> = []; @Published var mailMoveTargetMailboxName = ""

    @Published var mailNewMailboxName = ""; @Published var mailFilterName = ""; @Published var mailFilterContains = ""; @Published var mailFilterTargetMailbox = ""
    @Published var mailFilterField = MailFilterPayload.CriteriaField.subject; @Published var mailFilterMarkRead = false

    var mailRefreshID: UUID?
    var mailForegroundRefreshID: UUID?
    var mailKeyFailureCount = 0
    var mailHasOlderPages = false
    @Published var mailLastSuccessAt: Date?; @Published var mailBackgroundIssue = ""; @Published var mailAutoRefreshEnabled = true; @Published var shares: [DashboardShare] = []
    @Published var mailSearchResults: [MailOverviewEnvelope.Message] = []
    @Published var mailSearchCursor: String?
    @Published var mailSearchQuery = ""
    @Published var mailSearchError = ""
    @Published var mailSearchPending = false
    var mailSearchRequestGeneration = 0

    @Published var shareDraftName = ""; @Published var shareDraftContent = ""; @Published var selectedShareID = ""; @Published var shareEditName = ""

    @Published var shareEditPath = ""; @Published var shareEditContent = ""; @Published var shareTrees: [String: [DashboardShareTreeItem]] = [:]; @Published var articles: [DashboardArticle] = []
    var articleWorkspaceRowsContext: ArticleWorkspaceRequestContext?

    @Published var articleDraftID = ""; @Published var articleDraftContent = ""; @Published var selectedArticleID = ""; @Published var articleEditID = ""

    @Published var articleEditContent = ""; @Published var thoughts: [DashboardThought] = []; @Published var thoughtDraftTitle = ""; @Published var selectedThoughtID = ""
    @Published var thoughtMutationSafety = ThoughtMutationSafety()
    @Published var articleMutationSafety = ArticleMutationSafety() {
        didSet {
            if let data = try? JSONEncoder().encode(articleMutationSafety) {
                UserDefaults.standard.set(data, forKey: Self.articleMutationSafetyKey)
            }
        }
    }

    @Published var thoughtEditTitle = ""; @Published var profile: DashboardProfile?; @Published var profileSessions: [DashboardAuthSession] = []; @Published var profileCertificates: [DashboardCertificate] = []; @Published var profileSshKeys: [ProfileSshKey] = []
    @Published var profileSshKeyName = ""; @Published var profileSshPublicKey = ""
    @Published var profileSshKeyError: String?; @Published var profileSshKeyNotice: String?; @Published var profileSshKeyLoadError: String?
    @Published var profileEditName = ""; @Published var profileEditUsername = ""; @Published var profileIdentityOriginalName = ""; @Published var profileIdentityOriginalUsername = ""
    @Published var profileIdentityLoaded = false; @Published var isLoadingProfileIdentity = false; @Published var isSavingProfileIdentity = false
    @Published var profileIdentityError: String?; @Published var profileIdentityNotice: String?

    @Published var users: [DashboardUser] = []; @Published var selectedUserID = ""; @Published var selectedUserProfileID = ""; @Published var selectedUserProfile: DashboardUser?; @Published var isLoadingSelectedUserProfile = false; @Published var selectedUserRoles: [DashboardUserRoleAssignment] = []; @Published var isLoadingSelectedUserRoles = false; @Published var didLoadSelectedUserRoles = false; @Published var selectedUserRolesSelectionGeneration = UUID(); var selectedUserRolesRequestContext: SelectedDashboardUserRolesRequestContext?; @Published var roles: [DashboardRole] = []

    @Published var roleDraftID = ""; @Published var roleDraftName = ""; @Published var roleDraftDescription = ""; @Published var selectedRoleID = ""

    @Published var roleEditName = ""; @Published var roleEditDescription = ""; @Published var logs: [DashboardLogEntry] = []; @Published var dockerContainers: [DashboardDockerContainer] = []

    @Published var virtualMachines: [DashboardVM] = []; @Published var recentTests: [DashboardRecentTest] = []; @Published var testDraftURL = ""; @Published var testDraftTimeout = "30"

    @Published var testDraftStages = "30s:5, 1m:15"; @Published var selectedTestDetail: DashboardRecentTest?; @Published var serviceStatus: DashboardServiceStatus?; @Published var linkDraftID = ""

    @Published var linkDraftPath = ""; @Published var linkLookupID = ""; @Published var linkLookupResult: DashboardShortcutLink?; @Published var vulnerabilityReport: DashboardVulnerabilityReport?

    @Published var databaseOverview: DashboardDatabaseOverview?; @Published var trafficMetrics: DashboardTrafficMetrics?; @Published var rateLimitOverview: DashboardRateLimitOverview?; @Published var apiKeys: [DashboardApiKeySummary] = []

    @Published var monitoringCases: [MonitoringCase] = []; @Published var selectedMonitoringCase: MonitoringCase?; @Published var monitoringCaseSearch = ""; @Published var monitoringCaseStatusFilter = "active"; @Published var monitoringCaseSeverityFilter = "all"; @Published var monitoringCaseOwnerFilter = "all"; @Published var monitoringCaseReviewFilter = "all"; @Published var monitoringCaseResolutionFilter = "all"; @Published var monitoringCaseComment = ""
    @Published var monitoringCaseMutationNeedsReview = false; @Published var monitoringCaseMutationReviewRefreshed = false

    @Published var threatSearchQuery = ""; @Published var threatSearchResult: ThreatIntelSearchResult?; @Published var threatSearchStatus = ""; @Published var isLoadingThreatSearch = false; @Published var threatSearchResultLimit = 20; @Published var threatSavedSearches: [ThreatSavedSearch] = []; @Published var threatSavedSearchStatus = ""; @Published var isMutatingThreatSavedSearch = false

    @Published var organizationWatchlistPage: OrganizationWatchlistPage?; @Published var organizationWatchlistStatusFilter = "all"; @Published var organizationWatchlistSearch = ""; @Published var selectedOrganizationWatchlistItemID = ""; @Published var organizationWatchlistDraftKind = OrganizationWatchlistKind.domain; @Published var organizationWatchlistDraftValue = ""; @Published var organizationWatchlistDraftNotes = ""; @Published var organizationWatchlistEditingID = ""; @Published var organizationWatchlistFormPresented = false; @Published var isLoadingOrganizationWatchlists = false; @Published var isMutatingOrganizationWatchlists = false; @Published var organizationWatchlistStatus = ""; @Published var organizationWatchlistCollectionRequest: OrganizationCollectionRequest?; @Published var organizationWatchlistCollectionRequestIdempotencyKey = ""

    @Published var rateLimitKeyOwnerID = ""; @Published var rateLimitKeyName = ""; @Published var rateLimitKeyTier = "starter"; @Published var rateLimitKeyRoute = ""

    @Published var rateLimitIssuedSecret: String?; @Published var rateLimitOverrideRoute = ""; @Published var rateLimitOverrideScope = "anonymous"; @Published var rateLimitOverrideWindowMs = "60000"

    @Published var rateLimitOverrideMaxRequests = "60"; @Published var uploadFileURL: URL?; @Published var uploadName = ""; @Published var uploadDescription = ""

    @Published var uploadPath = ""; @Published var uploadType = "application/octet-stream"; @Published var uploadStatus = "Choose a file to upload to the CDN."; @Published var uploadedFileURL = ""; @Published var uploadedFileID = ""

    @Published var isUploadingFile = false; @Published var isCheckingUploadPath = false; @Published var uploadPathAvailable: Bool?; @Published var documentPages: [DesktopDocumentPage] = []

    @Published var reviewingLocalImages = false
    @Published var documentStatus = ""; @Published var exportedDocumentPath = ""; @Published var imageReviewItems: [DesktopImageReviewItem] = []; @Published var imageReviewIndex = 0

    @Published var imageReviewDecisions: [UUID: ImageReviewDecision] = [:]; @Published var imageReviewHistory: [UUID] = []; @Published var imageReviewStatus = "Import images to start a deferred delete review."


    static let appearancePreferenceKey = "hanasand.desktop.appearancePreference"
    static let settingsKey = "hanasand.desktop.settings"
    static let runHistoryKey = "hanasand.desktop.controlRunHistory"
    static let sidebarVisibleKey = "hanasand.desktop.sidebarVisible"
    static let selectedSectionKey = "hanasand.desktop.selectedSection"
    static let customProjectsKey = "hanasand.desktop.customProjects"
    static let backgroundInstalledUpdateVersionKey = "hanasand.desktop.backgroundInstalledUpdateVersion"
    static let deviceIdentifierKey = "hanasand.desktop.deviceIdentifier"
    static let articleMutationSafetyKey = "hanasand.desktop.articleMutationSafety"

    var server: LoopbackAgentServer?
    var codexWorkerProcess: Process?
    var updateTask: Task<Void, Never>?
    var desktopPresenceTask: Task<Void, Never>?
    var chatJobs: [String: Task<Void, Never>] = [:]
    var chatSendSockets: [String: ObjectIdentifier] = [:]
    var interruptedReplies: [String] = []
    var lastChatActivity: [String: Date] = [:]
    var chatPingID: UUID?
    var aiSocketTask: URLSessionWebSocketTask?
    var aiImageSlotCreatedAt: [String: Date] = [:]
    var aiReceiveTask: Task<Void, Never>?
    var aiSocketReconnectTask: Task<Void, Never>?
    var aiRateLimitTask: Task<Void, Never>?
    var aiSocketReconnectAttempt = 0
    var lastAutoVerifiedPasswordResetCode = ""

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.appearancePreferenceKey)
        let systemIsLight = NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua
        let preference = AppearancePreference.migrate(saved, systemIsLight: systemIsLight)
        appearancePreference = preference
        if let saved, saved != preference.rawValue {
            UserDefaults.standard.set(preference.rawValue, forKey: Self.appearancePreferenceKey)
        }
        var restoredSettings: HanasandDesktopSettings
        if let data = UserDefaults.standard.data(forKey: Self.settingsKey),
           let decoded = try? JSONDecoder().decode(HanasandDesktopSettings.self, from: data) {
            restoredSettings = decoded
        } else {
            restoredSettings = HanasandDesktopSettings()
        }
        do {
            if let token = try DesktopCredentialStore.read(.authToken) {
                restoredSettings.authToken = token
            }
            if let token = try DesktopCredentialStore.read(.impersonationToken) {
                restoredSettings.impersonationToken = token
            }
        } catch {
            // Keep legacy UserDefaults values in memory and retry migration on the next save.
        }
        settings = restoredSettings
        if let data = UserDefaults.standard.data(forKey: Self.articleMutationSafetyKey),
           let restoredSafety = try? JSONDecoder().decode(ArticleMutationSafety.self, from: data) {
            articleMutationSafety = restoredSafety
        }
        if let apiBaseURL = ProcessInfo.processInfo.environment["HANASAND_DESKTOP_API_BASE_URL"],
           !apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            settings.apiBaseURL = apiBaseURL
        }
        if UserDefaults.standard.object(forKey: Self.sidebarVisibleKey) != nil {
            sidebarVisible = UserDefaults.standard.bool(forKey: Self.sidebarVisibleKey)
        }
        if let savedSection = UserDefaults.standard.string(forKey: Self.selectedSectionKey) {
            if savedSection == "ai" {
                selectedSection = .command
            } else if savedSection == "albums" {
                selectedSection = .images
            } else if let section = DesktopSection(rawValue: savedSection) {
                selectedSection = section
            }
        }
        customProjectTitles = UserDefaults.standard.stringArray(forKey: Self.customProjectsKey) ?? []
        let storedInstalledUpdateVersion = UserDefaults.standard.string(forKey: Self.backgroundInstalledUpdateVersionKey) ?? ""
        if storedInstalledUpdateVersion.isNewerVersion(than: Self.appVersion) {
            backgroundInstalledUpdateVersion = storedInstalledUpdateVersion
        } else if !storedInstalledUpdateVersion.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.backgroundInstalledUpdateVersionKey)
        }
        runHistory = Self.loadPersistedRunHistory()
        if let initialSection = ProcessInfo.processInfo.environment["HANASAND_DESKTOP_INITIAL_SECTION"],
           let section = DesktopSection(rawValue: initialSection) {
            selectedSection = section
        }
        if let initialDashboardPath = ProcessInfo.processInfo.environment["HANASAND_DESKTOP_INITIAL_DASHBOARD_PATH"],
           !initialDashboardPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            selectedSection = .dashboard
            selectedDashboardPath = initialDashboardPath
            selectedDashboardTitle = ProcessInfo.processInfo.environment["HANASAND_DESKTOP_INITIAL_DASHBOARD_TITLE"] ?? "Dashboard"
        }
        saveSettings()
    }

#if DEBUG
    /// Creates an unauthenticated model for deterministic visual tests without
    /// consulting persistent preferences, Keychain credentials, or services.
    init(visualFixture: Void) {
        var fixtureSettings = HanasandDesktopSettings()
        fixtureSettings.websiteBaseURL = "https://visual-fixture.invalid"
        fixtureSettings.apiBaseURL = "https://visual-fixture.invalid/api"
        fixtureSettings.internalAPIBaseURL = "https://visual-fixture.invalid/api"
        fixtureSettings.cdnBaseURL = "https://visual-fixture.invalid/api"
        fixtureSettings.aiAPIURL = "https://visual-fixture.invalid/api/tools/ai"
        fixtureSettings.authToken = ""
        fixtureSettings.userID = ""
        fixtureSettings.impersonationToken = ""
        fixtureSettings.impersonatingUserID = ""
        fixtureSettings.impersonatingUserName = ""
        self.appearancePreference = .light
        self.settings = fixtureSettings
        self.isVisualFixture = true
    }
#endif

    var quickAppActions: [DesktopAction] {
        [
            .route("Hanasand", "Open the native public home screen.", "house", "/"),
            .route("Upload", "Native CDN file uploader.", "arrow.up.doc", "/upload"),
            .url("GitHub", "Open source repositories.", "chevron.left.forwardslash.chevron.right", "https://github.com/eirikhanasand"),
            .url("LinkedIn", "Open LinkedIn profile.", "person.text.rectangle", "https://linkedin.com/in/eirikhanasand"),
            .url("Mail", "Compose an email.", "paperplane", "mailto:eirik.hanasand@gmail.com"),
            .url("Discord", "Open Discord profile.", "bubble.left.and.bubble.right", "https://discordapp.com/users/376827396764073997"),
        ]
    }
}
