import 'package:material_ui/material_ui.dart';
import '../desktop_icon.dart';
import '../desktop_theme.dart';
import '../destinations.dart';
import 'project_tab.dart';

// IDEWorkspaceModel+Part06.codePlugins and iconName(for:).
(IconData, String) editorLanguage(String name) =>
    switch (name.split('.').last.toLowerCase()) {
      'swift' => (Icons.integration_instructions_outlined, 'Swift'),
      'ts' || 'tsx' => (Icons.code_outlined, 'TypeScript'),
      'js' || 'jsx' || 'mjs' => (Icons.data_object, 'JavaScript'),
      'json' => (Icons.playlist_add, 'JSON'),
      'md' || 'mdx' => (Icons.format_align_left, 'Markdown'),
      'sh' || 'zsh' || 'bash' => (Icons.terminal, 'Shell'),
      'py' => (Icons.more_horiz_outlined, 'Python'),
      'css' => (Icons.palette_outlined, 'CSS'),
      'html' => (Icons.public, 'HTML'),
      _ => (Icons.text_snippet_outlined, 'Plain Text'),
    };

// 210-IDEWorkspace+Part06.editorTabStrip and 214-IDEEditorTabButton.
class EditorTabs extends StatefulWidget {
  const EditorTabs(
      {super.key,
      required this.tabs,
      required this.active,
      required this.select,
      required this.close,
      required this.pin,
      required this.busy});
  final List<ProjectTab> tabs;
  final ProjectTab? active;
  final ValueChanged<ProjectTab> select, close, pin;
  final bool busy;
  @override
  State<EditorTabs> createState() => _EditorTabsState();
}

class _EditorTabsState extends State<EditorTabs> {
  final selectedKey = GlobalKey();
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final target = selectedKey.currentContext?.findRenderObject();
      if (target == null || !target.attached) return;
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart
      ]) {
        scroll.position.ensureVisible(target, alignmentPolicy: policy);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    reveal();
  }

  @override
  void didUpdateWidget(EditorTabs old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active ||
        old.tabs.length != widget.tabs.length ||
        old.tabs.indexWhere((t) => t == old.active) !=
            widget.tabs.indexWhere((t) => t == widget.active)) reveal();
  }

  @override
  Widget build(BuildContext context) {
    final palette = DesktopTheme.of(context);
    final active = widget.active;
    return SizedBox(
        height: 38,
        child: DecoratedBox(
            decoration: BoxDecoration(
                color: palette.backgroundElevated,
                border: Border(bottom: BorderSide(color: palette.divider))),
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: LayoutBuilder(
                    builder: (_, box) => Row(spacing: 8, children: [
                          Expanded(
                              child: SingleChildScrollView(
                                  controller: scroll,
                                  scrollDirection: Axis.horizontal,
                                  child: Row(spacing: 8, children: [
                                    for (final t in widget.tabs)
                                      tab(t, palette),
                                  ]))),
                          if (active != null) ...[
                            IconButton(
                                constraints: const BoxConstraints.tightFor(
                                    width: 28, height: 30),
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.standard,
                                tooltip: active.pinned
                                    ? context.tr('Unpin tab', 'Løsne fane',
                                        'Desfijar pestaña')
                                    : context.tr('Pin tab', 'Fest fane',
                                        'Fijar pestaña'),
                                onPressed: widget.busy
                                    ? null
                                    : () => widget.pin(active),
                                icon: DesktopIcon(
                                    active.pinned
                                        ? Icons.push_pin
                                        : Icons.push_pin_outlined,
                                    size: 18,
                                    style: SymbolStyle.editorFile,
                                    color: active.pinned
                                        ? palette.accent
                                        : palette.textTertiary)),
                            if (box.maxWidth >= 540)
                              ValueListenableBuilder(
                                  valueListenable: active.editor,
                                  builder: (_, __, ___) {
                                    final disk = active.file.path != null;
                                    final status = disk
                                        ? active.dirty
                                            ? context.tr(
                                                'Unsaved disk draft',
                                                'Ulagrede endringer',
                                                'Cambios sin guardar')
                                            : context.tr(
                                                'Saved disk file',
                                                'Lagret på disk',
                                                'Guardado en disco')
                                        : context.tr('Local draft',
                                            'Lokalt utkast', 'Borrador local');
                                    return Text(status,
                                        style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: active.dirty
                                                ? palette.accent
                                                : palette.textTertiary));
                                  }),
                            if (box.maxWidth >= 410)
                              Text(editorLanguage(active.file.name).$2,
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: palette.textTertiary)),
                          ]
                        ])))));
  }

  Widget tab(ProjectTab t, DesktopTheme palette) {
    final selected = t == widget.active;
    final ink = selected ? palette.text : palette.textSecondary;
    return Semantics(
        key: ObjectKey(t),
        selected: selected,
        child: Material(
            key: selected ? selectedKey : null,
            color: selected
                ? palette.commandBar
                : palette.card.withValues(alpha: .72),
            shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(8)),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
                height: 30,
                child: Row(children: [
                  Tooltip(
                      message: t.file.path ?? t.file.name,
                      child: InkWell(
                          onTap: widget.busy ? null : () => widget.select(t),
                          child: Padding(
                              padding: const EdgeInsets.only(left: 10),
                              child: Row(spacing: 8, children: [
                                DesktopIcon(editorLanguage(t.file.name).$1,
                                    size: 18,
                                    style: SymbolStyle.editorFile,
                                    color: ink),
                                ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 150),
                                    child: ValueListenableBuilder(
                                        valueListenable: t.editor,
                                        builder: (_, __, ___) => Text(
                                            '${t.file.name}${t.dirty ? " •" : ""}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: ink)))),
                              ])))),
                  IconButton(
                      tooltip: context.tr(
                          'Close tab', 'Lukk fane', 'Cerrar pestaña'),
                      onPressed: widget.busy ? null : () => widget.close(t),
                      constraints:
                          const BoxConstraints.tightFor(width: 30, height: 30),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.standard,
                      icon: DesktopIcon(Icons.close,
                          style: SymbolStyle.editorClose,
                          size: 18,
                          color: palette.textTertiary)),
                ]))));
  }
}
