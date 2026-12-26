import '../desktop_icon.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:camera_desktop/camera_desktop.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart'
    show CameraPlatform;
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';

abstract interface class ScanCamera {
  List<String> get names;
  Future<void> start(int index);
  Widget preview();
  Future<Uint8List> capture();
  Future<void> close();
}

class DesktopCamera implements ScanCamera {
  CameraController? controller;
  List<CameraDescription> devices = [];
  @override
  List<String> get names =>
      devices.map((d) => d.name.split(' (').first).toList();
  @override
  Future<void> start(int index) async {
    if (devices.isEmpty) devices = await availableCameras();
    if (devices.isEmpty) throw StateError('No camera');
    final camera = devices[index];
    final plugin = CameraPlatform.instance as CameraDesktopPlugin;
    plugin.setCameraSettings(
        camera, const CameraDesktopSettings(mirror: false));
    final c =
        CameraController(camera, ResolutionPreset.max, enableAudio: false);
    controller = c;
    await c.initialize();
  }

  @override
  Widget preview() => CameraPreview(controller!);
  @override
  Future<Uint8List> capture() async {
    final frame = await controller!.takePicture();
    try {
      if (await frame.length() > 32 * 1024 * 1024)
        throw const FormatException();
      return await frame.readAsBytes();
    } finally {
      await File(frame.path).delete();
    }
  }

  @override
  Future<void> close() async {
    final c = controller;
    controller = null;
    await c?.dispose();
  }
}

class ScanDialog extends StatefulWidget {
  const ScanDialog({super.key, required this.camera});
  final ScanCamera camera;
  @override
  State<ScanDialog> createState() => _ScanDialogState();
}

class _ScanDialogState extends State<ScanDialog> with WidgetsBindingObserver {
  int index = 0;
  bool busy = true, failed = false, leaving = false;
  Uint8List? frame;
  late Future<void> pending;
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    pending = start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      leaving = true;
      if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    leaving = true;
    WidgetsBinding.instance.removeObserver(this);
    final camera = widget.camera;
    unawaited(pending.whenComplete(camera.close).catchError((Object _) {}));
    super.dispose();
  }

  Future<void> start() async {
    try {
      await widget.camera.close();
      if (!mounted || leaving) return;
      await widget.camera.start(index);
    } catch (_) {
      failed = true;
      try {
        await widget.camera.close();
      } catch (_) {}
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void restart(int next) {
    setState(() {
      index = next;
      busy = true;
      failed = false;
      frame = null;
    });
    pending = start();
  }

  Future<void> capture() async {
    setState(() => busy = true);
    try {
      final bytes = await widget.camera.capture();
      if (bytes.isEmpty) throw const FormatException();
      frame = bytes;
    } catch (_) {
      failed = true;
    } finally {
      try {
        await widget.camera.close();
      } catch (_) {
        failed = true;
      }
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final devices = widget.camera.names;
    return Dialog.fullscreen(
        child: SafeArea(
            child: Column(children: [
      Row(children: [
        IconButton(
            tooltip: tr('Close', 'Lukk', 'Cerrar'),
            onPressed: () => Navigator.pop(context),
            icon: const DesktopIcon(Icons.close, size: 14)),
        Expanded(
            child: Text(tr('Scan page', 'Skann side', 'Escanear página'),
                style: Theme.of(context).textTheme.titleMedium)),
        if (!busy && !failed && frame == null && devices.length > 1)
          PopupMenuButton<int>(
              tooltip: tr('Choose camera', 'Velg kamera', 'Elegir cámara'),
              icon: const DesktopIcon(Icons.cameraswitch_outlined, size: 16),
              onSelected: restart,
              itemBuilder: (_) => [
                    for (final (i, name) in devices.indexed)
                      CheckedPopupMenuItem(
                          value: i, checked: index == i, child: Text(name))
                  ])
      ]),
      Expanded(
          child: Center(
              child: busy
                  ? const CircularProgressIndicator()
                  : failed
                      ? Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text(tr(
                              'Camera unavailable. Check camera access or import an image.',
                              'Kamera utilgjengelig. Sjekk kameratilgang eller importer et bilde.',
                              'Cámara no disponible. Comprueba el acceso o importa una imagen.')))
                      : frame == null
                          ? widget.camera.preview()
                          : Image.memory(frame!, fit: BoxFit.contain))),
      Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(spacing: 10, children: [
            if (failed || frame != null)
              TextButton(
                  onPressed: busy ? null : () => restart(index),
                  child: Text(tr('Try again', 'Prøv igjen', 'Reintentar'))),
            if (!failed && frame == null)
              FilledButton.icon(
                  onPressed: busy
                      ? null
                      : () {
                          pending = capture();
                        },
                  icon: const DesktopIcon(Icons.camera_alt_outlined, size: 16),
                  label: Text(tr('Capture', 'Ta bilde', 'Capturar'))),
            if (!failed && frame != null)
              FilledButton(
                  onPressed: busy ? null : () => Navigator.pop(context, frame),
                  child: Text(tr('Add page', 'Legg til side', 'Añadir página')))
          ]))
    ])));
  }
}
