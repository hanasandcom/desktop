import AppKit
import SwiftUI

private struct WebsiteWeightedColumns: Layout {
    var leadingFraction: CGFloat = 0.35
    var spacing: CGFloat = 16
    var minimumLeadingWidth: CGFloat = 240
    var minimumTrailingWidth: CGFloat = 520

    private var minimumWidth: CGFloat { minimumLeadingWidth + minimumTrailingWidth + spacing }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let width = max(proposal.width ?? minimumWidth, minimumWidth)
        let leadingWidth = widthForLeadingColumn(in: width)
        let trailingWidth = width - leadingWidth - spacing
        let leadingSize = subviews[0].sizeThatFits(ProposedViewSize(width: leadingWidth, height: nil))
        let trailingSize = subviews[1].sizeThatFits(ProposedViewSize(width: trailingWidth, height: nil))
        return CGSize(width: width, height: max(leadingSize.height, trailingSize.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let leadingWidth = widthForLeadingColumn(in: bounds.width)
        let trailingWidth = bounds.width - leadingWidth - spacing
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: leadingWidth, height: nil)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX + leadingWidth + spacing, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: trailingWidth, height: nil)
        )
    }

    private func widthForLeadingColumn(in width: CGFloat) -> CGFloat {
        let availableWidth = max(0, width - spacing)
        return min(max(minimumLeadingWidth, availableWidth * leadingFraction), availableWidth - minimumTrailingWidth)
    }
}

struct NativePublicInfoFAQGroup: Identifiable, Equatable {
    let category: String
    let items: [NativePublicInfoFAQ]

    var id: String { category }
}

enum NativePublicInfoFAQLayout {
    static func groups(from items: [NativePublicInfoFAQ]) -> [NativePublicInfoFAQGroup] {
        var categories: [String] = []
        var itemsByCategory: [String: [NativePublicInfoFAQ]] = [:]
        for item in items {
            if itemsByCategory[item.category] == nil {
                categories.append(item.category)
                itemsByCategory[item.category] = []
            }
            itemsByCategory[item.category, default: []].append(item)
        }
        return categories.compactMap { category in
            guard let items = itemsByCategory[category], !items.isEmpty else { return nil }
            return NativePublicInfoFAQGroup(category: category, items: items)
        }
    }

    static var initialExpandedQuestion: String? {
        NativePublicInfoPage.faqItems.first?.question
    }
}

struct NativePublicInfoPanel: View {
    let page: NativePublicInfoPage
    let onNavigate: (String) -> Void
    private let homeActivityViewModel: PublicExposureActivityViewModel?
    private let cookieSettingsDefaults: UserDefaults

    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    @State private var cookieSettings: NativeCookieSettingsSnapshot?
    @State private var consentMessage = ""
    @State private var draftClearMessage = ""
    @State private var confirmClearLocalDrafts = false
    @State private var contactName = ""
    @State private var contactEmail = ""
    @State private var contactCompany = ""
    @State private var contactSubject = ""
    @State private var contactMessage = ""
    @State private var contactStatus = ""
    @State private var contactError = ""
    @State private var contactTicket = ""
    @State private var isSubmitting = false
    @State private var search = ""
    @State private var selectedFAQCategory = "All"
    @State private var expandedFAQQuestion = NativePublicInfoFAQLayout.initialExpandedQuestion
    @State private var faqFeedback: [String: NativeFAQFeedbackVote]
    @StateObject private var planCheckout = NativePlanCheckoutCoordinator()

    @MainActor
    init(
        page: NativePublicInfoPage,
        onNavigate: @escaping (String) -> Void,
        homeActivityViewModel: PublicExposureActivityViewModel? = nil,
        initialFAQFeedback: [String: NativeFAQFeedbackVote]? = nil,
        cookieSettingsDefaults: UserDefaults = .standard
    ) {
        self.page = page
        self.onNavigate = onNavigate
        self.homeActivityViewModel = homeActivityViewModel
        self.cookieSettingsDefaults = cookieSettingsDefaults
        #if DEBUG
        if page.kind == .contact, let route = CommandLine.arguments.first(where: { $0.hasPrefix("--hanasand-review-route=contact-") }) {
            _contactName = State(initialValue: "Visual Review")
            _contactEmail = State(initialValue: "review@example.invalid")
            _contactCompany = State(initialValue: "Example")
            _contactSubject = State(initialValue: "Monitoring options")
            _contactMessage = State(initialValue: "How can I configure alerts for my team?")
            _isSubmitting = State(initialValue: route.hasSuffix("-sending"))
            if route.hasSuffix("-error") {
                _contactError = State(initialValue: "Unable to send the request right now.")
            } else if route.hasSuffix("-received") {
                _contactStatus = State(initialValue: "We received your request and will reply by email.")
                _contactTicket = State(initialValue: "T123")
            }
        }
        if page.kind == .faq, let route = CommandLine.arguments.first(where: { $0.hasPrefix("--hanasand-review-route=") }) {
            _faqFeedback = State(initialValue: [:])
            if route.hasSuffix("=faq-alerts") {
                _selectedFAQCategory = State(initialValue: "Alerts")
                _expandedFAQQuestion = State(initialValue: NativePublicInfoPage.faqItems.first { $0.category == "Alerts" }?.question)
            } else if route.hasSuffix("=faq-empty") {
                _search = State(initialValue: "no-match-8842")
                _expandedFAQQuestion = State(initialValue: nil)
            }
            return
        }
        #endif
        _faqFeedback = State(initialValue: initialFAQFeedback ?? NativeFAQFeedbackStore.load())
    }

    private var filteredFAQs: [NativePublicInfoFAQ] {
        NativePublicInfoPage.faqItems.filter { item in
            (selectedFAQCategory == "All" || item.category == selectedFAQCategory)
                && (search.isEmpty || "\(item.question) \(item.answer)".localizedCaseInsensitiveContains(search))
        }
    }

    private var faqGroups: [NativePublicInfoFAQGroup] {
        NativePublicInfoFAQLayout.groups(from: NativePublicInfoPage.faqItems).compactMap { group in
            let items = group.items.filter { item in
                (selectedFAQCategory == "All" || item.category == selectedFAQCategory)
                    && (search.isEmpty || "\(item.question) \(item.answer)".localizedCaseInsensitiveContains(search))
            }
            return items.isEmpty ? nil : NativePublicInfoFAQGroup(category: group.category, items: items)
        }
    }

    private var faqCategories: [String] {
        ["All"] + NativePublicInfoFAQLayout.groups(from: NativePublicInfoPage.faqItems).map(\.category)
    }

    private var heroTitleSize: CGFloat {
        switch page.kind {
        case .home, .pricing, .scannerSolution, .monitoringSolution: 42
        default: 24
        }
    }

    var body: some View {
        Group {
            if page.kind == .about {
                aboutContent
            } else {
                standardContent
            }
        }
        .task(id: page.kind) {
            if page.kind == .cookieSettings { refreshCookieSettings() }
        }
        .confirmationDialog("Clear local IDE drafts?", isPresented: $confirmClearLocalDrafts, titleVisibility: .visible) {
            Button("Clear IDE drafts", role: .destructive) { clearLocalDrafts() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes only allowlisted local IDE drafts from this Mac. Notes drafts, Keychain credentials, settings, appearance, identity, and workspace session preferences are kept.")
        }
        .onDisappear { planCheckout.cancel() }
    }

    @ViewBuilder private var standardContent: some View {
        if page.kind == .contact {
            contactContent
        } else {
            standardContentBody
        }
    }

    private var standardContentBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            if page.kind == .home {
                homeHero
            } else {
                NativeGroupPanel(title: page.eyebrow, subtitle: "", fillsAvailableWidth: true, showsTitle: page.kind != .faq) {
                    VStack(alignment: page.kind == .pricing ? .center : .leading, spacing: page.kind == .faq ? 12 : 8) {
                        if page.kind == .faq {
                            Text(page.eyebrow)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        }
                        Text(LocalizedStringKey(page.title))
                            .font(.system(size: heroTitleSize, weight: .semibold))
                            .foregroundStyle(theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(page.kind == .pricing ? .center : .leading)
                            .textSelection(.enabled)
                        Text(page.intro)
                            .font(.system(size: 14))
                            .foregroundStyle(theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(page.kind == .pricing ? .center : .leading)
                            .textSelection(.enabled)
                        if page.kind == .faq, let contactRoute = page.links.first(where: { $0.title == "Ask a different question" })?.route {
                            ActionButton(title: "Ask a different question", icon: "arrow.right") { open(contactRoute) }
                                .padding(.top, 4)
                        }
                        if page.kind == .faq { faqControls }
                        if page.kind == .scannerSolution || page.kind == .monitoringSolution {
                            solutionActions
                                .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: page.kind == .pricing ? 760 : .infinity)
                    .frame(maxWidth: .infinity, alignment: page.kind == .pricing ? .center : .leading)
                    if page.kind == .cookieSettings { cookieSettingsControls }
                }
            }

            if page.kind == .home {
                PublicExposureActivityNativePanel(viewModel: homeActivityViewModel)
                homeContent
            } else if page.kind == .faq {
                faqContent
            } else if page.kind == .reservedUsernames {
                reservedUsernameContent
            } else if page.kind == .pricing {
                pricingContent
            } else if page.kind == .scannerSolution || page.kind == .monitoringSolution {
                solutionContent
            } else {
                ForEach(page.sections) { section in
                    NativeGroupPanel(title: section.title, subtitle: "", fillsAvailableWidth: page.kind == .terms || page.kind == .cookieSettings) {
                        ForEach(Array(section.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                            Text(paragraph)
                                .font(.system(size: 12))
                                .foregroundStyle(theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        if !section.bullets.isEmpty {
                            VStack(alignment: .leading, spacing: 7) {
                                ForEach(section.bullets, id: \.self) { bullet in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "circle.fill")
                                            .font(.system(size: 4))
                                            .foregroundStyle(theme.accent)
                                            .padding(.top, 6)
                                        Text(bullet)
                                            .font(.system(size: 12))
                                            .foregroundStyle(theme.textSecondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if !page.links.isEmpty && page.kind != .home && page.kind != .faq && page.kind != .scannerSolution && page.kind != .monitoringSolution {
                NativeGroupPanel(title: page.kind == .home ? "Explore Hanasand" : "Related", subtitle: "") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), alignment: .leading)], alignment: .leading, spacing: 8) {
                        ForEach(page.links) { link in
                            Button { open(link.route) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(LocalizedStringKey(link.title)).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.text)
                                    if !link.detail.isEmpty {
                                        Text(link.detail).font(.system(size: 10)).foregroundStyle(theme.textTertiary)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                                .padding(9)
                                .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens the native \(link.title) page")
                        }
                    }
                }
            }
        }
    }

    private var contactContent: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 18) {
                contactIntroduction
                    .frame(minWidth: 210, maxWidth: 330, alignment: .topLeading)
                contactFormPanel
                    .frame(minWidth: 360, maxWidth: .infinity, alignment: .topLeading)
            }
            VStack(alignment: .leading, spacing: 14) {
                contactIntroduction
                contactFormPanel
            }
        }
        .frame(maxWidth: 1100, alignment: .leading)
    }

    private var contactIntroduction: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(LocalizedStringKey(page.title))
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Text(page.intro)
                .font(.system(size: 14))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let emailLink = page.links.first(where: { $0.route.hasPrefix("mailto:") }) {
                Button { open(emailLink.route) } label: {
                    Label(emailLink.title.replacingOccurrences(of: "Email ", with: ""), systemImage: "envelope")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var contactFormPanel: some View {
        NativeGroupPanel(title: page.eyebrow, subtitle: "") {
            contactForm
        }
    }

    private var aboutContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 400), alignment: .top)], alignment: .leading, spacing: 14) {
                aboutCompanyPanel
                aboutFocusPanel
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), alignment: .top)], alignment: .leading, spacing: 14) {
                aboutPrinciplePanels
            }
        }
    }

    private var aboutCompanyPanel: some View {
        NativeGroupPanel(title: page.eyebrow, subtitle: "", fillsAvailableWidth: true) {
            Text(LocalizedStringKey(page.title))
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Text(page.intro)
                .font(.system(size: 14))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { aboutLinks }
                VStack(alignment: .leading, spacing: 8) { aboutLinks }
            }
        }
    }

    private var aboutFocusPanel: some View {
        let focus = page.sections.first
        return NativeGroupPanel(title: focus?.title ?? "Current product focus", subtitle: "", fillsAvailableWidth: true) {
            if let focus {
                ForEach(focus.paragraphs, id: \.self) { paragraph in
                    Text(paragraph)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(focus.bullets, id: \.self) { bullet in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.green)
                            .padding(.top, 2)
                        Text(bullet)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    @ViewBuilder private var aboutLinks: some View {
        ForEach(Array(page.links.enumerated()), id: \.element.id) { index, link in
            let isPrimary = index == 0
            Button { open(link.route) } label: {
                HStack(spacing: 7) {
                    Text(LocalizedStringKey(link.title)).font(.system(size: 12, weight: .semibold))
                    if link.route == "/ti" { Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold)) }
                }
                .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                .padding(.horizontal, 12)
                .foregroundStyle(isPrimary ? theme.background : theme.text)
                .background(isPrimary ? theme.text : theme.cardRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(isPrimary ? Color.clear : theme.divider, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the native \(link.title) page")
        }
    }

    @ViewBuilder private var aboutPrinciplePanels: some View {
        ForEach(Array(page.sections.dropFirst())) { section in
            NativeGroupPanel(title: section.title, subtitle: "", fillsAvailableWidth: true) {
                let symbol = section.title.hasPrefix("Direct") ? "dot.radiowaves.left.and.right"
                    : section.title.hasPrefix("Clean") ? "point.3.connected.trianglepath.dotted"
                    : "checkmark.shield"
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.accent)
                ForEach(section.paragraphs, id: \.self) { paragraph in
                    Text(paragraph)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var homeSearch: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                searchField
                searchButton
            }
            VStack(alignment: .leading, spacing: 8) {
                searchField
                searchButton
            }
        }
    }

    private var homeHero: some View {
        ZStack(alignment: .leading) {
            if let image = homeHeroImage {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 460)
                    .clipped()
            } else {
                Rectangle().fill(Color.black)
            }
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.82), location: 0),
                    .init(color: .black.opacity(0.62), location: 0.48),
                    .init(color: .black.opacity(0.12), location: 1),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            VStack(alignment: .leading, spacing: 22) {
                ActionButton(title: "Start monitoring", icon: "arrow.right") { open("/organizations") }
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Know what’s exposed")
                        Text("before it’s too late.")
                            .foregroundStyle(.white.opacity(0.7))
                    }
                        .font(.system(size: 42, weight: .medium))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Text(page.intro)
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: 650, alignment: .leading)
                homeSearch
                    .frame(maxWidth: 620, alignment: .leading)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 48)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 460)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(theme.divider.opacity(0.8), lineWidth: 1)
        )
    }

    private var homeHeroImage: NSImage? {
        guard let url = Bundle.module.url(forResource: "lantern-hero", withExtension: "webp") else { return nil }
        return NSImage(contentsOf: url)
    }

    private var homeContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            homeConsoleSection
            homeFAQSection
            homeSolutionsSection
        }
    }

    private var homeConsoleSection: some View {
        ViewThatFits(in: .horizontal) {
            WebsiteWeightedColumns {
                homeConsoleIntro
                homeConsoleActions
            }
            VStack(alignment: .leading, spacing: 14) {
                homeConsoleIntro
                homeConsoleActions
            }
        }
    }

    private var homeConsoleIntro: some View {
        NativeGroupPanel(title: "Console", subtitle: "", fillsAvailableWidth: true) {
            Text("Get started.")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Button { open("/dashboard") } label: {
                Label("Go to dashboard", systemImage: "arrow.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            .buttonStyle(.plain)
        }
    }

    private var homeConsoleActions: some View {
        NativeGroupPanel(title: "Console actions", subtitle: "", fillsAvailableWidth: true) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 4) {
                ForEach(page.links) { link in
                    homeActionButton(link)
                }
            }
        }
    }

    private func homeActionButton(_ link: NativePublicInfoLink) -> some View {
        Button { open(link.route) } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(LocalizedStringKey(link.title))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.text)
                    Text(link.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .padding(.horizontal, 8)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.divider).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var homeFAQSection: some View {
        ViewThatFits(in: .horizontal) {
            WebsiteWeightedColumns {
                VStack(alignment: .leading, spacing: 6) {
                    Text("FAQ").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accent)
                    Text("A few useful answers.")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                homeFAQList
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("A few useful answers.")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(theme.text)
                homeFAQList
            }
        }
    }

    private var homeFAQList: some View {
        NativeGroupPanel(title: "Frequently asked questions", subtitle: "", fillsAvailableWidth: true) {
            ForEach(Array(NativePublicInfoPage.faqItems.prefix(3))) { item in
                DisclosureGroup {
                    Text(item.answer)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                } label: {
                    Text(item.question)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.text)
                }
                .padding(.vertical, 6)
                if item.id != NativePublicInfoPage.faqItems.prefix(3).last?.id {
                    Divider().overlay(theme.divider)
                }
            }
            DisclosureGroup("More questions") {
                ForEach(Array(NativePublicInfoPage.faqItems.dropFirst(3).prefix(7))) { item in
                    DisclosureGroup(item.question) {
                        Text(item.answer)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 5)
                }
                Button { open("/faq") } label: {
                    Label("Read all FAQs", systemImage: "arrow.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
            .font(.system(size: 12, weight: .semibold))
        }
    }

    private var homeSolutionsSection: some View {
        NativeGroupPanel(title: "Solutions", subtitle: "Tools for the next step") {
            Text("Tools for the next step.")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(theme.text)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                ForEach(NativePublicInfoPage.homeSolutions) { link in
                    Button { open(link.route) } label: {
                        HStack {
                            Text(LocalizedStringKey(link.title)).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.text)
                            Spacer(minLength: 8)
                            Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accent)
                        }
                        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                        .padding(.horizontal, 4)
                        .overlay(alignment: .bottom) { Rectangle().fill(theme.divider).frame(height: 1) }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Button { open("/dashboard") } label: {
                Label("Go to dashboard", systemImage: "arrow.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            .buttonStyle(.plain)
        }
    }

    private var searchField: some View {
        TextField("Search a company, vendor, or domain", text: $search)
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 240, maxWidth: .infinity)
            .onSubmit { submitSearch() }
    }

    private var searchButton: some View {
        ActionButton(title: "Search", icon: "magnifyingglass") { submitSearch() }
    }

    private var faqControls: some View {
        TextField("Search questions", text: $search)
            .textFieldStyle(.roundedBorder)
            .onChange(of: search) { _, _ in
                if !filteredFAQs.contains(where: { $0.question == expandedFAQQuestion }) {
                    expandedFAQQuestion = filteredFAQs.first?.question
                }
            }
    }

    private var faqContent: some View {
        NativeGroupPanel(title: "Frequently asked questions", subtitle: "\(filteredFAQs.count) answers", fillsAvailableWidth: true) {
            if filteredFAQs.isEmpty {
                NativeEmptyState(title: "No matching answers", message: "Try a different search or category.")
            } else {
                ViewThatFits(in: .horizontal) {
                    WebsiteWeightedColumns(
                        leadingFraction: 0.22,
                        spacing: 24,
                        minimumLeadingWidth: 184,
                        minimumTrailingWidth: 380
                    ) {
                        faqCategoryNavigation
                        faqGroupedQuestions
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 16) {
                        faqCompactCategoryPicker
                        faqGroupedQuestions
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var faqCategoryNavigation: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(faqCategories, id: \.self) { category in
                faqCategoryButton(category)
            }
        }
    }

    private var faqCompactCategoryPicker: some View {
        ViewThatFits(in: .horizontal) {
            Picker("Category", selection: faqCategorySelection) {
                ForEach(faqCategories, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Category", selection: faqCategorySelection) {
                ForEach(faqCategories, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
        }
    }

    private var faqCategorySelection: Binding<String> {
        Binding(
            get: { selectedFAQCategory },
            set: { selectFAQCategory($0) }
        )
    }

    private func faqCategoryButton(_ category: String) -> some View {
        Button {
            selectFAQCategory(category)
        } label: {
            Text(category)
                .font(.system(size: 13, weight: selectedFAQCategory == category ? .semibold : .medium))
                .foregroundStyle(selectedFAQCategory == category ? theme.text : theme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                .padding(.horizontal, 10)
                .background(selectedFAQCategory == category ? theme.cardRaised : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selectedFAQCategory == category ? .isSelected : [])
    }

    private var faqGroupedQuestions: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(faqGroups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.category)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(theme.text)
                        .padding(.bottom, 4)
                    ForEach(group.items) { item in
                        faqQuestion(item)
                        if item.id != group.items.last?.id {
                            Divider().overlay(theme.divider)
                        }
                    }
                }
            }
        }
    }

    private func faqQuestion(_ item: NativePublicInfoFAQ) -> some View {
        DisclosureGroup(
            isExpanded: Binding(
                get: { expandedFAQQuestion == item.question },
                set: { isExpanded in expandedFAQQuestion = isExpanded ? item.question : nil }
            )
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text(item.answer)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    Text("Was this useful?")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                    faqFeedbackButton("Yes", vote: .yes, question: item.question, icon: "hand.thumbsup")
                    faqFeedbackButton("No", vote: .no, question: item.question, icon: "hand.thumbsdown")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(theme.cardRaised, in: Capsule())
            }
        } label: {
            Text(item.question)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 5)
        .accessibilityIdentifier("faq-question-\(item.id)")
    }

    private func selectFAQCategory(_ category: String) {
        selectedFAQCategory = category
        expandedFAQQuestion = NativePublicInfoPage.faqItems.first { item in
            (category == "All" || item.category == category)
                && (search.isEmpty || "\(item.question) \(item.answer)".localizedCaseInsensitiveContains(search))
        }?.question
    }

    private func faqFeedbackButton(
        _ title: String,
        vote: NativeFAQFeedbackVote,
        question: String,
        icon: String
    ) -> some View {
        let isSelected = faqFeedback[question] == vote
        return Button {
            faqFeedback[question] = vote
            NativeFAQFeedbackStore.save(vote, for: question)
        } label: {
            Label(title, systemImage: isSelected ? "checkmark" : icon)
                .font(.system(size: 10, weight: .semibold))
        }
        .buttonStyle(.bordered)
        .tint(isSelected ? theme.accent : theme.textSecondary)
        .accessibilityLabel("\(title), was this answer useful")
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(isSelected ? "Your \(title.lowercased()) vote is saved on this Mac." : "Save a \(title.lowercased()) vote on this Mac.")
    }

    private var reservedUsernameContent: some View {
        NativeGroupPanel(title: "Protected usernames", subtitle: "\(NativePublicInfoPage.reservedNames.count) exact names, plus lookalike patterns") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 7) {
                ForEach(NativePublicInfoPage.reservedNames, id: \.self) { username in
                    Text(username)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var pricingContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            NativePricingCardsLayout {
                ForEach(NativePublicInfoPage.plans) { plan in
                    pricingPlanCard(plan)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NativeContainerHostPlansPanel(onNavigate: onNavigate)
            if !model.settings.impersonationToken.isEmpty {
                NativeNotice(message: AccountSubscriptionClientError.impersonationUnsupported.localizedDescription)
            }
            if !planCheckout.status.isEmpty {
                NativeNotice(message: planCheckout.status)
            }
            Text("Secure checkout is handled by Stripe.")
                .font(.system(size: 10)).foregroundStyle(theme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func pricingPlanCard(_ plan: NativePublicInfoPlan) -> some View {
        NativeGroupPanel(title: plan.name, subtitle: plan.quota, fillsAvailableWidth: true) {
            Text(plan.summary).font(.system(size: 12)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            Text("\(plan.priceNok) NOK / month").font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.accent)
            ForEach(plan.features, id: \.self) { feature in
                Label(feature, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11)).foregroundStyle(theme.textSecondary)
            }
            ActionButton(
                title: planCheckout.openingPlanID == plan.checkoutPlanID ? "Opening…" : (model.hasHanasandAuth ? "Buy now" : "Sign in to buy"),
                icon: model.hasHanasandAuth ? "creditcard" : "person.crop.circle",
                expands: true
            ) {
                planCheckout.buy(planID: plan.checkoutPlanID, model: model, source: "Pricing")
            }
            .disabled(planCheckout.openingPlanID != nil || !model.settings.impersonationToken.isEmpty)
        }
    }

    @ViewBuilder private var solutionActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { solutionActionButtons }
            VStack(alignment: .leading, spacing: 8) { solutionActionButtons }
        }
    }

    @ViewBuilder private var solutionActionButtons: some View {
        ForEach(page.links) { link in
            ActionButton(title: link.title, icon: "arrow.right") { open(link.route) }
        }
    }

    private var solutionContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 220), alignment: .top), count: 3), alignment: .leading, spacing: 14) {
                ForEach(Array(page.sections.prefix(3))) { section in
                    NativeGroupPanel(title: section.title, subtitle: "", fillsAvailableWidth: true) {
                        ForEach(section.paragraphs, id: \.self) { paragraph in
                            Text(paragraph)
                                .font(.system(size: 12))
                                .foregroundStyle(theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            if page.kind == .monitoringSolution {
                monitoringDetails
            }
        }
    }

    private var monitoringDetails: some View {
        let event = page.sections.first(where: { $0.title == "Send an event" })
        return HStack(alignment: .top, spacing: 14) {
            sendEventPanel(event).frame(maxWidth: .infinity, alignment: .topLeading)
            monitoringScopePanel.frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func sendEventPanel(_ section: NativePublicInfoSection?) -> some View {
        NativeGroupPanel(title: "Send an event", subtitle: "", fillsAvailableWidth: true) {
            if let sample = section?.paragraphs.first {
                Text(sample)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    private var monitoringScopePanel: some View {
        NativeGroupPanel(title: "Security Monitoring scope", subtitle: "", fillsAvailableWidth: true) {
            Text("A working MDR starting point, not a generic log dump.")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Text("Security Monitoring is built on the existing Hanasand organization, API-key, tenant, and analyst process. The API keeps one stable endpoint while vendor adapters and broader rule families feed the same event model.")
                .font(.system(size: 12))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(["Suspicious login findings", "Impossible-travel evidence", "Organization-specific raw and normalized events", "Extensible path for Sigma and Hanasand rules"], id: \.self) { item in
                Label(item, systemImage: "circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.textSecondary)
            }
        }
    }

    private var cookieSettingsControls: some View {
        let snapshot = cookieSettings ?? NativeCookieSettingsPolicy.snapshot(
            defaults: cookieSettingsDefaults,
            sessionToken: model.authTokenForRequests,
            impersonationToken: model.settings.impersonationToken
        )
        return VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    cookieConsentPanel(snapshot).frame(maxWidth: .infinity, alignment: .topLeading)
                    cookieAccountTokensPanel(snapshot).frame(maxWidth: .infinity, alignment: .topLeading)
                }
                VStack(alignment: .leading, spacing: 12) {
                    cookieConsentPanel(snapshot)
                    cookieAccountTokensPanel(snapshot)
                }
            }
            NativeGroupPanel(title: "Local Hanasand drafts", subtitle: "Saved only on this Mac") {
                Text("This removes allowlisted local IDE drafts from this Mac. Notes drafts are preserved and managed from the Notes route.")
                    .font(.system(size: 12)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                if snapshot.storedDraftKinds.isEmpty {
                    NativeEmptyState(title: "No local IDE drafts found", message: "No allowlisted IDE draft data is stored.")
                } else {
                    ForEach(snapshot.storedDraftKinds) { kind in
                        Label(kind.title, systemImage: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    }
                }
                NativeNotice(message: "Notes drafts are preserved. Manage them from the Notes route.", title: "Notes drafts are not cleared here", tone: .info)
                if !draftClearMessage.isEmpty { NativeNotice(message: draftClearMessage, tone: .success) }
                if model.pendingIDEEdit != nil {
                    NativeNotice(message: "Finish or discard the pending IDE edit before clearing local drafts.", title: "Draft clearing paused", tone: .info)
                } else if model.articleMutationSafety.isBlocked {
                    NativeNotice(message: "Resolve the pending safety review before clearing local drafts.", title: "Draft clearing paused", tone: .info)
                } else if !model.settings.impersonationToken.isEmpty || !model.settings.impersonatingUserID.isEmpty {
                    NativeNotice(message: "Return to your own account before clearing account-scoped drafts.", title: "Draft clearing paused", tone: .info)
                }
                ActionButton(title: "Clear local drafts", icon: "trash", tone: .danger) {
                    confirmClearLocalDrafts = true
                }
                .disabled(!snapshot.storedDraftKinds.contains(.ide) || !mayClearLocalDrafts)
            }
        }
    }

    private func cookieConsentPanel(_ snapshot: NativeCookieSettingsSnapshot) -> some View {
        NativeGroupPanel(title: "Consent", subtitle: snapshot.consent.title, fillsAvailableWidth: true) {
            Text("Required account and security functions remain enabled. Optional measurement consent applies to this Desktop app.")
                .font(.system(size: 12)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            Text(consentUpdatedLabel(snapshot.consentUpdatedAt))
                .font(.system(size: 11, weight: .medium)).foregroundStyle(theme.textTertiary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { consentActions }
                VStack(alignment: .leading, spacing: 8) { consentActions }
            }
            if !consentMessage.isEmpty { NativeNotice(message: consentMessage, tone: .success) }
        }
    }

    private func cookieAccountTokensPanel(_ snapshot: NativeCookieSettingsSnapshot) -> some View {
        NativeGroupPanel(title: "Account tokens", subtitle: "Presence only · token values are never shown", fillsAvailableWidth: true) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    presenceCard(title: "Session token", present: snapshot.hasSessionToken, icon: "key")
                    presenceCard(title: "Impersonation token", present: snapshot.hasImpersonationToken, icon: "person.crop.circle.badge.checkmark")
                }
                VStack(spacing: 8) {
                    presenceCard(title: "Session token", present: snapshot.hasSessionToken, icon: "key")
                    presenceCard(title: "Impersonation token", present: snapshot.hasImpersonationToken, icon: "person.crop.circle.badge.checkmark")
                }
            }
            ActionButton(title: "Open native sign out", icon: "rectangle.portrait.and.arrow.right") {
                model.openNativeDashboard(path: "/logout", label: "Sign out")
            }
        }
    }

    @ViewBuilder private var consentActions: some View {
        ActionButton(title: "Allow optional", icon: "checkmark.circle") { updateConsent(.optional) }
        ActionButton(title: "Essential only", icon: "lock.shield") { updateConsent(.essential) }
        ActionButton(title: "Reset choice", icon: "arrow.counterclockwise") { updateConsent(.unset) }
    }

    private var mayClearLocalDrafts: Bool {
        model.selectedSection != .ide
            && model.pendingIDEEdit == nil
            && !model.articleMutationSafety.isBlocked
            && model.settings.impersonationToken.isEmpty
            && model.settings.impersonatingUserID.isEmpty
    }

    private func presenceCard(title: String, present: Bool, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(present ? theme.accent : theme.textTertiary)
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalizedStringKey(title)).font(.system(size: 10, weight: .medium)).foregroundStyle(theme.textSecondary)
                Text(LocalizedStringKey(present ? "Present" : "Not present")).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.text)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func updateConsent(_ choice: NativeCookieSettingsSnapshot.Consent) {
        NativeCookieSettingsPolicy.saveConsent(choice)
        refreshCookieSettings()
        consentMessage = choice == .unset ? "Consent choice reset." : "Consent choice saved."
    }

    private func consentUpdatedLabel(_ date: Date?) -> String {
        guard let date else { return "No consent choice has been saved." }
        return "Updated \(ISO8601DateFormatter().string(from: date))"
    }

    private func refreshCookieSettings() {
        cookieSettings = NativeCookieSettingsPolicy.snapshot(
            defaults: cookieSettingsDefaults,
            sessionToken: model.authTokenForRequests,
            impersonationToken: model.settings.impersonationToken
        )
    }

    private func clearLocalDrafts() {
        guard mayClearLocalDrafts else { return }
        let cleared = NativeCookieSettingsPolicy.clearSafeDrafts(
            mayClearIDE: mayClearLocalDrafts
        )
        draftClearMessage = cleared.isEmpty ? "No IDE drafts were cleared." : "Cleared local IDE drafts."
        refreshCookieSettings()
    }

    private var contactForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            contactField("Name", text: $contactName)
            contactField("Email", text: $contactEmail)
            contactField("Company or team (optional)", text: $contactCompany)
            contactField("Subject", text: $contactSubject)
            VStack(alignment: .leading, spacing: 4) {
                Text("Message").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                TextEditor(text: $contactMessage)
                    .frame(minHeight: 130)
                    .padding(5)
                    .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            if !contactError.isEmpty { NativeNotice(message: contactError) }
            if !contactStatus.isEmpty {
                NativeNotice(message: contactStatus + (contactTicket.isEmpty ? "" : " Ticket \(contactTicket)."), tone: .success)
            }
            ActionButton(title: isSubmitting ? "Sending…" : "Send request", icon: isSubmitting ? "hourglass" : "paperplane") {
                Task { await submitContactRequest() }
            }
            .disabled(isSubmitting || !contactFormIsValid)
        }
    }

    private var contactFormIsValid: Bool {
        let emailParts = contactEmail.split(separator: "@")
        return !contactName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && emailParts.count == 2 && emailParts[1].contains(".")
            && contactSubject.trimmingCharacters(in: .whitespacesAndNewlines).count >= 5
            && contactMessage.trimmingCharacters(in: .whitespacesAndNewlines).count >= 20
    }

    private func contactField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(title)).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
            TextField(LocalizedStringKey(title), text: text).textFieldStyle(.roundedBorder)
        }
    }

    @MainActor private func submitContactRequest() async {
        guard contactFormIsValid, !isSubmitting, !model.isVisualFixture else { return }
        isSubmitting = true
        contactError = ""
        contactStatus = ""
        defer { isSubmitting = false }
        do {
            let client = try NativePublicInfoClient(apiBaseURL: model.settings.apiBaseURL.normalizedBaseURL.absoluteString)
            let response = try await client.submit(NativePublicContactRequest(
                name: contactName.trimmingCharacters(in: .whitespacesAndNewlines),
                email: contactEmail.trimmingCharacters(in: .whitespacesAndNewlines),
                company: contactCompany.trimmingCharacters(in: .whitespacesAndNewlines),
                subject: contactSubject.trimmingCharacters(in: .whitespacesAndNewlines),
                message: contactMessage.trimmingCharacters(in: .whitespacesAndNewlines),
                source: page.route
            ))
            contactTicket = response.ticketID ?? "received"
            contactStatus = response.nextStep ?? "We received your request and will reply by email."
        } catch {
            contactError = (error as? LocalizedError)?.errorDescription ?? "Unable to send the request right now."
        }
    }

    private func submitSearch() {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        var components = URLComponents()
        components.path = "/ti"
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        open(components.string ?? "/ti")
    }

    private func open(_ route: String) {
        if route.hasPrefix("mailto:"), let url = URL(string: route) {
            NSWorkspace.shared.open(url)
        } else {
            onNavigate(route)
        }
    }
}

private struct NativePricingCardsLayout: Layout {
    var spacing: CGFloat = 12
    var fourColumnBreakpoint: CGFloat = 1100

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? fourColumnBreakpoint
        let columns = width >= fourColumnBreakpoint ? 4 : 2
        let cardWidth = max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let rowHeights = rowHeights(for: subviews, cardWidth: cardWidth, columns: columns)
        let height = rowHeights.reduce(0, +) + spacing * CGFloat(max(0, rowHeights.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = bounds.width >= fourColumnBreakpoint ? 4 : 2
        let cardWidth = max(0, (bounds.width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let rowHeights = rowHeights(for: subviews, cardWidth: cardWidth, columns: columns)
        var rowY = bounds.minY

        for row in rowHeights.indices {
            let rowStart = row * columns
            let rowEnd = min(rowStart + columns, subviews.count)
            for index in rowStart..<rowEnd {
                let column = index - rowStart
                subviews[index].place(
                    at: CGPoint(x: bounds.minX + CGFloat(column) * (cardWidth + spacing), y: rowY),
                    proposal: ProposedViewSize(width: cardWidth, height: rowHeights[row])
                )
            }
            rowY += rowHeights[row] + spacing
        }
    }

    private func rowHeights(for subviews: Subviews, cardWidth: CGFloat, columns: Int) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: columns).map { start in
            let end = min(start + columns, subviews.count)
            return (start..<end).map { index in
                subviews[index].sizeThatFits(ProposedViewSize(width: cardWidth, height: nil)).height
            }.max() ?? 0
        }
    }
}
