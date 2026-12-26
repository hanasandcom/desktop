import SwiftUI

struct TrafficRecentNativePanel: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.locale) var locale
    @Environment(\.desktopTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @State private var domains: [String] = []
    @State private var selectedDomain = ""
    @State private var records: [TrafficRecentRecord] = []
    @State private var total = 0
    @State private var page = 1
    @State private var query = ""
    @State private var selectedMethod = "All methods"
    @State private var statusPrefix = "All statuses"
    @State private var expandedRecordID: String?
    @State private var status = "Recent traffic has not been loaded."
    @State private var lastUpdatedAt: Date?
    @State private var isLoading = false
    @State private var requestGeneration = UUID()

    init(initialRecords: [TrafficRecentRecord] = []) {
        _records = State(initialValue: initialRecords)
        _total = State(initialValue: initialRecords.count)
        _domains = State(initialValue: Array(Set(initialRecords.map(\.domain))).sorted())
    }

    private var scope: [String] { [model.infrastructureIdentity, model.settings.impersonatingUserID] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 10) {
                    SearchFieldRow(placeholder: "Search domain, path, or user agent", text: $query)
                    refreshButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    SearchFieldRow(placeholder: "Search domain, path, or user agent", text: $query)
                    HStack { Spacer(minLength: 0); refreshButton }
                }
            }

            ViewThatFits(in: .horizontal) {
                filterControls
                stackedFilterControls
            }
            .help("Search, method, and status filters apply to this loaded page only. Domain filtering is applied by the Traffic API.")

            if status.hasPrefix("Could not") {
                Text(status).font(.callout).foregroundStyle(theme.danger).textSelection(.enabled)
            }
            if isLoading && records.isEmpty {
                ProgressView().controlSize(.small)
            } else if filteredRecords.isEmpty {
                if !records.isEmpty || !status.hasPrefix("Could not") {
                    Text(locale.desktopText(records.isEmpty ? "No traffic records loaded" : "No matching requests"))
                        .foregroundStyle(theme.textSecondary)
                }
            } else {
                LazyVStack(alignment: .leading, spacing: 9) {
                    ForEach(filteredRecords) { record in
                        recordRow(record)
                    }
                }
            }

            if page > 1 || TrafficRecentClient.lastPage(total: total) > 1 {
                ViewThatFits(in: .horizontal) {
                    paginationControls
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Page \(page) · \(total.formatted()) retained requests")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.textSecondary)
                        HStack { Spacer(minLength: 0); previousPageButton; nextPageButton }
                    }
                }
            }

        }
        .task(id: scenePhase == .active ? scope + [selectedDomain] : nil) {
            guard scenePhase == .active, !Task.isCancelled else { return }
            if page == 1 { await load() }
            await refreshWhileVisible()
        }
        .onChange(of: scope) { _, _ in
            requestGeneration = UUID()
            isLoading = false
            domains = []
            selectedDomain = ""
            resetPage()
        }
        .onAppear {
            if selectedDomain.isEmpty, let initial = model.selectedNativeDashboardQuery["domain"], !initial.isEmpty {
                selectedDomain = initial
            }
        }
        .onChange(of: selectedDomain) { _, _ in resetPage() }
        .onDisappear { requestGeneration = UUID(); isLoading = false }
    }

    private var refreshButton: some View {
        Button {
            Task { await load() }
        } label: {
            Label(LocalizedStringKey(isLoading ? "Loading" : "Refresh"), systemImage: "arrow.clockwise")
        }
        .labelStyle(.iconOnly)
        .help(refreshStatus)
        .buttonStyle(.bordered)
        .disabled(isLoading)
    }

    private var paginationControls: some View {
        HStack {
            Text("Page \(page) · \(total.formatted()) retained requests")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.textSecondary)
            Spacer(minLength: 12)
            previousPageButton
            nextPageButton
        }
    }

    private var previousPageButton: some View {
        Button("Previous") {
            guard page > 1 else { return }
            Task { await loadRecordsOnly(requestedPage: page - 1) }
        }
        .disabled(page <= 1 || isLoading)
    }

    private var nextPageButton: some View {
        Button("Next") {
            guard page < TrafficRecentClient.lastPage(total: total) else { return }
            Task { await loadRecordsOnly(requestedPage: page + 1) }
        }
        .disabled(page >= TrafficRecentClient.lastPage(total: total) || isLoading)
    }

    @ViewBuilder
    private var filterControls: some View {
        HStack(spacing: 8) {
            domainPicker
            methodPicker
            statusPicker
        }
        .pickerStyle(.menu)
    }

    @ViewBuilder
    private var stackedFilterControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            domainPicker.frame(maxWidth: .infinity, alignment: .leading)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 8)], alignment: .leading, spacing: 8) {
                methodPicker
                statusPicker
            }
        }
        .pickerStyle(.menu)
    }

    private var domainPicker: some View {
        Picker(locale.desktopText("Domain"), selection: $selectedDomain) {
            Text(locale.desktopText("All domains")).tag("")
            ForEach(domains, id: \.self) { Text($0).tag($0) }
        }
        .frame(minWidth: 190, maxWidth: 330)
    }

    private var methodPicker: some View {
        Picker(locale.desktopText("Method"), selection: $selectedMethod) {
            ForEach(methodOptions, id: \.self) { Text($0 == "All methods" ? locale.desktopText($0) : $0).tag($0) }
        }
        .frame(minWidth: 200, maxWidth: 260)
    }

    private var statusPicker: some View {
        Picker(locale.desktopText("Status"), selection: $statusPrefix) {
            ForEach(statusOptions, id: \.self) { Text($0 == "All statuses" ? locale.desktopText($0) : $0).tag($0) }
        }
        .frame(minWidth: 200, maxWidth: 260)
    }

    private var methodOptions: [String] {
        ["All methods"] + Array(Set(records.map(\.method))).sorted()
    }

    private var statusOptions: [String] { ["All statuses", "2xx", "3xx", "4xx", "5xx"] }

    private var filteredRecords: [TrafficRecentRecord] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return records.filter { record in
            let matchesMethod = selectedMethod == "All methods" || record.method == selectedMethod
            let matchesStatus = statusPrefix == "All statuses" || String(record.status).hasPrefix(String(statusPrefix.prefix(1)))
            let matchesQuery = needle.isEmpty || "\(record.domain) \(record.path) \(record.userAgent)".lowercased().contains(needle)
            return matchesMethod && matchesStatus && matchesQuery
        }
    }

    @ViewBuilder
    private func recordRow(_ record: TrafficRecentRecord) -> some View {
        let expanded = expandedRecordID == record.id
        VStack(alignment: .leading, spacing: 9) {
            Button {
                expandedRecordID = expanded ? nil : record.id
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Text(record.status == 0 ? "Unknown" : "\(record.status)")
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .foregroundStyle(record.status >= 500 ? theme.danger : theme.text)
                        .frame(width: 46, height: 34)
                        .background(theme.cardRaised)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(record.method)  \(record.domain)\(record.path)")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.text)
                            .lineLimit(expanded ? 3 : 1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(record.requestTime, specifier: "%.1f") ms · \(record.timestamp.formatted(date: .abbreviated, time: .standard)) · \(record.countryISO ?? locale.desktopText("Location unknown"))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .foregroundStyle(theme.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 5) {
                    detailLine("Request ID", record.id)
                    detailLine("User agent", record.userAgent.isEmpty ? "Not recorded" : record.userAgent)
                    detailLine("Referrer", record.referer.isEmpty ? "Not recorded" : record.referer)
                }
                .padding(.leading, 58)
            }
        }
        .padding(12)
        .background(theme.card)
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(theme.divider, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private func detailLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(LocalizedStringKey(title)).foregroundStyle(theme.textTertiary).frame(width: 80, alignment: .leading)
            Text(value).foregroundStyle(theme.textSecondary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 11, weight: .medium))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func resetPage() {
        page = 1
        records = []
        expandedRecordID = nil
        total = 0
        lastUpdatedAt = nil
        status = ""
    }

    private func apply(_ result: TrafficRecentPage, page requestedPage: Int) {
        page = requestedPage
        records = result.result
        total = result.total
        if !records.contains(where: { $0.id == expandedRecordID }) { expandedRecordID = nil }
    }

    @MainActor
    private func load() async {
        let key = scope + [selectedDomain]
        let generation = UUID()
        requestGeneration = generation
        isLoading = true
        defer { if requestGeneration == generation { isLoading = false } }
        async let loadedDomains = capture { try await fetchDomains() }
        async let loadedPage = capture { try await fetchRecords(page: page) }
        let (domainResult, pageResult) = await (loadedDomains, loadedPage)
        guard !Task.isCancelled, key == scope + [selectedDomain], requestGeneration == generation else { return }

        var failures: [String] = []
        if case let .success(value) = domainResult { domains = value }
        else if case let .failure(error) = domainResult { failures.append("Domains: \(error.localizedDescription)") }
        if case let .success(value) = pageResult {
            apply(value, page: page)
        } else if case let .failure(error) = pageResult {
            failures.append("Requests: \(error.localizedDescription)")
        }
        if failures.isEmpty {
            lastUpdatedAt = .now
            status = "Loaded \(records.count) recent requests."
        } else {
            status = "Could not refresh recent traffic: " + failures.joined(separator: " · ")
        }
    }

    @MainActor
    private func loadRecordsOnly(requestedPage: Int = 1) async {
        let key = scope + [selectedDomain]
        let generation = UUID()
        requestGeneration = generation
        isLoading = true
        defer { if requestGeneration == generation { isLoading = false } }
        do {
            let result = try await fetchRecords(page: requestedPage)
            guard !Task.isCancelled, key == scope + [selectedDomain], requestGeneration == generation else { return }
            apply(result, page: requestedPage)
            lastUpdatedAt = .now
            status = "Loaded \(records.count) recent requests."
        } catch {
            guard !Task.isCancelled, key == scope + [selectedDomain], requestGeneration == generation else { return }
            status = "Could not load recent traffic: \(error.localizedDescription)"
        }
    }

    private func fetchDomains() async throws -> [String] {
        let url = try TrafficRecentClient.domainsURL(apiBaseURL: apiBaseURL)
        let request = try TrafficRecentClient.request(url: url, userID: model.userIDForRequests, authToken: model.authTokenForRequests, impersonationToken: model.settings.impersonationToken)
        return try TrafficRecentClient.decodeDomains(await TrafficRecentClient.fetch(request))
    }

    private func fetchRecords(page: Int) async throws -> TrafficRecentPage {
        let url = try TrafficRecentClient.recordsURL(apiBaseURL: apiBaseURL, domain: selectedDomain, page: page)
        let request = try TrafficRecentClient.request(url: url, userID: model.userIDForRequests, authToken: model.authTokenForRequests, impersonationToken: model.settings.impersonationToken)
        return try TrafficRecentClient.decodePage(await TrafficRecentClient.fetch(request))
    }

    private func capture<T>(_ operation: () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await operation()) }
        catch { return .failure(error) }
    }

    private var apiBaseURL: URL {
        model.settings.apiBaseURL.normalizedBaseURL
    }

    private var refreshStatus: String {
        guard let lastUpdatedAt else { return "Updates automatically every 30 seconds while viewing page 1." }
        let updatedTime = lastUpdatedAt.formatted(date: .omitted, time: .standard)
        return "Updated \(updatedTime) · Auto-refreshes every 30 seconds on page 1."
    }

    @MainActor
    private func refreshWhileVisible() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(TrafficRecentClient.autoRefreshIntervalSeconds))
            } catch {
                return
            }

            guard !Task.isCancelled,
                  TrafficRecentClient.shouldAutoRefresh(page: page, isLoading: isLoading) else { continue }
            await loadRecordsOnly()
        }
    }
}
