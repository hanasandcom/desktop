import 'dart:io';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'desktop_theme.dart';
import 'module_symbols.dart';
import 'destinations.dart';

// Native names from 005-DesktopSection, 118-Sidebar, 250-SettingsWorkspace
// and the feature panels. Material identifiers remain portable semantic keys.
enum SymbolStyle {
  standard(''),
  run('13b'),
  tools('13m'),
  header('13r'),
  resultTarget('13s'),
  resultTargetControl('16m'),
  expand('14r'),
  chatEmpty('22m'),
  mailEmpty('title2'),
  nativeEmpty('16black'),
  editorFile('11b'),
  editorClose('9b'),
  usage('10s'),
  sidebar('15r'),
  selected('15s'),
  tab('14m'),
  disclosure('10m'),
  upload('17m'),
  command('12m'),
  queue('12s');

  const SymbolStyle(this.key);
  final String key;
}

class DesktopIcon extends StatelessWidget {
  const DesktopIcon(this.icon,
      {super.key,
      this.size,
      this.style = SymbolStyle.standard,
      this.color,
      this.semanticLabel});
  final SymbolStyle style;
  final IconData icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;
  static final symbols = <IconData, String>{
    Icons.tune: 'slider.horizontal.3',
    ...moduleSymbols,
    Icons.vertical_split_outlined: 'sidebar.right',
    Icons.visibility_off_outlined: 'eye.slash',
    Icons.picture_in_picture_outlined:
        'rectangle.inset.filled.and.person.filled',
    Icons.school_outlined: 'graduationcap',
    Icons.web_asset_off_outlined: 'rectangle.slash',
    Icons.view_sidebar_outlined: 'sidebar.left',
    Icons.chat_bubble_outline: 'sparkles',
    Icons.hourglass_empty: 'hourglass',
    Icons.error_outline: 'exclamationmark.circle',
    Icons.check_circle_outline: 'checkmark.circle',
    Icons.mail_outline: 'envelope',
    Icons.dns_outlined: 'server.rack',
    Icons.photo_library_outlined: 'photo.on.rectangle.angled',
    Icons.work_outline: 'briefcase',
    Icons.workspaces_outline: 'rectangle.3.group',
    Icons.update: 'arrow.triangle.2.circlepath',
    Icons.code: 'curlybraces.square',
    Icons.description_outlined: 'doc.viewfinder',
    Icons.person_outline: 'person',
    Icons.settings_outlined: 'gearshape',
    Icons.auto_awesome: 'sparkles',
    Icons.auto_awesome_outlined: 'sparkles',
    Icons.home_outlined: 'house',
    Icons.monitor_heart_outlined: 'waveform.path.ecg',
    Icons.menu_book_outlined: 'book',
    Icons.assignment_outlined: 'tray',
    Icons.inbox_outlined: 'tray',
    Icons.source_outlined: 'folder',
    Icons.notes: 'note.text',
    Icons.receipt_long_outlined: 'doc.text.magnifyingglass',
    Icons.search: 'magnifyingglass',
    Icons.search_rounded: 'magnifyingglass',
    Icons.keyboard_arrow_down_rounded: 'chevron.down',
    Icons.keyboard_arrow_right_rounded: 'chevron.right',
    Icons.unfold_more_rounded: 'chevron.up.chevron.down',
    Icons.check: 'checkmark',
    Icons.check_box_outline_blank: 'square',
    Icons.check_box: 'checkmark.square.fill',
    Icons.refresh_rounded: 'arrow.clockwise',
    Icons.refresh: 'arrow.clockwise',
    Icons.logout: 'rectangle.portrait.and.arrow.right',
    Icons.all_inclusive: 'infinity',
    Icons.verified: 'checkmark.seal.fill',
    Icons.dark_mode: 'moon.fill',
    Icons.contrast: 'circle.lefthalf.filled',
    Icons.light_mode_outlined: 'sun.max',
    Icons.more_horiz: 'ellipsis',
    Icons.more_horiz_rounded: 'ellipsis.circle',
    Icons.expand_more: 'chevron.down',
    Icons.cancel_outlined: 'xmark.circle',
    Icons.clear: 'xmark.circle.fill',
    Icons.business: 'building.2',
    Icons.chevron_right: 'chevron.right',
    Icons.chevron_left: 'chevron.left',
    Icons.add: 'plus',
    Icons.add_alert_outlined: 'bell.badge',
    Icons.add_photo_alternate_outlined: 'photo.badge.plus',
    Icons.add_reaction_outlined: 'face.smiling',
    Icons.archive_outlined: 'archivebox',
    Icons.arrow_back: 'arrow.left',
    Icons.arrow_upward_rounded: 'arrow.up',
    Icons.arrow_downward: 'arrow.down',
    Icons.arrow_forward: 'arrow.right',
    Icons.arrow_outward: 'arrow.up.right',
    Icons.arrow_upward: 'paperplane.fill',
    Icons.attach_file: 'paperclip',
    Icons.attachment: 'paperclip',
    Icons.bar_chart: 'chart.bar',
    Icons.broken_image_outlined: 'photo.badge.exclamationmark',
    Icons.bug_report_outlined: 'ladybug',
    Icons.calendar_today_outlined: 'calendar',
    Icons.camera_alt_outlined: 'camera',
    Icons.cameraswitch_outlined: 'camera.rotate',
    Icons.circle: 'circle.fill',
    Icons.circle_outlined: 'circle',
    Icons.clear_all: 'line.3.horizontal.decrease',
    Icons.close: 'xmark',
    Icons.computer_outlined: 'desktopcomputer',
    Icons.memory: 'cpu',
    Icons.sd_storage: 'memorychip',
    Icons.copy: 'doc.on.doc',
    Icons.create_new_folder_outlined: 'folder.badge.plus',
    Icons.delete_outline: 'trash',
    Icons.delete_sweep_outlined: 'trash.slash',
    Icons.document_scanner_outlined: 'doc.viewfinder',
    Icons.download: 'arrow.down.to.line',
    Icons.download_outlined: 'arrow.down.to.line',
    Icons.drag_indicator: 'line.3.horizontal',
    Icons.edit_note: 'square.and.pencil',
    Icons.edit_outlined: 'pencil',
    Icons.edit_square: 'square.and.pencil',
    Icons.favorite: 'heart.fill',
    Icons.favorite_border: 'heart',
    Icons.file_open_outlined: 'doc',
    Icons.filter_alt: 'line.3.horizontal.decrease.circle',
    Icons.filter_list: 'line.3.horizontal.decrease',
    Icons.find_replace: 'magnifyingglass',
    Icons.fit_screen_outlined: 'arrow.up.left.and.arrow.down.right',
    Icons.folder_open: 'folder',
    Icons.folder_outlined: 'folder',
    Icons.forward: 'arrowshape.turn.up.right',
    Icons.help_outline: 'questionmark.circle',
    Icons.history: 'clock.arrow.circlepath',
    Icons.key_outlined: 'key.horizontal',
    Icons.image_outlined: 'photo',
    Icons.insert_drive_file_outlined: 'doc',
    Icons.link: 'link',
    Icons.link_off: 'link.badge.plus',
    Icons.lock_outline: 'lock',
    Icons.manage_search: 'text.magnifyingglass',
    Icons.mark_email_read_outlined: 'envelope.open',
    Icons.mark_email_unread_outlined: 'envelope.badge',
    Icons.note_add_outlined: 'note.text.badge.plus',
    Icons.notifications_active: 'bell.badge',
    Icons.notifications_none: 'bell',
    Icons.open_in_new: 'arrow.up.right.square',
    Icons.pause_rounded: 'pause.fill',
    Icons.people_outline: 'person.2',
    Icons.person_remove: 'person.crop.circle.badge.minus',
    Icons.person_remove_outlined: 'person.badge.minus',
    Icons.photo_album_outlined: 'rectangle.stack',
    Icons.photo_outlined: 'photo',
    Icons.play_arrow: 'play.fill',
    Icons.play_arrow_outlined: 'play',
    Icons.power_settings_new: 'power',
    Icons.public: 'globe',
    Icons.explore_outlined: 'safari',
    Icons.push_pin: 'pin.fill',
    Icons.push_pin_outlined: 'pin',
    Icons.radio_button_unchecked: 'circle',
    Icons.remove_circle_outline: 'minus.circle',
    Icons.reply_all: 'arrowshape.turn.up.left.2',
    Icons.reply: 'arrowshape.turn.up.left',
    Icons.restart_alt: 'arrow.clockwise',
    Icons.restore: 'arrow.counterclockwise',
    Icons.rotate_right: 'rotate.right',
    Icons.rss_feed: 'dot.radiowaves.left.and.right',
    Icons.save_alt: 'square.and.arrow.down',
    Icons.save_outlined: 'square.and.arrow.down',
    Icons.search_off: 'magnifyingglass',
    Icons.select_all: 'checkmark.circle',
    Icons.send_outlined: 'paperplane',
    Icons.show_chart: 'chart.xyaxis.line',
    Icons.star: 'star.fill',
    Icons.star_border: 'star',
    Icons.stop: 'stop.fill',
    Icons.stop_circle_outlined: 'stop.circle',
    Icons.stop_outlined: 'stop',
    Icons.subdirectory_arrow_right: 'arrow.turn.down.right',
    Icons.swap_horiz: 'arrow.left.arrow.right',
    Icons.terminal: 'terminal',
    Icons.warning_amber_outlined: 'exclamationmark.triangle',
    Icons.thumb_down_outlined: 'hand.thumbsdown',
    Icons.thumb_up_outlined: 'hand.thumbsup',
    Icons.translate: 'translate',
    Icons.undo: 'arrow.uturn.backward',
    Icons.upload_outlined: 'square.and.arrow.up',
    Icons.vertical_align_top: 'arrow.up.to.line',
    Icons.zoom_in: 'plus.magnifyingglass',
    Icons.zoom_out: 'minus.magnifyingglass',
  };
  static Set<String> get requests => {
        ...symbols.values,
        '14r:sidebar.left',
        '13r:sidebar.right', '13r:eye.slash',
        for (final symbol in const [
          'sidebar.right',
          'arrow.clockwise',
          'globe',
          'rectangle.slash',
          'rectangle.inset.filled.and.person.filled',
          'graduationcap'
        ])
          '13m:$symbol',
        'title2:tray',
        '16black:tray',
        '22m:briefcase',
        '13b:terminal', '13b:exclamationmark.triangle',
        '13s:desktopcomputer', '13s:server.rack',
        '16m:terminal', '16m:server.rack', '16m:play', '16m:stop',
        // 214-IDEEditorTabButton and 210-IDEWorkspace Part06.
        '9b:xmark', '10s:infinity',
        for (final name in const [
          'swift',
          'chevron.left.forwardslash.chevron.right',
          'curlybraces',
          'list.bullet.rectangle',
          'text.alignleft',
          'terminal',
          'ellipsis.curlybraces',
          'paintpalette',
          'globe',
          'doc.plaintext',
          'pin.fill',
          'pin'
        ])
          '11b:$name',
        for (final page in Destination.values)
          for (final style in [SymbolStyle.sidebar, SymbolStyle.selected])
            '${style.key}:${symbols[page.icon]!}',
        for (final icon in [
          Icons.add_alert_outlined,
          Icons.add_reaction_outlined,
          Icons.archive_outlined,
          Icons.arrow_back,
          Icons.attach_file,
          Icons.attachment,
          Icons.check,
          Icons.check_box_outline_blank,
          Icons.check_box,
          Icons.cancel_outlined,
          Icons.folder_outlined,
          Icons.more_horiz_rounded,
          Icons.circle,
          Icons.clear,
          Icons.close,
          Icons.delete_outline,
          Icons.download_outlined,
          Icons.edit_square,
          Icons.filter_list,
          Icons.forward,
          Icons.mark_email_read_outlined,
          Icons.mark_email_unread_outlined,
          Icons.notifications_active,
          Icons.notifications_none,
          Icons.radio_button_unchecked,
          Icons.refresh,
          Icons.reply,
          Icons.reply_all,
          Icons.search,
          Icons.search_off,
          Icons.select_all,
          Icons.send_outlined,
          Icons.settings_outlined,
          Icons.star,
          Icons.star_border,
          Icons.translate,
          Icons.view_sidebar_outlined
        ])
          '15r:${symbols[icon]!}',
        '14m:house',
        '14m:sparkles',
        '10m:chevron.right',
        '10m:chevron.down',
        '17m:photo.badge.plus',
        '17m:arrow.up',
        '17m:arrow.down',
        for (final symbol in [
          'paperplane.fill',
          'arrow.turn.down.right',
          'pause.fill'
        ])
          '12m:$symbol',
        for (final symbol in [
          'ellipsis',
          'trash',
          'pencil',
          'paperplane',
          'arrow.turn.down.right'
        ])
          '12s:$symbol'
      };
  static final _images = <String, Uint8List>{};
  // MainFlutterWindow rejects an entire render request above 256 names.
  static Iterable<List<String>> renderBatches(Set<String> names) sync* {
    final ordered = names.toList(growable: false);
    for (var start = 0; start < ordered.length; start += 256) {
      yield ordered.sublist(start, (start + 256).clamp(0, ordered.length));
    }
  }

  static Future<void> prepare() async {
    if (!Platform.isMacOS) {
      debugPrint(
          'Desktop symbols: using bundled Material glyphs on ${Platform.operatingSystem} (AppKit unavailable).');
      return;
    }
    try {
      const channel = MethodChannel('com.hanasand.desktop/symbols');
      for (final batch in renderBatches(requests)) {
        final data =
            await channel.invokeMapMethod<String, Uint8List>('render', batch);
        if (data != null) _images.addAll(data);
      }
      final missing = requests.difference(_images.keys.toSet());
      if (missing.isNotEmpty)
        debugPrint(
            'Desktop symbols missing from AppKit, using Material glyphs: ${missing.join(", ")}');
      if (_images.isNotEmpty) {
        // AppKit symbols are small, but decoding each bitmap the first time a
        // lazy row becomes visible can hitch a fast desktop scroll. Warm the
        // decoded image cache after the first frame so startup stays visible.
        SchedulerBinding.instance.scheduleTask(() {
          final views = WidgetsBinding.instance.platformDispatcher.views;
          final configuration = ImageConfiguration(
            devicePixelRatio: views.isEmpty ? 1 : views.first.devicePixelRatio,
          );
          for (final bytes in _images.values) {
            final stream = MemoryImage(bytes).resolve(configuration);
            late final ImageStreamListener listener;
            listener = ImageStreamListener(
              (_, __) => stream.removeListener(listener),
              onError: (_, __) => stream.removeListener(listener),
            );
            stream.addListener(listener);
          }
        }, Priority.idle);
      }
    } on MissingPluginException {
      debugPrint(
          'Desktop symbols: native channel unavailable, using Material glyphs.');
    } on PlatformException {
      debugPrint(
          'Desktop symbols: native render failed, using Material glyphs.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = symbols[icon];
    final data =
        _images[style == SymbolStyle.standard ? name : '${style.key}:$name'];
    final inherited = IconTheme.of(context);
    final theme = DesktopTheme.of(context);
    final side = size ?? inherited.size ?? 18;
    // Resolve disabled controls before explicit action colors, on both
    // the AppKit image path and the portable outline path.
    final tint = inherited.color == theme.textSoft
        ? theme.textSoft
        : color ?? inherited.color ?? theme.textMuted;
    if (data != null)
      return Image.memory(data,
          width: side,
          height: side,
          color: tint,
          colorBlendMode: BlendMode.srcIn,
          semanticLabel: semanticLabel,
          excludeFromSemantics: semanticLabel == null);
    final portable =
        Icon(icon, color: tint, size: side, semanticLabel: semanticLabel);
    return icon == Icons.view_sidebar_outlined
        ? Transform.flip(flipX: true, child: portable)
        : portable;
  }
}
