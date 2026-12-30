enum MachineFilter { all, running, stopped, other }

class Machine {
  const Machine(
      this.id,
      this.name,
      this.status,
      this.address,
      this.host,
      this.owner,
      this.createdBy,
      this.accessUsers,
      this.organization,
      this.cpu,
      this.memory,
      this.system,
      this.reason,
      this.actions,
      this.canAccess,
      this.organizationId,
      this.standby,
      this.failoverPremium,
      this.failoverEnabled,
      this.alwaysPremium,
      this.alwaysEnabled);
  final String? organizationId;
  final String? createdBy;
  final List<String> accessUsers;
  final String standby;
  final bool failoverPremium, failoverEnabled, alwaysPremium, alwaysEnabled;
  bool get canSwitch =>
      canAccess &&
      failoverPremium &&
      failoverEnabled &&
      host.isNotEmpty &&
      standby != host &&
      RegExp(r'^[a-z0-9][a-z0-9_-]{0,62}$').hasMatch(standby);

  final bool canAccess;
  final List<String> actions;

  final String id,
      name,
      status,
      address,
      host,
      owner,
      organization,
      cpu,
      memory,
      system,
      reason;

  MachineFilter get state => switch (status.toLowerCase()) {
        'running' => MachineFilter.running,
        'stopped' || 'shut off' || 'offline' => MachineFilter.stopped,
        _ => MachineFilter.other,
      };

  String get ownerLabel => owner.isNotEmpty
      ? owner
      : createdBy?.isNotEmpty == true
          ? createdBy!
          : 'Unknown owner';

  String get accessLabel =>
      accessUsers.isNotEmpty ? accessUsers.join(', ') : ownerLabel;

  bool matches(String query, MachineFilter filter) {
    if (filter != MachineFilter.all && state != filter) return false;
    final haystack = [
      name,
      id,
      address,
      host,
      owner,
      createdBy ?? '',
      ...accessUsers,
      organization,
      system,
      status
    ].join(' ').toLowerCase();
    return query
        .toLowerCase()
        .trim()
        .split(RegExp(r'\s+'))
        .every(haystack.contains);
  }

  static List<Machine> parse(Object? body) {
    if (body is! List) throw const FormatException('Expected inventory');
    final result = <Machine>[];
    for (final row in body) {
      if (row is! Map<String, dynamic>)
        throw const FormatException('Invalid machine');
      if (row['deleted_at'] != null && row['delete_after'] == null) continue;
      String field(String key) => row[key]?.toString().trim() ?? '';
      final rawAccessUsers = row['access_users'];
      if (rawAccessUsers != null && rawAccessUsers is! List) {
        throw const FormatException('Invalid VM access users');
      }
      final userRows = rawAccessUsers as List? ?? const [];
      if (userRows.any((user) => user is! String)) {
        throw const FormatException('Invalid VM access users');
      }
      final accessUsers = userRows
          .cast<String>()
          .map((user) => user.trim())
          .where((user) => user.isNotEmpty)
          .toList(growable: false);
      final id = field('name');
      if (id.isEmpty) throw const FormatException('Missing machine name');
      final validId = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]{0,62}$').hasMatch(id);
      final available = validId &&
          row['instance_missing'] != true &&
          row['delete_after'] == null;
      final display = field('display_name');
      final status = field('status');
      result.add(Machine(
          id,
          display.isEmpty ? id : display,
          row['delete_after'] != null
              ? 'Scheduled for deletion'
              : status.isEmpty
                  ? 'Unknown'
                  : status,
          field('device_eth0_ipv4_address'),
          field('primary_host'),
          field('owner'),
          field('created_by'),
          accessUsers,
          field('organization_name'),
          field('limits_cpu'),
          field('limits_memory'),
          [field('config_image_os'), field('config_image_version')]
              .join(' ')
              .trim(),
          field('status_reason'),
          [
            if (row['delete_after'] != null &&
                row['can_delete'] == true &&
                validId)
              'Restore',
            if (available) ...[
              if (row['can_delete'] == true) 'Delete',
              if (row['can_rename'] == true) 'Rename',
              if (row['can_manage'] == true) ...[
                if (['stopped', 'offline', 'shut off']
                    .contains(status.toLowerCase()))
                  'Start',
                if (status.toLowerCase() == 'running') ...['Restart', 'Stop']
              ]
            ]
          ],
          row['can_manage'] == true && available,
          row['organization_id'] as String?,
          field('failover_host'),
          row['failover_premium'] == true,
          row['failover_enabled'] == true,
          row['always_running_premium'] == true,
          row['always_running_enabled'] == true));
    }
    return result
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }
}

// Matches nativeVMMemoryGiB in 443-NativeVMWorkspace.swift.
final _memoryLimit =
    RegExp(r'^([\d.]+)\s*(B|[KMGT]I?B)?$', caseSensitive: false);
double? memoryGiB(String raw) {
  final match = _memoryLimit.firstMatch(raw.trim());
  if (match == null) return null;
  final n = double.tryParse(match[1]!);
  if (n == null || !n.isFinite) return null;
  return switch (match[2]?.toUpperCase()) {
    'B' => n / 1073741824,
    'KB' || 'KIB' => n / 1048576,
    'MB' || 'MIB' => n / 1024,
    'TB' || 'TIB' => n * 1024,
    _ => n,
  };
}

enum MachineLifecycle { all, active, scheduled }

class InventoryLimits {
  const InventoryLimits(
      {this.cpu = '',
      this.memory = '',
      this.editor = '',
      this.lifecycle = MachineLifecycle.all});
  final String cpu, memory, editor;
  final MachineLifecycle lifecycle;
  bool get active =>
      cpu.isNotEmpty ||
      memory.isNotEmpty ||
      editor.isNotEmpty ||
      lifecycle != MachineLifecycle.all;
  bool accepts(Machine vm) {
    if (!active) return true;
    final scheduled = vm.status == 'Scheduled for deletion';
    if (lifecycle != MachineLifecycle.all &&
        scheduled != (lifecycle == MachineLifecycle.scheduled)) return false;
    final cores = double.tryParse(cpu) ?? 0;
    if (cores > 0 && (double.tryParse(vm.cpu) ?? 0) < cores) return false;
    final gib = double.tryParse(memory) ?? 0;
    if (gib > 0 && (memoryGiB(vm.memory) ?? 0) < gib) return false;
    return switch (editor) {
      '' => true,
      'with' => vm.accessUsers.isNotEmpty,
      'without' => vm.accessUsers.isEmpty,
      _ => vm.accessUsers.contains(editor),
    };
  }
}
