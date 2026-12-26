import 'package:material_ui/material_ui.dart';
import 'machine.dart';

Future<String?> confirmVmAction(
    BuildContext context, List<Machine> targets, String action, int skipped) {
  final rename = action == 'Rename';
  final deleting = action == 'Delete';
  final challenge = 'DELETE ${targets.length}';
  final label =
      targets.length == 1 ? targets.first.name : '${targets.length} machines';
  var value = rename ? targets.first.name : '';
  return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (context, update) {
            final valid = rename
                ? value.isNotEmpty && value != targets.first.name
                : !deleting || value == challenge;
            return AlertDialog(
                scrollable: true,
                title: Text('$action $label?'),
                content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final m in targets)
                        Text(targets.length == 1
                            ? 'Instance: ${m.id}'
                            : m.name == m.id
                                ? m.id
                                : '${m.name} (${m.id})'),
                      if (skipped > 0)
                        Text('$skipped ineligible and excluded.'),
                      if (deleting)
                        const Text(
                            'Machines will stop and be scheduled for deletion. You can restore them for 14 days.'),
                      if (rename || deleting)
                        TextFormField(
                            initialValue: value,
                            autofocus: true,
                            decoration: InputDecoration(
                                labelText: rename
                                    ? 'Display name'
                                    : 'Type $challenge to confirm'),
                            onChanged: (text) =>
                                update(() => value = text.trim())),
                    ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: valid ? () => Navigator.pop(ctx, value) : null,
                      child: Text(rename
                          ? 'Save'
                          : deleting
                              ? 'Schedule deletion'
                              : action))
                ]);
          }));
}
