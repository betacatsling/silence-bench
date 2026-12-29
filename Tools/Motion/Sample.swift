import AVFoundation

enum MotionTheme: String {
  case classic, ember, lily, rosefall, crayon, fit, fill
  // Replay only. Older settings recordings had a different grid.
  case parchment, iris, mist, vigil, silk

  static let grid: [Self] = [.classic, .ember, .lily, .rosefall, .crayon]
  static let legacyGrid: [Self] = [.classic, .parchment, .iris, .mist, .vigil, .silk]

  func palette(legacy: Bool) -> Self {
    if self == .fit || self == .fill { return legacy ? .iris : .crayon }
    return self
  }

  // Choose a channel pair that separates this accent from its paper.
  func tint(red: Int, green: Int, blue: Int) -> Int {
    switch self {
    case .silk, .lily, .rosefall: red - green
    case .parchment, .ember: red - blue
    case .iris, .crayon, .fit, .fill: blue - green
    case .mist, .classic, .vigil: green - red
    }
  }
}

/// Input is a single window, recorded at one pixel per point.
/// Keep landmarks, not full images, so long tests can be streamed.
struct Sample {
  let ms: Double
  let dark: Bool
  let width: Int
  let height: Int
  let side, tab, divider, star: Int
  let searchVisible: Bool
  let searchX, markerX: Int
  let chaptersVisible: Bool
  let nextBookY: Int
  let lowerDivider: Int
  let studyButton, libraryButton, settingsTab: Int
  let ink: [UInt8]
  let headingX, wordX, wordWidth, sentenceY, noteY, firstRowY: Int

  let selectedTheme: MotionTheme?
  let imageLayout: MotionTheme?
  let paper: [UInt8]

  init?(_ sample: CMSampleBuffer, theme: MotionTheme = .classic, legacy: Bool = false) {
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
    func tint(_ x: Int, _ y: Int) -> Int {
      let i = y * pitch + x * 4
      return theme.tint(red: Int(p[i + 2]), green: Int(p[i + 1]), blue: Int(p[i]))
    }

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
      paper = []
      // Each selected preview has a high-contrast two-point outline.
      var selected = [MotionTheme]()
      let grid = legacy ? MotionTheme.legacyGrid : MotionTheme.grid
      for (index, choice) in grid.enumerated() {
        let x = w / 2 + (index % 3 - 1) * 150 - (legacy ? 0 : 34)
        let y = 148 + (index / 3) * 108
        let edge = (-1...1).map { foreground(x, y + $0) }.min()!
        if foreground(x, y + 6) - edge > 80 { selected.append(choice) }
      }
      selectedTheme = selected.count == 1 ? selected[0] : nil
      if h >= 460 && (theme == .fit || theme == .fill) {
        // macOS removes the accent when this window is inactive.
        let contrast = foreground(402, 444) - foreground(335, 444)
        imageLayout = abs(contrast) > 15 ? (contrast > 0 ? .fill : .fit) : nil
      } else {
        imageLayout = nil
      }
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
      wordWidth = -1
      sentenceY = -1
      noteY = -1
      firstRowY = -1
      side = -1
      divider = -1
      star = -1
      studyButton = -1
      libraryButton = -1
      searchVisible = false
      searchX = -1
      markerX = -1
      chaptersVisible = false
      nextBookY = -1
      lowerDivider = -1
      return
    }
    settingsTab = -1
    selectedTheme = nil
    imageLayout = nil
    // The lower-right motif stays at a fixed window position as the text moves.
    var corner = [UInt8]()
    for y in stride(from: h - 150, to: h - 10, by: 4) {
      for x in stride(from: w - 184, to: w - 16, by: 4) {
        // Mask the antialiased edges around moving text as well as the ink.
        let nearby = min(
          foreground(x - 2, y), foreground(x + 2, y), foreground(x, y - 2), foreground(x, y + 2))
        corner.append(nearby < 164 ? 0 : UInt8(foreground(x, y)))
      }
    }
    paper = corner
    // The second chapter occupies a previously blank sidebar row. Compare
    // to the background on its own scanline even in a dimmed window.
    var chapterInk = 0
    for y in 350...368 {
      let background = green(160, y)
      for x in 26...115 where abs(green(x, y) - background) > 28 { chapterInk += 1 }
    }
    chaptersVisible = chapterInk > 30
    // During a fold several rows pass through the old chapter scanline.
    // Follow the lower book icon instead. Its solid spine distinguishes
    // it from the narrower chapter glyphs and from the count label.
    nextBookY = (274...439).last { y in
      let background = green(154, y)
      return (21...36).filter { x in
        abs(green(x, y) - background) > 30 || abs(tint(x, y)) > 42
      }.count >= 7
    } ?? -1
    func primary(_ x: Int, _ y: Int) -> Bool {
      tint(x, y) > 22 && green(x, y) < 176 && green(x, y) > 30
    }
    // The study button fades in place. Also compare its unlabeled stripe
    // with the paper above it. Require a solid patch to exclude title glyphs.
    // At low opacity only the center of the rounded tip is visible.
    // Trace the continuous strip from the button's left padding, stopping
    // at the moving paper edge so the next column cannot count as ink.
    var tip = 0
    let margin = (10...13).filter { abs(foreground($0, 51) - foreground($0, 73)) < 4 }
    if margin.count >= 3 {
      for x in 17..<86 {
        let paper = foreground(x, 51)
        guard (4...12).contains(paper - foreground(x, 73)),
          paper - max(foreground(x, 66), foreground(x, 77)) >= 4
        else { break }
        tip = x
      }
    }
    let solidEdge =
      (0..<360).last { x in
        // The word selection also uses the accent. Confirm the button just
        // above the first row, allowing for the curve of its trailing end.
        if primary(x, 73) && primary(max(0, x - 4), 62) { return true }
        guard x >= 7 else { return false }
        return (x - 7...x).allSatisfy { i in
          // A fading accent loses chroma before luminance, including on
          // light Silk. The article filter text doesn't span both stripes.
          let paper = foreground(i, 51)
          return paper - foreground(i, 61) > 8 && paper - foreground(i, 85) > 8
        }
      } ?? 0
    // At the crossover both detectors can see the fading button. The
    // solid-patch test loses its top/bottom stripes before the center does.
    side = max(solidEdge, (20..<85).contains(tip) ? tip : 0)
    tab = Self.center(max(128, side + 20)..<min(510, w)) { x in
      // The top of the moving lens is brighter than dark glass and darker
      // than light glass, even on palettes without any teal.
      let edge = (foreground(x, 11) + foreground(x, 12)) / 2
      let inner = (foreground(x, 17) + foreground(x, 18) + foreground(x, 19)) / 3
      return edge - inner > 10 && inner > 115
    }
    // The glass rim is one pixel wide. The two arms of the star have
    // adjacent strokes on this scanline, independent of the accent.
    star =
      ((w - 64)..<(w - 6)).last {
        foreground($0, 27) < 160 && foreground($0 - 1, 27) < 160
      } ?? -1
    studyButton = ((w / 2 - 155)..<(w / 2 + 155)).filter { primary($0, h - 49) }.count
    libraryButton = (94..<173).first { x in (19...35).contains { foreground(x, $0) < 180 } } ?? -1

    // Find a consistent local edge. Absolute brightness confuses the tinted
    // paper and the divider, especially when the inspector is completely hidden.
    func rule(start: Int) -> Int {
      var best = 0
      var column = w
      let rows = stride(from: start, to: h - 12, by: 27)
      let count = Array(rows).count
      let missed = count / 5
      for x in 270..<(w - 10) {
        var misses = 0
        var visible = 0
        var bilateral = 0
        var score = 0
        for y in rows {
          let value = foreground(x, y)
          let left = foreground(x - 3, y) - value
          let right = foreground(x + 3, y) - value
          let edge = max(left, right)
          // A scrollbar thumb can cover the rule. Occluded rows provide
          // no votes. Require visible rule contrast on a majority of rows.
          if edge > 46 { continue }
          if edge >= 7 {
            visible += 1
            // Reject a one-sided transition at the boundary of a fitted image.
            if min(left, right) >= 2 { bilateral += 1 }
            score += 60 + 6 * min(20, edge)
          } else {
            misses += 1
            if misses > missed { break }
          }
        }
        score += 24 * bilateral
        if visible * 2 > count && bilateral >= count / 4 && misses <= missed && score > best {
          best = score
          column = x
        }
      }
      return column
    }
    let column = rule(start: 56)
    divider = column
    // A system suggestion popover can cover the top of the search divider.
    // Use the lower section only if the uninterrupted line is missing.
    lowerDivider = column == w ? rule(start: h / 2) : column
    let searchDivider = lowerDivider
    var pixels = 0
    for y in 20...34 {
      for x in (searchDivider - 41)...(searchDivider - 25) where foreground(x, y) < 155 {
        pixels += 1
      }
    }
    searchVisible = pixels >= 12
    // In the expanded field, the first glyph past the fixed sidebar
    // toggle is the magnifier. Coast's first word has an orange star. Older recordings used indigo.
    // Look for the empty center and both rims of the lens. The field
    // border and blinking insertion point also have strong vertical edges.
    searchX =
      (136..<(searchDivider - 48)).first { x in
        let center = foreground(x, 26)
        let top = min(foreground(x, 21), foreground(x, 22))
        let bottom = min(foreground(x, 30), foreground(x, 31))
        guard center - max(top, bottom) > 38 else { return false }
        // A moving capsule edge can also cross the top and bottom scanlines.
        // A lens has ink to the left and right of its center as well.
        func rim(_ column: Int) -> Bool {
          (24...28).contains { center - foreground(column, $0) > 30 }
        }
        return (3...7).contains { rim(x - $0) } && (3...7).contains { rim(x + $0) }
      } ?? -1
    markerX =
      ((searchDivider - 100)..<searchDivider).last { x in
        (104...116).filter { y in
          let i = y * pitch + x * 4
          return abs(Int(p[i]) - Int(p[i + 2])) > 55
        }.count >= 3
      } ?? -1

    // Coast begins with the same title, headword and example. Track actual
    // glyph edges and lower text lines independently of the pane's divider.
    func hasInk(_ column: Int, rows: Range<Int>) -> Bool {
      var n = 0
      for y in rows where foreground(column, y) < 124 {
        n += 1
        if n >= 3 { return true }
      }
      return false
    }
    func leftInk(from x: Int, to end: Int, rows: Range<Int>) -> Int {
      guard x < end else { return -1 }
      return (x..<end).first { hasInk($0, rows: rows) } ?? -1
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
    if word >= 0, let right = (word..<(w - 10)).last(where: { hasInk($0, rows: 106..<141) }) {
      wordWidth = right - word + 1
    } else {
      wordWidth = -1
    }
    sentenceY = line(at: title, rows: 182..<290)
    noteY = line(at: word, rows: 392..<min(h, 480))
    // The QA list starts 400 points before the divider. Its reading
    // position stays measurable even if macOS dims the sidebar button.
    firstRowY = line(at: column - 400 + 14, rows: 58..<130)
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

  // A stationary illustration changes a little under video compression.
  // Ignore high-contrast glyphs and compare the 80th percentile of the
  // remaining pixel differences, so moving text does not dominate the test.
  func paperDifference(from reference: Sample) -> Int? {
    var histogram = [Int](repeating: 0, count: 256)
    var total = 0
    for (a, b) in zip(paper, reference.paper) where min(a, b) > 164 {
      histogram[abs(Int(a) - Int(b))] += 1
      total += 1
    }
    guard total > paper.count / 2 else { return nil }
    var rank = total * 4 / 5
    for (value, count) in histogram.enumerated() {
      rank -= count
      if rank < 0 { return value }
    }
    return nil
  }

  func distance(to other: Sample) -> Int {
    zip(ink, other.ink).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
  }
}
