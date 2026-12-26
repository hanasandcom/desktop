import 'package:hanasand_desktop/inventory/vm_inventory.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart' show TerminalView;
import 'package:hanasand_desktop/session.dart';
import 'package:hanasand_desktop/inventory/machine.dart';
import 'package:hanasand_desktop/inventory/vm_console.dart';
import 'package:hanasand_desktop/inventory/vm_details.dart';

class _Socket extends Fake implements WebSocket {
  final frames = StreamController<dynamic>();
  final sent = <Map>[];
  bool closed = false;
  void emit(String type, [String? data]) =>
      frames.add(jsonEncode({'type': type, 'data': data}));
  @override
  StreamSubscription<dynamic> listen(void Function(dynamic)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      frames.stream.listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  void add(dynamic value) {
    sent.add(jsonDecode(value));
  }

  @override
  Future<void> close([int? code, String? reason]) {
    closed = true;
    return frames.close();
  }
}

const row = {
  'name': 'worker',
  'display_name': 'My VM',
  'status': 'running',
  'can_manage': true
};

class _Fixture {
  final socket = _Socket();
  Map<String, dynamic> current = {...row};
  final reads = <String>[];
  int opens = 0, renewals = 0;
  bool revoked = false;
  int attempts = 0;
  Object? reply = {'password': 'SAMPLE-ONLY'};
  String command = 'ssh -p 443 worker@ssh.example.test';
  Future<void> mount(WidgetTester t) async {
    final vm = Machine.parse([current]).single;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: VmDetails(
                machine: vm,
                post: (path, body) async {
                  attempts++;
                  expect(path, 'vm/worker/sudo-password');
                  expect(body, {'currentPassword': 'sample'});
                  return reply;
                },
                read: (path) async {
                  reads.add(path);
                  switch (path) {
                    case 'vm/details/worker':
                      return [row];
                    case 'vms':
                      return [current];
                    case 'vm/worker/connection':
                      return {
                        'vmName': 'worker',
                        'username': 'worker',
                        'certificateCount': 2,
                        'vmIp': '192.0.2.7',
                        'sshCommand': command,
                        'certificates': ['sensitive']
                      };
                    default:
                      throw StateError(path);
                  }
                },
                console: ConsoleTransport((id, active) async {
                  expect(id, 'worker');
                  expect(active(), isTrue);
                  opens++;
                  return socket;
                }, (id) async {
                  renewals++;
                  if (revoked) throw const SessionFailure(403);
                  return 'new.ticket';
                })))));
    await t.pumpAndSettle();
  }

  Future<void> open(WidgetTester t) async {
    await t.tap(find.byTooltip('Open console'));
    await t.pumpAndSettle();
    expect(opens, 0);
    await t.tap(find.text('Connect'));
    await t.pump();
    await t.pump();
  }
}

void main() {
  testWidgets(
      'changing workspace removes the host dialogs and closes the socket',
      (t) async {
    final socket = _Socket();
    final opened = <String>[];
    Widget shell(String workspace) => MaterialApp(
        home: Scaffold(
            body: VmInventory(
                key: ValueKey(workspace),
                load: () async => [],
                get: (path) async => path == 'host-overview'
                    ? {
                        'hosts': [
                          {'id': 'ovh', 'name': 'OVH', 'status': 'online'}
                        ]
                      }
                    : {
                        'host': 'ovh',
                        'displayName': 'OVH',
                        'hostStatus': 'online',
                        'runningVmCount': 0,
                        'runningServiceCount': 0,
                        'unverifiedVmCount': 0
                      },
                hostConsole: (id, active) async {
                  if (active()) opened.add(id);
                  return socket;
                })));
    await t.pumpWidget(shell('first'));
    await t.pumpAndSettle();
    for (final f in [
      find.byTooltip('Hosts'),
      find.text('OVH'),
      find.byTooltip('Host console')
    ]) {
      await t.tap(f);
      await t.pumpAndSettle();
    }
    expect(opened, isEmpty);
    await t.tap(find.text('Connect'));
    await t.pump();
    socket.emit('ready');
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(opened, ['ovh']);
    expect(find.byType(TerminalView), findsOneWidget);
    await t.pumpWidget(shell('second'));
    await t.pumpAndSettle();
    expect(socket.closed, isTrue);
    expect(find.byType(TerminalView), findsNothing);
    expect(find.text('OVH'), findsNothing);
  });

  test('ticket host and workspace cookies are bound to a specific account', () {
    expect(consoleTicketUri('vm-1').toString(),
        'https://hanasand.com/api/vm-console-ticket/vm-1');
    for (final id in ['..', 'a/b', 'vm?x', '%2F', '']) {
      expect(() => consoleTicketUri(id), throwsFormatException);
    }
    expect(consoleWorkspaceCookie('u', 'a;b', 'personal'),
        'id=u; access_token=a%3Bb');
    final cookie = consoleWorkspaceCookie('u', 'test', 'org-one');
    final workspace = jsonDecode(
        Uri.decodeComponent(cookie.split('hanasand_workspace=').last));
    expect(workspace['userId'], 'u');
    expect(workspace['organizationId'], 'org-one');
  });
  testWidgets(
      'SSH is opt-in, scoped and never renders certificates or extra shell text',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    expect(f.reads, ['vm/details/worker']);
    await t.tap(find.text('Access'));
    await t.pumpAndSettle();
    expect(f.reads.last, 'vm/worker/connection');
    expect(find.text(f.command), findsOneWidget);
    expect(find.text('sensitive'), findsNothing);
    f.command += '; unwanted';
    await t.tap(find.text('Access'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Copy SSH command'), findsNothing);
    f.current['can_manage'] = false;
    await t.tap(find.text('Access'));
    await t.pumpAndSettle();
    expect(f.reads.last, 'vms');
    expect(find.text('Could not load. Retry'), findsOneWidget);
  });
  testWidgets('read-only or unavailable VM has no access or console buttons',
      (t) async {
    for (final key in ['can_manage', 'instance_missing', 'delete_after']) {
      final f = _Fixture();
      f.current[key] = key != 'can_manage';
      await f.mount(t);
      expect(find.byTooltip('Open console'), findsNothing);
      expect(find.text('Access'), findsNothing);
      await t.pumpWidget(const SizedBox());
    }
  });
  testWidgets(
      'cancel and fresh stopped state never open a socket or start a VM',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    await t.tap(find.byTooltip('Open console'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    f.current['status'] = 'stopped';
    await f.open(t);
    expect(f.opens, 0);
    expect(f.reads, ['vm/details/worker', 'vms']);
    expect(find.text('Disconnected'), findsOneWidget);
  });
  testWidgets(
      'console gates input, separates boot output and closes on lost authorization',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    await f.open(t);
    final socket = f.socket;
    expect(f.opens, 1);
    expect(socket.sent, isEmpty);
    expect(t.widget<TerminalView>(find.byType(TerminalView)).readOnly, isTrue);
    socket.emit('boot-output', 'Booting');
    socket.emit('output', 'Shell');
    socket.emit('ready');
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    final terminal = t.widget<TerminalView>(find.byType(TerminalView)).terminal;
    expect(terminal.buffer.getText(), contains('Shell'));
    expect(socket.sent.first['type'], 'resize');
    terminal.textInput('demo');
    expect(socket.sent.last, {'type': 'input', 'data': 'demo'});
    await t.tap(find.byTooltip('Interrupt foreground process (Ctrl+C)'));
    await t.pump();
    expect(socket.sent.last['data'], '\x03');
    await t.tap(find.text('Boot log'));
    await t.pump();
    final boot = t.widget<TerminalView>(find.byType(TerminalView));
    expect(boot.readOnly, isTrue);
    expect(boot.terminal.cursorVisibleMode, isFalse);
    expect(boot.terminal.buffer.getText(), contains('Booting'));
    await t.pump(const Duration(seconds: 15));
    expect(
        socket.sent.last, {'type': 'workspace-auth', 'ticket': 'new.ticket'});
    f.revoked = true;
    await t.pump(const Duration(seconds: 15));
    await t.pump();
    expect(socket.closed, isTrue);
    expect(find.text('Disconnected'), findsOneWidget);
    await t.pump(const Duration(seconds: 16));
    expect(f.renewals, 2);
  });
  testWidgets(
      'disposing the workspace closes a pending console and cancels renewal',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    await f.open(t);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 35));
    expect(f.socket.closed, isTrue);
    expect(f.renewals, 0);
  });

  testWidgets(
      'an oversized terminal event closes without displaying its contents',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    await f.open(t);
    f.socket.emit('output', 'Z' * 131073);
    await t.pump();
    await t.pump();
    expect(f.socket.closed, isTrue);
    final terminal = t.widget<TerminalView>(find.byType(TerminalView));
    expect(terminal.readOnly, isTrue);
    expect(terminal.terminal.buffer.getText(), isNot(contains('Z')));
  });
  testWidgets(
      'renamed VM cannot reuse the confirmation for an earlier identity',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    f.current['display_name'] = 'Changed';
    await f.open(t);
    expect(f.opens, 0);
    expect(find.text('Disconnected'), findsOneWidget);
  });

  Future<void> showPrompt(WidgetTester t, _Fixture f) async {
    await f.mount(t);
    await t.tap(find.text('Access'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sudo password…'));
    await t.pumpAndSettle();
    expect(f.attempts, 0);
    expect(t.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
    expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Reveal'))
            .onPressed,
        isNull);
    await t.enterText(find.byType(TextField), 'sample');
    await t.pump();
  }

  for (final blur in [true, false]) {
    testWidgets(
        'synthetic password closes on ${blur ? "focus loss" : "expiry"}',
        (t) async {
      final f = _Fixture();
      await showPrompt(t, f);
      await t.tap(find.text('Reveal'));
      await t.pumpAndSettle();
      expect(f.attempts, 1);
      expect(find.text('SAMPLE-ONLY'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      if (blur) {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      } else {
        await t.pump(const Duration(seconds: 30));
      }
      await t.pumpAndSettle();
      expect(find.text('SAMPLE-ONLY'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });
  }
  for (final revoked in [true, false]) {
    testWidgets(
        'sensitive dialog fails closed without retry on ${revoked ? "revocation" : "invalid response"}',
        (t) async {
      final f = _Fixture();
      await showPrompt(t, f);
      if (revoked) f.current['can_manage'] = false;
      f.reply = {'password': 'bad value'};
      await t.tap(find.text('Reveal'));
      await t.pumpAndSettle();
      expect(f.attempts, revoked ? 0 : 1);
      expect(find.text('Could not verify access.'), findsOneWidget);
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty);
      expect(find.text('bad value'), findsNothing);
    });
  }
}
