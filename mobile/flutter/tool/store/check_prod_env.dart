import 'dart:convert';
import 'dart:io';

import 'prod_env_policy.dart';

/// `dart run tool/store/check_prod_env.dart env/prod.json [API_URL]`: exits 3
/// listing every problem when the file is not a store build's env, 1 when it
/// cannot be read.
void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('usage: check_prod_env.dart <env/prod.json> [api url]');
    exit(1);
  }
  final file = File(args.first);
  if (!file.existsSync()) {
    stderr.writeln('${args.first} does not exist');
    exit(1);
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(file.readAsStringSync());
  } on FormatException catch (error) {
    stderr.writeln('${args.first} is not JSON: ${error.message}');
    exit(1);
  }
  if (decoded is! Map<String, Object?>) {
    stderr.writeln('${args.first} is not a JSON object');
    exit(1);
  }
  final problems = prodEnvViolations(
    decoded,
    apiUrl: args.length > 1 ? args[1] : storeApiUrl,
  );
  stdout.writeln(
    'checked ${decoded.length} keys in ${args.first}: '
    '${problems.length} problems',
  );
  for (final problem in problems) {
    stdout.writeln('  $problem');
  }
  if (problems.isNotEmpty) exit(3);
}
