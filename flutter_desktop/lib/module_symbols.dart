import 'package:material_ui/material_ui.dart';

// Separate semantic keys for 170-DocumentWorkspace and the IDE task picker.
final moduleSymbols = <IconData, String>{
  Icons.grid_view_outlined: 'square.grid.2x2',
  Icons.remove: 'minus',
  Icons.crop_free: 'viewfinder',
  Icons.edit: 'pencil',
  Icons.horizontal_rule: 'line.diagonal',
  Icons.north_east: 'arrow.up.right',
  Icons.crop_square: 'rectangle',
  Icons.format_color_fill: 'highlighter',
  Icons.title: 'textformat',
  Icons.share: 'square.and.arrow.up',
  Icons.print: 'printer',
  Icons.screenshot_monitor: 'camera.viewfinder',

  // 442-PublicArticleNativePanel
  Icons.book_outlined: 'book.closed',
  Icons.article_outlined: 'doc.richtext',
  Icons.schedule: 'clock',
  Icons.videocam_outlined: 'video',
  Icons.videocam: 'video.fill',
  Icons.forum_outlined: 'bubble.left.and.bubble.right',
  Icons.support_agent: 'questionmark.bubble',
  // 209-IDEWorkspaceModel+Part06.codePlugins
  Icons.integration_instructions_outlined: 'swift',
  Icons.code_outlined: 'chevron.left.forwardslash.chevron.right',
  Icons.data_object: 'curlybraces',
  Icons.format_align_left: 'text.alignleft',
  Icons.more_horiz_outlined: 'ellipsis.curlybraces',
  Icons.palette_outlined: 'paintpalette',
  Icons.text_snippet_outlined: 'doc.plaintext',
  // 303-PublicStatusNativePanel.statusSymbol
  Icons.check_circle: 'checkmark.circle.fill',
  Icons.warning: 'exclamationmark.triangle.fill',
  // 302-RepositoryWorkspaceNativePanel.swift, projectRowContent.
  Icons.folder: 'folder.fill',
  Icons.file_download_outlined: 'square.and.arrow.down',
  Icons.picture_as_pdf_outlined: 'doc.richtext',
  Icons.playlist_add: 'list.bullet.rectangle',
  // 150-AIModelsNativePanel connection state.
  Icons.wifi_off: 'network.slash',
};
