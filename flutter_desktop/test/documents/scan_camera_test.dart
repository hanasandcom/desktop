import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/documents/scan_camera.dart';

class CameraFixture implements ScanCamera {
  @override
  List<String> names = ['Built-in', 'Desk'];
  int? active;
  bool denied = false;
  Completer<void>? gate;
  @override
  Future<void> start(int index) async {
    await gate?.future;
    if (denied) throw StateError('denied');
    active = index;
  }

  @override
  Future<void> close() async {
    active = null;
  }

  @override
  Widget preview() => Text('Preview $active');
  @override
  Future<Uint8List> capture() async => base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
}

void main() {
  late CameraFixture camera;
  Uint8List? result;
  setUp(() {
    camera = CameraFixture();
    result = null;
  });
  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (ctx) => TextButton(
                    onPressed: () async {
                      result = await showDialog<Uint8List>(
                          context: ctx,
                          builder: (_) => ScanDialog(camera: camera));
                    },
                    child: const Text('Open'))))));
    await t.tap(find.text('Open'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('switch, review, retake, add only after confirmation', (t) async {
    await open(t);
    await t.pumpAndSettle();
    expect(camera.active, 0);
    await t.tap(find.byTooltip('Choose camera'));
    await t.pumpAndSettle();
    await t.tapAt(t.getCenter(find.text('Desk')));
    await t.pumpAndSettle();
    expect(camera.active, 1);
    await t.tap(find.text('Capture'));
    await t.pumpAndSettle();
    expect(camera.active, isNull);
    expect(result, isNull);
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(camera.active, 1);
    await t.tap(find.text('Capture'));
    await t.pumpAndSettle();
    await t.tap(find.text('Add page'));
    await t.pumpAndSettle();
    expect(result, isNotEmpty);
    expect(camera.active, isNull);
  });
  testWidgets('close during initialization releases late camera', (t) async {
    camera.gate = Completer<void>();
    await open(t);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    camera.gate!.complete();
    await t.pumpAndSettle();
    expect(camera.active, isNull);
    expect(result, isNull);
  });
  testWidgets('unavailable camera can retry without exposing an exception',
      (t) async {
    camera.denied = true;
    await open(t);
    await t.pumpAndSettle();
    expect(find.textContaining('Camera unavailable'), findsOneWidget);
    camera.denied = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(camera.active, 0);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(camera.active, isNull);
  });
}
