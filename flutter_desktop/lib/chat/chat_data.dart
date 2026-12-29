import 'dart:math';

import '../destinations.dart';
import 'chat_images.dart';
import 'chat_power.dart';
import 'chat_mail.dart' show safeMailArtifact;
import 'chat_targets.dart' show safeTargets;
import 'chat_visual_validation.dart';

typedef ChatJson = Map<String, dynamic>;

String text(Object? value) => value is String ? value : '';
Iterable<ChatJson> rows(Object? data) =>
    data is List ? data.whereType<ChatJson>() : const [];
String chatId(Object? value) {
  final id = text(value);
  return RegExp(r'^[a-zA-Z0-9_-]{1,160}$').hasMatch(id) ? id : '';
}

String freshId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  return [
    for (var i = 0; i < 16; i++) ...[
      if ([4, 6, 8, 10].contains(i)) '-',
      bytes[i].toRadixString(16).padLeft(2, '0')
    ]
  ].join();
}

// Apply the same public transcript boundary to history and accumulated deltas.
// Never use tool results, errors, labels from internal fields or raw JSON as text.
String publicAnswer(String raw) {
  final content = raw
      .replaceAll(
          RegExp(
              r'<(tool_call|function|think|tool_response)\b[^>]*>[\s\S]*?(?:</\1>|$)',
              caseSensitive: false),
          '')
      .split(RegExp(
          r'\*\*Tool Call:|<(?:tool_call|function=|think|tool_response)|\b(?:toolDetail|toolLabel|toolTargets|stdout|stderr)\s*["' +
              "'" +
              r']?\s*:',
          caseSensitive: false))
      .first
      .replaceFirst(
          RegExp(
              r'<[a-z_]*$|\*\*(?:T(?:o(?:o(?:l(?: C(?:a(?:ll?)?)?)?)?)?)?)?$',
              caseSensitive: false),
          '');
  if (RegExp(r'^\s*(?:\x60{3}(?:json)?\s*)?\[?\s*\{').hasMatch(content))
    return '';
  return content.trim();
}

String progressText(Object? value) {
  final label = text(value).trim().replaceFirst(RegExp(r'^✨\s*'), '');
  if (label.isEmpty ||
      label.length > 120 ||
      RegExp(r'[\x00-\x1f\x7f<>{}\[\]\x60$|;\\=_]|://|(?:bearer|token|stdout|stderr|password|secret|command|arguments)\b',
              caseSensitive: false)
          .hasMatch(label)) return '';
  return label;
}

class ChatLine {
  ChatLine(this.id, this.user, this.content, this.createdAt,
      {this.pending = false, this.failed = false, this.label = ''});
  final String id, createdAt;
  final bool user;
  String content, label;
  bool pending, failed;
  final activities = <String, ChatJson>{};

  final destinations = <Destination>{};

  final visuals = <ChatJson>[];
  final power = <String, ChatJson>{};
  final mail = <ChatJson>[];
  List<ChatJson> get targets {
    if (pending || user || failed) return const [];
    final result = <(String, String), ChatJson>{};
    for (final activity in activities.values) {
      if (activity['state'] != 'completed') continue;
      for (final target in rows(activity['targets'])) {
        result[(target['type'], target['id'])] = target;
      }
    }
    return result.values.toList(growable: false);
  }

  void readArtifacts(Object? artifacts) {
    if (user || failed || pending) return;
    for (final item in rows(artifacts).take(20)) {
      final proposal = safePowerArtifact(item);
      if (proposal != null) {
        power[proposal['data']['host']['id']] = proposal;
        continue;
      }
      final message = safeMailArtifact(item);
      if (message != null) {
        mail.add(message);
        continue;
      }
      if (item['kind'] == 'visualization') {
        if (validVisualization(item)) visuals.add(item);
        continue;
      }
      final data = item['data'];
      if (item['kind'] != 'app_navigation' || data is! ChatJson) continue;
      final destination = Destination.fromWire(data['destination']);
      if (destination != null) destinations.add(destination);
    }
  }

  final images = <ChatImage>[];
  final files = <ChatJson>[];

  static ChatLine? read(ChatJson row, {String owner = ''}) {
    final id = chatId(row['id']);
    if (id.isEmpty || !['user', 'assistant'].contains(row['role'])) return null;
    final user = row['role'] == 'user';
    final failed = !user && row['error'] == true;
    final pending = !user && !failed && row['pending'] == true;
    final meta = row['metadata'];
    final content = text(row['content']);
    final line = ChatLine(
        id,
        user,
        user
            ? content
            : failed
                ? ''
                : publicAnswer(content),
        text(row['createdAt']),
        pending: pending,
        failed: failed,
        label: pending && meta is Map
            ? progressText(meta['toolProgressLabel'])
            : '');
    if (meta is ChatJson && !user && !failed) {
      line.readArtifacts(meta['artifacts']);
      for (final activity in rows(meta['toolActivities']).take(80)) {
        line._record(
            activity['id'],
            activity['state'],
            activity['label'] ?? activity['name'],
            activity['targets'],
            activity['reply']);
      }
    }
    final attachments = meta is Map ? meta['files'] : row['files'];
    for (final file in rows(attachments).take(25)) {
      final photo = ChatImage.reference(file, owner);
      if (photo != null) line.images.add(ChatImage(photo: photo));
    }
    return line;
  }

  void tool(ChatJson event) {
    label = !['completed', 'error'].contains(event['toolState'])
        ? progressText(event['toolProgressLabel'])
        : '';
    _record(event['toolId'], event['toolState'], event['toolProgressLabel'],
        event['toolTargets'], event['agentReply']);
  }

  void _record(Object? rawId, Object? rawState, Object? rawLabel,
      Object? rawTargets, Object? reply) {
    final id = text(rawId);
    if (!RegExp(r'^[a-zA-Z0-9_.:-]{1,160}$').hasMatch(id)) return;
    final targets = safeTargets(rawTargets);
    final state = switch (rawState) {
      'completed' => 'completed',
      'error' => 'error',
      _ => 'running'
    };
    final safe = progressText(rawLabel);
    if (id.isEmpty || (!activities.containsKey(id) && activities.length >= 80))
      return;
    activities[id] = {
      'id': id,
      if (reply is String && id.startsWith('agent-')) 'reply': reply,
      'label': safe.isEmpty ? 'Working' : safe,
      'state': state,
      if (targets.isNotEmpty)
        'targets': targets
      else if (rawTargets == null && activities[id]?['targets'] != null)
        'targets': activities[id]!['targets']
    };
  }

  ChatJson toJson() => {
        'id': id,
        'role': user ? 'user' : 'assistant',
        'content': content,
        'createdAt': createdAt,
        'pending': pending,
        'error': failed,
        'metadata': {
          if (!user &&
              !failed &&
              !pending &&
              (destinations.isNotEmpty ||
                  visuals.isNotEmpty ||
                  power.isNotEmpty ||
                  mail.isNotEmpty))
            'artifacts': [
              ...visuals,
              ...mail,
              ...power.values,
              for (final page in destinations)
                {
                  'kind': 'app_navigation',
                  'title': 'Open ${page.english}',
                  'data': {
                    'destination': page.wireId,
                    'path':
                        page == Destination.chat ? '/ai' : '/${page.wireId}',
                    'label': page.english
                  }
                }
            ],
          if (files.isNotEmpty) 'files': files,
          if (pending && label.isNotEmpty) 'toolProgressLabel': label,
          if (activities.isNotEmpty)
            'toolActivities': activities.values.toList(),
        },
      };
}

class ChatThread {
  ChatThread(this.id, this.title, {this.writable = true, this.pinned = false});
  final String id;
  String title;
  final bool writable;
  bool pinned;
  final workspaceMeta = <String, dynamic>{};
  DateTime? updatedAt;
  final lines = <String, ChatLine>{};

  static List<ChatThread> history(Object? workspace, String userId) {
    if (workspace is! Map || workspace['conversations'] is! List)
      throw const FormatException();
    final list = rows(workspace['conversations'])
        .where(
            (c) => chatId(c['id']).isNotEmpty && text(c['archivedAt']).isEmpty)
        .toList();
    bool pinned(ChatJson c) =>
        c['workspaceMeta'] is Map &&
        text(c['workspaceMeta']['sidebarPinnedAt']).isNotEmpty;
    list.sort((a, b) => pinned(a) != pinned(b)
        ? (pinned(a) ? -1 : 1)
        : text(b['updatedAt']).compareTo(text(a['updatedAt'])));
    return list.map((c) {
      final collab = c['collaboration'];
      final writable = collab is Map
          ? ['owner', 'editor'].contains(collab['role'])
          : c['ownerId'] == userId;
      final thread = ChatThread(c['id'], text(c['title']),
          writable: writable, pinned: pinned(c))
        ..updatedAt = DateTime.tryParse(text(c['updatedAt']));
      final meta = c['workspaceMeta'];
      if (meta is ChatJson) thread.workspaceMeta.addAll(meta);
      for (final row in rows(c['messages'])) {
        final line = ChatLine.read(row, owner: userId);
        if (line != null) thread.lines[line.id] = line;
      }
      return thread;
    }).toList();
  }
}
