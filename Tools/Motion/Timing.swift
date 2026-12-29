import AppKit
import ScreenCaptureKit

/// Compare pixels at native display timestamps, without video encoding,
/// accessibility tree lookup or fixed waits counting as animation work.
final class MotionTiming: NSObject, SCStreamOutput, @unchecked Sendable {
  // All pixel buffers and frame records are accessed on this serial queue.
  private let queue = DispatchQueue(label: "Folio.sampling")
  private var old = [UInt8]()
  private struct Frame {
    let time: Double
    let total, body, subtle, toolbar: Int
  }
  private var samples = [Frame]()
  private let msPerTick: Double = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return Double(info.numer) / Double(info.denom) * 1e-6
  }()

  func stream(
    _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard let image = sample.imageBuffer,
      let data =
        (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
        as? [[SCStreamFrameInfo: Any]])?.first,
      let time = data[.displayTime] as? UInt64,
      let status = data[.status] as? Int,
      status == SCFrameStatus.complete.rawValue
    else { return }
    let w = CVPixelBufferGetWidth(image)
    let h = CVPixelBufferGetHeight(image)
    CVPixelBufferLockBaseAddress(image, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    let pixels = CVPixelBufferGetBaseAddress(image)!.assumingMemoryBound(to: UInt8.self)
    let pitch = CVPixelBufferGetBytesPerRow(image)
    let cols = (w + 3) / 4
    if old.count != cols * ((h + 3) / 4) {
      old = [UInt8](repeating: 0, count: cols * ((h + 3) / 4))
    }
    var total = 0
    var center = 0
    var subtle = 0
    var toolbar = 0
    for y in stride(from: 0, to: h, by: 4) {
      var offset = y / 4 * cols
      let body = (80..<(h - 100)).contains(y)
      for x in stride(from: 0, to: w, by: 4) {
        let value = pixels[y * pitch + 4 * x + 1]
        let delta = abs(Int(old[offset]) - Int(value))
        if delta > 2 {
          if body { subtle += 1 }
          if y < 54 { toolbar += 1 }
        }
        if delta > 8 {
          total += 1
          if body { center += 1 }
        }
        old[offset] = value
        offset += 1
      }
    }
    samples.append(
      Frame(
        time: Double(time) * msPerTick, total: total, body: center, subtle: subtle, toolbar: toolbar
      ))
  }

  private func cpu(_ pid: pid_t) throws -> Double {
    var info = proc_taskinfo()
    let size = Int32(MemoryLayout<proc_taskinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else {
      throw Failure("Missing CPU sample")
    }
    return Double(info.pti_total_user + info.pti_total_system) * msPerTick
  }

  func run(_ qa: QA, window: SCWindow, out: URL, hz: Int) async throws {
    let config = SCStreamConfiguration()
    config.width = Int(window.frame.width)
    config.height = Int(window.frame.height)
    config.minimumFrameInterval = .zero
    config.queueDepth = 6
    config.pixelFormat = kCVPixelFormatType_32BGRA
    config.showsCursor = false
    config.capturesAudio = false
    config.ignoreShadowsSingleWindow = true
    let stream = SCStream(
      filter: SCContentFilter(desktopIndependentWindow: window), configuration: config,
      delegate: nil)
    try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
    try await stream.startCapture()
    try await Capture.pause(600)
    var lines = [
      "iteration,action,cpu_ms,first_ms,changes,max_gap_ms,end_ms,hz,updates,p50_ms,p95_ms,longest_ms,late,long"
    ]
    var trace = ["iteration,action,time_ms,changed,body,gesture,subtle,toolbar"]
    let pid = qa.app.processIdentifier
    for round in 1...3 {
      let actions = [
        ("select", "shore", 490), ("select", "tide", 490),
        ("hide", "隐藏边栏", 520), ("show", "显示边栏", 520),
        ("search", "搜索", 550), ("closeSearch", "清除搜索", 550),
        ("read", "阅读", 720), ("closeInspector", "显示或隐藏释义", 575),
        ("openInspector", "显示或隐藏释义", 575), ("words", "词汇", 600),
        ("study", "开始学习", 800), ("reveal", "看释义", 650),
        ("grade", "记得", 480), ("undo", "撤销上一次作答", 480),
        ("library", "资料库", 910),
      ]
      for (index, action) in actions.enumerated() {
        let (label, name, ms) = action
        let perform: () -> AXError
        if label == "select" {
          let row = try qa.row(name)
          perform = { AXUIElementSetAttributeValue(row, "AXSelected" as CFString, kCFBooleanTrue) }
        } else {
          guard let button = qa.button(try qa.window(), name) else {
            throw Failure("Missing \(name)")
          }
          perform = { AXUIElementPerformAction(button, "AXPress" as CFString) }
        }
        let before = try cpu(pid)
        let start = Double(mach_absolute_time()) * msPerTick
        guard perform() == .success else { throw Failure("Press \(name)") }
        try await Capture.pause(ms)
        let used = try cpu(pid) - before
        let frames = queue.sync {
          defer { samples.removeAll(keepingCapacity: true) }
          return samples.filter { $0.time >= start && $0.time <= start + Double(ms) }
        }
        // Exclude toolbar-only changes, caret flashes and the tail of the prior
        // action. Count visible updates to the body in a fixed time window.
        let header = label == "search" || label == "closeSearch"
        let visible = frames.filter { header ? $0.toolbar > 32 : $0.body > 160 }.map {
          $0.time - start
        }
        guard let first = visible.first else { throw Failure("No visible change for " + label) }
        let duration: Double
        switch label {
        case "select", "search", "closeSearch": duration = 240
        case "grade", "undo": duration = 215
        case "hide", "show": duration = 260
        case "reveal": duration = 340
        default: duration = 315
        }
        let times = visible.prefix { $0 - first < duration }
        let gap = zip(times, times.dropFirst()).map { $1 - $0 }.max() ?? 0
        // Also count small movements and fades. Never infer a new frame from
        // a callback with identical pixels, or count the idle tail as a stall.
        let updates = frames.filter { (header ? $0.toolbar : $0.subtle) > 32 }
          .map { $0.time - start }.filter { $0 >= first && $0 - first < duration }
        let gaps = zip(updates, updates.dropFirst()).map { $1 - $0 }.sorted()
        func percentile(_ p: Double) -> Double {
          gaps.isEmpty ? 0 : gaps[Int(ceil(p * Double(gaps.count))) - 1]
        }
        let interval = 1000 / Double(max(hz, 1))
        let line = String(
          format: "%d,%@,%.1f,%.1f,%d,%.1f,%.1f,%d,%d,%.2f,%.2f,%.2f,%d,%d",
          round, label, used, first, times.count, gap, times.last ?? -1, hz, updates.count,
          percentile(0.5), percentile(0.95), gaps.last ?? 0,
          gaps.filter { $0 > 1.5 * interval }.count, gaps.filter { $0 > 2.5 * interval }.count)
        print(line)
        lines.append(line)
        trace += frames.map {
          String(
            format: "%d,%@,%.2f,%d,%d,%d,%d,%d", round, label, $0.time - start, $0.total,
            $0.body, index + 1, $0.subtle, $0.toolbar)
        }
      }
    }
    try await stream.stopCapture()
    for (file, rows) in [("timings", lines), ("trace", trace)] {
      try rows.joined(separator: "\n").write(
        to: out.appendingPathComponent(file + ".csv"), atomically: true, encoding: .utf8)
    }
  }
}
