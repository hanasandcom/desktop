# Desktop screen review

Source baseline `079fba3` under `Sources/Hanasand`. This is a static checklist. An unchecked box means the corresponding interaction or layout still needs verification. Static checks do not establish visual quality, live access, server authorization or recovery. Findings describe the baseline and may be superseded by subsequent fixes.

## Review record

The [first 57 routes](review-routes-a.md) and [remaining 56 routes](review-routes-b.md) cover the registry in source. The screenshot suite has a separate set of 124 route and context combinations at 1080 and 1512 points. A rendered fixture alone does not count as review approval or an authenticated interaction.

The following decisions are from the Hanasand App reviewer. Pass names refer to the local sample-data capture sets under `/tmp/desktop-review`. Original captures are kept separate from revisions. No screenshots containing customer data belong in the repository.

| Screen and state | Width in points | Approved revision |
|---|---|---|
| Mail inbox and selection | 860, 1340 | pass1 |
| Mail empty | 860, 1340 | pass3 |
| Mail compose, setup and rules in English | 480 | pass6 |
| Folders and shared mailboxes | 340 | pass8 |
| Sidebar categories collapsed | 860, 1340 | pass2b |
| Sidebar Files expanded with selected destination | 860, 1340 | pass3 |
| Settings | 860, 1340 | pass3 |
| Flutter Chat sidebar, Home and Previous chats (sample fixtures) | 860, 1340 | sidebar-revised |
| Flutter Chat, Open Images navigation action | 860, 1340 | nav-chats-after |
| Flutter Cmd+K, Open Images and dimmed background (macOS fixtures) | 860, 1340 | nav-shortcut-desktop |
| Flutter Mail reader original, translated and language picker (sample messages only) | 860, 1340 | mail-reader-after, mail-reader-translated, mail-reader-picker2 |
| Flutter Chat and Cmd+K, repeated series and interactive mesh (default layouts only) | 860, 1340 | viz-compact, viz-teapot |
| Flutter Chat and Cmd+K, inline and expanded browser (recorded public frame only) | 860, 1340 | viz-live-revised, viz-expanded-revised |
| Flutter chart and trend toggle with peak label, 3D rotation and expanded preview (Light Norwegian and Graphite Spanish samples) | 860, 1340 | cards_compact-themes-peak, teapot-themes-rotated, cards_compact-themes-expanded |
| Flutter Chat and Cmd+K, Mail search and selected message | 860, 1340 | results-mail, results-message (after) |
| Flutter Chat and Cmd+K, seven VM results (default view) | 860, 1340 | results-infra (revised) |
| Flutter Chat and Cmd+K, host proposal and Cmd+K confirmation (simulated only) | 860, 1340 | results-power (after), results-power-confirm (polish) |
| Flutter Chat and Cmd+K follow-ups and edit dialog | 860, 1340 | results-queue (candidate) |
| Flutter Chat and Cmd+K VM rows, action menu and restart confirmation (simulated) | 860, 1340 | results-controls (candidate) |
| Flutter Infrastructure list, VM details, metrics, public services and actions menu (fixtures) | 860, 1340 | results-machines (fix31) |
| Flutter VM public services, Remove and Publish (blank and valid sample forms) | 860, 1340 | results-machines (fixed32, polish32) |
| Flutter VM Access, console confirmation, interactive console and read-only boot log (simulated) | 860, 1340 | results-machines (before33, pass33, pass33b) |
| Flutter VM Access, account reauthentication and time-limited sudo display (synthetic data only) | 860, 1340 | results-machines (pass33, pass34) |
| Flutter Infrastructure, VM creation, plan, manual services, Website and Review (fixtures) | 860, 1340 | results-machines (before35, fix35) |
| Flutter VM custom resources, packages and game settings (no EULA accepted) | 860, 1340 | results-machines (extras35, games35) |
| Flutter VM management, host switch and disable failover (simulated) | 860, 1340 | results-machines (before36, fix36) |
| Flutter host overview, details, metrics, updates, access, console and connect confirmation (simulated) | 860, 1340 | results-machines (before37, pass37, fix37) |
| Flutter Mail setup, diagnostics, add and delete rules (fixtures) | 860, 1340 | mail-setup (before39, 39, 39b) |
| Flutter Mail uniform and mixed selection, overflow, reader and context actions | 860, 1340 | mail-setup (before40, pass40, fix40) |
| Flutter Settings SSH list, add, review and remove (fixtures) | 860, 1340 | profile (before41, after41, list41, entry41, review41, remove41) |
| Flutter Monitoring cases and priority sidebar, details, check runs, actions and resolution confirmation | 860, 1340 | results-machines (before43, pass43, fix43b) |
| Flutter transcript Markdown, table and list fixtures | 860, 1340 | chatmd-after |
| Flutter Settings, signed out in Obsidian (widget fixtures only) | 860, 1340 | signin-after |
| Documents, empty and one page | 860, 1340 | pass5 |
| System containers, populated and empty | 860, 1340 | pass8 |
| Notes, populated and empty | 860, 1340 | pass8 |
| AI models connected, disconnected and stale | 860, 1340 | pass8 |
| Shared album in English, Norwegian and Spanish | 860, 1340 | pass8 |
| Local image review after import | 860, 1340 | pass10 |
| Logs, service-specific Logs and Realtime | 1080, 1512 | ops4 |
| VM console, standalone and provisioning | 1080, 1512 | ops4 |
| Recent traffic and Rate limits, empty and populated | 1080, 1512 | ops6 |

The signed Mac Keychain failure remains unconfirmed on a real mailbox. Tests inject transient Keychain failures, check stale refresh suppression and exercise recovery. The Flutter session client completed sign-in, organization and VM reads and logout against isolated staging through a test transport with in-memory key storage. The disposable account had no organizations or machines and was removed after logout. It did not exercise the operating system credential stores or Mail. User sessions are excluded from these tests.

## Current partial native capture evidence

The current source candidate is version 0.1.178 at `672a7d529ba46f24ea779ed06163622df0f496a0`, pushed to `main` and `parity-integration` on GitHub and Forgejo. It is integrated on `main`, but no new signed production release was published. Native CI for the app source (`fde4f4f5e8d5ae4f0c4b7d38957085d72ea482cc`) passed on Ubuntu (`52694908187`), Windows (`52694908119`), and macOS (`52694908116`); the macOS job completed analyze, release build and bundled-PDFium tests, and uploaded its unsigned app for later release signing. The desktop analytics destinations are present: Traffic, Rate Limits, AI Metrics, Usage Analytics and Subscription. On the local pinned Flutter 3.50.4 SDK, focused Logs, Traffic, Rate Limits and Usage Analytics tests passed (22 total). The screenshot matrix (`52694908127`) completed Linux and Windows captures, but the macOS capture job (`163080276337`) was cancelled while still queued: GitHub reports `runner_id: 0`, no steps, and no macOS capture artifact. The assembly job was skipped because all three platform artifacts were not available. A rerun request through the connected GitHub integration returned HTTP 403 (`Resource not accessible by integration`); the local `gh` CLI session is also unauthenticated. Current-source macOS screenshot evidence and the four-column PDF are still missing.

Each platform capture manifest lists 57 named states at two logical window sizes (1080×752 and 1512×948), for 114 target pages per platform when complete. The states cover signed-out forms, all 25 primary Flutter destinations, Gallery filters/loading/scrolling, public deep links, scroll probes, VM inventory and chat VM targets. Local review fixtures supply empty/read-only data for Mail, Support, Logs, Cases, Notes, Gallery, repositories and organization pages. The route test verifies fixture content for selected destinations. The four-column assembler still needs successful current macOS captures before it can emit a PDF. These captures do not cover every nested state, loading/error/selection/confirmation state, scale, or access mode across the app; even after assembly the result is partial evidence, not the user's requested full screen/state comparison PDF.

The user reports lag in both the sidebar and page content. Current-source Linux (`52694908187`) and Windows (`52694908119`) release builds and native scroll/capture probes passed; current-source macOS native build/test passed (`52694908116`). The screenshot workflow's Linux and Windows capture jobs passed, but its macOS job was cancelled before a runner was allocated, so the macOS scroll probe in that job did not run. Current Linux Xvfb timings from the screenshot logs show build p95 under 1.1 ms, but raster p95 of 32–69 ms and frame p95 of 61–135 ms across sidebar, Help, history and Gallery. This is consistent with visible jank on that software-rendered runner, but it does not isolate application cost from Xvfb/software GPU limits. Current Windows 1080-point timings show build p95 under 1 ms, raster p95 about 2.7–7 ms and frame p95 about 6–9 ms; at 1512 points content raster p95 reaches 20 ms and frame p95 about 34 ms. These hosted results do not establish performance on the user's Mac. The latest local focused regressions passed for chat history scroll, sidebar tooltips, and Gallery paging/auto-fill (20 tests total across those suites); the user's Mac trace remains unmeasured because no visible native app window was available to the local capture session.

The native probes start fresh processes, send wheel input over the sidebar, Help content, chat history and Gallery timeline, and check that pixels move. The first burst is a cold sample; the second reverses direction to keep the warm sample away from a reached boundary. The current Linux run exposed that the sidebar and Help warm bursts still used the first direction; the scripts now reverse every warm burst on Linux, Windows and macOS. Existing source already uses lazy builders for chat history and Gallery rows and caches grouped Gallery rows. The source and frame probes do not yet isolate text, clipping, image decoding or GPU/driver scheduling from raster cost. Next evidence is the corrected three-platform native matrix, then a matched-size real Mac trace and Windows high-size comparison before changing rendering code.

The AI socket client had a confirmed per-client eligibility mismatch: Swift excludes model statuses `preparing`, `error`, and `unavailable` case-insensitively, while Flutter excluded only exact-case `preparing` and `error`. A high-throughput but unavailable client could therefore be auto-selected over an available client. The current source fix and regression test exclude all three statuses case-insensitively; current-source three-platform CI is green, though live user credentials/model connectivity have not been exercised from the installed build.

Recent user review also found that the chat VM result cards were rendered as an inline sequence rather than a compact five-row scrollable list and that their controls did not match the app's VM rows. `ChatTargets` now caps the card viewport at five rows and exposes a scrollbar for overflow; the current capture matrix has first-page and scrolled fixtures, but no cross-platform visual approval yet. User-reported auth-field text sizing, broad/low field proportions, excessive red text, Settings theme/language controls, and shared public-page sidebar styling also remain open for matched Swift comparison.

## Baseline issues for verification

1. **Lost work.** `Lib/DesktopAgentModel+Navigation.swift` clears note selection, content and title on Back. Verify discard handling with an unsaved edit. Keep drafts isolated between accounts and organizations. A brief focus loss must preserve drafts.
2. **Invisible image review.** File and Images import into `imageReviewItems`. Only screen 171 displays that queue. MainWorkspace mounts 376 and GalleryLibraryNativePanel instead. Verify a local import, keep, undo and return to the gallery. Do not delete real files.
3. **Shortcut conflicts.** The app registers all command groups. Resolve ⌘⌥R (Infrastructure and Reply), ⌘⌥U (Updates and Choose Upload File), ⇧⌘L (Server Logs and Flag) and duplicate ⇧⌘I (Import Images). Scope selection commands to the active workspace. Confirm the responder still receives text editing shortcuts.
4. **Navigation collisions.** Screen 500 uses the same canonical paths for local Documents and Document Scanner, Settings and Profile, Updates and Host Updates, Chat and AI Workspace. Check both via Enter and mouse. Preserve distinct targets. Infrastructure and Hosts both mount HostsNativePanel via different wrappers. Management and Users both dispatch to UsersNativePanel. SidebarCatalog suppresses dedicated Mail and Images from its page list. The empty palette returns the full items array before ranking or deduplication.
5. **Scope.** `Lib/011-DesktopAgentModel+Computed.swift` returns static action arrays. The palette adds every registry entry. An admin catalog label does not establish privilege. Compare ordinary, authorized admin, impersonation and organization switch behavior at the sidebar, palette, deep link, panel and API. Preserve intentional public access and enforce write restrictions. Never use a real mutation as an access test.
6. **Duplicate loads.** `openNativeDashboard` schedules a load by default and component 130 also loads on path change except for panel-owned cases. The loader changes its UUID on every invocation. Trace request counts for first open, same-path detail switches and Back. Preserve older results during background refresh.
7. **Paging and inactivity.** Screen 148 displays only the first 120 filtered logs or 200 filtered search matches and polls analytics every ten seconds. Check access to older records through search. Screens 138, 320 and VMUsageFeed schedule periodic reads without a local scene phase check. Compare with Support Desk’s visibility and active phase guards. Pause nonessential reads while inactive without abandoning pending actions, terminals or chat turns.
8. **Content density.** Screens 169 and 135 stack Mail headings and status. Screen 170 offers Export PDF with no pages and renders a Last export card even for None. Screen 140 shows three container count cards and a no-match panel repeating the same message. Screen 151 includes a Notes heading beneath the generic dashboard title. Check Data/156’s permanent refresh caption. Lib/150’s AI operations refresh button coexists with component 130’s generic Refresh because /system/ai is absent from hasPanelRefresh. Verify actual rendered hierarchy before changing a shared wrapper.

## Verification sequence

- [ ] Use matched narrow and wide captures with sample data for Mail, expanded sidebar and Documents. Check keyboard focus, tooltips, accessibility names and clipping.
- [ ] For each list test loading, empty, error, retry, populated, filter, clear, next page, selection removal, return from detail and focus restoration.
- [ ] For each editor test a draft, cancel, retry, scope switch and return. Keep confirmations and uncertain-write recovery intact.
- [ ] For each route compare menu, palette, favorite, direct link and Back where supported. Repeat with denied and allowed access. Check missing, invalid and valid detail IDs.
- [ ] For each presentation check trigger, Escape, cancel, keyboard order, focus return and draft retention. Use fixtures for destructive flows.

## Main workspaces

`Models/005-DesktopSection.swift` supplies 11 Navigate commands. `Screens/119-MainWorkspace.swift` dispatches them. All keys below use ⌘⌥.

| Check | Section | Key | Surface |
|---|---|---|---|
| [ ] | Chat | 1 | AIWorkspace |
| [ ] | Control | 2 | ControlPlaneWorkspace |
| [ ] | Overview | 3 | NativeDashboardDetail |
| [ ] | Workspace | 4 | BrowserWorkspace |
| [ ] | IDE | 5 | IDEWorkspace |
| [ ] | Mail | 7 | MailWorkspace |
| [ ] | Documents | 8 | DocumentWorkspace |
| [ ] | Images | 9 | ImagesJourneyNativePanel |
| [ ] | Infrastructure | r | ServerWorkspace |
| [ ] | Updates | u | UpdatesWorkspace |
| [ ] | Settings | , | SettingsWorkspace |

## Dashboard and detail routes

All 113 distinct paths in `Components/130-NativeDashboardDetail.swift` have switch cases. The two action arrays contribute 75 paths. “Registry” indicates absence from those arrays. Dispatch is a static check only. Keep path aliases working even when the sidebar shows a single destination.

| Check | Path | Source | Dispatch targets |
|---|---|---|---|
| [ ] | `/` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/about` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/contact` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/faq` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/cookies` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/cookie-settings` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/privacy` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/terms` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/reserved-usernames` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/pricing` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/solutions/scanner` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/solutions/security-monitoring` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/security.txt` | Registry | NativePublicInfoPanel, NativeRouteFallbackPanel |
| [ ] | `/dashboard` | dashboardActions | DashboardOverviewNativePanel |
| [ ] | `/cases` | dashboardActions | CasesWorkspaceNativePanel |
| [ ] | `/cases/intelligence` | Registry | IntelligenceCasesNativePanel |
| [ ] | `/documents/scanner` | Registry | DocumentScannerNativePanel |
| [ ] | `/scan` | dashboardActions | DocumentScannerNativePanel |
| [ ] | `/status` | dashboardActions | PublicStatusNativePanel |
| [ ] | `/monitor` | Registry | NativeDomainMonitorPanel |
| [ ] | `/ti/darkweb/index` | Registry | NativeTIDarkwebIndexNativePanel |
| [ ] | `/activity` | Registry | PublicExposureActivityNativePanel |
| [ ] | `/ai/workspace` | Registry | DesktopAIWorkspaceNativePanel |
| [ ] | `/organization-workspace` | adminActions | OrganizationWorkspaceNativePanel |
| [ ] | `/organizations/settings` | adminActions | OrganizationWorkspaceNativePanel |
| [ ] | `/organizations/events` | adminActions | OrganizationWorkspaceNativePanel |
| [ ] | `/organizations/activity` | adminActions | OrganizationWorkspaceNativePanel |
| [ ] | `/organizations` | adminActions | OrganizationDirectoryNativePanel |
| [ ] | `/organizations/team` | adminActions | OrganizationMembersNativePanel |
| [ ] | `/ti` | dashboardActions | ThreatIntelligenceNativePanel |
| [ ] | `/ti/overview` | Registry | ThreatIntelligenceOverviewNativePanel |
| [ ] | `/ti/workbench` | Registry | ThreatIntelligenceWorkbenchNativePanel |
| [ ] | `/ti/enrichment` | Registry | ActorEnrichmentNativePanel |
| [ ] | `/ti/activity` | adminActions | ActorEnrichmentNativePanel |
| [ ] | `/ti/profiles` | dashboardActions | ThreatIntelligenceOperationsNativePanel |
| [ ] | `/ti/sources` | dashboardActions | ThreatIntelligenceOperationsNativePanel |
| [ ] | `/ti/runs` | dashboardActions | ThreatIntelligenceOperationsNativePanel |
| [ ] | `/ti/captures` | dashboardActions | ThreatIntelligenceOperationsNativePanel |
| [ ] | `/ti/timeliness` | dashboardActions | ThreatIntelligenceOperationsNativePanel |
| [ ] | `/watchlists` | dashboardActions | OrganizationWatchlistsNativePanel |
| [ ] | `/organization-api-keys` | dashboardActions | OrganizationApiKeysNativePanel |
| [ ] | `/api` | dashboardActions | APIReferenceNativePanel |
| [ ] | `/api/openapi` | adminActions | APIReferenceNativePanel |
| [ ] | `/developers` | Registry | NativeDeveloperOnboardingPanel |
| [ ] | `/public-profile` | Registry | NativePublicProfilePanel |
| [ ] | `/sandbox` | adminActions | SandboxLiveWorkspaceNativePanel, SandboxHistoryNativePanel |
| [ ] | `/sandbox/result` | Registry | SandboxStoredReportNativePanel |
| [ ] | `/sandbox/report` | Registry | SandboxStoredReportNativePanel |
| [ ] | `/pwned` | dashboardActions | PasswordCheckNativePanel |
| [ ] | `/support` | dashboardActions | SupportDeskNativePanel |
| [ ] | `/thesis` | dashboardActions | ThesisNativePanel |
| [ ] | `/tools` | dashboardActions | NativeToolsExplorePanel |
| [ ] | `/authenticator` | dashboardActions | NativeAuthenticatorPanel |
| [ ] | `/traffic/map` | dashboardActions | TrafficMapNativePanel |
| [ ] | `/images/library` | dashboardActions | ImagesJourneyNativePanel |
| [ ] | `/cdn/files` | Registry | NativeCDNFilePreviewPanel |
| [ ] | `/shared/album` | Registry | NativePublicAlbumPanel |
| [ ] | `/scanner` | dashboardActions | SecurityScannerNativePanel |
| [ ] | `/dashboard/scanner` | Registry | SecurityScannerNativePanel |
| [ ] | `/organization-privacy` | dashboardActions | OrganizationPrivacyNativePanel |
| [ ] | `/dashboard/delivery-history` | dashboardActions | ThreatDeliveryHistoryNativePanel |
| [ ] | `/traffic/recent` | dashboardActions | TrafficRecentNativePanel |
| [ ] | `/subscription` | dashboardActions | SubscriptionNativePanel |
| [ ] | `/findings` | dashboardActions | ThreatFindingsNativePanel |
| [ ] | `/findings/actions` | dashboardActions | NativeFindingsActionsPanel |
| [ ] | `/rules/match` | dashboardActions | ThreatRulesNativePanel |
| [ ] | `/rules/detail` | Registry | ThreatRulesNativePanel |
| [ ] | `/rules/analysis` | dashboardActions | ThreatRulesNativePanel |
| [ ] | `/rules/detection` | dashboardActions | ThreatRulesNativePanel |
| [ ] | `/rules/tuning` | dashboardActions | ThreatRuleTuningNativePanel |
| [ ] | `/integrations` | dashboardActions | IntegrationsNativePanel |
| [ ] | `/dashboard/management/service-accounts` | dashboardActions | ServiceAccountsNativePanel |
| [ ] | `/system/hosts` | dashboardActions | HostsNativePanel |
| [ ] | `/system/updates` | dashboardActions | HostUpdatesNativePanel |
| [ ] | `/g` | dashboardActions | LinksNativePanel |
| [ ] | `/dashboard/tests` | dashboardActions | RecentTestsNativePanel |
| [ ] | `/load-testing` | Registry | RecentTestsNativePanel |
| [ ] | `/test` | Registry | RecentTestsNativePanel |
| [ ] | `/dashboard/automations` | dashboardActions | AutomationsNativePanel |
| [ ] | `/dashboard/automation` | Registry | AutomationsNativePanel |
| [ ] | `/automation/health` | dashboardActions | AutomationsNativePanel |
| [ ] | `/automation/cron` | dashboardActions | AutomationsNativePanel, SystemCronNativePanel |
| [ ] | `/system/cron` | dashboardActions | SystemCronNativePanel |
| [ ] | `/mail` | dashboardActions | MailNativePanel |
| [ ] | `/system` | dashboardActions | SystemNativePanel |
| [ ] | `/system/containers` | dashboardActions | InfrastructureContainersNativePanel |
| [ ] | `/traffic/blocklist` | dashboardActions | InfrastructureBlocklistNativePanel |
| [ ] | `/vms` | dashboardActions | VMsNativePanel |
| [ ] | `/vms/console` | Registry | NativeVMConsolePanel |
| [ ] | `/logs` | adminActions | LogsNativePanel |
| [ ] | `/logs/realtime` | adminActions | LogsRealtimeNativePanel |
| [ ] | `/logs/search` | adminActions | LogsSearchNativePanel |
| [ ] | `/logs/errors` | adminActions | LogErrorsNativePanel |
| [ ] | `/system/ai` | dashboardActions | AIModelsNativePanel |
| [ ] | `/system/rates` | dashboardActions | RateLimitsNativePanel |
| [ ] | `/profile` | dashboardActions | ProfileNativePanel, NativePublicProfilePanel |
| [ ] | `/management` | adminActions | UsersNativePanel |
| [ ] | `/users` | adminActions | UsersNativePanel |
| [ ] | `/role` | adminActions | RolesNativePanel |
| [ ] | `/s` | dashboardActions | SharesNativePanel, NativeShareWorkspacePanel |
| [ ] | `/repositories` | dashboardActions | RepositoryWorkspaceNativePanel |
| [ ] | `/content/articles` | dashboardActions | ArticlesNativePanel |
| [ ] | `/content/thoughts` | dashboardActions | ThoughtsNativePanel |
| [ ] | `/public-articles` | Registry | PublicArticleNativePanel |
| [ ] | `/public-article` | Registry | PublicArticleNativePanel |
| [ ] | `/notes` | dashboardActions | NotesNativePanel |
| [ ] | `/db` | adminActions | DatabaseNativePanel |
| [ ] | `/db/backups` | adminActions | BackupNativePanel |
| [ ] | `/db/restore` | adminActions | RestoreNativePanel |
| [ ] | `/vulnerability-findings` | adminActions | VulnerabilityNativePanel |
| [ ] | `/traffic` | dashboardActions | TrafficNativePanel |
| [ ] | `/upload` | Registry | UploadNativePanel |
| [ ] | `/dashboard/files` | Registry | UploadNativePanel |

### Additional entry points and variants

- [ ] Login gate and account router (115, 441) including `/login`, `/signup`, `/register`, `/logout`, `/secure-account`, `/switch-account`, `/reset-password`, `/reset-password-again`, `/account-pending-deletion`, `/upload`, `/test` and public test IDs. Keep logout and authentication callbacks out of shortcut execution.
- [ ] Browser and AI handoff through `/browser` and `/ai`, conversation and share links, inline preview, expanded session, history and command palette. Test exact matches, localized aliases, Ask AI, attachments and Escape.
- [ ] Cases with organization and alert context, source filters and page, delivery history, rules and tuning, SLA and incident details. Verify switching organizations cannot show prior results.
- [ ] Mail account, folder and message IDs, composer, recipient details, reply, forward, reminders, translation, attachment navigation and reaction confirmation. Keep mailbox navigation local.
- [ ] Profile self versus public user, automation monitor and setup, personal versus system cron, share alias, file path, project, chat, repository, article, thought and user detail.
- [ ] Host overview, details, metrics, updates, access and console. VM provisioning, service, usage, permissions and terminal. Check impersonation restrictions without performing power operations.
- [ ] Public album, CDN file, stored report and sandbox token, API JSON, test result, database backup and restore progress. No sensitive tokens in evidence.
- [ ] Sidebar expanded, compact, favorites, usage, quick actions and search. Inspect global options and impersonation return. Verify role-limited entries in Explore and palette.

## App command bindings

Review against `App/002-Hanasand+Commands.swift`. Navigate bindings are above. The conditional image undo mapping also uses ⇧⌘Z.

- [ ] **Agent** — Run Status ⌘r, Search or Ask Hanasand AI ⌘k, Focus Chat ⌘⇧k
- [ ] **App menu** — Search or Ask Hanasand AI…
- [ ] **Control** — Open Control ⌘⇧0, Run Prompt ⌘↩, Approve Pending Action ⌘⇧↩, Cancel Pending Action ⌘⎋, Refresh This Mac ⌘⇧m, Server Logs ⌘⇧l, Health Check ⌘⇧h, Copy Server Diagnostics ⌘⇧d, Start Server, Stop Server..., VPN
- [ ] **Document** — Open Documents ⌘⌥d, Import Pages... ⌘⌥o, Export PDF... ⌘⌥p, Reveal Last Export, Clear Pages...
- [ ] **File** — Import Document Pages... ⌘o, Import Images... ⌘⇧i, Choose Upload File... ⌘⌥u, Export Document PDF... ⌘⌥e
- [ ] **Image** — Open Images ⌘⌥i, Import Images... ⌘⇧i, Keep Current ⌘→, Discard Current ⌘←, Undo Image Decision, Reveal Current Image, Trash Marked...
- [ ] **Mail** — Open Mail ⌘⇧1, Refresh Mail ⌘⇧r, New Message ⌘⇧n, Mark Read/Unread ⌘⇧u, Flag/Unflag ⌘⇧l, Archive ⌘⇧e, Reply ⌘⌥r, Reply All ⌘⌥⇧r, Forward ⌘⌥f, Move to Trash ⌘⌫
- [ ] **Sidebar** — Toggle Sidebar ⌘⌥s
- [ ] **Window** — Focus Control ⌘⌥k, Zoom Window ⌘⌥=, Minimize Window ⌘m, Toggle Full Screen ⌘⌃f, Reset Native Layout ⌘⌥0

## Presentations

Static SwiftUI presentation sites. Binding indicates an inline binding requiring inspection at the listed line. Locations refer to the baseline.

| Check | Owner and line | Kind | Trigger or title |
|---|---|---|---|
| [ ] | `Components/120-TopBar:97` | popover | showOptions |
| [ ] | `Components/120-TopBar:155` | confirmationDialog | confirmLogout |
| [ ] | `Components/227-AILiveBrowserPreviewCard:42` | sheet | isExpanded |
| [ ] | `Components/SidebarUsageButton:28` | popover | presented |
| [ ] | `Screens/135-MailNativePanel+Part01:95` | sheet | showsMailReminders |
| [ ] | `Screens/135-MailNativePanel+Part01:98` | sheet | Binding |
| [ ] | `Screens/138-RecentTestsNativePanel+Part01:94` | confirmationDialog | showStartConfirmation |
| [ ] | `Screens/138-RecentTestsNativePanel+Part01:102` | confirmationDialog | showRerunConfirmation |
| [ ] | `Screens/138-RecentTestsNativePanel+Part01:110` | confirmationDialog | showLiveJoinConfirmation |
| [ ] | `Screens/140-SystemNativePanel:54` | confirmationDialog | Binding |
| [ ] | `Screens/141-VMsNativePanel:80` | confirmationDialog | Binding |
| [ ] | `Screens/141-VMsNativePanel:103` | confirmationDialog | pendingPublicServiceCreate |
| [ ] | `Screens/141-VMsNativePanel:112` | confirmationDialog | Remove public service? |
| [ ] | `Screens/141-VMsNativePanel:258` | confirmationDialog | Confirm VM action |
| [ ] | `Screens/142-SharesNativePanel+Part02:40` | alert | Delete share? |
| [ ] | `Screens/143-ArticlesNativePanel:51` | alert | Delete article? |
| [ ] | `Screens/143-ArticlesNativePanel:67` | sheet | previewArticle |
| [ ] | `Screens/144-ThoughtsNativePanel:257` | alert | Delete thought? |
| [ ] | `Screens/145-ProfileNativePanel:231` | alert | Revoke session? |
| [ ] | `Screens/145-ProfileNativePanel:242` | alert | Delete certificate? |
| [ ] | `Screens/145-ProfileNativePanel:253` | alert | Remove SSH key? |
| [ ] | `Screens/145-ProfileNativePanel:262` | alert | confirmRevokeOtherSessions |
| [ ] | `Screens/145-ProfileNativePanel:270` | alert | confirmLogout |
| [ ] | `Screens/145-ProfileNativePanel:278` | alert | confirmDeleteAccount |
| [ ] | `Screens/146-UsersNativePanel+Part01:162` | alert | Binding |
| [ ] | `Screens/146-UsersNativePanel+Part01:178` | alert | Schedule user deletion? |
| [ ] | `Screens/146-UsersNativePanel+Part01:194` | sheet | pendingImpersonationUser |
| [ ] | `Screens/147-RolesNativePanel:40` | alert | Delete role? |
| [ ] | `Screens/148-VMProvisioningNativePanel:229` | confirmationDialog | pendingConfirmation |
| [ ] | `Screens/148-VMProvisioningNativePanel:235` | confirmationDialog | pendingPlanConfirmation |
| [ ] | `Screens/151-NotesNativePanel:155` | alert | isConfirmingDelete |
| [ ] | `Screens/170-DocumentWorkspace:116` | alert | confirmClear |
| [ ] | `Screens/171-ImageReviewWorkspace:93` | alert | confirmTrash |
| [ ] | `Screens/210-IDEWorkspace+Part01:102` | confirmationDialog | confirmingDiskOverwrite |
| [ ] | `Screens/250-SettingsWorkspace:72` | confirmationDialog | confirmLogout |
| [ ] | `Screens/292-AutomationsNativePanel:213` | alert | confirmsDelete |
| [ ] | `Screens/292-AutomationsNativePanel:219` | confirmationDialog | confirmsSenderKeyReplacement |
| [ ] | `Screens/293-SystemCronNativePanel:86` | confirmationDialog | confirmsUpdate |
| [ ] | `Screens/294-MonitoringCasesNativePanel:160` | alert | Binding |
| [ ] | `Screens/294-MonitoringCasesNativePanel:164` | confirmationDialog | confirmingCaseReview |
| [ ] | `Screens/295-IntelligenceCasesNativePanel:90` | confirmationDialog | Binding |
| [ ] | `Screens/295-ThreatIntelligenceNativePanel:192` | confirmationDialog | Binding |
| [ ] | `Screens/296-OrganizationWatchlistsNativePanel:115` | confirmationDialog | Binding |
| [ ] | `Screens/298-HostsNativePanel:92` | popover | isSearchPresented |
| [ ] | `Screens/298-OrganizationMembersNativePanel:137` | confirmationDialog | Binding |
| [ ] | `Screens/298-OrganizationMembersNativePanel:147` | confirmationDialog | Binding |
| [ ] | `Screens/299-OrganizationApiKeysNativePanel:98` | confirmationDialog | Binding |
| [ ] | `Screens/300-OrganizationPrivacyNativePanel:95` | confirmationDialog | Confirm privacy action |
| [ ] | `Screens/300-OrganizationPrivacyNativePanel:111` | sheet | showDeletionForm |
| [ ] | `Screens/301-OrganizationWorkspaceNativePanel:133` | confirmationDialog | confirmSave |
| [ ] | `Screens/302-InfrastructureViewsNativePanel:63` | confirmationDialog | Restart Docker container? |
| [ ] | `Screens/302-InfrastructureViewsNativePanel:313` | sheet | Binding |
| [ ] | `Screens/302-InfrastructureViewsNativePanel:319` | confirmationDialog | Binding |
| [ ] | `Screens/302-InfrastructureViewsNativePanel:327` | confirmationDialog | Binding |
| [ ] | `Screens/302-RepositoryWorkspaceNativePanel:103` | confirmationDialog | Binding |
| [ ] | `Screens/302-ThreatIntelligenceOperationsNativePanel:173` | confirmationDialog | showStatusConfirmation |
| [ ] | `Screens/302-ThreatIntelligenceOperationsNativePanel:185` | confirmationDialog | showRunConfirmation |
| [ ] | `Screens/310-ThreatDeliveryHistoryNativePanel:91` | confirmationDialog | Binding |
| [ ] | `Screens/325-IntegrationsNativePanel:97` | confirmationDialog | Binding |
| [ ] | `Screens/325-ThreatRulesNativePanel:93` | confirmationDialog | confirmSave |
| [ ] | `Screens/325-ThreatRulesNativePanel:671` | confirmationDialog | confirmCreate |
| [ ] | `Screens/325-ThreatRulesNativePanel:677` | confirmationDialog | confirmReprocess |
| [ ] | `Screens/325-ThreatRulesNativePanel:683` | confirmationDialog | Binding |
| [ ] | `Screens/333-ActorEnrichmentNativePanel:75` | confirmationDialog | showQueueConfirmation |
| [ ] | `Screens/340-ServiceAccountsNativePanel:155` | confirmationDialog | Binding |
| [ ] | `Screens/350-SupportDeskNativePanel:127` | confirmationDialog | pendingGuestResolve |
| [ ] | `Screens/350-SupportDeskNativePanel:265` | confirmationDialog | Binding |
| [ ] | `Screens/375-GalleryLibraryNativePanel:296` | alert | Create album |
| [ ] | `Screens/375-GalleryLibraryNativePanel:307` | confirmationDialog | Delete album? |
| [ ] | `Screens/375-GalleryLibraryNativePanel:318` | confirmationDialog | Share album? |
| [ ] | `Screens/377-DevicePhotoReviewNativePanel:86` | alert | showingDeleteConfirmation |
| [ ] | `Screens/421-DocumentScannerNativePanel:110` | alert | showingClearConfirmation |
| [ ] | `Screens/421-DocumentScannerNativePanel:120` | confirmationDialog | Delete page? |
| [ ] | `Screens/430-DesktopAIWorkspaceNativePanel:67` | alert | showingDeleteConfirmation |
| [ ] | `Screens/430-DesktopAIWorkspaceNativePanel:73` | confirmationDialog | showingDeploymentConfirmation |
| [ ] | `Screens/430-DesktopAIWorkspaceNativePanel:85` | confirmationDialog | showingRollbackConfirmation |
| [ ] | `Screens/430-DesktopAIWorkspaceNativePanel:94` | confirmationDialog | AI requests permission |
| [ ] | `Screens/430-DesktopAIWorkspaceNativePanel:103` | confirmationDialog | showingRemoveCollaboratorConfirmation |
| [ ] | `Screens/430-DesktopAIWorkspaceNativePanel:112` | sheet | showingSupportBundle |
| [ ] | `Screens/431-NativeShareWorkspacePanel:212` | confirmationDialog | Binding |
| [ ] | `Screens/431-NativeShareWorkspacePanel:229` | confirmationDialog | Binding |
| [ ] | `Screens/440-NativePublicInfoPanel:154` | confirmationDialog | confirmClearLocalDrafts |
| [ ] | `Screens/442-NativeVMConsolePanel:81` | confirmationDialog | Binding |
| [ ] | `Screens/445-NativeCasesWorkspacePanel:186` | confirmationDialog | pendingMerge |
| [ ] | `Screens/445-NativeCasesWorkspacePanel:197` | confirmationDialog | confirmingMutationReview |
| [ ] | `Screens/445-NativeCasesWorkspacePanel:205` | sheet | pendingCreate |
| [ ] | `Screens/446-CasesDevelopmentNativePanel:105` | confirmationDialog | Disconnect repository? |
| [ ] | `Screens/447-VMAdministrationNativePanel:43` | confirmationDialog | pendingStopAll |
| [ ] | `Screens/447-VMAdministrationNativePanel:218` | confirmationDialog | Binding |
| [ ] | `Screens/449-NativeVMAccessPanels:164` | confirmationDialog | Binding |
| [ ] | `Screens/449-NativeVMAccessPanels:309` | sheet | isPresented |
| [ ] | `Screens/462-NativeAuthenticatorPanel:103` | confirmationDialog | Delete authenticator code? |
| [ ] | `Screens/466-ThesisCodeReviewNativePanel:111` | confirmationDialog | Binding |
| [ ] | `Screens/469-DwmCaseWorkflowPanel:60` | confirmationDialog | pendingLive |
| [ ] | `Screens/469-DwmCaseWorkflowPanel:66` | confirmationDialog | Binding |
| [ ] | `Screens/HostInfrastructureDetail:191` | confirmationDialog | Remove this SSH key from your account? |
| [ ] | `Screens/MailAttachmentStrip:79` | sheet | preview |
| [ ] | `Screens/MailReaderView:70` | sheet | showSecurity |
| [ ] | `Screens/MailReaderView:77` | alert | labeling |
| [ ] | `Screens/MailReaderView:83` | confirmationDialog | Confirm mail action |
| [ ] | `Screens/MailReaderView:178` | popover | Binding |
| [ ] | `Screens/MailTranslationBanner:39` | sheet | info |
| [ ] | `Data/137-RateLimitsNativePanel+Part01:61` | alert | Delete API key? |
| [ ] | `Data/152-DatabaseNativePanel:80` | confirmationDialog | isReviewingSQL |

## Source review queue

This index covers all screen files and named SwiftUI views, modifiers and AppKit representables across the target. Each of the 241 rows tracks a source file, including split extensions and supporting components. File counts are separate from route counts. Flags count literal FeatureCard calls, numeric prefix limits, cancellation loops, dialog and modal declarations, and keyboard shortcut modifiers. A flag alone is not a defect.

| Check | File without .swift | Declarations | Inspect |
|---|---|---|---|
| [ ] | `App/113-DesktopShell` | DesktopShell |  |
| [ ] | `Components/114-PasswordResetCodeBoxes` | PasswordResetCodeBoxes |  |
| [ ] | `Components/116-WindowFrameRestorer` | WindowFrameRestorer |  |
| [ ] | `Components/117-SidebarResizeHandle` | ResizableSidebar |  |
| [ ] | `Components/118-Sidebar` | Sidebar |  |
| [ ] | `Components/120-TopBar` | TopBar | 1 dialogs, 1 modal |
| [ ] | `Components/121-TopBarIconButton` | TopBarIconButton |  |
| [ ] | `Components/122-Transcript` | Transcript |  |
| [ ] | `Components/123-EventBlock` | EventBlock |  |
| [ ] | `Components/124-EmptyTranscript` | EmptyTranscript |  |
| [ ] | `Components/125-AgentFact` | AgentFact |  |
| [ ] | `Components/126-ChangedFilesDock` | ChangedFilesDock |  |
| [ ] | `Components/127-CommandDock` | CommandDock, AIDraftImageTile, ScheduledPromptRow |  |
| [ ] | `Components/128-CommandDockQuickButton` | CommandDockQuickButton |  |
| [ ] | `Components/130-NativeDashboardDetail` | NativeDashboardDetail |  |
| [ ] | `Components/133-SearchFieldRow` | SearchFieldRow |  |
| [ ] | `Components/134-MiniMetricCard` | MiniMetricCard |  |
| [ ] | `Components/149-FilterChip` | FilterChip |  |
| [ ] | `Components/158-NativeEmptyState` | NativeEmptyState |  |
| [ ] | `Components/159-NativeNotice` | NativeNotice |  |
| [ ] | `Components/160-CompactInfoCard` | CompactInfoCard |  |
| [ ] | `Components/161-DashboardSectionHeader` | DashboardSectionHeader |  |
| [ ] | `Components/164-ControlButtonGrid` | ControlButtonGrid |  |
| [ ] | `Components/165-ControlStateChip` | ControlStateChip |  |
| [ ] | `Components/183-NativeBrowserView` | NativeBrowserView |  |
| [ ] | `Components/187-MiniBrowserFloatingView` | MiniBrowserFloatingView |  |
| [ ] | `Components/188-BrowserTabButton` | BrowserTabButton |  |
| [ ] | `Components/189-BrowserAgentButton` | BrowserAgentButton |  |
| [ ] | `Components/190-BrowserAgentField` | BrowserAgentField |  |
| [ ] | `Components/191-BrowserIconButton` | BrowserIconButton |  |
| [ ] | `Components/192-BrowserAddressField` | BrowserAddressField |  |
| [ ] | `Components/211-IDEToolIconButton` | IDEToolIconButton |  |
| [ ] | `Components/212-IDEToolCommandRow` | IDEToolCommandRow |  |
| [ ] | `Components/213-IDEProblemRow` | IDEProblemRow |  |
| [ ] | `Components/214-IDEEditorTabButton` | IDEEditorTabButton |  |
| [ ] | `Components/215-IDEMemoryFileButton` | IDEMemoryFileButton |  |
| [ ] | `Components/216-IDEHighlightedCodeView` | IDEHighlightedCodeView |  |
| [ ] | `Components/217-IDEInlineDiffView` | IDEInlineDiffView | 1 limits |
| [ ] | `Components/218-HanasandCodeEditor` | HanasandCodeEditor |  |
| [ ] | `Components/221-AIRightRail` | AIRightRail | 1 limits |
| [ ] | `Components/222-AIRailButton` | AIRailButton |  |
| [ ] | `Components/223-AIIconButton` | AIIconButton |  |
| [ ] | `Components/224-AIChatBrowserPreview` | AIChatBrowserPreview | 1 limits |
| [ ] | `Components/225-AITraceRow` | AITraceRow |  |
| [ ] | `Components/226-EmptyAIChatCard` | EmptyAIChatCard |  |
| [ ] | `Components/227-AILiveBrowserPreviewCard` | AILiveBrowserPreviewCard | 1 modal, 1 keys |
| [ ] | `Components/227-AIMessageBubble` | AIMessageBubble, AIArtifactCard, AIHostPowerPreviewCard, AIChatAttachmentPreview, AIResultTargetCard, AIWorkingProgressView, AIProgressShimmer, AIWorkingStepRow | 5 limits, 1 loops |
| [ ] | `Components/228-AIReconnectNoticeView` | AIReconnectNoticeView |  |
| [ ] | `Components/229-ReconnectSweepBar` | ReconnectSweepBar |  |
| [ ] | `Components/230-AIMessageContentView` | AIMessageContentView |  |
| [ ] | `Components/234-AIJSONCodeBlock` | AIJSONCodeBlock |  |
| [ ] | `Components/235-AICodeBlock` | AICodeBlock |  |
| [ ] | `Components/236-AIBlockHeader` | AIBlockHeader |  |
| [ ] | `Components/245-FeatureCard` | FeatureCard |  |
| [ ] | `Components/246-ActionGrid` | ActionGrid |  |
| [ ] | `Components/247-ActionCard` | ActionCard |  |
| [ ] | `Components/249-ActionButton` | ActionButton |  |
| [ ] | `Components/252-AppUpdateCard` | AppUpdateCard |  |
| [ ] | `Components/253-UpdateToolbarButton` | UpdateToolbarButton |  |
| [ ] | `Components/255-SettingsField` | SettingsField |  |
| [ ] | `Components/256-UpdateMetric` | UpdateMetric |  |
| [ ] | `Components/259-CodePane` | CodePane |  |
| [ ] | `Components/260-HanasandLogo` | HanasandLogo |  |
| [ ] | `Components/266-NavRow` | NavRow |  |
| [ ] | `Components/267-ProjectRow` | ProjectRow |  |
| [ ] | `Components/434-NativeVideoPreview` | NativeVideoPreview |  |
| [ ] | `Components/AIVisualizationCard` | AIVisualizationCard, VisualizationSection |  |
| [ ] | `Components/ChatHistoryRow` | ChatHistoryRow |  |
| [ ] | `Components/ChatHistorySidebar` | ChatHistorySidebar |  |
| [ ] | `Components/DesktopMarkdownBlock` | DesktopMarkdownBlock, PublicArticleMarkdownTable |  |
| [ ] | `Components/GallerySearchField` | GallerySearchField, OutsideClickMonitor |  |
| [ ] | `Components/SidebarAccount` | SidebarAccount | 1 limits |
| [ ] | `Components/SidebarUsageButton` | SidebarUsageButton | 1 modal |
| [ ] | `Components/VisualizationGraphicView` | VisualizationGraphicView, OrbitScene |  |
| [ ] | `Screens/115-HanasandLoginGate+Part01` | AccountSignupForm | 1 limits |
| [ ] | `Screens/115-HanasandLoginGate+Part02` | Extension |  |
| [ ] | `Screens/115-HanasandLoginGate+Part03` | Extension |  |
| [ ] | `Screens/115-HanasandLoginGate` | HanasandLoginGate |  |
| [ ] | `Screens/119-MainWorkspace` | MainWorkspace |  |
| [ ] | `Screens/131-NativeRouteFallbackPanel` | NativeRouteFallbackPanel |  |
| [ ] | `Screens/132-DashboardOverviewNativePanel` | DashboardOverviewNativePanel | 7 cards |
| [ ] | `Screens/135-MailNativePanel+Part01` | Extension | 1 loops, 2 modal |
| [ ] | `Screens/135-MailNativePanel+Part02` | Extension |  |
| [ ] | `Screens/135-MailNativePanel+Part03` | Extension |  |
| [ ] | `Screens/135-MailNativePanel+Part04` | MailSafeHTMLBodyView |  |
| [ ] | `Screens/135-MailNativePanel+Part05` | Extension | 1 limits |
| [ ] | `Screens/135-MailNativePanel+Part06` | Extension |  |
| [ ] | `Screens/135-MailNativePanel` | MailNativePanel |  |
| [ ] | `Screens/138-RecentTestsNativePanel+Part01` | Extension | 7 cards, 1 loops, 3 dialogs |
| [ ] | `Screens/138-RecentTestsNativePanel+Part02` | LoadTestSummaryPanel, LoadTestMetricSeriesPanel | 15 cards, 1 limits |
| [ ] | `Screens/138-RecentTestsNativePanel` | RecentTestsNativePanel |  |
| [ ] | `Screens/139-LinksNativePanel` | LinksNativePanel | 6 cards |
| [ ] | `Screens/140-SystemNativePanel` | SystemNativePanel | 6 cards, 1 limits, 1 dialogs |
| [ ] | `Screens/141-VMsNativePanel` | VMsNativePanel | 3 cards, 3 limits, 4 dialogs |
| [ ] | `Screens/142-SharesNativePanel+Part01` | Extension |  |
| [ ] | `Screens/142-SharesNativePanel+Part02` | Extension | 2 cards, 1 dialogs |
| [ ] | `Screens/142-SharesNativePanel+Part03` | Extension | 1 limits |
| [ ] | `Screens/142-SharesNativePanel` | SharesNativePanel |  |
| [ ] | `Screens/143-ArticlesNativePanel` | ArticlesNativePanel, NativeArticlePreviewSheet | 1 dialogs, 1 modal, 1 keys |
| [ ] | `Screens/144-ThoughtsNativePanel` | ThoughtsNativePanel, MarkdownPreviewView | 2 cards, 1 limits, 1 dialogs |
| [ ] | `Screens/145-ProfileNativePanel` | ProfileNativePanel, NativeGoogleConnectionStatus | 3 cards, 6 dialogs |
| [ ] | `Screens/146-UsersNativePanel+Part01` | Extension | 2 dialogs, 1 modal |
| [ ] | `Screens/146-UsersNativePanel+Part02` | Extension |  |
| [ ] | `Screens/146-UsersNativePanel+Part03` | Extension |  |
| [ ] | `Screens/146-UsersNativePanel` | UsersNativePanel |  |
| [ ] | `Screens/147-RolesNativePanel` | RolesNativePanel | 1 dialogs |
| [ ] | `Screens/148-LogsNativePanel` | LogsNativePanel | 9 cards, 4 limits, 1 loops |
| [ ] | `Screens/148-VMProvisioningNativePanel` | VMProvisioningNativePanel | 2 dialogs |
| [ ] | `Screens/151-NotesNativePanel` | NotesNativePanel | 1 dialogs |
| [ ] | `Screens/153-BackupNativePanel` | BackupNativePanel | 3 cards, 1 loops |
| [ ] | `Screens/154-RestoreNativePanel` | RestoreNativePanel | 3 cards, 2 limits, 1 loops |
| [ ] | `Screens/155-VulnerabilityNativePanel` | VulnerabilityNativePanel | 8 cards |
| [ ] | `Screens/157-UploadNativePanel` | UploadNativePanel | 3 cards |
| [ ] | `Screens/159-NativeGroupPanel` | NativeGroupPanel |  |
| [ ] | `Screens/162-IDELaunchpadWorkspace` | IDELaunchpadWorkspace |  |
| [ ] | `Screens/163-ControlPlaneWorkspace` | ControlPlaneWorkspace |  |
| [ ] | `Screens/166-ControlApprovalPanel` | ControlApprovalPanel |  |
| [ ] | `Screens/167-ControlRunHistoryPanel` | ControlRunHistoryPanel | 1 limits |
| [ ] | `Screens/168-MacWorkspace` | MacWorkspace | 3 cards |
| [ ] | `Screens/169-MailWorkspace` | MailWorkspace |  |
| [ ] | `Screens/170-DocumentWorkspace` | DocumentWorkspace | 2 cards, 1 dialogs |
| [ ] | `Screens/171-ImageReviewWorkspace` | ImageReviewWorkspace | 3 cards, 1 dialogs |
| [ ] | `Screens/182-BrowserWorkspace+Part01` | Extension |  |
| [ ] | `Screens/182-BrowserWorkspace+Part02` | Extension |  |
| [ ] | `Screens/182-BrowserWorkspace+Part03` | Extension | 1 loops |
| [ ] | `Screens/182-BrowserWorkspace` | BrowserWorkspace |  |
| [ ] | `Screens/210-IDEWorkspace+Part01` | Extension | 1 limits, 1 dialogs |
| [ ] | `Screens/210-IDEWorkspace+Part02` | Extension | 2 limits |
| [ ] | `Screens/210-IDEWorkspace+Part03` | Extension |  |
| [ ] | `Screens/210-IDEWorkspace+Part04` | Extension | 5 limits |
| [ ] | `Screens/210-IDEWorkspace+Part05` | Extension |  |
| [ ] | `Screens/210-IDEWorkspace+Part06` | Extension |  |
| [ ] | `Screens/210-IDEWorkspace+Part07` | Extension |  |
| [ ] | `Screens/210-IDEWorkspace+Part08` | Extension |  |
| [ ] | `Screens/210-IDEWorkspace+Part09` | Extension |  |
| [ ] | `Screens/210-IDEWorkspace+Rail01` | Extension | 3 limits |
| [ ] | `Screens/210-IDEWorkspace+Rail02` | Extension | 2 limits |
| [ ] | `Screens/210-IDEWorkspace+Rail03` | Extension | 3 limits |
| [ ] | `Screens/210-IDEWorkspace+Rail04` | Extension | 2 limits |
| [ ] | `Screens/210-IDEWorkspace` | IDEWorkspace |  |
| [ ] | `Screens/219-AIWorkspace` | AIWorkspace | 1 loops |
| [ ] | `Screens/231-AIChangedFilesInlinePanel` | AIChangedFilesInlinePanel |  |
| [ ] | `Screens/233-AIPendingEditPanel` | AIPendingEditPanel |  |
| [ ] | `Screens/243-UpdatesWorkspace` | UpdatesWorkspace, VersionHistoryPanel |  |
| [ ] | `Screens/244-FeatureWorkspace` | FeatureWorkspace |  |
| [ ] | `Screens/250-SettingsWorkspace` | SettingsWorkspace | 1 dialogs |
| [ ] | `Screens/251-SettingsDisclosurePanel` | SettingsDisclosurePanel |  |
| [ ] | `Screens/292-AutomationsNativePanel` | AutomationsNativePanel | 2 dialogs |
| [ ] | `Screens/293-SystemCronNativePanel` | SystemCronNativePanel | 1 limits, 1 dialogs |
| [ ] | `Screens/294-MonitoringCasesNativePanel` | MonitoringCasesNativePanel | 2 dialogs |
| [ ] | `Screens/295-IntelligenceCasesNativePanel` | IntelligenceCasesNativePanel | 1 dialogs |
| [ ] | `Screens/295-ThreatIntelligenceNativePanel` | ThreatIntelligenceNativePanel | 1 dialogs |
| [ ] | `Screens/296-OrganizationWatchlistsNativePanel` | OrganizationWatchlistsNativePanel | 1 dialogs |
| [ ] | `Screens/297-OrganizationDirectoryNativePanel` | OrganizationDirectoryNativePanel |  |
| [ ] | `Screens/298-APIReferenceNativePanel` | APIReferenceNativePanel, APIReferenceJSONView |  |
| [ ] | `Screens/298-HostConsoleView` | HostConsoleView, HostConsoleHostView |  |
| [ ] | `Screens/298-HostsNativePanel` | HostsNativePanel, HostUpdatesNativePanel | 3 cards, 1 modal |
| [ ] | `Screens/298-OrganizationMembersNativePanel` | OrganizationMembersNativePanel | 2 dialogs |
| [ ] | `Screens/299-OrganizationApiKeysNativePanel` | OrganizationApiKeysNativePanel | 1 dialogs |
| [ ] | `Screens/300-OrganizationPrivacyNativePanel` | OrganizationPrivacyNativePanel | 1 dialogs, 1 modal |
| [ ] | `Screens/301-OrganizationWorkspaceNativePanel` | OrganizationWorkspaceNativePanel | 2 limits, 1 dialogs |
| [ ] | `Screens/302-InfrastructureViewsNativePanel` | InfrastructureContainersNativePanel, InfrastructureBlocklistNativePanel, NativeInlineStatus | 3 cards, 1 limits, 3 dialogs, 1 modal |
| [ ] | `Screens/302-RepositoryWorkspaceNativePanel` | RepositoryWorkspaceNativePanel | 1 dialogs |
| [ ] | `Screens/302-ThreatIntelligenceOperationsNativePanel` | ThreatIntelligenceOperationsNativePanel | 2 dialogs |
| [ ] | `Screens/303-PublicStatusNativePanel` | PublicStatusNativePanel |  |
| [ ] | `Screens/310-ThreatDeliveryHistoryNativePanel` | ThreatDeliveryHistoryNativePanel | 2 limits, 1 dialogs |
| [ ] | `Screens/320-TrafficRecentNativePanel` | TrafficRecentNativePanel | 3 cards, 1 limits, 1 loops |
| [ ] | `Screens/325-IntegrationsNativePanel` | IntegrationsNativePanel | 1 dialogs |
| [ ] | `Screens/325-SubscriptionNativePanel` | SubscriptionNativePanel |  |
| [ ] | `Screens/325-ThreatRulesNativePanel` | ThreatRulesNativePanel, ThreatRuleTuningNativePanel | 8 limits, 1 loops, 4 dialogs |
| [ ] | `Screens/330-ThreatFindingsNativePanel` | ThreatFindingsNativePanel | 3 limits |
| [ ] | `Screens/330-TrafficMapNativePanel` | TrafficMapNativePanel | 3 cards, 2 limits, 4 loops |
| [ ] | `Screens/331-ThreatIntelligenceWorkbenchNativePanel` | ThreatIntelligenceWorkbenchNativePanel | 2 limits |
| [ ] | `Screens/333-ActorEnrichmentNativePanel` | ActorEnrichmentNativePanel | 3 limits, 1 dialogs |
| [ ] | `Screens/340-ServiceAccountsNativePanel` | ServiceAccountsNativePanel | 1 dialogs |
| [ ] | `Screens/350-PasswordCheckNativePanel` | PasswordCheckNativePanel | 1 limits |
| [ ] | `Screens/350-SupportDeskNativePanel` | SupportDeskNativePanel | 2 dialogs |
| [ ] | `Screens/360-ThesisNativePanel` | ThesisNativePanel | 1 limits |
| [ ] | `Screens/361-ThesisWorkspaceEditor` | ThesisWorkspaceEditor | 2 limits, 5 keys |
| [ ] | `Screens/370-NativeToolsExplorePanel` | NativeToolsExplorePanel |  |
| [ ] | `Screens/370-SecurityScannerNativePanel` | SecurityScannerNativePanel | 3 cards, 2 limits, 1 loops |
| [ ] | `Screens/375-GalleryLibraryNativePanel` | GalleryLibraryNativePanel, GalleryLibraryThumbnail, GalleryLibraryPreview | 3 dialogs, 1 keys |
| [ ] | `Screens/376-ImagesJourneyNativePanel` | ImagesJourneyNativePanel |  |
| [ ] | `Screens/377-DevicePhotoReviewNativePanel` | DevicePhotoReviewNativePanel | 1 dialogs |
| [ ] | `Screens/405-SandboxHistoryNativePanel` | SandboxHistoryNativePanel |  |
| [ ] | `Screens/421-DocumentScannerNativePanel` | DocumentScannerNativePanel, DocumentScannerCameraPreview | 3 cards, 2 dialogs |
| [ ] | `Screens/421-LogsRealtimeNativePanel` | LogsRealtimeNativePanel | 1 loops |
| [ ] | `Screens/422-LogsSearchNativePanel` | LogsSearchNativePanel, LogsDetectionLinks | 1 limits |
| [ ] | `Screens/422-PublicExposureActivityNativePanel` | PublicExposureActivityNativePanel |  |
| [ ] | `Screens/423-LogErrorsNativePanel` | LogErrorsNativePanel | 4 cards, 1 limits |
| [ ] | `Screens/423-SandboxStoredReportNativePanel` | SandboxStoredReportNativePanel | 3 cards |
| [ ] | `Screens/430-DesktopAIWorkspaceNativePanel` | DesktopAIWorkspaceNativePanel | 5 dialogs, 1 modal |
| [ ] | `Screens/431-NativeShareWorkspacePanel` | NativeShareWorkspacePanel | 1 limits, 1 loops, 2 dialogs |
| [ ] | `Screens/432-NativeCDNFilePreviewPanel` | NativeCDNFilePreviewPanel, NativeCDNPDFView |  |
| [ ] | `Screens/432-NativeShareTerminalPanel` | NativeShareTerminalPanel |  |
| [ ] | `Screens/433-NativePublicAlbumPanel` | NativePublicAlbumPanel, NativePublicAlbumTile |  |
| [ ] | `Screens/434-NativeTIDarkwebIndexNativePanel` | NativeTIDarkwebIndexNativePanel | 1 limits |
| [ ] | `Screens/435-NativeSharePreviewView` | NativeSharePreviewView, NativeSharePreviewWebView |  |
| [ ] | `Screens/440-ContainerHostPlansNativePanel` | NativeContainerHostPlansPanel |  |
| [ ] | `Screens/440-NativePublicInfoPanel` | NativePublicInfoPanel | 4 limits, 1 dialogs |
| [ ] | `Screens/441-NativeAccountRoutePanel` | NativeAccountRoutePanel | 4 limits |
| [ ] | `Screens/441-NativeDomainMonitorPanel` | NativeDomainMonitorPanel |  |
| [ ] | `Screens/442-NativeDeveloperOnboardingPanel` | NativeDeveloperOnboardingPanel |  |
| [ ] | `Screens/442-NativeVMConsolePanel` | NativeVMConsolePanel | 1 dialogs |
| [ ] | `Screens/442-PublicArticleNativePanel` | PublicArticleNativePanel |  |
| [ ] | `Screens/443-NativePublicProfilePanel` | NativePublicProfilePanel | 1 limits |
| [ ] | `Screens/443-NativeVMTerminalView` | NativeVMTerminalView, NativeTerminalPointerBridge | 1 loops |
| [ ] | `Screens/444-ThreatIntelligenceOverviewNativePanel` | ThreatIntelligenceOverviewNativePanel | 6 limits |
| [ ] | `Screens/445-NativeCasesWorkspacePanel` | CasesWorkspaceNativePanel | 2 dialogs, 1 modal |
| [ ] | `Screens/446-CasesDevelopmentNativePanel` | CasesDevelopmentNativePanel | 3 limits, 1 dialogs |
| [ ] | `Screens/447-VMAdministrationNativePanel` | VMPlatformAdministrationControls, VMAdministrationControls | 2 dialogs |
| [ ] | `Screens/449-NativeVMAccessPanels` | NativeVMAccessPanel, NativeVMHostOptionsPanel, NativeVMSudoPasswordButton | 1 dialogs, 1 modal |
| [ ] | `Screens/462-NativeAuthenticatorPanel` | NativeAuthenticatorPanel, NativeAuthenticatorCameraPreview, AuthenticatorCodeRow | 1 dialogs, 1 keys |
| [ ] | `Screens/464-NativeFindingsActionsPanel` | NativeFindingsActionsPanel |  |
| [ ] | `Screens/466-ThesisCodeReviewNativePanel` | ThesisCodeReviewNativePanel | 1 loops, 1 dialogs |
| [ ] | `Screens/469-DwmCaseWorkflowPanel` | DwmCaseWorkflowPanel | 2 limits, 2 dialogs |
| [ ] | `Screens/500-DesktopRouteSearchPalette` | DesktopRouteSearchPalette |  |
| [ ] | `Screens/HostInfrastructureDetail` | HostInfrastructureDetail | 2 cards, 1 dialogs |
| [ ] | `Screens/MailAttachmentStrip` | MailAttachmentStrip, MailImagePreview | 1 modal, 3 keys |
| [ ] | `Screens/MailReaderView` | MailReaderView | 2 dialogs, 2 modal, 1 keys |
| [ ] | `Screens/MailRemindersView` | MailRemindersView |  |
| [ ] | `Screens/MailTranslationBanner` | MailTranslationBanner | 1 modal, 1 keys |
| [ ] | `Screens/SandboxLiveWorkspaceNativePanel` | SandboxLiveWorkspaceNativePanel, NativeSandboxWebRTCStreamView, NativeSandboxLiveViewport | 1 limits |
| [ ] | `Screens/VMResourceSummary` | VMNameLabel, VMResourceSummary, VMDeletionCountdown |  |
| [ ] | `Screens/VMUsageFeed` | VMUsageFeed | 1 loops |
| [ ] | `Data/108-DesktopLanguage` | DesktopLanguageButton |  |
| [ ] | `Data/136-MailHTMLBodyView` | MailHTMLBodyView |  |
| [ ] | `Data/137-RateLimitsNativePanel+Part01` | Extension | 4 cards, 2 limits, 1 dialogs |
| [ ] | `Data/137-RateLimitsNativePanel+Part02` | Extension | 1 limits |
| [ ] | `Data/137-RateLimitsNativePanel+Part03` | Extension | 2 limits |
| [ ] | `Data/137-RateLimitsNativePanel` | RateLimitsNativePanel |  |
| [ ] | `Data/152-DatabaseNativePanel` | DatabaseNativePanel | 3 cards, 1 dialogs |
| [ ] | `Data/156-TrafficNativePanel` | TrafficNativePanel | 2 limits, 1 loops |
| [ ] | `Data/242-ServerEndpointStatusCard` | ServerEndpointStatusCard |  |
| [ ] | `Data/268-AgentStatusPill` | AgentStatusPill |  |
| [ ] | `Data/269-UpdateStatusPill` | UpdateStatusPill |  |
| [ ] | `Lib/150-AIModelsNativePanel` | AIModelsNativePanel, AIMetricsNativeContent |  |
| [ ] | `Lib/220-AIClientRow` | AIClientRow |  |
| [ ] | `Lib/241-ServerWorkspace` | ServerWorkspace |  |
| [ ] | `Theme/257-AppearanceOptionButton` | AppearanceOptionButton |  |
| [ ] | `Theme/258-ThemeDiffPreview` | ThemeDiffPreview |  |

Logs pass 47. Internal workspace fixture at 860 and 1340, including the sidebar, event search, expanded message, errors and realtime feed. Sent for visual review. No production events were requested.

Shared Flutter styling review, superseding the previous Flutter visual approvals pending recheck. Settings and Logs were sent for review at 860 and 1340, with an additional Settings pair at 1511×948. Pass 54 uses local AppKit symbol renders and system fonts. Native56 separately captured the macOS release engine using an isolated demo session in Personal. Programmatic navigation into a collapsed category is covered by a widget test. Verify all outstanding states after sign-off.

VM setup recovery pass 60. Empty details before and after plus the new form and typed confirmation were sent at 860 and 1340, both 1x and 2x. Synthetic data only. Review pending.

Pass 62. Restored original Swift group order for implemented destinations. Settings, Logs, expanded event, errors and realtime sidebar comparisons at 860 and 1340. Also sent 1511 Settings and Logs. Explore is new, with initial and revised captures at both widths. Visual review pending. Control and remaining route coverage stay open.

Pass 62 overview review found no new overlaps. Full parity remains open. Pass 64 adds Control, changes the sidebar and makes Control available in Explore. Synthetic initial-state captures at 860, 1340 and 1511 sent for review. No earlier Flutter Control page.

Pass 70. Reader and Reply all with visible CC sent for review at both widths. Narrow toolbar tests cover 320 and 330. Pass 71. Organization Team, sidebar and Explore sent for review with a simulated admin, three members and an invitation. No organization writes or real mail.

Pass 73. Organization Team action, empty invitation form and review sent at 860 and 1340. Synthetic recipients only. Pending approval.

Pass 74. IDE title and shortcut search before/after at 860 and 1340 shared for review. Disabled icon checks use the Swift textSoft color in all three palettes. Local AppKit generated each added symbol. Former IDE labels remain accepted in search.

Pass 76–78. Matched 860 and 1340 Flutter samples at 1× and 2× for Chat, inbox, Mail reader, reply, VM list and detail, host list and detail, monitoring list and case. Sent to App for review, including a second Chat pair after updating the circular actions. These are fixtures using local system fonts and AppKit images. They do not demonstrate release interaction parity.

- [008-DesktopTheme.swift](../Sources/Hanasand/Theme/008-DesktopTheme.swift) supplies 25 palette values per theme. The tests check every component and alpha, plus disabled tint on shared controls. Individual uses, shadows and inherited toolkit states still need comparison.
- [005-DesktopSection.swift](../Sources/Hanasand/Models/005-DesktopSection.swift) supplies the main destination names. [118-Sidebar.swift](../Sources/Hanasand/Components/118-Sidebar.swift) defines the 13/14 pt collapse/expand icons, 14 pt medium tabs, 15 pt regular and semibold row symbols, 18 pt symbol frame, 10 pt gap, 13 pt row labels and 30 pt row height. The Flutter sidebar still uses circular rather than continuous corners on some surfaces. Native default line metrics and tracking need measurement.
- [117-SidebarResizeHandle.swift](../Sources/Hanasand/Components/117-SidebarResizeHandle.swift) specifies a 260 pt default, 210–380 pt drag range, 68 pt collapsed rail, 1 pt hover rule and 9 pt target. Global-coordinate drag and release persistence are tested. The Flutter spring uses the 0.24 response and 0.9 damping ratio from 118. Interruption and reduced motion are widget-tested. No native timing comparison yet.
- [127-CommandDock.swift](../Sources/Hanasand/Components/127-CommandDock.swift) supplies the 32 pt circular buttons, 12 pt medium send and pause, and 17 pt medium upload. Queue entry uses a 160 ms ease-out fade. Exit and row reordering still need comparison.
- [MailReaderView.swift](../Sources/Hanasand/Screens/MailReaderView.swift) uses text for Reply all in the menu. The current Flutter dedicated Reply All icon and Translate and Download controls are differences. Check the [symbol inventory](desktop-symbols.md) before treating a source occurrence as a semantic match.
- Windows and Linux use bundled Inter for proportional UI text, platform-specific code fonts and Material fallback glyphs. Apple fonts and SF Symbols are not bundled. Package tests check glyph availability and the Inter faces and license. These checks cannot establish identical outlines, line breaks, optical sizing, control behavior or motion.
- Open across all platforms: native reference interaction comparisons, focus traversal, contextual menus, editable selection, scroll indicators, toggle and dropdown states, and resolved borders, shadows and transitions on each route. Keep release on hold.

Pass 79–81. Mail Part03 empty inbox, delayed search and no matching results at 860 and 1340 captured in both scales and sent for visual review. Localized search and recovery verified with simulated data. AppKit resolves the tray using the native title2 point size. Direct status and key behavior on real mailboxes are unverified.

Navigation follows 002-Hanasand+NavigateCommands.swift and 005-DesktopSection.swift, with Command+Option on macOS and Control+Alt on other platforms. The retired Dashboard binding remains unassigned. A widget test exercises unavailable Mail, local Documents, Cmd/Ctrl+K, modal focus protection and returning to Settings. Hardware keyboard layouts and OS-reserved key combinations are unverified.

214-IDEEditorTabButton.swift and 210-IDEWorkspace+Part06.swift supply the 11 pt bold file and pin glyphs and 9 pt bold close glyph. Keep OS window chrome, draggable regions, native notifications, popovers and alerts, accessibility and pointer/trackpad behavior open until verified on real builds. Modal focus and synthetic drag tests cover only their named cases.

Pass 83–84. SidebarAccount.swift and SidebarUsageButton.swift supply the 24 pt avatar, 7 pt account inset, 9 pt label gap, 13 pt medium label, separate 10 pt semibold infinity glyph and 2 pt ring. Signed-in profile display is gated on the exact account ID, with the initial while image retrieval is pending or unavailable. Sent paired synthetic account, collapsed rail and usage captures in both widths and scales. The second usage capture fixes trigger overlap. Tested an unrelated profile, collapsed access, popover placement and Escape dismissal. Remote avatar delivery, OS accessibility announcements and the native Swift popover arrow are unverified.

### Window and motion checks, pass 85

- Swift 002, 113 and 116 define the hidden title, full-screen startup, saved normal frame and visibility bounds. The Flutter Mac target now compiles the same 116 coordinator. The isolated capture uses --windowed to prevent a Space transition. Native title controls keep their own hit areas. The compact layout remains available below the Swift 1080-point width.
- Win32 persists only normal workspace bounds in HKCU. GTK remembers normal logical size on close, bounded by the primary work area. The compositor chooses placement. Neither platform forces full screen. Their native window decorations differ from macOS.
- The Swift 117/118 panel sample reached 90% collapsed in 125 ms. Native Flutter Settings measured 117–125 ms at 860, 1340 and 1511 points. The final 1% threshold arrived 17–25 ms earlier in Flutter. This comparison used a Swift panel fixture and the Flutter release renderer. Full-app transitions, hardware gestures, multiple displays and physical scale changes remain open.

### Organization Team, passes 86 and 87

Swift 298 and DesktopAgentModel+OrganizationMembers define invitation actions and role restrictions. Flutter uses the API role content for Editor, hides protected controls, and asks for confirmation even on resend. Pending invitation links are not copied. The synthetic 860 and 1340 captures with 1× and 2× output went to App review. The menus and confirmations are new states. Visual review is pending. No live changes were made.

### Inbox keyboard navigation, pass 88

Swift 135 Part03 defines Up and Down, Enter, Space and select all. The list takes focus on navigation and returns it after reading. Editing search keeps the keys. Arrow movement and checked messages use the accentSoft background. The interactive shell fixture initially moved to Repositories. After fixing focus, the 860 and 1340 fixtures reached selection using Down and Space. App received before and revised inbox captures plus focused and selected states at both scales. Visual approval pending. These checks used synthetic data.

Native CI for 66b3732 passed on Ubuntu 51960239465 (X11 relaunch at 860 and 1340), Windows 51960242514 (860 by 600 relaunch, installer and test MSIX), and macOS 51960245641 (unsigned build and tests). These runs predate the Team, Support and Mail changes.

### Control history, pass 89

Swift 163, 167, 271 and DesktopAgentModel+ApprovalsAndRunHistory establish the 24-entry bound, eight displayed rows, command and error symbols and actions. Flutter records normalized public health summaries and diagnostic copies under separate account and organization keys. Run again repeats the public status check. No local prompt, approval or configured management actions are implied. Empty history stays hidden. The 860 and 1340 comparisons at 1× and 2× used synthetic success and failure responses. App review is pending.

An isolated two-process AppKit probe compiled the same 116 coordinator with fullscreen disabled and recovered an 800×550 normal frame at (100, 140) using a temporary preferences key. This exercises the native coordinator, not the installed app or fullscreen transitions.

## Newly restored website overview route

The authenticated website landing route `/dashboard` and Swift route `/dashboard` now have a matching Flutter `Overview` destination. The Flutter screen reads `GET /api/findings/product` and `GET /api/cases?summary=true&openOnly=true` through the authenticated desktop session, sends the selected organization scope on both reads, and rejects a snapshot whose `tenantId` does not match the active user or organization. The view preserves its last snapshot while retrying and reports case-summary failure independently. A scoped regression test covers response fields, tenant validation, case count validation, route aliases, and visible metrics.

The capture route `top-overview` uses the same synthetic monitoring snapshot in Swift and Flutter; no real account data or writes are used. Flutter now has a separate authenticated Findings route backed by `GET /api/findings/alerts`, with tenant and organization validation, source text scrubbing, local search/review filters, and cursor paging. The overview action opens Findings. The Findings screen has unit/widget coverage and a synthetic `top-findings` capture route; native CI and visual review are still pending for this commit. The website `/watchlists` destination remains a separate route gap; the empty-overview state does not pretend that an unrelated page creates a watchlist.
