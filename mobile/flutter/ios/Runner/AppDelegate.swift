import DeviceCheck
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppAttestChannel") {
      AppAttestChannel.register(with: registrar.messenger())
    }
  }
}

// App Attest for lib/src/features/auth/data/app_attest.dart: isSupported,
// generateKey, attestKey and generateAssertion over DCAppAttestService. A
// failure answers the DCError name (invalidKey, serverUnavailable, ...).
final class AppAttestChannel {
  static let name = "io.cuesoft.apparule/app_attest"

  private let service = DCAppAttestService.shared

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
    let handler = AppAttestChannel()
    channel.setMethodCallHandler { call, result in handler.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      result(service.isSupported)
    case "generateKey":
      service.generateKey { keyId, error in
        if let keyId = keyId {
          result(keyId)
        } else {
          result(Self.failure(error))
        }
      }
    case "attestKey":
      guard let (keyId, hash) = Self.arguments(call) else {
        result(Self.badArguments)
        return
      }
      service.attestKey(keyId, clientDataHash: hash) { attestation, error in
        if let attestation = attestation {
          result(FlutterStandardTypedData(bytes: attestation))
        } else {
          result(Self.failure(error))
        }
      }
    case "generateAssertion":
      guard let (keyId, hash) = Self.arguments(call) else {
        result(Self.badArguments)
        return
      }
      service.generateAssertion(keyId, clientDataHash: hash) { assertion, error in
        if let assertion = assertion {
          result(FlutterStandardTypedData(bytes: assertion))
        } else {
          result(Self.failure(error))
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static let badArguments = FlutterError(code: "BAD_ARGUMENTS", message: nil, details: nil)

  private static func arguments(_ call: FlutterMethodCall) -> (String, Data)? {
    guard let args = call.arguments as? [String: Any],
      let keyId = args["keyId"] as? String,
      let hash = args["clientDataHash"] as? FlutterStandardTypedData
    else { return nil }
    return (keyId, hash.data)
  }

  private static func failure(_ error: Error?) -> FlutterError {
    guard let error = error as NSError?, error.domain == DCError.errorDomain,
      let code = DCError.Code(rawValue: error.code)
    else { return FlutterError(code: "UNKNOWN_ERROR", message: nil, details: nil) }
    let name: String
    switch code {
    case .invalidInput: name = "invalidInput"
    case .invalidKey: name = "invalidKey"
    case .featureUnsupported: name = "featureUnsupported"
    case .serverUnavailable: name = "serverUnavailable"
    case .unknownSystemFailure: name = "unknownSystemFailure"
    @unknown default: name = "UNKNOWN_ERROR"
    }
    return FlutterError(code: name, message: nil, details: nil)
  }
}
