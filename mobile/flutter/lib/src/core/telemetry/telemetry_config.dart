import 'package:apparule/src/core/utils/app_flavor.dart';

/// The Datadog service and RUM application of the app.
const String kTelemetryService = 'apparule-mobile';

/// What the Datadog SDK needs, read from `--dart-define`
/// (`env/<flavor>.json`): `DD_CLIENT_TOKEN` and `DD_APPLICATION_ID` come from
/// the IaC's Doppler config for the app's RUM application. With either unset
/// RUM stays off, as local development runs.
class TelemetryConfig {
  const TelemetryConfig({
    required this.env,
    this.clientToken = '',
    this.applicationId = '',
    this.apiUrl = '',
  });

  /// Reads the defines; [flavor] picks the Datadog environment: dev reports as
  /// `staging`, prod as `production`, and `development` never ships.
  factory TelemetryConfig.fromEnvironment(AppFlavor flavor) => TelemetryConfig(
    env: envOf(flavor),
    // ignore: avoid_redundant_argument_values, the define is unset in local runs.
    clientToken: const String.fromEnvironment('DD_CLIENT_TOKEN'),
    // ignore: avoid_redundant_argument_values, the define is unset in local runs.
    applicationId: const String.fromEnvironment('DD_APPLICATION_ID'),
    // ignore: avoid_redundant_argument_values, the define is unset in local runs.
    apiUrl: const String.fromEnvironment('API_URL'),
  );

  final String env;
  final String clientToken;
  final String applicationId;

  /// The API origin: the one first-party host that gets trace headers.
  final String apiUrl;

  bool get enabled => clientToken.isNotEmpty && applicationId.isNotEmpty;

  /// The API's host, or none when `API_URL` is unset or not a URL.
  List<String> get firstPartyHosts {
    final host = Uri.tryParse(apiUrl)?.host ?? '';
    return host.isEmpty ? const <String>[] : <String>[host];
  }

  static String envOf(AppFlavor flavor) => switch (flavor) {
    AppFlavor.dev => 'staging',
    AppFlavor.prod => 'production',
  };
}
