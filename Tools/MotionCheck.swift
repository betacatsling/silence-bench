import AVFoundation
import Foundation

// Analyze an isolated light-mode window recording of the Coast fixture. Use the
// presentation timestamps, since ScreenCaptureKit may omit unchanged frames.
struct Sample {
  let ms: Double
  let side, tab, divider, star: Int
  let searchVisible: Bool

  init?(_ sample: CMSampleBuffer) {
    guard let image = sample.imageBuffer, CVPixelBufferGetWidth(image) == 1150,
      CVPixelBufferGetHeight(image) == 740
    else { return nil }
    CVPixelBufferLockBaseAddress(image, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    let p = CVPixelBufferGetBaseAddress(image)!.assumingMemoryBound(to: UInt8.self)
    let stride = CVPixelBufferGetBytesPerRow(image)
    func tint(_ x: Int, _ y: Int) -> Int {
      let i = y * stride + 4 * x
      return Int(p[i + 1]) - Int(p[i + 2])
    }
    ms = sample.presentationTimeStamp.seconds * 1000
    side = (0..<222).last { tint($0, 73) > 55 } ?? 0
    // Top rim of the selected capsule, above the label. Use the longest
    // tinted run so that other buttons and compression noise are ignored.
    var best = 0
    var center = -1
    var length = 0
    for x in 128..<455 {
      length = tint(x, 17) + tint(x, 18) + tint(x, 19) > 9 ? length + 1 : 0
      if length > best {
        best = length
        center = x - length / 2
      }
    }
    tab = best >= 19 ? center : -1
    star = (1060..<1146).last { tint($0, 27) > 20 } ?? -1
    // The separator is a continuous line. Score by the lightest pixel
    // across rows, rather than confusing an isolated dark letter with a rule.
    var score = 256
    var column = -1
    for x in 280..<845 {
      var lightest = 0
      for y in Swift.stride(from: 56, to: 725, by: 27) {
        lightest = max(lightest, Int(p[y * stride + x * 4 + 1]))
        if lightest >= score { break }
      }
      if lightest < score {
        score = lightest
        column = x
      }
    }
    divider = score < 253 ? column : -1
    var ink = 0
    for y in 20...34 {
      for x in (column - 41)...(column - 25) where p[y * stride + x * 4 + 1] < 155 { ink += 1 }
    }
    searchVisible = ink >= 12
  }
}

@main struct MotionCheck {
  static func main() async throws {
    guard CommandLine.arguments.count == 2 else {
      print("Usage: check-motion <window.mp4>")
      exit(2)
    }
    let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
    let reader = try AVAssetReader(asset: asset)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else { exit(2) }
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
      ])
    reader.add(output)
    guard reader.startReading() else { exit(2) }
    var samples = [Sample]()
    while let buffer = output.copyNextSampleBuffer() {
      guard let s = Sample(buffer) else { exit(2) }
      samples.append(s)
    }
    guard reader.status == .completed, !samples.isEmpty else { exit(2) }
    check(samples)
  }

  // Separate gestures at rests, including one settled frame on either side.
  // Reversals intentionally have one turning point and return to the start.
  static func check(_ frames: [Sample]) {
    var runs = [ClosedRange<Int>]()
    for i in frames.indices.dropFirst() {
      let a = frames[i - 1]
      let b = frames[i]
      guard abs(b.divider - a.divider) > 1 || abs(b.side - a.side) > 2 else { continue }
      if let last = runs.last, b.ms - frames[last.upperBound].ms < 180 {
        runs[runs.count - 1] = last.lowerBound...i
      } else {
        runs.append((i - 1)...i)
      }
    }
    let actions = ["hide", "show", "read", "hide", "show", "words", "reverse", "reverse"]
    guard runs.count == actions.count else {
      print("Expected eight gestures, found \(runs.count). Check recording and layout.")
      exit(2)
    }
    var failures = 0
    for (index, bounds) in runs.enumerated() {
      let action = actions[index]
      let reversal = action == "reverse"
      let sidebar = action != "read" && action != "words"
      let first = frames[bounds.lowerBound]
      let last = frames[bounds.upperBound]
      let window = frames.filter { $0.ms >= first.ms - 35 && $0.ms <= last.ms + 80 }
      var problems = [String]()
      // Fixed Coast fixture, 1150 x 740. Validate the actual destinations too:
      // a stationary control or a failed AX action must never count as a pass.
      let destinations = [308, 467, 777, 689, 777, 467, 467, 467]
      if abs((window.last?.divider ?? -1) - destinations[index]) > 5 {
        problems.append("wrong endpoint")
      }
      if reversal && (window.map(\.side).min() ?? 206) > 160 { problems.append("no reversal") }
      var report = [String]()
      func track(_ name: String, _ key: KeyPath<Sample, Int>, tolerance: Int, maxStep: Int) {
        let values = window.map { $0[keyPath: key] }
        if values.contains(-1) {
          problems.append(name + " lost")
          return
        }
        let steps = zip(values, values.dropFirst()).map { abs($1 - $0) }
        let largest = steps.max() ?? 0
        report.append(name + "=" + String(largest))
        if largest > maxStep { problems.append(name + " jump") }
        var direction = last[keyPath: key] >= first[keyPath: key] ? 1 : -1
        if reversal { direction = -1 }
        var extreme = values[0]
        var turned = false
        for x in values {
          if (x - extreme) * direction >= 0 {
            extreme = x
          } else if abs(x - extreme) > tolerance {
            if reversal && !turned {
              direction = 1
              turned = true
              extreme = x
            } else {
              problems.append(name + " backtrack")
              break
            }
          }
        }
      }
      // Bounds cover two refresh periods at 120 Hz plus codec noise.
      track("divider", \.divider, tolerance: 4, maxStep: sidebar ? 37 : 64)
      track("tab", \.tab, tolerance: 16, maxStep: 36)
      if sidebar {
        if index != 3 && index != 4 && window.contains(where: { !$0.searchVisible }) {
          problems.append("search clipped")
        }
        track("sidebar", \.side, tolerance: 4, maxStep: 44)
        if window.contains(where: { abs($0.star - 1122) > 5 }) { problems.append("star drift") }
      }
      if !problems.isEmpty { failures += 1 }
      print(
        Int(last.ms), action, report.joined(separator: " "),
        problems.isEmpty ? "OK" : problems.joined(separator: ", "))
    }
    if failures > 0 { exit(1) }
  }
}
