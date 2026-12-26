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
