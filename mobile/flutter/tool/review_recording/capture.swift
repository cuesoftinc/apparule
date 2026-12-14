import AVFoundation
import CoreMediaIO
import Foundation

// Records the USB-connected iPhone's screen to a .mov until SIGINT or SIGTERM.
// Usage: swift capture.swift <device name contains> <out.mov>
let name = CommandLine.arguments[1]
let out = URL(fileURLWithPath: CommandLine.arguments[2])
var prop = CMIOObjectPropertyAddress(
  mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
var allow: UInt32 = 1
CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil, UInt32(MemoryLayout<UInt32>.size), &allow)

var device: AVCaptureDevice?
for _ in 0..<20 {
  let found = AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .muxed, position: .unspecified).devices
  device = found.first { $0.localizedName.contains(name) }
  if device != nil { break }
  RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
}
guard let device else { print("NO_DEVICE"); exit(2) }
let session = AVCaptureSession()
let input = try AVCaptureDeviceInput(device: device)
let movie = AVCaptureMovieFileOutput()
session.addInput(input)
session.addOutput(movie)
session.startRunning()
RunLoop.current.run(until: Date(timeIntervalSinceNow: 3))
print("SESSION_RUNNING \(session.isRunning) fmt \(device.activeFormat)")
try? FileManager.default.removeItem(at: out)

final class Delegate: NSObject, AVCaptureFileOutputRecordingDelegate {
  func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
    print("RECORDING_STARTED \(Date().timeIntervalSince1970)")
    fflush(stdout)
  }
  func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
    print("RECORDING_FINISHED \(error.map { "\($0)" } ?? "ok")")
    exit(error == nil ? 0 : 1)
  }
}
let delegate = Delegate()
var sources: [DispatchSourceSignal] = []
movie.startRecording(to: out, recordingDelegate: delegate)
for sig in [SIGINT, SIGTERM] {
  signal(sig, SIG_IGN)
  let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
  source.setEventHandler { movie.stopRecording() }
  source.resume()
  sources.append(source)
}

RunLoop.main.run()
