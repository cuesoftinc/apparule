import AppKit
import CoreGraphics
import Foundation

// Prints "x y w h", in screen pixels, of the iPhone Mirroring window's opaque body: the window's own bounds less
// the transparent margin it draws around the phone (the hidden title bar on top, a thin edge on the other sides).
// With a path argument it also writes a PNG of that size that is black where the window is see-through (the
// rounded corners) and clear elsewhere, so the recording lays it over the crop and nothing behind the window shows.
// Usage: swift window_bounds.swift [mask.png]
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
guard
  let window = windows.first(where: {
    ($0[kCGWindowOwnerName as String] as? String) == "iPhone Mirroring"
      && (($0[kCGWindowBounds as String] as? [String: Double])?["Width"] ?? 0) > 200
  }),
  let id = window[kCGWindowNumber as String] as? Int,
  let bounds = window[kCGWindowBounds as String] as? [String: Double]
else { exit(1) }
let scale = NSScreen.main?.backingScaleFactor ?? 2
let originX = Int((bounds["X"]! * scale).rounded())
let originY = Int((bounds["Y"]! * scale).rounded())

// The window alone, without its shadow, keeps its transparency: that is where the margin and corners are.
let shot = FileManager.default.temporaryDirectory.appendingPathComponent("iphone-mirroring-\(getpid()).png")
let capture = Process()
capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
capture.arguments = ["-x", "-o", "-l", String(id), shot.path]
try capture.run()
capture.waitUntilExit()
defer { try? FileManager.default.removeItem(at: shot) }
guard capture.terminationStatus == 0, let image = NSImage(contentsOf: shot),
  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
else { exit(1) }

let width = cg.width, height = cg.height
var pixels = [UInt8](repeating: 0, count: width * height * 4)
let space = CGColorSpaceCreateDeviceRGB()
guard
  let context = CGContext(
    data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
else { exit(1) }
context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
func alpha(_ x: Int, _ y: Int) -> UInt8 { pixels[(y * width + x) * 4 + 3] }

// The opaque body: the first and last solid pixel across the middle row and down the middle column.
let midRow = height / 2, midCol = width / 2
guard let left = (0..<width).first(where: { alpha($0, midRow) == 255 }),
  let right = (0..<width).last(where: { alpha($0, midRow) == 255 }),
  let top = (0..<height).first(where: { alpha(midCol, $0) == 255 }),
  let bottom = (0..<height).last(where: { alpha(midCol, $0) == 255 })
else { exit(1) }
// x264 with yuv420p needs even sides.
let cropW = (right - left + 1) & ~1, cropH = (bottom - top + 1) & ~1

if CommandLine.arguments.count > 1 {
  var mask = [UInt8](repeating: 0, count: cropW * cropH * 4)
  for y in 0..<cropH {
    for x in 0..<cropW {
      mask[(y * cropW + x) * 4 + 3] = 255 - alpha(left + x, top + y)
    }
  }
  let provider = CGDataProvider(data: Data(mask) as CFData)!
  let out = CGImage(
    width: cropW, height: cropH, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: cropW * 4, space: space,
    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
    decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
  let rep = NSBitmapImageRep(cgImage: out)
  try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
print(originX + left, originY + top, cropW, cropH)
