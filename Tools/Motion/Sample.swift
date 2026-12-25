import AVFoundation

/// Input is a single light-mode window, recorded at one pixel per point.
/// Keep landmarks, not full images, so long tests can be streamed.
struct Sample {
  let ms: Double
  let width: Int
  let height: Int
  let side, tab, divider, star: Int
  let searchVisible: Bool
  let lowerDivider: Int
  let studyButton, libraryButton, settingsTab: Int
  let ink: [UInt8]

  init?(_ sample: CMSampleBuffer) {
    guard let image = sample.imageBuffer else { return nil }
    let w = CVPixelBufferGetWidth(image)
    let h = CVPixelBufferGetHeight(image)
    guard w >= 480, h >= 420 else { return nil }
    width = w
    height = h
    ms = sample.presentationTimeStamp.seconds * 1000
    CVPixelBufferLockBaseAddress(image, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    let p = CVPixelBufferGetBaseAddress(image)!.assumingMemoryBound(to: UInt8.self)
    let pitch = CVPixelBufferGetBytesPerRow(image)
    func green(_ x: Int, _ y: Int) -> Int { Int(p[y * pitch + x * 4 + 1]) }
    func tint(_ x: Int, _ y: Int) -> Int { green(x, y) - Int(p[y * pitch + x * 4 + 2]) }

    // A coarse map of foreground ink detects blank frames, content that
    // doesn't change, and a brief return to the old page after a replacement.
    var cells = [UInt8]()
    for y in stride(from: 90, to: h - 25, by: 16) {
      for x in stride(from: 8, to: w - 16, by: 16) {
        var count = 0
        for j in stride(from: y, to: y + 16, by: 3) {
          for i in stride(from: x, to: x + 16, by: 3) where green(i, j) < 175 { count += 1 }
        }
        cells.append(UInt8(count))
      }
    }
    ink = cells

    if w < 800 {
      // The preview has a tinted landscape. Track its darker pill against
      // the warm background, separately from the native selected tab.
      tab = Self.center((w / 2 - 74)..<(w / 2 + 33)) { x in
        // Account for the left-to-right gradient and display color conversion.
        let baseline = 216 + (x - (w / 2 - 74)) / 10
        return green(x, h - 238) + green(x, h - 239) + green(x, h - 240) < 3 * baseline
      }
      var blue = [Int]()
      for y in 32...74 {
        for x in (w / 2 - 130)..<(w / 2 + 130) {
          let i = y * pitch + x * 4
          if Int(p[i]) - Int(p[i + 2]) > 85 { blue.append(x) }
        }
      }
      if blue.isEmpty {
        // An inactive macOS toolbar replaces the accent with a gray selection.
        let centers = (0..<4).map { w / 2 - 84 + 56 * $0 }
        let selected = centers.filter { x in
          (39...60).allSatisfy { green(x - 21, $0) < 245 && green(x + 21, $0) < 245 }
        }
        settingsTab = selected.count == 1 ? selected[0] : -1
      } else {
        settingsTab = blue.reduce(0, +) / blue.count
      }
      side = -1
      divider = -1
      star = -1
      studyButton = -1
      libraryButton = -1
      searchVisible = false
      lowerDivider = -1
      return
    }
    settingsTab = -1
    side = (0..<360).last { tint($0, 73) > 55 } ?? 0
    tab = Self.center(128..<min(510, w)) { x in
      // H.264 chroma subsampling can split a single moving pill down the
      // middle. Average a narrow strip before finding the contiguous run.
      var sum = 0
      for i in (x - 2)...(x + 2) {
        sum += tint(i, 17) + tint(i, 18) + tint(i, 19)
      }
      return sum > 45 && green(x, 18) < 246
    }
    star = ((w - 90)..<(w - 4)).last { tint($0, 27) > 20 } ?? -1
    studyButton = ((w / 2 - 155)..<(w / 2 + 155)).filter { tint($0, h - 49) > 55 }.count
    libraryButton = (94..<173).first { x in (19...35).contains { green(x, $0) < 180 } } ?? -1

    // A continuous rule stays darker than the surrounding paper at every
    // sampled height. A hidden inspector has its rule beyond the right edge.
    func rule(start: Int) -> Int {
      var score = 256
      var column = w
      for x in 270..<(w - 2) {
        var lightest = 0
        for y in stride(from: start, to: h - 12, by: 27) {
          lightest = max(lightest, green(x, y))
          if lightest >= score { break }
        }
        if lightest < score {
          score = lightest
          column = x
        }
      }
      return score < 253 ? column : w
    }
    let column = rule(start: 56)
    divider = column
    // A system suggestion popover can cover the top of the search divider.
    // Use the lower section only if the uninterrupted line is missing.
    lowerDivider = column == w ? rule(start: h / 2) : column
    var pixels = 0
    for y in 20...34 {
      for x in (column - 41)...(column - 25) where green(x, y) < 155 { pixels += 1 }
    }
    searchVisible = pixels >= 12
  }

  private static func center(_ range: Range<Int>, matching: (Int) -> Bool) -> Int {
    var best = 0
    var length = 0
    var center = -1
    for x in range {
      length = matching(x) ? length + 1 : 0
      if length > best {
        best = length
        center = x - length / 2
      }
    }
    return best >= 19 ? center : -1
  }

  func distance(to other: Sample) -> Int {
    zip(ink, other.ink).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
  }
}
