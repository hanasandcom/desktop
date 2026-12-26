import 'host_power.dart';
import 'vm_setup.dart';

typedef ResumeTarget = ({
  String name,
  String created,
  String host,
  String? organization,
  String owner
});

/// A missing details response alone does not authorize provisioning.
Future<ResumeTarget?> resumeTarget(
    HostRead read, String name, String user, String workspace) async {
  if (!validVmName(name) || user.isEmpty) return null;
  final response = await read('vm/$name');
  if (response is! List || response.length != 1) return null;
  final row = response.single;
  final org = workspace.isEmpty || workspace == 'personal' ? null : workspace;
  if (row is! Map ||
      row['name'] != name ||
      row['owner'] != user ||
      row['organization_id'] != org ||
      row['can_resume_setup'] != true ||
      row['instance_missing'] == true ||
      row['deleted_at'] != null ||
      row['delete_after'] != null) return null;
  final created = row['created'], host = row['primary_host'];
  if (created is! String ||
      created.trim().isEmpty ||
      host is! String ||
      host.trim().isEmpty) return null;
  return (
    name: name,
    owner: user,
    created: created,
    host: host,
    organization: org
  );
}

Future<void> verifyResume(HostRead read, ResumeTarget expected) async {
  final fresh = await resumeTarget(
      read, expected.name, expected.owner, expected.organization ?? 'personal');
  if (fresh != expected) throw const FormatException('VM changed');
  final details = await read('vm/details/${expected.name}');
  if (details is! List || details.isNotEmpty)
    throw const FormatException('Setup no longer available');
}

Map<String, dynamic> resumeBody(
    ResumeTarget expected, Map<String, dynamic> setup) {
  if (setup['name'] != expected.name ||
      setup['organization_id'] != expected.organization)
    throw const FormatException();
  return {
    ...setup,
    'organization_id': expected.organization,
    'expected_created': expected.created,
    'expected_primary_host': expected.host,
  }..removeWhere((k, _) => const {
        'owner',
        'created_by',
        'access_users',
        'provision_local'
      }.contains(k));
}
