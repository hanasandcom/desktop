import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart' show Terminal, TerminalView;
import '../destinations.dart';
import 'machine.dart';
import 'host_power.dart' show HostRead;

class ConsoleTransport {
  const ConsoleTransport(this.open, this.ticket);
  final Future<WebSocket> Function(String, bool Function()) open;
  final Future<String> Function(String) ticket;
}

Future<void> checkVmAccess(HostRead read, Machine target,
    {bool running = false}) async {
  final current =
      Machine.parse(await read('vms')).singleWhere((vm) => vm.id == target.id);
  if (!current.canAccess ||
      current.name != target.name ||
      current.host != target.host ||
      (running && current.state != MachineFilter.running))
    throw const FormatException();
}

class VmConsole extends StatefulWidget {
  const VmConsole(
      {super.key,
      required this.transport,
      required this.read,
      required this.machine,
      required this.inScope});
  final ConsoleTransport transport;
  final HostRead read;
  final Machine machine;
  final bool Function() inScope;
  @override
  State<VmConsole> createState() => _VmConsoleState();
}

enum _Phase { review, connecting, ready, closed }

class _VmConsoleState extends State<VmConsole> {
  _Phase phase = _Phase.review;
  final terminal = Terminal(maxLines: 1500);
  final boot = Terminal(maxLines: 300);
  WebSocket? socket;
  StreamSubscription<dynamic>? subscription;
  Timer? refresh, deadline;
  bool renewing = false, showBoot = false, hasBoot = false;
  bool get active => mounted && phase != _Phase.closed && widget.inScope();
  void shutdown() {
    phase = _Phase.closed;
    refresh?.cancel();
    deadline?.cancel();
    terminal.onOutput = null;
    terminal.onResize = null;
    subscription?.cancel();
    socket?.close();
    socket = null;
  }

  void finish() {
    if (!mounted || phase == _Phase.closed) return;
    setState(shutdown);
  }

  @override
  void dispose() {
    shutdown();
    super.dispose();
  }

  Future<void> connect() async {
    if (!active || phase != _Phase.review) return;
    setState(() => phase = _Phase.connecting);
    deadline = Timer(const Duration(seconds: 65), finish);
    try {
      await checkVmAccess(widget.read, widget.machine, running: true);
      if (!active) return;
      final ws = await widget.transport.open(widget.machine.id, () => active);
      if (!active) {
        await ws.close();
        return;
      }
      socket = ws;
      subscription = ws.listen(receive,
          onDone: finish, onError: (_) => finish(), cancelOnError: true);
      refresh = Timer.periodic(const Duration(seconds: 15), (_) => renew());
    } catch (_) {
      finish();
    }
  }

  Future<void> renew() async {
    if (!active || renewing) return;
    renewing = true;
    try {
      final ticket = await widget.transport.ticket(widget.machine.id);
      if (active) send({'type': 'workspace-auth', 'ticket': ticket});
    } catch (_) {
      finish();
    } finally {
      renewing = false;
    }
  }

  void send(Map<String, Object> event) {
    if (!active || socket == null) return;
    try {
      final data = jsonEncode(event);
      if (utf8.encode(data).length > 32768) {
        finish();
        return;
      }
      socket!.add(data);
    } catch (_) {
      finish();
    }
  }

  void input(String data) {
    if (phase == _Phase.ready && !showBoot)
      send({'type': 'input', 'data': data});
  }

  void resize(int cols, int rows, int _, int __) {
    if (phase == _Phase.ready)
      send({
        'type': 'resize',
        'cols': cols.clamp(20, 500),
        'rows': rows.clamp(8, 200)
      });
  }

  void receive(dynamic raw) {
    if (!active) return;
    try {
      if (raw is! String || raw.length > 131072) throw const FormatException();
      final event = jsonDecode(raw);
      switch (event['type']) {
        case 'ready':
          if (phase != _Phase.connecting) throw const FormatException();
          deadline?.cancel();
          terminal.onOutput = input;
          terminal.onResize = resize;
          setState(() => phase = _Phase.ready);
          resize(terminal.viewWidth, terminal.viewHeight, 0, 0);
        case 'output':
          terminal.write(event['data'] as String);
        case 'boot-output':
          boot.write(event['data'] as String);
          boot.setCursorVisibleMode(false);
          if (!hasBoot) setState(() => hasBoot = true);
        case 'status':
        case 'boot-error':
          break;
        default:
          finish();
      }
    } catch (_) {
      finish();
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.machine;
    final title = '${vm.name} · ${vm.id}';
    if (phase == _Phase.review) {
      return AlertDialog(
          title: Text(context.tr(
              'Open VM console?', 'Åpne VM-konsoll?', '¿Abrir consola de VM?')),
          content: Text(title),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.tr('Cancel', 'Avbryt', 'Cancelar'))),
            FilledButton(
                onPressed: connect,
                child: Text(context.tr('Connect', 'Koble til', 'Conectar')))
          ]);
    }
    final ready = phase == _Phase.ready;
    return Dialog(
        child: SizedBox(
            width: 940,
            height: 610,
            child: Column(children: [
              Padding(
                  padding: const EdgeInsets.only(left: 16, right: 6),
                  child: Row(children: [
                    Expanded(
                        child: Text(title, overflow: TextOverflow.ellipsis)),
                    if (phase == _Phase.closed)
                      Text(context.tr(
                          'Disconnected', 'Frakoblet', 'Desconectado')),
                    if (hasBoot)
                      for (final log in [false, true])
                        Semantics(
                            selected: log == showBoot,
                            child: TextButton(
                                onPressed: () => setState(() => showBoot = log),
                                style: TextButton.styleFrom(
                                    foregroundColor:
                                        Theme.of(context).colorScheme.onSurface,
                                    backgroundColor: log == showBoot
                                        ? Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerHighest
                                        : null),
                                child: Text(log
                                    ? context.tr('Boot log', 'Oppstartslogg',
                                        'Registro de arranque')
                                    : context.tr(
                                        'Console', 'Konsoll', 'Consola')))),
                    if (ready && !showBoot)
                      IconButton(
                          tooltip: context.tr(
                              'Interrupt foreground process (Ctrl+C)',
                              'Avbryt aktiv prosess (Ctrl+C)',
                              'Interrumpir proceso activo (Ctrl+C)'),
                          icon: const Icon(Icons.stop_circle_outlined),
                          onPressed: () => input('\x03')),
                    IconButton(
                        tooltip: context.tr('Close', 'Lukk', 'Cerrar'),
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          finish();
                          Navigator.pop(context);
                        })
                  ])),
              if (phase == _Phase.connecting) const LinearProgressIndicator(),
              Expanded(
                  child: ClipRect(
                      child: TerminalView(showBoot ? boot : terminal,
                          key: ValueKey((ready, showBoot)),
                          padding: const EdgeInsets.all(10),
                          readOnly: !ready || showBoot,
                          autofocus: ready && !showBoot)))
            ])));
  }
}
