import 'package:crypto/crypto.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/desktop_icon.dart';

// Guard source anchors independently of screenshots. Native defaults, motion
// and non-Apple glyph outlines still require separate platform verification.
void main() {
  test('offline catalog and covers match the Swift package byte for byte', () {
    for (final file in [
      'public-articles.json',
      'city.jpg',
      'project.jpg',
      'abstract.jpg',
      'art.png'
    ]) {
      final relative = file.endsWith('.json') ? file : 'images/assets/$file';
      final source = File('../Sources/Hanasand/Resources/$relative');
      expect(sha256.convert(File('assets/articles/$file').readAsBytesSync()),
          sha256.convert(source.readAsBytesSync()),
          reason: file);
    }
  });
  final references = {
    '442-PublicArticleNativePanel': {
      Icons.book_outlined: 'book.closed',
      Icons.article_outlined: 'doc.richtext',
      Icons.arrow_back: 'arrow.left',
      Icons.calendar_today_outlined: 'calendar',
      Icons.schedule: 'clock',
      Icons.format_align_left: 'text.alignleft',
    },
    '350-SupportDeskNativePanel': {
      Icons.forum_outlined: 'bubble.left.and.bubble.right',
      Icons.copy: 'doc.on.doc',
    },
    '151-NotesNativePanel': {
      Icons.edit_note: 'square.and.pencil',
      Icons.check: 'checkmark',
      Icons.delete_outline: 'trash',
      Icons.view_sidebar_outlined: 'sidebar.left',
    },
    '170-DocumentWorkspace': {
      Icons.file_download_outlined: 'square.and.arrow.down',
      Icons.picture_as_pdf_outlined: 'doc.richtext',
      Icons.delete_outline: 'trash',
    },
    '210-IDEWorkspace+Rail04': {Icons.add: 'plus', Icons.folder_open: 'folder'},
    '298-APIReferenceNativePanel': {Icons.refresh: 'arrow.clockwise'},
    '302-RepositoryWorkspaceNativePanel': {
      Icons.folder: 'folder.fill',
      Icons.folder_outlined: 'folder',
      Icons.insert_drive_file_outlined: 'doc',
      Icons.arrow_outward: 'arrow.up.right',
    },
    '303-PublicStatusNativePanel': {
      Icons.warning: 'exclamationmark.triangle.fill',
      Icons.check_circle: 'checkmark.circle.fill',
      Icons.clear: 'xmark.circle.fill',
      Icons.help_outline: 'questionmark.circle',
    },
    '377-DevicePhotoReviewNativePanel': {
      Icons.undo: 'arrow.uturn.backward',
      Icons.check: 'checkmark',
      Icons.close: 'xmark',
      Icons.delete_outline: 'trash',
    },
    '421-DocumentScannerNativePanel': {Icons.camera_alt_outlined: 'camera'},
    '422-PublicExposureActivityNativePanel': {Icons.refresh: 'arrow.clockwise'},
  };
  for (final entry in references.entries) {
    test('Desktop symbol names anchored to ${entry.key}', () {
      final source = File('../Sources/Hanasand/Screens/${entry.key}.swift')
          .readAsStringSync();
      for (final pair in entry.value.entries) {
        expect(source, contains('"${pair.value}"'));
        expect(DesktopIcon.symbols[pair.key], pair.value);
      }
    });
  }
}
