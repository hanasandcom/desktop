import '../desktop_icon.dart';
import 'workspace_tasks.dart';
import '../desktop_style.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';

/// Local-only. No deep link, remote payload or saved session starts a command.
class ProjectProcess {
  ProjectProcess(this.root);
  final String root;
  Process? _process;
  bool _cancelled = false;
  Timer? _forceStop;
  void stop() {
    _cancelled = true;
    final p = _process;
    if (p == null) return;
    p.kill();
    _forceStop?.cancel();
    _forceStop = Timer(const Duration(seconds: 2), () {
      if (_process == p) p.kill(ProcessSignal.sigkill);
    });
  }

  Future<int> run(String command, void Function(String) onOutput) async {
    if (_process != null || _cancelled || command.trim().isEmpty)
      throw StateError('No command');
    if (await Directory(root).resolveSymbolicLinks() != root || _cancelled)
      throw StateError('Folder changed');
    final shell = Platform.isWindows
        ? '${Platform.environment["SystemRoot"] ?? r"C:\Windows"}\\System32\\cmd.exe'
        : Platform.isMacOS
            ? '/bin/zsh'
            : '/bin/sh';
    final args =
        Platform.isWindows ? ['/d', '/s', '/c', command] : ['-c', command];
    final p = await Process.start(shell, args,
        workingDirectory: root,
        environment: const {
          'TERM': 'dumb',
          'GIT_TERMINAL_PROMPT': '0',
          'GIT_PAGER': 'cat',
          'GIT_OPTIONAL_LOCKS': '0'
        });
    _process = p;
    if (_cancelled) stop();
    final done = <Future<void>>[];
    final subs = <StreamSubscription<String>>[];
    for (final pipe in [p.stdout, p.stderr]) {
      final end = Completer<void>();
      subs.add(pipe
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen(onOutput, onError: (Object error) {
        if (!end.isCompleted) end.complete();
      }, onDone: () {
        if (!end.isCompleted) end.complete();
      }));
      done.add(end.future);
    }
    try {
      unawaited(p.stdin.close().catchError((Object _) {}));
      final code = await p.exitCode;
      await Future.wait(done)
          .timeout(const Duration(seconds: 1), onTimeout: () => []);
      return code;
    } finally {
      _forceStop?.cancel();
      _process = null;
      for (final sub in subs) {
        await sub.cancel();
      }
    }
  }
}

class ProjectTerminal extends StatefulWidget {
  const ProjectTerminal(
      {super.key,
      required this.root,
      this.selected,
      this.prefill,
      this.paths = const []});
  final String? selected, prefill;
  final List<String> paths;
  final String root;
  @override
  State<ProjectTerminal> createState() => _ProjectTerminalState();
}

class _ProjectTerminalState extends State<ProjectTerminal> {
  late final command = TextEditingController(text: widget.prefill);
  final input = FocusNode();
  final scroll = ScrollController();
  final history = <String>[];
  int cursor = 0;
  String output = '';
  Timer? repaint;
  ProjectProcess? job;
  bool stopping = false;
  String tr(String a, String b, String c) => context.tr(a, b, c);
  @override
  void dispose() {
    repaint?.cancel();
    job?.stop();
    command.dispose();
    scroll.dispose();
    input.dispose();
    super.dispose();
  }

  void append(String chunk) {
    if (!mounted) return;
    const limit = 128 * 1024;
    output += chunk;
    if (output.length > limit)
      output = '…\n' + output.substring(output.length - limit);
    repaint ??= Timer(const Duration(milliseconds: 60), () {
      repaint = null;
      if (!mounted) return;
      final follow = !scroll.hasClients || scroll.position.extentAfter < 40;
      setState(() {});
      if (follow)
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && scroll.hasClients)
            scroll.jumpTo(scroll.position.maxScrollExtent);
        });
    });
  }

  Future<void> run(String value) async {
    if (job != null ||
        value.trim().isEmpty ||
        !TickerMode.valuesOf(context).enabled) return;
    if (history.lastOrNull != value) history.add(value);
    if (history.length > 100) history.removeAt(0);
    cursor = history.length;
    final task = ProjectProcess(widget.root);
    setState(() {
      job = task;
      command.clear();
      stopping = false;
    });
    append('\n\$ $value\n');
    try {
      final code = await task.run(value, append);
      if (mounted)
        append(
            '\n' + tr('Exit $code', 'Avsluttet $code', 'Salida $code') + '\n');
    } catch (_) {
      if (mounted)
        append(tr(
                'Could not run the command in this folder.',
                'Kan ikke kjøre kommandoen i mappen.',
                'No se pudo ejecutar el comando en la carpeta.') +
            '\n');
    } finally {
      if (mounted) {
        setState(() => job = null);
        input.requestFocus();
      }
    }
  }

  void recall(int delta) {
    if (job != null || history.isEmpty) return;
    cursor = (cursor + delta).clamp(0, history.length);
    final value = cursor == history.length ? '' : history[cursor];
    command.value = TextEditingValue(
        text: value, selection: TextSelection.collapsed(offset: value.length));
  }

  @override
  Widget build(BuildContext context) {
    final ui = DesktopStyle(context);
    final palette = ui.theme;
    final current = currentFileTasks(widget.paths, widget.selected,
        windows: Platform.isWindows);
    final workspace = workspaceTasks(widget.paths);
    final tasks = [...current, ...workspace];
    final folder = widget.root.split(RegExp(r'[/\\]')).last;
    final style = TextStyle(
        fontFamily: Platform.isWindows
            ? 'Consolas'
            : Platform.isMacOS
                ? 'Menlo'
                : 'monospace',
        fontSize: 13,
        height: 1.45);
    return PopScope(
        canPop: job == null,
        child: Dialog(
            backgroundColor: palette.card,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: palette.surfaceBorder),
            ),
            insetPadding: const EdgeInsets.all(16),
            child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: 920, maxHeight: 600),
                child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(children: [
                      Row(children: [
                        DesktopIcon(Icons.terminal, size: 16, color: ui.muted),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Tooltip(
                                message: widget.root,
                                child: Text(
                                    folder.isEmpty ? widget.root : folder,
                                    style: DesktopStyle.label
                                        .copyWith(color: palette.text),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textDirection: TextDirection.ltr))),
                        PopupMenuButton<String>(
                            position: PopupMenuPosition.under,
                            color: palette.cardRaised,
                            surfaceTintColor: Colors.transparent,
                            elevation: 4,
                            shape: RoundedRectangleBorder(
                              borderRadius: DesktopStyle.radius,
                              side: BorderSide(color: palette.surfaceBorder),
                            ),
                            enabled: job == null,
                            tooltip: tr('Workspace tasks', 'Prosjektoppgaver',
                                'Tareas del proyecto'),
                            icon: DesktopIcon(Icons.playlist_add,
                                size: 16,
                                color: job == null
                                    ? ui.muted
                                    : palette.textTertiary),
                            onSelected: (value) {
                              if (job != null) return;
                              command.value = TextEditingValue(
                                  text: value,
                                  selection: TextSelection.collapsed(
                                      offset: value.length));
                              input.requestFocus();
                            },
                            itemBuilder: (_) => [
                                  for (final task in tasks) ...[
                                    if (task != tasks.first &&
                                        (task == workspace.first ||
                                            task == 'git pull --ff-only'))
                                      const PopupMenuDivider(height: 9),
                                    PopupMenuItem(
                                        value: task,
                                        height: 32,
                                        child: Tooltip(
                                            message: task,
                                            child: Text(task,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: style.copyWith(
                                                    color: palette.text))))
                                  ]
                                ]),
                        IconButton(
                            tooltip: tr(
                                'Clear output', 'Tøm utdata', 'Limpiar salida'),
                            onPressed: () => setState(() => output = ''),
                            icon: DesktopIcon(Icons.clear_all,
                                size: 16, color: ui.muted)),
                        IconButton(
                            tooltip: tr('Close', 'Lukk', 'Cerrar'),
                            onPressed: job == null
                                ? () => Navigator.pop(context)
                                : null,
                            icon: const DesktopIcon(Icons.close, size: 14))
                      ]),
                      Align(
                          alignment: Alignment.centerLeft,
                          child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(children: [
                                for (final item in [
                                  (
                                    tr('Changes', 'Endringer', 'Cambios'),
                                    'git -c core.fsmonitor=false status --short --branch'
                                  ),
                                  (
                                    tr('History', 'Historikk', 'Historial'),
                                    'git log --oneline -14'
                                  ),
                                  (
                                    'Diff',
                                    'git diff --no-ext-diff --no-textconv'
                                  ),
                                  (
                                    tr('Staged', 'Klargjort', 'Preparados'),
                                    'git diff --cached --no-ext-diff --no-textconv'
                                  )
                                ])
                                  Tooltip(
                                      message: item.$2,
                                      child: TextButton(
                                          style: TextButton.styleFrom(
                                              foregroundColor: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface),
                                          onPressed: job == null
                                              ? () => run(item.$2)
                                              : null,
                                          child: Text(item.$1)))
                              ]))),
                      const Divider(height: 1),
                      Expanded(
                          child: Scrollbar(
                              controller: scroll,
                              child: SingleChildScrollView(
                                  controller: scroll,
                                  padding: const EdgeInsets.all(8),
                                  child: SizedBox(
                                      width: double.infinity,
                                      child: output.isEmpty
                                          ? Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                  Text(
                                                      tr(
                                                          'Local terminal',
                                                          'Lokal terminal',
                                                          'Terminal local'),
                                                      style: DesktopStyle.label
                                                          .copyWith(
                                                              color: palette
                                                                  .text)),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                      tr(
                                                          'Commands run locally in the selected folder.',
                                                          'Kommandoer kjøres lokalt i valgt mappe.',
                                                          'Los comandos se ejecutan en la carpeta local seleccionada.'),
                                                      style: ui.secondary)
                                                ])
                                          : SelectionArea(
                                              child: Text(output,
                                                  style: style)))))),
                      CallbackShortcuts(
                          bindings: {
                            const SingleActivator(LogicalKeyboardKey.arrowUp):
                                () => recall(-1),
                            const SingleActivator(LogicalKeyboardKey.arrowDown):
                                () => recall(1)
                          },
                          child: TextField(
                              controller: command,
                              focusNode: input,
                              autofocus: true,
                              readOnly: job != null,
                              autocorrect: false,
                              enableSuggestions: false,
                              smartDashesType: SmartDashesType.disabled,
                              smartQuotesType: SmartQuotesType.disabled,
                              style: style,
                              onSubmitted: run,
                              decoration: InputDecoration(
                                  isDense: true,
                                  filled: true,
                                  fillColor: palette.field,
                                  enabledBorder: ui.border(ui.rule),
                                  focusedBorder: ui.border(ui.muted),
                                  hintStyle: style.copyWith(color: ui.muted),
                                  hintText: tr('Local command',
                                      'Lokal kommando', 'Comando local'),
                                  suffixIcon: job == null
                                      ? IconButton(
                                          tooltip:
                                              tr('Run', 'Kjør', 'Ejecutar'),
                                          icon: const DesktopIcon(
                                              Icons.play_arrow,
                                              size: 16),
                                          onPressed: () => run(command.text))
                                      : IconButton(
                                          tooltip: tr('Stop', 'Stopp', 'Parar'),
                                          onPressed: stopping
                                              ? null
                                              : () {
                                                  setState(
                                                      () => stopping = true);
                                                  job?.stop();
                                                },
                                          icon: const DesktopIcon(Icons.stop,
                                              size: 16)))))
                    ])))));
  }
}
