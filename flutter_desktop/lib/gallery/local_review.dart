import 'review_swipe.dart';
import '../desktop_icon.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import 'gallery_actions.dart';

Future<void> movePhotoToTrash(String path, {Directory? isolatedHome}) async {
  if (Platform.isLinux) {
    final result = await Process.run('/usr/bin/gio', ['trash', '--', path],
        environment: isolatedHome == null
            ? null
            : {
                'HOME': isolatedHome.path,
                'XDG_DATA_HOME': '${isolatedHome.path}/data',
                'GIO_USE_VFS': 'local',
                'LC_ALL': 'C.UTF-8'
              },
        includeParentEnvironment: isolatedHome == null);
    if (result.exitCode != 0)
      throw const FileSystemException('Trash unavailable');
  } else {
    const channel = MethodChannel('com.hanasand.desktop/photo-review');
    if (await channel.invokeMethod<bool>('recycle', path) != true)
      throw const FileSystemException('Trash unavailable');
  }
}

class ReviewedPhoto {
  ReviewedPhoto(this.file, this.hash);
  final XFile file;
  final Digest hash;
  Future<void> recycle(
      Future<void> Function(String) action, bool Function() active) async {
    final path = file.path;
    if (!File(path).isAbsolute ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file ||
        !photoTypes.containsKey(file.name.split('.').last.toLowerCase()) ||
        await file.length() > photoLimit ||
        await sha256.bind(File(path).openRead(0, photoLimit + 1)).single !=
            hash ||
        !active()) throw const FormatException();
    await action(path);
  }
}

class LocalReview extends StatefulWidget {
  const LocalReview(
      {super.key,
      required this.files,
      required this.active,
      this.recycle = movePhotoToTrash});
  final List<XFile> files;
  final bool Function() active;
  final Future<void> Function(String) recycle;
  @override
  State<LocalReview> createState() => _LocalReviewState();
}

class _LocalReviewState extends State<LocalReview> {
  final history = <ReviewedPhoto?>[];
  final removed = <String>{};
  ui.Image? image;
  ReviewedPhoto? photo;
  bool busy = false, failed = false;
  String tr(String en, String nb, String es) => context.tr(en, nb, es);

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  Future<void> load() async {
    image?.dispose();
    image = null;
    photo = null;
    failed = false;
    if (history.length >= widget.files.length) return;
    busy = true;
    try {
      final f = widget.files[history.length];
      if (await f.length() > photoLimit) throw const FormatException();
      final bytes =
          (await f.openRead().fold(BytesBuilder(copy: false), (builder, chunk) {
        if (builder.length + chunk.length > photoLimit)
          throw const FormatException();
        return builder..add(chunk);
      }))
              .takeBytes();
      if (bytes.isEmpty || bytes.length > photoLimit)
        throw const FormatException();
      final codec = await ui.instantiateImageCodecWithSize(
          await ui.ImmutableBuffer.fromUint8List(bytes), getTargetSize: (w, h) {
        if (w * h > 100000000) throw const FormatException();
        return w >= h
            ? ui.TargetImageSize(width: w.clamp(1, 2400), height: null)
            : ui.TargetImageSize(width: null, height: h.clamp(1, 2400));
      });
      try {
        final frame = await codec.getNextFrame();
        if (!mounted) {
          frame.image.dispose();
          return;
        }
        image = frame.image;
        photo = ReviewedPhoto(f, sha256.convert(bytes));
      } finally {
        codec.dispose();
      }
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void decide(bool keep) {
    if (busy ||
        history.length >= widget.files.length ||
        (!keep && photo == null)) return;
    setState(() => history.add(keep ? null : photo));
    load();
  }

  void undo() {
    if (busy || history.isEmpty || removed.isNotEmpty) return;
    setState(() => history.removeLast());
    load();
  }

  Future<void> trash(List<ReviewedPhoto> items) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(tr(
                    'Move ${items.length} to Trash?',
                    'Flytt ${items.length} til papirkurven?',
                    '¿Mover ${items.length} a la papelera?')),
                content: SizedBox(
                    width: 360,
                    child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: items.length,
                        itemBuilder: (_, i) => Text(items[i].file.path))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(tr('Cancel', 'Avbryt', 'Cancelar'))),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(tr('Move to Trash', 'Flytt til papirkurven',
                          'Mover a la papelera')))
                ]));
    if (ok != true || !mounted || !widget.active()) return;
    setState(() => busy = true);
    try {
      for (final p in items) {
        if (!mounted || !widget.active()) return;
        await p.recycle(widget.recycle, () => mounted && widget.active());
        removed.add(p.file.path);
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr(
                'Stopped. A file changed or Trash is unavailable.',
                'Stoppet. En fil er endret eller papirkurven er utilgjengelig.',
                'Se detuvo. Un archivo cambió o la papelera no está disponible.'))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = history.length, done = i == widget.files.length;
    final marked = history
        .whereType<ReviewedPhoto>()
        .where((e) => !removed.contains(e.file.path))
        .toList();
    return Dialog.fullscreen(
        child: CallbackShortcuts(
            bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              decide(false),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              decide(true),
          const SingleActivator(LogicalKeyboardKey.backspace): undo
        },
            child: Focus(
                autofocus: true,
                child: SafeArea(
                    child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(children: [
                          Row(children: [
                            IconButton(
                                tooltip: tr('Close', 'Lukk', 'Cerrar'),
                                onPressed: () => Navigator.pop(context),
                                icon: const DesktopIcon(Icons.close, size: 14)),
                            Expanded(
                                child: Text(
                                    done
                                        ? tr(
                                            'Review complete',
                                            'Gjennomgang fullført',
                                            'Revisión completa')
                                        : widget.files[i].name,
                                    overflow: TextOverflow.ellipsis)),
                            if (widget.files.length > 1)
                              Text(
                                  '${done ? i : i + 1} / ${widget.files.length}'),
                            IconButton(
                                tooltip:
                                    tr('Undo last', 'Angre siste', 'Deshacer'),
                                onPressed: i > 0 && !busy && removed.isEmpty
                                    ? undo
                                    : null,
                                icon: const DesktopIcon(Icons.undo, size: 16))
                          ]),
                          if (widget.files.length > 1)
                            LinearProgressIndicator(
                                value: i / widget.files.length, minHeight: 2),
                          Expanded(
                              child: Center(
                                  child: done
                                      ? Text(tr(
                                          '${marked.length} marked for removal',
                                          '${marked.length} merket for fjerning',
                                          '${marked.length} para eliminar'))
                                      : failed
                                          ? Text(tr(
                                              'Preview unavailable',
                                              'Forhåndsvisning utilgjengelig',
                                              'Vista previa no disponible'))
                                          : image == null
                                              ? const CircularProgressIndicator()
                                              : ReviewSwipe(
                                                  key: ValueKey(i),
                                                  onDecision: decide,
                                                  child: RawImage(
                                                      image: image,
                                                      fit: BoxFit.contain)))),
                          Wrap(
                              spacing: 12,
                              alignment: WrapAlignment.center,
                              children: [
                                if (!done) ...[
                                  OutlinedButton.icon(
                                      onPressed: busy || photo == null
                                          ? null
                                          : () => decide(false),
                                      icon: const DesktopIcon(Icons.close,
                                          size: 14),
                                      label: Text(tr(
                                          'Discard', 'Forkast', 'Descartar'))),
                                  FilledButton.icon(
                                      onPressed:
                                          busy ? null : () => decide(true),
                                      icon: const DesktopIcon(Icons.check,
                                          size: 16),
                                      label: Text(failed
                                          ? tr('Skip', 'Hopp over', 'Omitir')
                                          : tr('Keep', 'Behold', 'Conservar'))),
                                ] else if (marked.isNotEmpty)
                                  FilledButton.icon(
                                      onPressed:
                                          busy ? null : () => trash(marked),
                                      icon: const DesktopIcon(
                                          Icons.delete_outline,
                                          size: 16),
                                      label: Text(tr(
                                          'Review marked files',
                                          'Se merkede filer',
                                          'Ver archivos marcados')))
                                else
                                  TextButton(
                                      onPressed: () => Navigator.pop(context),
                                      child:
                                          Text(tr('Done', 'Ferdig', 'Listo')))
                              ])
                        ]))))));
  }
}
