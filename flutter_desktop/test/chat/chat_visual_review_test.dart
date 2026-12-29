import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/chat/chat_data.dart';
import 'package:hanasand_desktop/chat/chat_pane.dart';
import 'package:hanasand_desktop/chat/chat_store.dart';
import 'package:hanasand_desktop/chat/chat_targets.dart';
import 'package:hanasand_desktop/destinations.dart';
import 'package:hanasand_desktop/session.dart';

void main() {
  testWidgets('new chat shows the Swift welcome card', (tester) async {
    final session = DesktopSession.visualReview();
    await tester.pumpWidget(MaterialApp(
        home:
            Scaffold(body: ChatPane(session: session, inlineHistory: false))));
    await tester.pumpAndSettle();
    final title = find.text('What can I help you with?');
    final subtitle = find.textContaining('Ask for a feature, a bug fix');
    expect(tester.widget<Text>(title).style?.fontSize, 24);
    expect(tester.widget<Text>(subtitle).style?.fontSize, 15);
    expect(tester.getTopLeft(subtitle).dy - tester.getBottomLeft(title).dy, 8);
  });

  testWidgets('visual review loads a local chat result with five-row scrolling',
      (tester) async {
    final session = DesktopSession.visualReview();
    ChatStore.of(session).selected =
        ChatThread('visual-review-vm-targets', 'List my VMs');
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ChatPane(
      session: session,
      inlineHistory: false,
      destinations: const {Destination.infra},
      navigate: (_) {},
      openVm: (_) {},
    ))));
    await tester.pumpAndSettle();

    expect(find.text('Connecting…'), findsNothing,
        reason: 'visual fixtures must show a stable offline status');
    expect(find.text('Offline preview'), findsOneWidget);
    expect(find.text('which vms do I have access to?'), findsOneWidget);
    expect(
        find.text(
            'I found 18 VMs. Scroll the list below to see the remaining machines.'),
        findsOneWidget);
    expect(find.text('aaSylh'), findsOneWidget);
    expect(find.text('BAKdod'), findsOneWidget);
    expect(find.text('BPSZMk'), findsOneWidget);
    expect(find.text('CKPGeC'), findsOneWidget);
    expect(find.text('codex-mouiw0'), findsOneWidget);
    expect(find.text('codex-mouiy4'), findsNothing);
    final powerAction = find.byTooltip('Power options for aaSylh');
    expect(powerAction, findsOneWidget);
    await tester.tap(powerAction);
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsNothing);

    final list = find.descendant(
        of: find.byType(ChatTargets), matching: find.byType(ListView));
    expect(list, findsOneWidget);
    await tester.drag(list, const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(find.text('codex-mouiy4'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(const Size(1512, 948));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();
    final prompt = find.text('which vms do I have access to?');
    final reply = find.byType(ChatTargets);
    expect(tester.getTopLeft(reply).dx, closeTo((1512 - 900) / 2, 1));
    expect(tester.getTopRight(prompt).dx, closeTo((1512 + 900) / 2 - 14, 1));
    String? clipboard;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        clipboard = call.arguments['text'];
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(prompt));
    await tester.pumpAndSettle();
    final copy = find.text('Copy').hitTestable();
    expect(copy, findsOneWidget);
    await tester.tap(copy);
    await tester.pump();
    expect(clipboard, 'which vms do I have access to?');
    expect(find.text('Copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Copied'), findsNothing);
    await mouse.removePointer();
    ChatPane.endSession(session);
  });
}
