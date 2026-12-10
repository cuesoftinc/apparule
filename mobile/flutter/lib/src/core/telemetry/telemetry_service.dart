import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Datadog RUM behind one seam (the way `CameraService` hides the camera):
/// screens and repositories never import the SDK. The fake is the default, so
/// tests and local runs send nothing; `bootstrap` overrides it with the real
/// one when `DD_CLIENT_TOKEN` and `DD_APPLICATION_ID` are defined.
abstract class TelemetryService {
  /// Whether events are being sent.
  bool get isActive;

  /// Records a RUM view for each route; null when RUM is off.
  NavigatorObserver? get navigatorObserver;

  /// Adds the interceptor that records each API call as a RUM resource and
  /// carries the trace headers to the first-party API.
  void instrumentHttp(Dio dio);

  /// Names the signed-in account by its id, never by name or email; null on
  /// sign-out.
  void setAccount(String? accountId);
}

/// Sends nothing and remembers the calls, for tests and local runs.
class TelemetryServiceFake implements TelemetryService {
  final List<String?> accounts = <String?>[];
  final List<Dio> instrumented = <Dio>[];

  @override
  bool get isActive => false;

  @override
  NavigatorObserver? get navigatorObserver => null;

  @override
  void instrumentHttp(Dio dio) => instrumented.add(dio);

  @override
  void setAccount(String? accountId) => accounts.add(accountId);
}

final telemetryServiceProvider = Provider<TelemetryService>(
  (ref) => TelemetryServiceFake(),
);
