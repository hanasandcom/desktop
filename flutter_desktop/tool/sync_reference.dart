import 'dart:convert';
import 'dart:io';

void main() {
  final swift = File('../Sources/Hanasand/Models/298-APIReference.swift')
      .readAsStringSync();
  final raw = swift.split('static let json = #"""')[1].split('"""#').first;
  final snapshot = jsonDecode(raw);
  if (snapshot['applicationEndpoints'] is! List ||
      snapshot['responseExamples'] is! Map ||
      raw.contains("'''")) throw const FormatException();
  File('lib/public/reference_snapshot.dart').writeAsStringSync(
      "// Generated from the Swift reference with dart run tool/sync_reference.dart.\nconst referenceSnapshot = r'''\n${const JsonEncoder.withIndent('  ').convert(snapshot)}\n''';\n");
}
