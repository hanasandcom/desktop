import 'dart:convert';

// Match the API provisioner. Only games with available host images are selectable.
const games = {
  'game-cs2': ('Counter-Strike 2', 8, 100),
  'game-factorio': ('Factorio', 4, 20),
  'game-valheim': ('Valheim', 4, 30),
  'game-luanti': ('Luanti', 2, 20),
  'game-openra': ('OpenRA: Red Alert', 2, 20),
  'game-xonotic': ('Xonotic', 2, 20),
  'game-warfork': ('Warfork', 2, 20),
};
const loaders = {
  'VANILLA': <String>[],
  'PAPER': [
    'essentialsx',
    'luckperms',
    'viaversion',
    'viabackwards',
    'worldedit',
    'placeholderapi',
    'chunky'
  ],
  'PURPUR': [
    'essentialsx',
    'luckperms',
    'viaversion',
    'viabackwards',
    'worldedit',
    'placeholderapi',
    'chunky'
  ],
  'FOLIA': ['viaversion', 'viabackwards', 'placeholderapi', 'chunky'],
  'FABRIC': [
    'fabric-api',
    'lithium',
    'ferritecore',
    'krypton',
    'carpet',
    'chunky',
    'spark'
  ],
  'QUILT': ['qsl', 'lithium', 'ferritecore', 'spark'],
  'FORGE': ['jei', 'ferritecore', 'modernfix', 'chunky', 'spark'],
  'NEOFORGE': ['jei', 'ferritecore', 'modernfix', 'chunky', 'spark'],
};
const operatingSystems = {
  'ubuntu-24.04': 'Ubuntu 24.04 LTS',
  'ubuntu-22.04': 'Ubuntu 22.04 LTS',
  'ubuntu-26.04': 'Ubuntu 26.04 LTS',
  'ubuntu-24.04-desktop': 'Ubuntu 24.04 Desktop',
  'debian-13': 'Debian 13',
  'kali': 'Kali Linux',
  'fedora-44': 'Fedora 44',
  'almalinux-9': 'AlmaLinux 9',
  'rocky-9': 'Rocky Linux 9',
  'centos-stream-10': 'CentOS Stream 10'
};
const catalog = {
  'nodejs': 'Node.js',
  'postgresql': 'PostgreSQL',
  'mysql': 'MySQL',
  'sqlite': 'SQLite',
  'redis': 'Redis',
  'python': 'Python',
  'bun': 'Bun',
  'rust': 'Rust',
  'ruby': 'Ruby',
  'cpp': 'C++',
  'docker': 'Docker',
  'java': 'Java',
  'go': 'Go',
  'php': 'PHP',
  'nginx': 'Nginx',
  'website': 'Website',
  'minecraft-java': 'Minecraft Java'
};
const allocations = [(1, 2, 10), (2, 4, 20), (4, 8, 40)];
typedef Allocation = (int, int, int);

extension AllocationText on Allocation {
  String label(String disk) => '${$1} vCPU · ${$2} GB RAM · ${$3} GB $disk';
  bool get valid =>
      allocations.contains(this) ||
      ($1 >= 1 && $1 <= 10 && $2 >= 1 && $2 <= 64 && $3 >= 20 && $3 <= 100);
}

bool validVmName(String name) =>
    RegExp(r'^[a-z][a-z0-9-]{0,61}[a-z0-9]$').hasMatch(name) &&
    !RegExp(r'^(warmv|unclaimed)-[a-z0-9]{6}$').hasMatch(name);
bool supportsApt(String os) =>
    os.startsWith('ubuntu-') || os == 'kali' || os == 'debian-13';
String serviceLabel(String id) => catalog[id] ?? games[id]!.$1;
typedef Json = Map<String, dynamic>;

void _check(bool ok) {
  if (!ok) throw const FormatException();
}

String _string(Object? value, int max) {
  if (value is! String || value.length > max) throw const FormatException();
  return value;
}

Json _website(Json site) {
  final title = _string(site['title'], 120);
  _check(title.trim().isNotEmpty);
  final sections = site['sections'] as List;
  final gallery = (site['gallery'] ?? []) as List;
  final email = _string(site['contactEmail'] ?? '', 254);
  _check(sections.length <= 5 &&
      gallery.length <= 8 &&
      (email.isEmpty || RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)));
  return {
    'title': title,
    'tagline': _string(site['tagline'], 120),
    'contactEmail': email,
    'sections': [
      for (final s in sections)
        {'heading': _string(s['heading'], 100), 'body': _string(s['body'], 500)}
    ],
    'gallery': gallery.map((g) {
      final url = Uri.parse(_string(g['url'], 2048));
      final alt = _string(g['alt'], 240);
      _check(url.scheme == 'https' &&
          url.host.isNotEmpty &&
          url.userInfo.isEmpty &&
          alt.trim().isNotEmpty);
      return {
        'url': url.toString(),
        'alt': alt,
        'caption': _string(g['caption'], 240)
      };
    }).toList()
  };
}

Map<String, String> _files(List items) {
  _check(items.length <= 96);
  final files = <String, String>{};
  int bytes = 0;
  for (final item in items) {
    final path = _string(item['path'], 180);
    final content = _string(item['content'], 49152);
    final size = utf8.encode(content).length;
    bytes += size;
    _check(size <= 49152 &&
        bytes <= 122880 &&
        !files.containsKey(path) &&
        RegExp(r'^[A-Za-z0-9_.@/-]+$').hasMatch(path) &&
        path.toLowerCase().split('/').every((p) =>
            !{'', '.', '..', '.git', '.next', 'node_modules'}.contains(p) &&
            !p.startsWith('.env')));
    files[path] = content;
  }
  if (files.isNotEmpty) {
    final manifest = jsonDecode(files['package.json'] ?? '') as Map;
    final scripts = manifest['scripts'] as Map;
    final dependencies = {
      ...?manifest['dependencies'] as Map?,
      ...?manifest['devDependencies'] as Map?
    };
    _check(['next', 'react', 'react-dom'].every(dependencies.containsKey) &&
        scripts['build'] == 'next build' &&
        scripts['start'] == 'next start --hostname 0.0.0.0 --port 3000' &&
        ![
          'prebuild',
          'postbuild',
          'prestart',
          'poststart',
          'preinstall',
          'install',
          'postinstall',
          'prepare'
        ].any(scripts.containsKey));
  }
  return files;
}

class VmSetup {
  final services = <String>{};
  final addons = <String>{};
  String summary = '', packages = '', loader = 'PAPER';
  bool accepted = false;
  Json? website;
  Map<String, String> files = {};
  bool get minecraft => services.contains('minecraft-java');
  String? get game => services.where(games.containsKey).firstOrNull;
  List<String> get apt => packages
      .split(RegExp(r'[\s,]+'))
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList();

  VmSetup();
  factory VmSetup.fromPlan(Object? raw, String os) {
    try {
      final plan = raw as Json;
      final setup = VmSetup()
        ..summary = _string(plan['summary'], 1200)
        ..packages = (plan['packages'] as List).map((p) {
          final name = _string(p, 128);
          _check(!name.contains(RegExp(r'[\s,]')) && name.isNotEmpty);
          return name;
        }).join(', ')
        ..files = _files((plan['projectFiles'] ?? []) as List);
      setup.services.addAll((plan['services'] as List).cast<String>());
      if (plan['website'] != null) setup.website = _website(plan['website']);
      if (plan['minecraftServerType'] != null) {
        _check(setup.minecraft);
        setup.loader = plan['minecraftServerType'];
      }
      _check(setup.services.isNotEmpty || setup.apt.isNotEmpty);
      _check(setup.compatible(os));
      return setup;
    } catch (_) {
      throw const FormatException();
    }
  }

  bool compatible(String os) =>
      operatingSystems.containsKey(os) &&
      services.every((s) => catalog.containsKey(s) || games.containsKey(s)) &&
      services.where(games.containsKey).length <= 1 &&
      (game == null || (!minecraft && os == 'ubuntu-24.04')) &&
      (files.isEmpty || services.contains('nodejs')) &&
      (website == null || services.contains('website')) &&
      (apt.isEmpty || supportsApt(os)) &&
      apt.length <= 12 &&
      apt.every((s) =>
          RegExp(r'^[a-z0-9][a-z0-9+.-]{0,127}$').hasMatch(s) &&
          !s.endsWith('-')) &&
      loaders.containsKey(loader) &&
      addons.every(loaders[loader]!.contains);
  (int, int) minimum(String os) {
    final heavy = files.isNotEmpty ||
        minecraft &&
            {'QUILT', 'FABRIC', 'FORGE', 'NEOFORGE', 'FOLIA'}.contains(loader);
    final gameSpec = games[game];
    return (
      os.endsWith('desktop') ? 8 : gameSpec?.$2 ?? (heavy ? 4 : 1),
      os.endsWith('desktop')
          ? 40
          : os == 'kali'
              ? 30
              : gameSpec?.$3 ?? (heavy ? 20 : 10)
    );
  }

  Json payload(
      String name, String os, Allocation allocation, String organization) {
    final min = minimum(os);
    _check(validVmName(name) &&
        compatible(os) &&
        allocation.valid &&
        allocation.$2 >= min.$1 &&
        allocation.$3 >= min.$2 &&
        (!minecraft || accepted));
    return {
      'name': name,
      'os': os,
      'resources': {
        'cpu': '${allocation.$1}',
        'memory': '${allocation.$2}GiB',
        'disk': '${allocation.$3}GiB'
      },
      'services': services.toList(),
      if (organization.isNotEmpty && organization != 'personal')
        'organization_id': organization,
      if (apt.isNotEmpty) 'custom_apt_packages': apt,
      if (minecraft) ...{
        'minecraft_eula_accepted': true,
        'minecraft_server_type': loader,
        'minecraft_addons': addons.toList()
      },
      if (website != null) 'website': _website(website!),
      if (files.isNotEmpty)
        'project_files': [
          for (final entry in files.entries)
            {'path': entry.key, 'content': entry.value}
        ]
    };
  }
}
