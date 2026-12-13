import 'dart:io';

import 'ios_dev_plugins.dart';

const String _dependencies = '.flutter-plugins-dependencies';
const String _package =
    'ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage/'
    'Package.swift';
const String _registrant = 'ios/Runner/GeneratedPluginRegistrant.m';

/// `dart run tool/store/strip_ios_dev_plugins.dart`, after
/// `flutter build ios --config-only`: drops the dev-dependency plugins
/// (patrol, integration_test) from the iOS registrant and Swift package so
/// the release archive neither links nor registers them. Exits 1 when a file
/// is missing or a dev plugin is still named afterwards.
void main() {
  for (final path in <String>[_dependencies, _package, _registrant]) {
    if (!File(path).existsSync()) {
      stderr.writeln('$path is missing: run flutter build ios --config-only');
      exit(1);
    }
  }
  final plugins = iosDevPlugins(File(_dependencies).readAsStringSync());
  final package = File(_package);
  final registrant = File(_registrant);
  package.writeAsStringSync(
    stripPackageSwift(package.readAsStringSync(), plugins),
  );
  registrant.writeAsStringSync(
    stripRegistrant(registrant.readAsStringSync(), plugins),
  );
  final left = <String>{
    ...remainingDevPlugins(package.readAsStringSync(), plugins),
    ...remainingDevPlugins(registrant.readAsStringSync(), plugins),
  };
  if (left.isNotEmpty) {
    stderr.writeln('still linked into the iOS release: ${left.join(', ')}');
    exit(1);
  }
  stdout.writeln(
    'dropped ${plugins.length} dev plugins from the iOS release: '
    '${(plugins.toList()..sort()).join(', ')}',
  );
}
