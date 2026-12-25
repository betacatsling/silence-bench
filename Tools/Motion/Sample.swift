import AVFoundation

/// Input is a single window, recorded at one pixel per point.
/// Keep landmarks, not full images, so long tests can be streamed.
struct Sample {
  let ms: Double
  let dark: Bool
  let width: Int
  let height: Int
  let side, tab, divider, star: Int
  let searchVisible: Bool
  let chaptersVisible: Bool
  let lowerDivider: Int
  let studyButton, libraryButton, settingsTab: Int
  let ink: [UInt8]
  let headingX, wordX, sentenceY, noteY, firstRowY: Int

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

    // Sample the paper on a grid, avoiding the title bar and window corners.
    // A launch argument alone does not guarantee either window applied the theme.
    var votes = 0
    for row in 1...7 {
      for col in 1...9 where green(w * col / 10, h * row / 8) < 128 { votes += 1 }
    }
    let isDark = votes > 31
    dark = isDark
    func foreground(_ x: Int, _ y: Int) -> Int {
      let value = green(x, y)
      return isDark ? 255 - value : value
    }

    // A coarse map of foreground ink detects blank frames, content that
    // doesn't change, and a brief return to the old page after a replacement.
    var cells = [UInt8]()
    for y in stride(from: 90, to: h - 25, by: 16) {
      for x in stride(from: 8, to: w - 16, by: 16) {
        var count = 0
        for j in stride(from: y, to: y + 16, by: 3) {
          for i in stride(from: x, to: x + 16, by: 3) where foreground(i, j) < 175 { count += 1 }
        }
        cells.append(UInt8(count))
      }
    }
    ink = cells

    if w < 800 {
      // The preview pill brightens the landscape in dark mode and
      // darkens it in light mode. Track the native toolbar separately.
      tab = Self.center((w / 2 - 74)..<(w / 2 + 33)) { x in
        // Account for the left-to-right gradient and display color conversion.
        let baseline = 216 + (x - (w / 2 - 74)) / 10
        let stripe = green(x, h - 238) + green(x, h - 239) + green(x, h - 240)
        return isDark ? stripe > 3 * 92 : stripe < 3 * baseline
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
        let centers = (-4...4).map { w / 2 + 28 * $0 }
        let selected = centers.filter { x in
          let cutoff = isDark ? 205 : 245
          return (39...60).allSatisfy {
            foreground(x - 21, $0) < cutoff && foreground(x + 21, $0) < cutoff
          }
        }
        settingsTab = selected.count == 1 ? selected[0] : -1
      } else {
        settingsTab = blue.reduce(0, +) / blue.count
      }
      headingX = -1
      wordX = -1
      sentenceY = -1
      noteY = -1
      firstRowY = -1
      side = -1
      divider = -1
      star = -1
      studyButton = -1
      libraryButton = -1
      searchVisible = false
      chaptersVisible = false
      lowerDivider = -1
      return
    }
    settingsTab = -1
    // The second chapter occupies a previously blank sidebar row. Compare
    // to the background on its own scanline even in a dimmed window.
    var chapterInk = 0
    for y in 350...368 {
      let background = green(160, y)
      for x in 26...115 where abs(green(x, y) - background) > 28 { chapterInk += 1 }
    }
    chaptersVisible = chapterInk > 30
    // Both appearances desaturate the teal action buttons when inactive.
    let buttonTint = 21
    side = (0..<360).last { tint($0, 73) > buttonTint } ?? 0
    tab = Self.center(128..<min(510, w)) { x in
      // H.264 chroma subsampling can split a single moving pill down the
      // middle. Average a narrow strip before finding the contiguous run.
      var sum = 0
      for i in (x - 2)...(x + 2) {
        sum += tint(i, 17) + tint(i, 18) + tint(i, 19)
      }
      return isDark ? sum > 120 && green(x, 18) > 67 : sum > 45 && green(x, 18) < 246
    }
    star = ((w - 90)..<(w - 4)).last { tint($0, 27) > 20 } ?? -1
    studyButton = ((w / 2 - 155)..<(w / 2 + 155)).filter { tint($0, h - 49) > buttonTint }.count
    libraryButton = (94..<173).first { x in (19...35).contains { foreground(x, $0) < 180 } } ?? -1

    // A continuous rule contrasts with the surrounding paper at every
    // sampled height. A hidden inspector has its rule beyond the right edge.
    func rule(start: Int) -> Int {
      var score = 256
      var column = w
      for x in 270..<(w - 2) {
        // One row can be lost where a glyph touches a subpixel divider.
        // Require contrast on all remaining rows, without inferring a position.
        var worst = 0
        var second = 0
        for y in stride(from: start, to: h - 12, by: 27) {
          let value = foreground(x, y)
          second = max(second, min(worst, value))
          worst = max(worst, value)
          if second >= score { break }
        }
        if second < score {
          score = second
          column = x
        }
      }
      return score < (isDark ? 221 : 253) ? column : w
    }
    let column = rule(start: 56)
    divider = column
    // A system suggestion popover can cover the top of the search divider.
    // Use the lower section only if the uninterrupted line is missing.
    lowerDivider = column == w ? rule(start: h / 2) : column
    var pixels = 0
    for y in 20...34 {
      for x in (column - 41)...(column - 25) where foreground(x, y) < 155 { pixels += 1 }
    }
    searchVisible = pixels >= 12

    // Coast begins with the same title, headword and example. Track actual
    // glyph edges and lower text lines independently of the pane's divider.
    func leftInk(from x: Int, to end: Int, rows: Range<Int>) -> Int {
      guard x < end else { return -1 }
      return (x..<end).first { column in
        var n = 0
        for y in rows where foreground(column, y) < 124 {
          n += 1
          if n >= 3 { return true }
        }
        return false
      } ?? -1
    }
    func line(at x: Int, rows: Range<Int>) -> Int {
      guard x >= 0, x + 130 < w else { return -1 }
      return rows.first { y in
        var n = 0
        for i in x..<(x + 130) where foreground(i, y) < 145 {
          n += 1
          if n >= 5 { return true }
        }
        return false
      } ?? -1
    }
    let title = leftInk(from: side + 20, to: column - 10, rows: 79..<116)
    let word = leftInk(from: column + 10, to: w - 10, rows: 106..<141)
    headingX = title
    wordX = word
    sentenceY = line(at: title, rows: 182..<290)
    noteY = line(at: word, rows: 392..<min(h, 480))
    firstRowY = line(at: side + 28, rows: 58..<130)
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
