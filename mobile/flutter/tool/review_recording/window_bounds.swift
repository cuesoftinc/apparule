import CoreGraphics
import Foundation

// Prints "x y w h" in screen pixels of the iPhone Mirroring window (Retina 2x).
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
for window in windows {
  guard let owner = window[kCGWindowOwnerName as String] as? String, owner == "iPhone Mirroring",
    let bounds = window[kCGWindowBounds as String] as? [String: Double],
    let width = bounds["Width"], width > 200
  else { continue }
  let scale = 2.0
  print(Int((bounds["X"]! * scale).rounded()), Int((bounds["Y"]! * scale).rounded()), Int((width * scale).rounded()), Int((bounds["Height"]! * scale).rounded()))
  exit(0)
}
exit(1)
