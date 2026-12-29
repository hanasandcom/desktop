import 'desktop_icon.dart';
import 'desktop_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Compact controls for desktop toolbars. Inherit the platform's font family.
class DesktopStyle {
  DesktopStyle(BuildContext context)
      : colors = Theme.of(context).colorScheme,
        theme = DesktopTheme.of(context),
        family = Theme.of(context).textTheme.bodyMedium?.fontFamily;
  final DesktopTheme theme;
  final String? family;
  final ColorScheme colors;
  Color get muted => theme.textSecondary;
  Color get rule => theme.divider;
  static const radius = BorderRadius.all(Radius.circular(9));
  static const label = TextStyle(
      fontSize: 13, fontWeight: FontWeight.w500, letterSpacing: 0, height: 1.3);
  TextStyle get secondary =>
      label.copyWith(fontSize: 12, color: muted, fontWeight: FontWeight.w400);
  OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: radius, borderSide: BorderSide(color: color));
  InputDecoration search(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: label.copyWith(color: muted),
      filled: true,
      fillColor: theme.field,
      prefixIcon: Center(
          child: DesktopIcon(Icons.search_rounded, size: 18, color: muted)),
      prefixIconConstraints:
          const BoxConstraints.tightFor(width: 34, height: 32),
      isDense: true,
      contentPadding: const EdgeInsets.only(right: 10),
      enabledBorder: border(rule),
      focusedBorder: border(muted),
      hoverColor: theme.accentSoft);
  ButtonStyle get button => ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.hovered)
              ? colors.surfaceContainer
              : colors.surfaceContainerLow),
      foregroundColor: WidgetStatePropertyAll(colors.onSurface),
      side: WidgetStateProperty.resolveWith((s) =>
          BorderSide(color: s.contains(WidgetState.focused) ? muted : rule)),
      minimumSize: const WidgetStatePropertyAll(Size(34, 34)),
      padding:
          const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 9)),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: radius)),
      textStyle: WidgetStatePropertyAll(label.copyWith(fontFamily: family)));
}

Widget desktopGroup(BuildContext context, String title, Widget body) {
  final t = DesktopTheme.of(context);
  return Container(
      width: double.infinity,
      decoration: ShapeDecoration(
          shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(18)),
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [t.divider, t.divider.withValues(alpha: .45)])),
      padding: const EdgeInsets.all(1),
      child: Container(
          padding: const EdgeInsets.all(13),
          decoration: ShapeDecoration(
              color: t.card,
              shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(17))),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: TextStyle(
                    fontFamily:
                        Theme.of(context).textTheme.bodyMedium?.fontFamily,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: t.text,
                    letterSpacing: 0,
                    height: 1.22)),
            const SizedBox(height: 12),
            body
          ])));
}

// 158-NativeEmptyState.swift
Widget desktopEmptyState(BuildContext context, String title, String message) {
  final theme = DesktopTheme.of(context);
  return desktopGroup(
      context,
      title,
      Row(children: [
        Container(
            width: 38,
            height: 38,
            decoration: ShapeDecoration(
                color: theme.accentSoft,
                shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(14))),
            child: Center(
                child: DesktopIcon(Icons.inbox_outlined,
                    style: SymbolStyle.emptyState,
                    size: 16,
                    color: theme.accent))),
        const SizedBox(width: 12),
        Expanded(
            child: Text(message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: theme.textSecondary,
                    letterSpacing: 0)))
      ]));
}
