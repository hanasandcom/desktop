# Desktop symbol inventory

Every row identifies a platform difference. macOS requests AppKit symbols. Windows and Linux use the named Material glyphs. The local logo is shared byte for byte. An exact string occurrence in Swift is a starting point for review. It does not verify the intended control, weight, rendering mode or state. Rows without a Swift literal need source review.

AppKit | Portable glyph | Flutter files | Example Swift literal
---|---|---|---
`plus` | `add` | gallery_toolbar, vm_details, vm_inventory, mail_setup, organization_team, profile_ssh, projects_pane | 142-SharesNativePanel+Part02.swift L81
`bell.badge` | `add_alert_outlined` | mail_pane | 301-OrganizationWorkspaceNativePanel.swift L163
`photo.badge.plus` | `add_photo_alternate_outlined` | chat_pane, gallery_toolbar | 127-CommandDock.swift L79
`face.smiling` | `add_reaction_outlined` | mail_pane | MailReaderView.swift L175
`infinity` | `all_inclusive` | navigation | SidebarUsageButton.swift L17
`archivebox` | `archive_outlined` | mail_pane | 325-IntegrationsNativePanel.swift L171
`arrow.left` | `arrow_back` | chat_pane, documents_pane, mail_extras, mail_pane, mail_setup, detail, repositories_pane, help_pane, support_pane | 442-PublicArticleNativePanel.swift L138
`arrow.down` | `arrow_downward` | projects_pane | 446-CasesDevelopmentNativePanel.swift L92
`arrow.right` | `arrow_forward` | documents_pane | 012-DesktopAction.swift L54
`arrow.up.right` | `arrow_outward` | chat_targets, repositories_pane | 302-RepositoryWorkspaceNativePanel.swift L138
`paperplane.fill` | `arrow_upward` | chat_pane | 432-NativeShareTerminalPanel.swift L79
`tray` | `assignment_outlined` | destinations | 243-UpdatesWorkspace.swift L27
`paperclip` | `attach_file` | chat_mail, mail_pane | 135-MailNativePanel+Part05.swift L58
`paperclip` | `attachment` | mail_pane | 135-MailNativePanel+Part05.swift L58
`sparkles` | `auto_awesome` | chat_pane, navigation | 005-DesktopSection.swift L46
`sparkles` | `auto_awesome_outlined` | vm_create_fields | 005-DesktopSection.swift L46
`chart.bar` | `bar_chart` | chat_visual | 182-BrowserWorkspace+Part03.swift L64
`book.closed` | `book_outlined` | destinations, articles | 442-PublicArticleNativePanel.swift L55
`photo.badge.exclamationmark` | `broken_image_outlined` | chat_browser_surface, gallery_image | 375-GalleryLibraryNativePanel.swift L791
`ladybug` | `bug_report_outlined` | project_search | 423-LogErrorsNativePanel.swift L149
`building.2` | `business` | main | 299-OrganizationApiKeysNativePanel.swift L60
`calendar` | `calendar_today_outlined` | gallery_pane | 442-PublicArticleNativePanel.swift L179
`camera` | `camera_alt_outlined` | scan_camera | 421-DocumentScannerNativePanel.swift L36
`xmark.circle` | `cancel_outlined` | pending_invites | 421-DocumentScannerNativePanel.swift L157
`sparkles` | `chat_bubble_outline` | destinations | 005-DesktopSection.swift L46
`checkmark` | `check` | gallery_pane, local_review, logs, mail_extras, mail_pane, main, notes_pane, support_pane | 299-OrganizationApiKeysNativePanel.swift L148
`checkmark.circle.fill` | `check_circle` | status_pane | MailAttachmentStrip.swift L66
`chevron.left` | `chevron_left` | document_review, gallery_pane | MailAttachmentStrip.swift L115
`chevron.right` | `chevron_right` | chat_mail, document_review, explore, gallery_pane, host_panel, main, api_pane, help_pane, support_pane | 298-HostsNativePanel.swift L192
`circle.fill` | `circle` | chat_targets, host_panel, vm_inventory, mail_pane | 423-SandboxStoredReportNativePanel.swift L184
`circle` | `circle_outlined` | gallery_pane | MailAttachmentStrip.swift L66
`xmark.circle.fill` | `clear` | vm_create_fields, mail_pane, status_pane | 298-HostsNativePanel.swift L99
`line.3.horizontal.decrease` | `clear_all` | project_terminal | 141-VMsNativePanel.swift L184
`xmark` | `close` | chat_pane, chat_targets, document_review, scan_camera, gallery_pane, gallery_toolbar, local_review, host_details, vm_console, vm_inventory, mail_pane, mail_setup, disk_review, editor_actions, editor_tabs, project_search, project_terminal, projects_pane, api_pane | 325-IntegrationsNativePanel.swift L200
`curlybraces.square` | `code` | destinations | 005-DesktopSection.swift L50
`chevron.left.forwardslash.chevron.right` | `code_outlined` | editor_tabs | 440-NativePublicInfoPanel.swift L989
`desktopcomputer` | `computer_outlined` | chat_targets | 168-MacWorkspace.swift L20
`circle.lefthalf.filled` | `contrast` | settings_view | 003-AppearancePreference.swift L11
`doc.on.doc` | `copy` | control, album_dialog, vm_details, api_pane | 449-NativeVMAccessPanels.swift L35
`folder.badge.plus` | `create_new_folder_outlined` | gallery_toolbar | 431-NativeShareWorkspacePanel.swift L282
`moon.fill` | `dark_mode` | settings_view | 003-AppearancePreference.swift L10
`curlybraces` | `data_object` | editor_tabs | 011-DesktopAgentModel+Computed.swift L125
`trash` | `delete_outline` | chat_queue, documents_pane, gallery_pane, gallery_toolbar, local_review, mail_pane, mail_setup, notes_pane, profile_ssh | 002-Hanasand+MailCommands.swift L79
`doc.viewfinder` | `description_outlined` | destinations | 005-DesktopSection.swift L52
`server.rack` | `dns_outlined` | chat_targets, destinations, vm_inventory | 005-DesktopSection.swift L54
`doc.viewfinder` | `document_scanner_outlined` | documents_pane | 005-DesktopSection.swift L52
`arrow.down.to.line` | `download` | updates | Difference — 243 Updates has no matching glyph. Flutter adds verified package save.
`arrow.down.to.line` | `download_outlined` | mail_pane | Difference — MailAttachmentStrip.swift L103 uses a text Download action.
`square.and.pencil` | `edit_note` | notes_pane | 151-NotesNativePanel.swift L173
`pencil` | `edit_outlined` | chat_queue, gallery_toolbar | 302-InfrastructureViewsNativePanel.swift L351
`square.and.pencil` | `edit_square` | chat_history, chat_pane, mail_pane | 151-NotesNativePanel.swift L173
`chevron.down` | `expand_more` | explore, album_dialog, main, support_filters | MailAttachmentStrip.swift L38
`heart.fill` | `favorite` | gallery_pane | 375-GalleryLibraryNativePanel.swift L860
`heart` | `favorite_border` | gallery_pane | 375-GalleryLibraryNativePanel.swift L125
`square.and.arrow.down` | `file_download_outlined` | documents_pane | 423-SandboxStoredReportNativePanel.swift L40
`doc` | `file_open_outlined` | projects_pane | 302-RepositoryWorkspaceNativePanel.swift L222
`line.3.horizontal.decrease.circle` | `filter_alt` | gallery_pane | 421-LogsRealtimeNativePanel.swift L171
`line.3.horizontal.decrease` | `filter_list` | mail_pane, support_pane | 141-VMsNativePanel.swift L184
`magnifyingglass` | `find_replace` | projects_pane | 446-CasesDevelopmentNativePanel.swift L195
`arrow.up.left.and.arrow.down.right` | `fit_screen_outlined` | document_review | 298-HostConsoleView.swift L67
`folder.fill` | `folder` | repositories_pane | 302-RepositoryWorkspaceNativePanel.swift L157
`bubble.left.and.bubble.right` | `forum_outlined` | support_discord | 350-SupportDeskNativePanel.swift L276
`folder` | `folder_open` | gallery_pane, projects_pane | 435-NativeSharePreview.swift L41
`folder` | `folder_outlined` | repositories_pane | 435-NativeSharePreview.swift L41
`text.alignleft` | `format_align_left` | editor_tabs | 442-PublicArticleNativePanel.swift L185
`arrowshape.turn.up.right` | `forward` | mail_pane | MailReaderView.swift L65
`questionmark.circle` | `help_outline` | destinations, status_pane | 132-DashboardOverviewNativePanel.swift L364
`clock.arrow.circlepath` | `history` | chat_pane, notes_pane | 141-VMsNativePanel.swift L369
`house` | `home_outlined` | navigation | 182-BrowserWorkspace+Part02.swift L47
`photo` | `image_outlined` | chat_images | 375-GalleryLibraryNativePanel.swift L126
`tray` | `inbox_outlined` | mail_pane | 243-UpdatesWorkspace.swift L27
`doc` | `insert_drive_file_outlined` | gallery_pane, repositories_pane | 302-RepositoryWorkspaceNativePanel.swift L222
`swift` | `integration_instructions_outlined` | editor_tabs | 432-NativeCDNFilePreview.swift L16
`chevron.down` | `keyboard_arrow_down_rounded` | member_actions | MailAttachmentStrip.swift L38
`sun.max` | `light_mode_outlined` | settings_view | 003-AppearancePreference.swift L12
`link` | `link` | album_dialog | 446-CasesDevelopmentNativePanel.swift L169
`lock` | `lock_outline` | vm_details | 340-ServiceAccountsNativePanel.swift L88
`rectangle.portrait.and.arrow.right` | `logout` | gallery_toolbar, settings_view | 250-SettingsWorkspace.swift L34
`envelope` | `mail_outline` | chat_mail, destinations | 005-DesktopSection.swift L51
`envelope.open` | `mark_email_read_outlined` | mail_pane | MailReaderView.swift L101
`envelope.badge` | `mark_email_unread_outlined` | mail_pane | 441-NativeAccountRoutePanel.swift L519
`book` | `menu_book_outlined` | destinations | 143-ArticlesNativePanel.swift L299
`waveform.path.ecg` | `monitor_heart_outlined` | control, destinations | 138-RecentTestsNativePanel+Part02.swift L200
`ellipsis` | `more_horiz` | chat_history, chat_queue, chat_targets, documents_pane, vm_inventory, mail_actions, main, detail, projects_pane, repositories_pane | 142-SharesNativePanel+Part02.swift L193
`ellipsis.curlybraces` | `more_horiz_outlined` | editor_tabs | 209-IDEWorkspaceModel+Part06.swift L46
`note.text` | `notes` | destinations | 011-DesktopAgentModel+Computed.swift L82
`bell.badge` | `notifications_active` | mail_pane | 301-OrganizationWorkspaceNativePanel.swift L163
`bell` | `notifications_none` | mail_pane | 135-MailNativePanel+Part01.swift L177
`arrow.up.right.square` | `open_in_new` | vm_create_fields | 446-CasesDevelopmentNativePanel.swift L134
`paintpalette` | `palette_outlined` | editor_tabs | 209-IDEWorkspaceModel+Part06.swift L47
`pause.fill` | `pause_rounded` | chat_pane | 292-AutomationsNativePanel.swift L405
`person.2` | `people_outline` | destinations, gallery_pane, gallery_toolbar | 301-OrganizationWorkspaceNativePanel.swift L223
`person` | `person_outline` | destinations, main | VMResourceSummary.swift L44
`person.crop.circle.badge.minus` | `person_remove` | member_actions | 298-OrganizationMembersNativePanel.swift L279
`person.badge.minus` | `person_remove_outlined` | album_dialog | 430-DesktopAIWorkspaceNativePanel.swift L543
`rectangle.stack` | `photo_album_outlined` | gallery_pane | 375-GalleryLibraryNativePanel.swift L410
`photo.on.rectangle.angled` | `photo_library_outlined` | destinations, gallery_pane, gallery_toolbar | 005-DesktopSection.swift L53
`photo` | `photo_outlined` | gallery_pane | 375-GalleryLibraryNativePanel.swift L126
`doc.richtext` | `picture_as_pdf_outlined` | documents_pane | 442-PublicArticleNativePanel.swift L124
`play.fill` | `play_arrow` | project_terminal | 210-IDEWorkspace+Part09.swift L32
`play` | `play_arrow_outlined` | chat_vm | 296-OrganizationWatchlistsNativePanel.swift L168
`list.bullet.rectangle` | `playlist_add` | editor_tabs, project_terminal | 301-OrganizationWorkspaceNativePanel.swift L223
`power` | `power_settings_new` | chat_power | 150-AIMetrics.swift L147
`globe` | `public` | chat_browser, editor_tabs | 182-BrowserWorkspace+Part03.swift L17
`pin.fill` | `push_pin` | chat_history, editor_tabs | 210-IDEWorkspace+Rail01.swift L123
`pin` | `push_pin_outlined` | gallery_pane, gallery_toolbar, editor_tabs | 375-GalleryLibraryNativePanel.swift L454
`circle` | `radio_button_unchecked` | mail_pane | MailAttachmentStrip.swift L66
`doc.text.magnifyingglass` | `receipt_long_outlined` | destinations | 138-RecentTestsNativePanel+Part02.swift L149
`arrow.clockwise` | `refresh` | album_dialog, gallery_image, gallery_pane, vm_details, vm_inventory, mail_extras, mail_pane, mail_setup, main, cases, notes_pane, organization_team, profile_ssh, projects_pane, repositories_pane, activity, api_pane, status_pane, support_pane, updates | 299-OrganizationApiKeysNativePanel.swift L70
`arrow.clockwise` | `refresh_rounded` | logs | 299-OrganizationApiKeysNativePanel.swift L70
`minus.circle` | `remove_circle_outline` | gallery_pane, vm_details | 202-IDEGitChange.swift L21
`arrowshape.turn.up.left` | `reply` | mail_pane | MailReaderView.swift L64
`arrowshape.turn.up.left.2` | `reply_all` | mail_pane | Difference — MailReaderView.swift L146 uses a text Reply all action.
`arrow.clockwise` | `restart_alt` | chat_power, chat_vm | 299-OrganizationApiKeysNativePanel.swift L70
`arrow.counterclockwise` | `restore` | gallery_pane | 157-UploadNativePanel.swift L55
`rotate.right` | `rotate_right` | document_review, documents_pane | Difference — 170-DocumentWorkspace.swift L85 and L113 use text Rotate actions.
`dot.radiowaves.left.and.right` | `rss_feed` | destinations | 138-RecentTestsNativePanel+Part02.swift L172
`square.and.arrow.down` | `save_outlined` | projects_pane | 423-SandboxStoredReportNativePanel.swift L40
`clock` | `schedule` | articles | 442-PublicArticleNativePanel.swift L182
`magnifyingglass` | `search` | chat_targets, destinations, vm_inventory, mail_pane, main, cases, navigation, project_search, projects_pane | 446-CasesDevelopmentNativePanel.swift L195
`magnifyingglass` | `search_off` | mail_pane | 446-CasesDevelopmentNativePanel.swift L195
`magnifyingglass` | `search_rounded` | desktop_style | 446-CasesDevelopmentNativePanel.swift L195
`checkmark.circle` | `select_all` | mail_pane | 138-RecentTestsNativePanel+Part02.swift L35
`paperplane` | `send_outlined` | chat_queue, mail_pane, pending_invites | 310-ThreatDeliveryHistoryNativePanel.swift L140
`gearshape` | `settings_outlined` | mail_pane | 005-DesktopSection.swift L56
`chart.xyaxis.line` | `show_chart` | chat_visual | 141-VMsNativePanel.swift L465
`folder` | `source_outlined` | destinations | 435-NativeSharePreview.swift L41
`star.fill` | `star` | mail_pane, support_pane | MailReaderView.swift L52
`star` | `star_border` | mail_pane, support_pane | MailReaderView.swift L52
`stop.fill` | `stop` | project_terminal | 210-IDEWorkspace+Part09.swift L26
`stop.circle` | `stop_circle_outlined` | vm_console | 447-VMAdministrationNativePanel.swift L29
`stop` | `stop_outlined` | chat_vm | 034-DashboardVM.swift L80
`arrow.turn.down.right` | `subdirectory_arrow_right` | chat_pane, chat_queue | 298-OrganizationMembersNativePanel.swift L256
`questionmark.bubble` | `support_agent` | destinations | 011-DesktopAgentModel+Computed.swift L74
`arrow.left.arrow.right` | `swap_horiz` | vm_management | 449-NativeVMAccessPanels.swift L141
`terminal` | `terminal` | control, control_history, host_details, vm_details, editor_tabs, project_terminal, projects_pane | 162-IDELaunchpadWorkspace.swift L23
`doc.plaintext` | `text_snippet_outlined` | editor_tabs | 209-IDEWorkspaceModel+Part06.swift L53
`hand.thumbsdown` | `thumb_down_outlined` | help_pane | 440-NativePublicInfoPanel.swift L786
`hand.thumbsup` | `thumb_up_outlined` | help_pane | 440-NativePublicInfoPanel.swift L785
`translate` | `translate` | mail_pane | Difference — MailTranslationBanner.swift L24 uses a text Translate action.
`slider.horizontal.3` | `tune` | destinations | 005-DesktopSection.swift L47
`arrow.uturn.backward` | `undo` | local_review, support_pane | 151-NotesNativePanel.swift L294
`chevron.up.chevron.down` | `unfold_more_rounded` | logs | Difference — 148-LogsNativePanel.swift L74–85 uses native Picker indicators.
`arrow.triangle.2.circlepath` | `update` | destinations | 005-DesktopSection.swift L55
`square.and.arrow.up` | `upload_outlined` | gallery_toolbar | 421-DocumentScannerNativePanel.swift L169
`checkmark.seal.fill` | `verified` | settings_view | 243-UpdatesWorkspace.swift L27
`sidebar.left` | `view_sidebar_outlined` | mail_pane, main, notes_pane, projects_pane | 151-NotesNativePanel.swift L168
`exclamationmark.triangle.fill` | `warning` | status_pane | 422-LogsSearchNativePanel.swift L224
`exclamationmark.triangle` | `warning_amber_outlined` | control_history | 204-IDEProblemMarker.swift L22
`rectangle.3.group` | `workspaces_outline` | destinations | 005-DesktopSection.swift L49
`plus.magnifyingglass` | `zoom_in` | document_review | Difference — 170-DocumentWorkspace.swift has no matching zoom icon.
`minus.magnifyingglass` | `zoom_out` | document_review | Difference — 170-DocumentWorkspace.swift has no matching zoom icon.
