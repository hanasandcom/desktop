import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hanasand_desktop/inventory/infrastructure_pane.dart';
import 'package:hanasand_desktop/desktop_theme.dart';

void main() {
  testWidgets('Infrastructure loads hosts and VMs into the Swift card sections',
      (tester) async {
    final requests = <String>[];
    Future<Object?> read(String path) async {
      requests.add(path);
      if (path == 'host-overview') {
        return {
          'hosts': [
            {
              'id': 'inspur',
              'name': 'Inspur',
              'address': 'host.example.test',
              'username': 'eirik',
              'status': 'online',
              'hostname': 'host-01',
              'operatingSystem': 'Ubuntu 24.04',
            },
          ],
          'users': [
            {'id': 'u1', 'name': 'Eirik', 'username': 'eirik', 'keyCount': 2}
          ],
        };
      }
      if (path == 'vms') {
        return [
          {
            'name': 'bakery',
            'display_name': 'Bakery',
            'status': 'running',
            'primary_host': 'inspur',
            'owner': 'eirik',
            'limits_cpu': '2',
            'limits_memory': '8 GiB',
            'config_image_os': 'Ubuntu',
            'config_image_version': '24.04',
            'device_eth0_ipv4_address': '192.0.2.10',
          },
        ];
      }
      throw StateError('Unexpected data request: $path');
    }

    await tester.pumpWidget(MaterialApp(
      theme: DesktopTheme.palettes['Obsidian']!.data,
      home: Scaffold(body: InfrastructurePane(read: read)),
    ));
    await tester.pumpAndSettle();

    expect(requests, containsAll(['host-overview', 'vms']));
    expect(find.text('Infrastructure'), findsOneWidget);
    expect(find.text('Servers'), findsOneWidget);
    expect(find.text('VMs'), findsOneWidget);
    expect(find.text('Inspur'), findsOneWidget);
    expect(find.text('Bakery').first, findsOneWidget);
    expect(find.text('host.example.test'), findsOneWidget);
    expect(find.text('8 GiB'), findsOneWidget);
    expect(find.byType(CustomScrollView), findsOneWidget);
  });

  testWidgets('Infrastructure shows empty sections from valid empty responses',
      (tester) async {
    Future<Object?> read(String path) async => path == 'host-overview'
        ? {'hosts': [], 'users': []}
        : <Map<String, dynamic>>[];

    await tester.pumpWidget(MaterialApp(
      theme: DesktopTheme.palettes['Obsidian']!.data,
      home: Scaffold(body: InfrastructurePane(read: read)),
    ));
    await tester.pumpAndSettle();

    expect(find.text('No servers available.'), findsOneWidget);
    expect(find.text('No VMs.'), findsOneWidget);
  });
}
