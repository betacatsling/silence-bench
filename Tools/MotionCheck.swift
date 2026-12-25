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
    let profile = asset.url.deletingLastPathComponent().appendingPathComponent("theme")
    var theme = MotionTheme.classic
    if FileManager.default.fileExists(atPath: profile.path) {
      let value = try String(contentsOf: profile, encoding: .utf8).trimmingCharacters(
        in: .whitespacesAndNewlines)
      guard let requested = MotionTheme(rawValue: value) else {
        throw InvalidInput("Unknown theme: " + value)
      }
      theme = requested
    }
    // Previous recordings always switched to or from Silk in the settings window.
    let events = asset.url.deletingPathExtension().appendingPathExtension("events")
    let recorded = FileManager.default.fileExists(atPath: events.path) ? try Action.read(events) : nil
    let legacy = recorded?.contains { $0.name == "theme-silk" } == true
    var samples = [Sample]()
    while let buffer = output.copyNextSampleBuffer() {
      guard let s = Sample(buffer, theme: theme, legacy: legacy) else { exit(2) }
      samples.append(s)
    }
    guard reader.status == .completed, !samples.isEmpty else { exit(2) }
    let actions = try recorded ?? Action.sidebarReplay(samples)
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
      // Share one boundary frame between adjacent gestures. The tail of a
      // slow first layout must not be classified as the next gesture.
      let start = samples.lastIndex { $0.ms <= action.ms - 40 } ?? 0
      let end =
        i + 1 < actions.count
        ? samples.lastIndex { $0.ms <= actions[i + 1].ms - 40 } ?? 0
        : samples.count - 1
      let frames = Array(samples[start...end])
      var check = Check(frames: frames, theme: theme, legacy: legacy)
      check.run(action.name, initial: first)
      if !check.issues.isEmpty {
        failures += 1
        // Keep the failure. Report missing time separately so the recording
        // can be distinguished from a sampled discontinuity at normal cadence.
        let gap = zip(frames, frames.dropFirst()).map { $1.ms - $0.ms }.max() ?? 0
        if gap > 50 { check.report.append("sampleGap=\(Int(gap.rounded()))ms") }
      }
      let result = check.issues.isEmpty ? "OK" : check.issues.joined(separator: ", ")
      print(Int(action.ms), action.name, check.report.joined(separator: " "), result)
    }
    print("Passed", actions.count - failures, "of", actions.count)
    if failures > 0 { exit(1) }
  }
}
