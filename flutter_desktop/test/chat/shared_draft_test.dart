import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/chat/chat_data.dart';
import 'package:hanasand_desktop/chat/chat_images.dart';
import 'package:hanasand_desktop/chat/shared_draft.dart';

class _Cache extends DraftCache {
  _Cache() : super('demo', 'new');
  ChatJson? snapshot;
  @override
  Future<ChatJson?> read() async => snapshot;
  @override
  Future<void> write(ChatJson data) async {
    snapshot = data;
  }
}

class _Server {
  String revision = '';
  ChatJson draft = {'text': '', 'files': []};
  final chunks = <String, String>{};
  int uploads = 0;
  bool offline = false;
  Future<Object?> call(Map<String, String> query, ChatJson? body) async {
    if (offline) throw StateError('offline');
    if (query.containsKey('file')) {
      final key = "${query['file']}-${query['part']}";
      if (body == null) return {'data': chunks[key]};
      uploads++;
      chunks[key] = body['data'];
      return {'ok': true};
    }
    if (body != null) {
      if (body['base'] != revision) throw StateError('conflict');
      revision = body['revision'];
      draft = body;
    }
    return {
      'revision': revision,
      if (body == null && query['since'] != revision) 'body': draft
    };
  }
}

void main() {
  test(
      'two-part files survive handoff, text edits reuse parts and clearing is explicit',
      () async {
    final server = _Server();
    final original = Uint8List.fromList(List.generate(294913, (i) => i % 256));
    final file = await ChatUpload.fromDraft(
        'map.bin', 'application/octet-stream', original);
    final first = SharedDraft(server.call, _Cache(), (_, __) {}, (_) {});
    addTearDown(first.close);
    first.edit('hello', [file]);
    await first.sync();
    expect(server.uploads, 2);
    expect(server.chunks.values.first.length, SharedDraft.chunk);
    expect(base64Decode(server.chunks.values.join()), orderedEquals(original));
    var files = <ChatUpload>[];
    final second = SharedDraft(server.call, _Cache(), (text, incoming) {
      files = incoming;
    }, (_) {});
    addTearDown(second.close);
    await second.activate();
    expect(files.single.sendable, isFalse);
    expect(files.single.draftBytes, orderedEquals(original));
    second.edit('ny tekst', files);
    await second.sync();
    expect(server.uploads, 2);
    expect(server.draft['text'], 'ny tekst');
    second.edit('', []);
    await second.sync();
    expect(server.draft['files'], isEmpty);
    expect(server.draft['text'], '');
  });

  test('stale edits survive a conflict until the user chooses to edit again',
      () async {
    final server = _Server();
    DraftWarning? warning;
    final draft = SharedDraft(server.call, _Cache(), (_, __) {}, (value) {
      warning = value;
    });
    addTearDown(draft.close);
    await draft.activate();
    draft.edit('unsent', []);
    server.revision = 'other';
    await draft.sync();
    expect(warning, DraftWarning.conflict);
    expect(draft.dirty, isTrue);
    expect(server.revision, 'other');
    draft.edit('', [], explicit: false);
    await draft.sync();
    expect(server.revision, 'other');
    draft.edit('intentional', []);
    await draft.sync();
    expect(server.draft['text'], 'intentional');
    expect(draft.dirty, isFalse);
  });

  test('offline edits restore after restart and synchronize on reconnect',
      () async {
    final server = _Server()..offline = true;
    final cache = _Cache();
    final draft = SharedDraft(server.call, cache, (_, __) {}, (_) {});
    draft.edit('offline draft', []);
    await draft.sync();
    draft.close();
    await Future<void>.delayed(Duration.zero);
    String? restored;
    final next = SharedDraft(server.call, cache, (text, _) {
      restored = text;
    }, (_) {});
    addTearDown(next.close);
    await next.activate();
    expect(restored, 'offline draft');
    server.offline = false;
    await next.sync();
    expect(server.draft['text'], restored);
  });
}
