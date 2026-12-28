import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/chat/chat_data.dart';
import 'package:hanasand_desktop/chat/chat_pane.dart';
import 'package:hanasand_desktop/chat/chat_store.dart';
import 'package:hanasand_desktop/chat/chat_targets.dart';
import 'package:hanasand_desktop/destinations.dart';
import 'package:hanasand_desktop/session.dart';

void main() {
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
    expect(find.text('Offline'), findsOneWidget);
    final prompt = find.byType(TextField).last;
    expect(tester.widget<TextField>(prompt).minLines, 2);
    expect(tester.widget<TextField>(prompt).maxLines, 5);
    expect(tester.getTopLeft(find.byTooltip('Attach images')).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(prompt).dy));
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
    ChatPane.endSession(session);
  });
}
