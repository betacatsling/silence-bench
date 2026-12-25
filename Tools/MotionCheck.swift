import AVFoundation
import Foundation

@main struct MotionCheck {
  static func main() async {
    do { try await run() } catch {
      print("Motion test error: \(error)")
      exit(2)
    }
  }

  static func run() async throws {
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
    let events = asset.url.deletingPathExtension().appendingPathExtension("events")
    let actions: [Action]
    if FileManager.default.fileExists(atPath: events.path) {
      actions = try Action.read(events)
    } else {
      actions = try Action.sidebarReplay(samples)
    }
    let first = samples[0]
    guard samples.allSatisfy({ $0.width == first.width && $0.height == first.height }) else {
      exit(2)
    }
    let appearance = first.dark ? "dark" : "light"
    let expected = asset.url.deletingLastPathComponent().appendingPathComponent("appearance")
    if FileManager.default.fileExists(atPath: expected.path) {
      let requested = try String(contentsOf: expected, encoding: .utf8).trimmingCharacters(
        in: .whitespacesAndNewlines)
      guard requested == appearance else {
        throw InvalidInput("Expected \(requested), recorded \(appearance)")
      }
    }
    guard samples.allSatisfy({ $0.dark == first.dark }) else {
      throw InvalidInput("Window appearance changed during capture")
    }
    print("Window", first.width, first.height, appearance, "samples", samples.count)
    var failures = 0
    for (i, action) in actions.enumerated() {
      let end = i + 1 < actions.count ? actions[i + 1].ms - 65 : samples.last!.ms
      // Include settled frames on both sides of the input. A skipped click,
      // one-frame jump or an empty recording must not count as a pass.
      let frames = samples.filter { $0.ms >= action.ms - 85 && $0.ms <= end }
      var check = Check(frames: frames)
      check.run(action.name, initial: first)
      if !check.issues.isEmpty { failures += 1 }
      let result = check.issues.isEmpty ? "OK" : check.issues.joined(separator: ", ")
      print(Int(action.ms), action.name, check.report.joined(separator: " "), result)
    }
    print("Passed", actions.count - failures, "of", actions.count)
    if failures > 0 { exit(1) }
  }
}
