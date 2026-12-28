// window-id PID: prints the number of the largest ordinary window of a process, for `screencapture -l`.
import CoreGraphics
import Foundation

let pid = Int32(CommandLine.arguments[1])!
var best = (id: 0, area: 0.0)
for w in (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? [] {
    guard (w[kCGWindowOwnerPID as String] as? Int32) == pid, (w[kCGWindowLayer as String] as? Int) == 0,
          let b = w[kCGWindowBounds as String] as? [String: Double], let id = w[kCGWindowNumber as String] as? Int,
          let width = b["Width"], let height = b["Height"], width >= 760, height >= 480 else { continue }
    if width * height > best.area { best = (id, width * height) }
}
print(best.id)
