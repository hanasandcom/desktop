# Desktop source review, routes 1–57

The order follows `Components/130-NativeDashboardDetail.swift` under `Sources/Hanasand`. The first column identifies paths, including aliases, rather than unique panels. References point to the Swift sources inspected before the follow-up edits. The numbers in the source column identify lines within the indicated file in `Screens`, except for explicit directory prefixes. The review covers code paths. No screenshot, server authorization or running-window result is implied. Recheck items are proposed exercises with synthetic data.

## Public pages

`Models/440-NativePublicInfo.swift` lines 90–102 resolve all thirteen pages. Components/130 suppresses the shared title on public pages. The following line references use `440-NativePublicInfoPanel.swift` unless otherwise specified.

| Path | Source lines | Observed behavior and recheck |
|---|---|---|
| `/` | 211–213, 439–481, 587–620 | A 460-point hero precedes the exposure feed. Check how much activity remains above the fold. The home FAQ is a preview with a separate full FAQ. |
| `/about` | 145–149, 318–402 | Dedicated introduction, focus section and linked pages. Check wrapping of the long heading at narrow widths. |
| `/contact` | 278–291, 1098–1156 | The form stacks when the two columns do not fit. Name, email and minimum lengths gate submission. Check draft preservation and field focus when resizing. |
| `/faq` | 122–130, 660–699, 785–824 | Live category and text matching, explicit search, empty state and answer feedback. Verify clearing a filter restores the expected expanded item. |
| `/cookies` | 223–249, 253–269, Models/440 lines 166–179 | Nine policy sections precede the settings link. Consider earlier access to settings while retaining all policy text. |
| `/cookie-settings` | 151–157, 965–993 | The IDE-draft clear confirmation is scoped. The explanation that Notes are preserved is repeated in the local storage panel. |
| `/privacy` | 176–194, 223–249, Models/440 lines 189–212 | Repeated group panels contain selectable policy paragraphs. Verify text wrapping and reading order for long content. |
| `/terms` | 223–249, Models/440 lines 215–245 | Each section fills available width and includes selectable text. Verify scrolling and keyboard selection through the final section. |
| `/reserved-usernames` | 215–216, 833–848 | The panel renders the entire exact-name list, with its count and lookalike context. Check scanning and wrapping of longer names. |
| `/pricing` | 851–888 | Plan layout includes host plans. Buy actions depend on authentication and are disabled during checkout or token impersonation. Check restricted state without initiating payment. |
| `/solutions/scanner` | 198–202, 891–920 | The three fixed columns require at least 688 points before padding. Check clipping in the narrow workspace. |
| `/solutions/security-monitoring` | 904–948 | Same column constraint, plus a side-by-side event example and scope panel. Verify horizontal overflow and code selection. |
| `/security.txt` | 223–249, Models/440 lines 295–307 | Static contact metadata includes an expiry and canonical address. Contact text is selectable. Check freshness and whether direct mail access is needed. |

## Workspace, incidents and organization

| Path | Source and lines | Observed behavior and recheck |
|---|---|---|
| `/dashboard` | 132-DashboardOverviewNativePanel 36–39, 222–225, 265, 303–305 | Four leading cards, another group of three status cards and separate refresh actions. Check which summaries are useful at narrow sizes and keep distinct refresh scopes. |
| `/cases` | 445-NativeCasesWorkspacePanel 136–205, 245–286 | Combined feeds include explicit Open, merge selection, create sheet, more pages and uncertain-write recovery. Check selection after organization change and keep recovery locks. |
| `/cases/intelligence` | 295-IntelligenceCasesNativePanel 73–118 | Paged list, explicit open, initial-ID task and detail actions. Check same-path ID replacement. Keep read-only and impersonation guards. |
| `/documents/scanner` | 421-DocumentScannerNativePanel 35–37, 86–128 | Three summary cards precede the page controls. Verify keyboard reordering and delete versus clear confirmations. |
| `/scan` | 421-DocumentScannerNativePanel 147–176 | Same camera, capture and PDF export surface. Retain both links and differentiate the local Documents import workspace. |
| `/status` | 303-PublicStatusNativePanel 25–48, 62–82 | The section picker stacks with refresh. The incident task starts polling. Check incident changes without a section change and background activity. |
| `/monitor` | 441-NativeDomainMonitorPanel 48–50, 101–124 | Initial snapshot, workspace change and filter reset have separate handlers. Test switching scope while loading and retaining a usable clear action. |
| `/ti/darkweb/index` | 434-NativeTIDarkwebIndexNativePanel 19–78, 123–139, 247, 320–326 | Source map and search are separate groups. Rankings cap at eight. Canonical links have a URL check. Check Enter, Clear and returning from intelligence detail. |
| `/activity` | 422-PublicExposureActivityNativePanel 17–36, 44–74, 146 | Separates applied filters from editing and uses applied values for pagination. Verify no mixing of old and new searches after Clear. |
| `/ai/workspace` | 430-DesktopAIWorkspaceNativePanel 44–62, 68–112 | Side rail has a 210-point minimum. Check conversation and share handoff at narrow width, support sheet dismissal and collaborator confirmations. |
| `/organization-workspace` | 301-OrganizationWorkspaceNativePanel 77–100, 132, 187, 221–227 | Shared tabs, six-row overview and organization-aware links. Verify drill-down retains the chosen organization. |
| `/organizations/settings` | 301-OrganizationWorkspaceNativePanel 229–257 | Owner/admin draft, retention validation, reset and save confirmation. Check an uncancelled refresh cannot silently replace edits. |
| `/organizations/events` | 301-OrganizationWorkspaceNativePanel 269–317 | Five summary counts plus six scope lists. Check unavailable sources stay distinct from legitimate empty results. |
| `/organizations/activity` | 301-OrganizationWorkspaceNativePanel 372, 529 | The rendering loop caps activity at 120. Check whether the service can return more and whether older activity remains reachable. |
| `/organizations` | 297-OrganizationDirectoryNativePanel 184–223, 255, 340–345 | Directory embeds members and loads on task. Dashboard data loading also handles this path. Check duplicate fetches and stale membership handling. |
| `/organizations/team` | 298-OrganizationMembersNativePanel 115–141 | Membership gates invitations and actions. Filter and route focus reset on switching organizations. Recheck pending member confirmation across that switch. |

## Intelligence, access and developer tools

| Path | Source and lines | Observed behavior and recheck |
|---|---|---|
| `/ti` | 295-ThreatIntelligenceNativePanel 79, 113–175, 276 | Scope and active phase guard search. Keep guest search available separately from signed-in saved searches. |
| `/ti/overview` | 444-ThreatIntelligenceOverviewNativePanel 79–87, 107, 151, 191 | Six sources, six runs and eight captures are summary samples. Keep dedicated list links accessible. |
| `/ti/workbench` | 331-ThreatIntelligenceWorkbenchNativePanel 20–33, 56, 70, 91 | Findings and cases each show three records with navigation to full lists. Check action row fit and correct organization in each link. |
| `/ti/enrichment` | 333-ActorEnrichmentNativePanel 42–46, 74–77, 180–203 | Manual run is gated and confirmed. Recent snapshots use fixed preview sizes. Verify denied roles cannot queue runs. |
| `/ti/activity` | 333-ActorEnrichmentNativePanel 36–42, 144–149, 265–293, 328 | Search resets page, profiles use 50-row requests and events use 25-row pages. A busy load rejects additional requests. Check rapid searches. |
| `/ti/profiles` | 302-ThreatIntelligenceOperationsNativePanel 1096–1112, 1295–1302 | Organization profiles filter an actor directory locally, public search pages use a client request. Verify transitions keep those datasets separate. |
| `/ti/sources` | 302-ThreatIntelligenceOperationsNativePanel 167–193, 219–235, 1033, 1075, 1225–1254 | Source changes use confirmation and loaded-source checks. The busy guard can skip a filter change. Test changing source while a prior lookup is pending. |
| `/ti/runs` | 302-ThreatIntelligenceOperationsNativePanel 561, 677–681, 1138–1145 | Run pages also request the first operational-source page. Verify metadata fallback for sources outside that page. |
| `/ti/captures` | 302-ThreatIntelligenceOperationsNativePanel 601–611, 790–794, 1146–1150 | Read-only metadata pages replace the snapshot. Check navigation to previous pages and avoid exposing capture bodies. |
| `/ti/timeliness` | 302-ThreatIntelligenceOperationsNativePanel 241–249, 900–938, 1151–1162 | Cursor loading replaces records. Verify return to earlier entries and clear evidence drafts on tenant switch. |
| `/watchlists` | 296-OrganizationWatchlistsNativePanel 92–117 | A successful deep link explicitly reloads after changing organization and the change observer also reloads. Keep active membership checks and one reload. |
| `/organization-api-keys` | 299-OrganizationApiKeysNativePanel 59–97 | Active owner/admin verification and impersonation rejection precede management. Preserve deliberate one-time secret clearing on inactivity. |
| `/api` | 298-APIReferenceNativePanel 18–36, 72–98, 121–143 | Routes and schemas use incremental expansion. Reference state invalidates on disappearance. Recheck pagination after switching filters. |
| `/api/openapi` | 298-APIReferenceNativePanel 11, 86, 245–250 | JSON is a section of the same reference panel with bounded Previous and Next. Check first and last pages after updating the contract. |
| `/developers` | 442-NativeDeveloperOnboardingPanel 19–41, 77–113 | Steps and key actions stack on smaller screens. First request example uses published contract details. Verify offline fallback and restricted account navigation. |
| `/public-profile` | 443-NativePublicProfilePanel 78–92, 187–203 | Missing ID and missing authentication share one message. Request completion writes directly to view state. Check account and rapid profile changes. |

## Sandbox and media

| Path | Source and lines | Observed behavior and recheck |
|---|---|---|
| `/sandbox` | SandboxLiveWorkspaceNativePanel 88, 179, 290, 429–436 and 405-SandboxHistoryNativePanel 140–166 | Credential changes stop the live context. History and quota load together. Check report selection after switching accounts and keep Stop accessible. |
| `/sandbox/result` | 423-SandboxStoredReportNativePanel 25, 51–60, 127, 212–235 | Run selection drives both an observer and a task. The busy guard can discard the newest selection. Use one load owner. |
| `/sandbox/report` | 423-SandboxStoredReportNativePanel 28–45, 145–152, 212–235 | The report and export depend on mutable loaded state. Ensure old report data cannot be exported after route or account replacement. |
| `/pwned` | 350-PasswordCheckNativePanel 16–49, 76–80 | Local hash and hash-check inputs are distinct. The input permits more than the stated 40 characters. Verify invalid lengths and cleanup with synthetic values only. |
| `/support` | 350-SupportDeskNativePanel 123–126, 260–263, 471, 591 | Guest and authenticated live connections each check visibility and active phase. Verify draft retention and a single reconnect. |
| `/thesis` | 360-ThesisNativePanel 21–41, 51–60, 86–87 and 466-ThesisCodeReviewNativePanel 110, 269 | Edit and conflict handling preserve read-only restrictions. Check source inventory polling during inactivity and draft conflict decisions. |
| `/tools` | 370-NativeToolsExplorePanel 20–49 and Models/370-NativeToolsCatalog 10–47 | Search includes both action arrays and groups by known categories. Check scope and uncategorized destinations against the sidebar. |
| `/authenticator` | 462-NativeAuthenticatorPanel 43–57, 97–111, 156–166, 377 | QR image and camera entry, deletion confirmation and one-second code display. Verify camera stops when appropriate and no sensitive data enters screenshots. |
| `/traffic/map` | 330-TrafficMapNativePanel 52–54, 113–127, 486–560 | Three leading counts plus a clock and transport loops. No scene-phase condition in those loops. Verify reconnect behavior and pause avoidable work while inactive. |
| `/images/library` | 376-ImagesJourneyNativePanel 6–12 and 375-GalleryLibraryNativePanel 267–346, 799, 889 | Gallery handles identity, album queries, scroll position, tile and preview tasks. Verify selected preview closes on account change and distinguish local image review. |
| `/cdn/files` | 432-NativeCDNFilePreviewPanel 17–63, 75–108 | Impersonation suppresses account credentials. File-ID-only loading can retain stale private previews while switching accounts. Check PDF, text, video and Save copy. |
| `/shared/album` | 433-NativePublicAlbumPanel 23–74, 140–191, 224 | The baseline displayed the share token in the subtitle. Removed immediately without capturing secrets. Recheck query pagination and rapid photo or video switching. |

**Capture exception.** The shared-album subtitle was a credential exposure. No real album, production link, or screenshot of the old state was used. The source observation is separate from visual approval.
