import 'dart:convert';

/// The iOS plugins `.flutter-plugins-dependencies` marks as dev dependencies.
///
/// Flutter leaves them in the iOS registrant and Swift package of a release
/// build (flutter/flutter#163874), so the store archive drops them itself.
Set<String> iosDevPlugins(String pluginsDependencies) {
  final json = jsonDecode(pluginsDependencies) as Map<String, dynamic>;
  final plugins = json['plugins'] as Map<String, dynamic>? ?? const {};
  return <String>{
    for (final plugin in plugins['ios'] as List<dynamic>? ?? const <dynamic>[])
      if ((plugin as Map<String, dynamic>)['dev_dependency'] == true)
        plugin['name'] as String,
  };
}

/// [packageSwift] without the package and product of each of [plugins].
String stripPackageSwift(String packageSwift, Set<String> plugins) {
  bool dev(String line) => plugins.any(
    (name) =>
        line.contains('.package(name: "$name"') ||
        line.contains('package: "$name")'),
  );
  final kept = const LineSplitter().convert(packageSwift).where((l) => !dev(l));
  return '${kept.join('\n')}\n';
}

/// [registrant] (GeneratedPluginRegistrant.m) without the import block and
/// the registration of each of [plugins].
String stripRegistrant(String registrant, Set<String> plugins) {
  final lines = const LineSplitter().convert(registrant);
  final classes = <String>{};
  final kept = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final header = RegExp(
      r'^#if __has_include\(<(\w+)/(\w+)\.h>\)$',
    ).firstMatch(lines[i]);
    if (header != null && plugins.contains(header.group(1))) {
      classes.add(header.group(2)!);
      while (i < lines.length && lines[i] != '#endif') {
        i++;
      }
      if (i + 1 < lines.length && lines[i + 1].isEmpty) i++;
      continue;
    }
    kept.add(lines[i]);
  }
  bool registers(String line) =>
      classes.any((c) => line.contains('registrarForPlugin:@"$c"'));
  return '${kept.where((l) => !registers(l)).join('\n')}\n';
}

/// The names of [plugins] still in [source].
Set<String> remainingDevPlugins(String source, Set<String> plugins) => {
  for (final name in plugins)
    if (source.contains('"$name"') || source.contains('<$name/')) name,
};
