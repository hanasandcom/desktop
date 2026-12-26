// Separate CI entrypoint. Never built into the installer or MSIX.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:jose/jose.dart';

Future<void> main(List<String> args) async {
  final env = Platform.environment;
  if (!Platform.isWindows ||
      env['GITHUB_ACTIONS'] != 'true' ||
      env['HANASAND_TEST_RUNNER'] != 'github-hosted' ||
      args.length != 1 ||
      !{'create', 'restore'}.contains(args.single)) exit(2);
  WidgetsFlutterBinding.ensureInitialized();
  final name =
      'hanasand.ci.storage.${env["GITHUB_RUN_ID"]}.${env["GITHUB_RUN_ATTEMPT"]}';
  final fingerprint = File('${env["RUNNER_TEMP"]}/$name.sha256');
  const storage = FlutterSecureStorage();
  final create = args.single == 'create';
  try {
    if (create) {
      if (await storage.containsKey(key: name) || fingerprint.existsSync())
        exit(3);
      final key = JsonWebKey.generate('ES256');
      fingerprint.writeAsStringSync(digest(DeviceIdentity(key)), flush: true);
      await storage.write(key: name, value: jsonEncode(key.toJson()));
    } else {
      final saved = await storage.read(key: name);
      if (saved == null) exit(4);
      final identity = DeviceIdentity(JsonWebKey.fromJson(jsonDecode(saved)));
      if (digest(identity) != fingerprint.readAsStringSync()) exit(5);
      final proof = identity.headers(
          Uri.parse('https://api.hanasand.com/api/vms'), 'GET', 'fixture');
      if (proof['dpop']?.split('.').length != 3) exit(6);
      await storage.delete(key: name);
      fingerprint.deleteSync();
      if (await storage.containsKey(key: name)) exit(7);
    }
    exit(0);
  } catch (_) {
    // Keep platform error details and keys out of CI logs.
    exit(8);
  }
}

String digest(DeviceIdentity identity) =>
    sha256.convert(utf8.encode(jsonEncode(identity.publicKey))).toString();
