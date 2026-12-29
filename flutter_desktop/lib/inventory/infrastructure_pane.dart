import 'package:material_ui/material_ui.dart';

import '../desktop_icon.dart';
import '../desktop_theme.dart';
import 'machine.dart';
import 'host_power.dart' show HostRead, HostWrite;
import 'vm_console.dart';
import 'vm_details.dart';
import 'vm_services.dart';

class InfrastructurePane extends StatefulWidget {
  const InfrastructurePane({
    super.key,
    required this.read,
    this.post,
    this.put,
    this.services,
    this.console,
    this.hostConsole,
  });

  final HostRead read;
  final HostWrite? post, put;
  final ServiceControls? services;
  final ConsoleTransport? console;
  final ConsoleOpen? hostConsole;

  @override
  State<InfrastructurePane> createState() => _InfrastructurePaneState();
}

class _InfrastructurePaneState extends State<InfrastructurePane> {
  late Future<_InfrastructureData> data;

  @override
  void initState() {
    super.initState();
    data = _load();
  }

  Future<_InfrastructureData> _load() async {
    final results = await Future.wait([
      widget.read('host-overview'),
      widget.read('vms'),
    ]);
    final rawHosts = results[0];
    final rawVMs = results[1];
    if (rawHosts is! Map ||
        rawHosts['hosts'] is! List ||
        rawHosts['users'] is! List ||
        (rawHosts['hosts'] as List).any((row) => row is! Map) ||
        (rawHosts['users'] as List).any((row) => row is! Map)) {
      throw const FormatException('Invalid host overview response');
    }
    final users = (rawHosts['users'] as List)
        .cast<Map>()
        .map(_HostUser.fromJson)
        .toList(growable: false);
    final hosts = (rawHosts['hosts'] as List)
        .cast<Map>()
        .map((row) => _Host.fromJson(row, users))
        .toList(growable: false);
    if (hosts.map((host) => host.id).toSet().length != hosts.length ||
        users.map((user) => user.id).toSet().length != users.length) {
      throw const FormatException('Duplicate host overview identities');
    }
    return _InfrastructureData(hosts, Machine.parse(rawVMs));
  }

  @override
  Widget build(BuildContext context) {
    final theme = DesktopTheme.of(context);
    return FutureBuilder<_InfrastructureData>(
      future: data,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return Center(
            child: Text(
              'Infrastructure is unavailable. Refresh to try again.',
              style: TextStyle(color: theme.textSecondary),
            ),
          );
        }
        final value = snapshot.data!;
        Widget gridFor<T>(
          List<T> items,
          Widget Function(BuildContext, T) buildItem,
        ) =>
            SliverLayoutBuilder(
              builder: (context, constraints) {
                final columns =
                    (constraints.crossAxisExtent / 326).floor().clamp(1, 4);
                return SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 12,
                    mainAxisExtent: 252,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => buildItem(context, items[index]),
                    childCount: items.length,
                  ),
                );
              },
            );
        return CustomScrollView(
          key: const ValueKey('infrastructure-scroll-view'),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              sliver: SliverList.list(children: [
                Text('Infrastructure',
                    style: TextStyle(
                        color: theme.text,
                        fontSize: 24,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 22),
                _SectionTitle('Servers', theme: theme),
                const SizedBox(height: 12),
              ]),
            ),
            if (value.hosts.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                sliver: SliverToBoxAdapter(
                    child:
                        _EmptySection('No servers available.', theme: theme)),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                sliver: gridFor<_Host>(
                  value.hosts,
                  (context, host) => _HostCard(
                    host: host,
                    theme: theme,
                    onToggleUsers: () => _showHostUsers(host),
                    onConsole: () => _openHostConsole(host),
                    canOpenConsole: widget.hostConsole != null &&
                        host.status.toLowerCase() == 'online',
                  ),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 12),
              sliver: SliverToBoxAdapter(
                child: _SectionTitle('VMs', theme: theme),
              ),
            ),
            if (value.vms.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                sliver: SliverToBoxAdapter(
                    child: _EmptySection('No VMs.', theme: theme)),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                sliver: gridFor<Machine>(
                  value.vms,
                  (context, vm) => _VMCard(
                    machine: vm,
                    theme: theme,
                    onTap: () => _openVM(vm),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  void _showHostUsers(_Host host) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('SSH users · ${host.name}'),
        content: SizedBox(
          width: 360,
          child: host.users.isEmpty
              ? const Text('No SSH keys reported')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final user in host.users)
                      ListTile(
                        title: Text(user.name),
                        subtitle: Text('@${user.username}'),
                        trailing: Text(user.keyCount == null
                            ? 'Not reported'
                            : '${user.keyCount} ${user.keyCount == 1 ? 'key' : 'keys'}'),
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  void _openVM(Machine machine) {
    if (!mounted) return;
    Navigator.of(context).push<void>(DialogRoute<void>(
      context: context,
      builder: (_) => VmDetails(
        machine: machine,
        read: widget.read,
        post: widget.post,
        put: widget.put,
        services: widget.services,
        console: widget.console,
      ),
    ));
  }

  void _openHostConsole(_Host host) {
    final open = widget.hostConsole;
    if (open == null || host.status.toLowerCase() != 'online') return;
    late final DialogRoute<void> route;
    route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => VmConsole.host(
        id: host.id,
        open: open,
        read: widget.read,
        inScope: () => mounted && route.isCurrent,
      ),
    );
    Navigator.of(context).push<void>(route);
  }
}

class _InfrastructureData {
  const _InfrastructureData(this.hosts, this.vms);
  final List<_Host> hosts;
  final List<Machine> vms;
}

class _Host {
  const _Host({
    required this.id,
    required this.name,
    required this.status,
    required this.address,
    required this.username,
    required this.hostname,
    required this.operatingSystem,
    required this.users,
  });

  final String id, name, status, address, username, hostname, operatingSystem;
  final List<_HostUser> users;

  factory _Host.fromJson(Map row, List<_HostUser> users) {
    String text(String key) => row[key]?.toString().trim() ?? '';
    final id = text('id');
    if (!const {'inspur', 'ovh'}.contains(id)) {
      throw const FormatException('Host is missing a supported id');
    }
    return _Host(
      id: id,
      name: text('name').isEmpty
          ? id[0].toUpperCase() + id.substring(1)
          : text('name'),
      status: text('status').isEmpty ? 'unknown' : text('status'),
      address: text('address'),
      username: text('username'),
      hostname: text('hostname'),
      operatingSystem: text('operatingSystem'),
      users: users,
    );
  }
}

class _HostUser {
  const _HostUser(this.id, this.name, this.username, this.keyCount);
  final String id, name, username;
  final int? keyCount;

  factory _HostUser.fromJson(Map row) {
    final id = row['id']?.toString().trim() ?? '';
    final username = row['username']?.toString().trim() ?? '';
    if (id.isEmpty || username.isEmpty) {
      throw const FormatException('Invalid host user');
    }
    final count = row['keyCount'];
    return _HostUser(
      id,
      row['name']?.toString().trim().isNotEmpty == true
          ? row['name'].toString().trim()
          : username,
      username,
      count is int && count >= 0 ? count : null,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {required this.theme});
  final String title;
  final DesktopTheme theme;

  @override
  Widget build(BuildContext context) => Text(
        title,
        style: TextStyle(
            color: theme.text, fontSize: 19, fontWeight: FontWeight.w600),
      );
}

class _EmptySection extends StatelessWidget {
  const _EmptySection(this.message, {required this.theme});
  final String message;
  final DesktopTheme theme;

  @override
  Widget build(BuildContext context) => Text(
        message,
        style: TextStyle(color: theme.textSecondary, fontSize: 13),
      );
}

class _HostCard extends StatelessWidget {
  const _HostCard({
    required this.host,
    required this.theme,
    required this.onToggleUsers,
    required this.onConsole,
    required this.canOpenConsole,
  });
  final _Host host;
  final DesktopTheme theme;
  final bool canOpenConsole;
  final VoidCallback onToggleUsers, onConsole;

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (host.status.toLowerCase()) {
      'online' => theme.success,
      'offline' => theme.danger,
      _ => theme.textSecondary,
    };
    return _CardSurface(
      theme: theme,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(host.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: theme.text,
                    fontSize: 20,
                    fontWeight: FontWeight.w700)),
          ),
          Tooltip(
            message: 'Open ${host.name} console',
            child: IconButton(
              onPressed: canOpenConsole ? onConsole : null,
              icon: const DesktopIcon(Icons.terminal, size: 15),
              style: IconButton.styleFrom(
                minimumSize: const Size(40, 40),
                backgroundColor: theme.cardRaised,
                foregroundColor: theme.textSecondary,
              ),
            ),
          ),
          Tooltip(
            message: 'Show SSH users for ${host.name}',
            child: IconButton(
              onPressed: onToggleUsers,
              icon: const DesktopIcon(Icons.key_outlined, size: 15),
              style: IconButton.styleFrom(
                minimumSize: const Size(40, 40),
                backgroundColor: theme.cardRaised,
                foregroundColor: theme.textSecondary,
              ),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Container(
              width: 9,
              height: 9,
              decoration:
                  BoxDecoration(color: statusColor, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Text(_hostStatus(host.status),
              style: TextStyle(color: theme.textSecondary, fontSize: 15)),
        ]),
        const SizedBox(height: 12),
        Divider(height: 1, color: theme.divider),
        const SizedBox(height: 12),
        Wrap(spacing: 16, runSpacing: 12, children: [
          _Detail(label: 'Address', value: host.address, theme: theme),
          _Detail(label: 'SSH user', value: host.username, theme: theme),
          _Detail(label: 'Hostname', value: host.hostname, theme: theme),
          _Detail(
              label: 'Operating system',
              value: host.operatingSystem,
              theme: theme),
        ]),
      ]),
    );
  }
}

class _VMCard extends StatelessWidget {
  const _VMCard(
      {required this.machine, required this.theme, required this.onTap});
  final Machine machine;
  final DesktopTheme theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: _CardSurface(
            theme: theme,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(machine.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: theme.text,
                          fontSize: 20,
                          fontWeight: FontWeight.w700)),
                ),
                DesktopIcon(Icons.chevron_right,
                    size: 16, color: theme.textSecondary),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _ResourceChip(
                    Icons.memory,
                    machine.cpu.isEmpty
                        ? 'CPU not reported'
                        : '${machine.cpu} CPU',
                    theme),
                _ResourceChip(
                    Icons.memory,
                    machine.memory.isEmpty
                        ? 'Memory not reported'
                        : machine.memory,
                    theme),
              ]),
              const SizedBox(height: 12),
              Divider(height: 1, color: theme.divider),
              const SizedBox(height: 12),
              Wrap(spacing: 16, runSpacing: 12, children: [
                _Detail(label: 'Address', value: machine.address, theme: theme),
                _Detail(
                    label: 'Operating system',
                    value: machine.system,
                    theme: theme),
                _Detail(label: 'Hostname', value: machine.name, theme: theme),
                _Detail(
                    label: 'Access users',
                    value: machine.accessLabel,
                    theme: theme),
              ]),
            ]),
          ),
        ),
      );
}

class _CardSurface extends StatelessWidget {
  const _CardSurface({required this.theme, required this.child});
  final DesktopTheme theme;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.divider),
        ),
        child: child,
      );
}

class _Detail extends StatelessWidget {
  const _Detail(
      {required this.label, required this.value, required this.theme});
  final String label, value;
  final DesktopTheme theme;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 128,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: theme.textSecondary, fontSize: 13)),
          const SizedBox(height: 4),
          Text(value.isEmpty ? 'Not reported' : value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: theme.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w500)),
        ]),
      );
}

class _ResourceChip extends StatelessWidget {
  const _ResourceChip(this.icon, this.label, this.theme);
  final IconData icon;
  final String label;
  final DesktopTheme theme;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: theme.accentSoft,
          border: Border.all(color: theme.divider),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          DesktopIcon(icon, size: 13, color: theme.textSecondary),
          const SizedBox(width: 5),
          Text(label,
              style: TextStyle(color: theme.textSecondary, fontSize: 12)),
        ]),
      );
}

String _hostStatus(String status) => switch (status.toLowerCase()) {
      'online' => 'Online',
      'offline' => 'Offline',
      _ => 'Status not reported',
    };
