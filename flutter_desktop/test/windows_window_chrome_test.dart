import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/desktop_theme.dart';
import 'package:hanasand_desktop/windows_window_chrome.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.hanasand.desktop/window');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
      'Windows chrome exposes caption actions and tracks maximize state',
      (tester) async {
    final methods = <String>[];
    var topActionTapped = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return call.method == 'isMaximized'
          ? false
          : call.method == 'toggleMaximize'
              ? true
              : null;
    });

    await tester.pumpWidget(MaterialApp(
      theme: DesktopTheme.palettes['Obsidian']!.data
          .copyWith(platform: TargetPlatform.windows),
      home: WindowsWindowChrome(
        child: SizedBox.expand(
          key: ValueKey('windows.content'),
          child: Align(
            alignment: Alignment.topLeft,
            child: TextButton(
              key: const ValueKey('windows.top.action'),
              onPressed: () => topActionTapped = true,
              child: const Text('App action'),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Minimize'), findsOneWidget);
    expect(find.bySemanticsLabel('Maximize'), findsOneWidget);
    expect(find.bySemanticsLabel('Close'), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('windows.content'))),
        const Size(800, 600));
    await tester.tapAt(
        tester.getCenter(find.byKey(const ValueKey('windows.top.action'))),
        kind: PointerDeviceKind.mouse);
    expect(topActionTapped, isTrue);
    await tester.dragFrom(const Offset(240, 16), const Offset(24, 12));
    await tester.pumpAndSettle();
    expect(methods, contains('startDrag'));

    await tester.tapAt(const Offset(240, 16), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(240, 16), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(methods.where((method) => method == 'toggleMaximize').length, 1);

    await tester
        .tap(find.byKey(const ValueKey('windows.window.toggleMaximize')));
    await tester.pumpAndSettle();

    expect(methods, containsAllInOrder(['isMaximized', 'toggleMaximize']));
    expect(find.bySemanticsLabel('Restore'), findsOneWidget);
    expect(
        tester
            .getSize(find.byKey(const ValueKey('windows.window.titlebar')))
            .height,
        32);

    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      channel.name,
      const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('captureOverlayChanged', true)),
      (_) {},
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('windows.window.titlebar')), findsNothing);

    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      channel.name,
      const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('captureOverlayChanged', false)),
      (_) {},
    );
    await tester.pump();
    expect(
        find.byKey(const ValueKey('windows.window.titlebar')), findsOneWidget);
  });

  testWidgets('non-Windows platforms keep the child layout unchanged',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: DesktopTheme.palettes['Obsidian']!.data
          .copyWith(platform: TargetPlatform.linux),
      home: const WindowsWindowChrome(child: Text('Content')),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Content'), findsOneWidget);
    expect(find.bySemanticsLabel('Minimize'), findsNothing);
  });
}
