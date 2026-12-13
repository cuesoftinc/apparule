import 'package:apparule/src/core/telemetry/telemetry_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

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
