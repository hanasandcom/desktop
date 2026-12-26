import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'desktop_theme.dart';

// Native names from 005-DesktopSection, 118-Sidebar, 250-SettingsWorkspace
// and the feature panels. Material identifiers remain portable semantic keys.
class DesktopIcon extends StatelessWidget {
  const DesktopIcon(this.icon,
      {super.key, this.size, this.color, this.semanticLabel});
  final IconData icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;
  static final symbols = <IconData, String>{
    Icons.view_sidebar_outlined: 'sidebar.left',
    Icons.chat_bubble_outline: 'sparkles',
    Icons.mail_outline: 'envelope',
    Icons.dns_outlined: 'server.rack',
    Icons.photo_library_outlined: 'photo.on.rectangle.angled',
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
    Icons.source_outlined: 'folder',
    Icons.notes: 'note.text',
    Icons.receipt_long_outlined: 'doc.text.magnifyingglass',
    Icons.search: 'magnifyingglass',
    Icons.search_rounded: 'magnifyingglass',
    Icons.keyboard_arrow_down_rounded: 'chevron.down',
    Icons.keyboard_arrow_right_rounded: 'chevron.right',
    Icons.unfold_more_rounded: 'chevron.up.chevron.down',
    Icons.check: 'checkmark',
    Icons.refresh_rounded: 'arrow.clockwise',
    Icons.refresh: 'arrow.clockwise',
    Icons.logout: 'rectangle.portrait.and.arrow.right',
    Icons.all_inclusive: 'infinity',
    Icons.verified: 'checkmark.seal.fill',
    Icons.dark_mode: 'moon.fill',
    Icons.contrast: 'circle.lefthalf.filled',
    Icons.light_mode_outlined: 'sun.max',
    Icons.more_horiz: 'ellipsis',
    Icons.expand_more: 'chevron.down',
    Icons.clear: 'xmark.circle.fill',
    Icons.business: 'building.2',
    Icons.chevron_right: 'chevron.right',
    Icons.chevron_left: 'chevron.left',
  };
  static final _images = <String, Uint8List>{};
  static Future<void> prepare() async {
    if (!Platform.isMacOS) return;
    try {
      final data = await const MethodChannel('com.hanasand.desktop/symbols')
          .invokeMapMethod<String, Uint8List>(
              'render', symbols.values.toSet().toList());
      if (data != null) _images.addAll(data);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _images[symbols[icon]];
    final side = size ?? IconTheme.of(context).size ?? 18;
    final tint = color ?? DesktopTheme.of(context).textMuted;
    if (data != null)
      return Image.memory(data,
          width: side,
          height: side,
          color: tint,
          colorBlendMode: BlendMode.srcIn,
          semanticLabel: semanticLabel,
          excludeFromSemantics: semanticLabel == null);
    if (icon == Icons.view_sidebar_outlined) {
      return Semantics(
          label: semanticLabel,
          child: CustomPaint(size: Size.square(side), painter: _Sidebar(tint)));
    }
    return Icon(icon, color: tint, size: side, semanticLabel: semanticLabel);
  }
}

class _Sidebar extends CustomPainter {
  const _Sidebar(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 18);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..color = color
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(1.8, 3.5, 14.4, 11), const Radius.circular(2)),
        p);
    canvas.drawLine(const Offset(6.6, 3.5), const Offset(6.6, 14.5), p);
    for (final y in [6.0, 7.8, 9.6])
      canvas.drawLine(Offset(3.6, y), Offset(4.8, y), p);
  }

  @override
  bool shouldRepaint(_Sidebar old) => old.color != color;
}
