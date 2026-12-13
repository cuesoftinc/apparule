import 'package:apparule/src/core/telemetry/redact.dart';
import 'package:apparule/src/core/telemetry/telemetry_config.dart';
import 'package:apparule/src/core/telemetry/telemetry_service.dart';
import 'package:datadog_dio/datadog_dio.dart';
import 'package:datadog_flutter_plugin/datadog_flutter_plugin.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

/// The Datadog SDK's side of [TelemetryService]. RUM is operational
/// telemetry, so tracking consent is granted at start; no replay, no user
/// text, only the account id.
class DatadogTelemetryService implements TelemetryService {
  DatadogTelemetryService(this._sdk);

  final DatadogSdk _sdk;
  late final DatadogNavigationObserver _observer = DatadogNavigationObserver(
    datadogSdk: _sdk,
  );

  /// The SDK configuration: service `apparule-mobile`, the flavor's
  /// environment, every session sampled, native crashes on, the API as the
  /// one first-party host, and a `token` query value never leaving the phone.
  static DatadogConfiguration configurationOf(TelemetryConfig config) =>
      DatadogConfiguration(
        clientToken: config.clientToken,
        env: config.env,
        site: DatadogSite.us1,
        service: kTelemetryService,
        nativeCrashReportEnabled: true,
        firstPartyHosts: config.firstPartyHosts,
        rumConfiguration: DatadogRumConfiguration(
          applicationId: config.applicationId,
          resourceEventMapper: (event) {
            event.resource.url = redactTokenQuery(event.resource.url);
            return event;
          },
        ),
      );

  /// Starts the SDK, hooks Flutter and platform errors, then runs [runner].
  static Future<void> runApp(
    TelemetryConfig config,
    Future<void> Function(TelemetryService telemetry) runner,
  ) => DatadogSdk.runApp(
    configurationOf(config),
    TrackingConsent.granted,
    () => runner(DatadogTelemetryService(DatadogSdk.instance)),
  );

  @override
  bool get isActive => true;

  @override
  NavigatorObserver? get navigatorObserver => _observer;

  @override
  void instrumentHttp(Dio dio) =>
      dio.interceptors.add(DatadogDioInterceptor(datadogSdk: _sdk));

  @override
  void setAccount(String? accountId) {
    if (accountId == null || accountId.isEmpty) {
      _sdk.clearUserInfo();
    } else {
      _sdk.setUserInfo(id: accountId);
    }
  }
}
