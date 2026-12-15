import AuthenticationServices
import DeviceCheck
import Flutter
import Network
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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ReducedDataChannel") {
      ReducedDataChannel.register(with: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppleSignInChannel") {
      AppleSignInChannel.register(with: registrar.messenger())
    }
  }
}

// Sign in with Apple for lib/src/features/auth/data/native_apple_sign_in.dart:
// isAvailable and signIn {nonce} over ASAuthorizationController, the system
// sheet. Only the store App ID carries the capability, so the dev build
// answers isAvailable false and keeps the web flow. A closed sheet answers
// CANCELED; any other failure the ASAuthorizationError name.
final class AppleSignInChannel: NSObject, ASAuthorizationControllerDelegate,
  ASAuthorizationControllerPresentationContextProviding
{
  static let name = "io.cuesoft.apparule/apple_sign_in"
  static let storeBundleID = "io.cuesoft.apparule"

  private var pending: FlutterResult?
  private var controller: ASAuthorizationController?

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
    let handler = AppleSignInChannel()
    channel.setMethodCallHandler { call, result in handler.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "isAvailable":
      result(Bundle.main.bundleIdentifier == Self.storeBundleID)
    case "signIn":
      guard let args = call.arguments as? [String: Any], let nonce = args["nonce"] as? String,
        !nonce.isEmpty
      else {
        result(FlutterError(code: "BAD_ARGUMENTS", message: nil, details: nil))
        return
      }
      if let earlier = pending {
        earlier(FlutterError(code: "CANCELED", message: nil, details: nil))
      }
      let request = ASAuthorizationAppleIDProvider().createRequest()
      request.requestedScopes = [.fullName, .email]
      request.nonce = nonce
      let controller = ASAuthorizationController(authorizationRequests: [request])
      controller.delegate = self
      controller.presentationContextProvider = self
      pending = result
      self.controller = controller
      controller.performRequests()
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    return windows.first(where: { $0.isKeyWindow }) ?? windows.first ?? ASPresentationAnchor()
  }

  func authorizationController(
    controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization
  ) {
    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
      let tokenData = credential.identityToken, let token = String(data: tokenData, encoding: .utf8),
      let codeData = credential.authorizationCode, let code = String(data: codeData, encoding: .utf8)
    else {
      finish(FlutterError(code: "NO_CREDENTIAL", message: nil, details: nil))
      return
    }
    var answer: [String: Any] = ["identityToken": token, "authorizationCode": code]
    if let given = credential.fullName?.givenName { answer["givenName"] = given }
    if let family = credential.fullName?.familyName { answer["familyName"] = family }
    finish(answer)
  }

  func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
    let code = (error as? ASAuthorizationError)?.code
    let name: String
    switch code {
    case .canceled: name = "CANCELED"
    case .failed: name = "failed"
    case .invalidResponse: name = "invalidResponse"
    case .notHandled: name = "notHandled"
    case .notInteractive: name = "notInteractive"
    case .unknown: name = "unknown"
    default: name = "UNKNOWN_ERROR"
    }
    finish(FlutterError(code: name, message: nil, details: nil))
  }

  private func finish(_ value: Any) {
    let result = pending
    pending = nil
    controller = nil
    result?(value)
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

// Reduced data for lib/src/core/video/reduced_data.dart: isReduced is true
// under Low Data Mode (the path is constrained), when feed videos hold their
// poster until tapped. Low Power Mode does not: muted feed videos still
// autoplay, as on other social apps.
final class ReducedDataChannel {
  static let name = "io.cuesoft.apparule/reduced_data"
  private static let monitor = NWPathMonitor()
  private static var constrained = false

  static func register(with messenger: FlutterBinaryMessenger) {
    monitor.pathUpdateHandler = { path in constrained = path.isConstrained }
    monitor.start(queue: DispatchQueue(label: "reduced-data"))
    let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      if call.method == "isReduced" {
        result(constrained)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
