/// Commands are fixed strings. Never use filenames or manifest contents as
/// shell input. Choosing a task only fills the editable terminal prompt.
List<String> workspaceTasks(Iterable<String> paths) {
  final files = paths.toSet();
  final runner = switch (files) {
    _ when files.contains('bun.lock') || files.contains('bun.lockb') => 'bun',
    _ when files.contains('pnpm-lock.yaml') => 'pnpm',
    _ when files.contains('yarn.lock') => 'yarn',
    _ => 'npm',
  };
  return [
    if (files.contains('Package.swift')) ...['swift build', 'swift test'],
    if (files.contains('package.json')) ...[
      '$runner install',
      '$runner run build',
      '$runner test'
    ],
    if (files.contains('pubspec.yaml')) ...[
      'flutter pub get',
      'flutter analyze',
      'flutter test'
    ],
    if (files.contains('Cargo.toml')) ...['cargo build', 'cargo test'],
    if (files.contains('go.mod')) ...['go build ./...', 'go test ./...'],
    if ([
      'compose.yaml',
      'compose.yml',
      'docker-compose.yaml',
      'docker-compose.yml'
    ].any(files.contains)) ...[
      'docker compose ps',
      'docker compose up --build'
    ],
    'git pull --ff-only',
    'git push',
  ];
}

/// Only suggest saved files from the local index. Keep the same conservative
/// filename subset across cmd, sh and zsh. No manifest-provided scripts.
List<String> currentFileTasks(List<String> paths, String? selected,
    {required bool windows}) {
  if (selected == null || !paths.contains(selected)) return const [];
  final parts = selected.split(windows ? r'\' : '/');
  if (parts.any((s) =>
      s.isEmpty ||
      s == '.' ||
      s == '..' ||
      s.trim() != s ||
      s.endsWith('.') ||
      RegExp(r'[^a-zA-Z0-9._ -]').hasMatch(s))) {
    return const [];
  }
  final arg = '"./${parts.join('/')}"';
  if (parts.last.lastIndexOf('.') <= 0) return const [];
  final ext = parts.last.split('.').last.toLowerCase();
  final bun = paths.contains('bun.lock') || paths.contains('bun.lockb');
  final python = windows ? 'python' : 'python3';
  return switch (ext) {
    'swift' => ['swift $arg', 'swiftc -typecheck $arg'],
    'js' || 'mjs' || 'cjs' => ['${bun ? "bun" : "node"} $arg'],
    'ts' || 'tsx' => [bun ? 'bun $arg' : 'npx --no-install tsx $arg'],
    'dart' => ['dart run $arg', 'dart analyze $arg'],
    'py' => ['$python $arg'],
    'json' => ['$python -m json.tool $arg'],
    'sh' || 'bash' || 'zsh' when !windows => ['$ext $arg', '$ext -n $arg'],
    _ => const [],
  };
}
