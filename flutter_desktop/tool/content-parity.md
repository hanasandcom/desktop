# Desktop content verification

From flutter_desktop in a complete checkout, run
`flutter test tool/module_sources_test.dart` for Swift symbol references and
`flutter test test/portable_font_test.dart test/gallery test/projects test/public test/notes`
for behavior and bundled font checks. The source test reads the Swift files
directly, so it runs separately from builds with only Flutter sources.

| Swift reference under Sources/Hanasand | Flutter scope | Verified values or remaining difference |
| --- | --- | --- |
| Theme/008-DesktopTheme.swift | desktop_theme.dart | Semantic palette, including textSecondary = textMuted, textTertiary = textSoft and green = success. Service status tests cover all three themes. |
| Screens/151-NotesNativePanel.swift, notesSidebar | notes/notes_pane.dart | 3 pt spacing, 8 pt inset, radius 6, sidebarSelected. Flutter uses 13 bold and 10 regular for headline and caption. Verify resolved native metrics. Draft preview retained. |
| Screens/302-RepositoryWorkspaceNativePanel.swift, projectRowContent and treeRow | projects/repositories_pane.dart | 28 pt folder surface, radius 8, 10 pt row gap, 4 pt text gap, 13 semibold and 11 medium. Tree uses 11 medium mono, gap 6, depth step 14 with narrow width cap. Ellipsis differs from Swift middle truncation. Deletion remains in overflow. |
| Screens/377-DevicePhotoReviewNativePanel.swift, DevicePhotoReviewSwipe and photoCard | gallery/review_swipe.dart | 12 pt drag start, horizontal displacement greater than 110 pt and vertical magnitude, 15% vertical movement, rotation clamped to 10 degrees, 12 inset, 14 radius, divider stroke 1. Return uses a 180 ms Flutter spring with 0.15 bounce. Native spring equivalence unverified. Reduced motion resets immediately. |
| Screens/303-PublicStatusNativePanel.swift, statusSymbol and statusColor | public/status_pane.dart | Four status symbols and semantic colors, including unknown and stale readings. |
| Screens/170-DocumentWorkspace.swift, 421-DocumentScannerNativePanel.swift, 298-APIReferenceNativePanel.swift, 422-PublicExposureActivityNativePanel.swift and 210-IDEWorkspace+Rail04.swift | documents, public and projects | Source checks cover import, export, clear, camera, refresh, open folder and new scratch symbols. Other toolbar states still need comparison. |

The renderer requests SF Symbols on macOS. Windows and Linux require portable
artwork. Inter 4.1 is the portable UI face. Do not package Apple font files or
symbol captures. Monospaced editor text uses platform-specific fonts.
These checks cannot establish native font fallback, tracking, line height,
corner curves, shadows, hit testing, selection, context menu placement or
transition timing. Compare actual builds at matching logical sizes and display
scales before marking those items complete.
