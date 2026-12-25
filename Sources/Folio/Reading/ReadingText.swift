import SwiftUI

struct ReadingJump: Equatable {
  let articleID: UUID
  let range: NSRange
  var indicate = false
  let nonce = UUID()
}

/// The view owns selection and scrolling. A dictionary refresh must not
/// recompose text, change offsets, or move the insertion point.
struct ReadingText: NSViewRepresentable {
  @Environment(\.benchAccent) private var accent: Color
  @Environment(\.textColumnWidth) private var measure
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let article: ReadingArticle
  let active: ReadingMark?
  let jump: ReadingJump?
  let size: Double
  let choose: (NSRange) -> Void

  func makeNSView(context: Context) -> NSScrollView {
    let scroll = ReadingScroll()
    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    scroll.automaticallyAdjustsContentInsets = false
    let view = PassageView(frame: scroll.bounds)
    view.measure = measure
    view.isEditable = false
    view.isSelectable = true
    // Keep AppKit's selection for copying and keyboard navigation. Paint it
    // with the same text-layer background as an ordinary lookup.
    view.selectedTextAttributes = [.backgroundColor: NSColor.clear]
    view.drawsBackground = false
    view.isRichText = true
    view.importsGraphics = false
    view.isAutomaticLinkDetectionEnabled = false
    view.isVerticallyResizable = true
    view.isHorizontallyResizable = false
    view.autoresizingMask = [.width]
    view.maxSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    view.textContainer?.containerSize = NSSize(
      width: scroll.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
    view.textContainer?.widthTracksTextView = true
    view.textContainerInset = NSSize(width: 30, height: 18)
    view.addSubview(view.portrait)
    scroll.documentView = view
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let scroll = scroll as? ReadingScroll, let view = scroll.documentView as? PassageView
    else { return }
    view.choose = choose
    view.measure = measure
    let fresh = view.articleID != article.id
    let rebuilt = fresh || view.fontSize != size
    if rebuilt {
      if fresh {
        scroll.resetPosition()
      } else {
        scroll.prepareReflow()
        scroll.needsLayout = true
      }
      view.articleID = article.id
      view.setAccessibilityLabel(article.title)
      view.fontSize = size
      let art = article.styles.filter { $0.kind == .image }
      let portrait =
        art.count == 1 && art.first?.range.location == article.title.utf16.count + 1
        ? art.first?.image.flatMap { NSImage(data: $0) } : nil
      view.portrait.image = portrait
      view.portrait.isHidden = portrait == nil
      view.needsLayout = true
      view.textStorage?.setAttributedString(styledText(portrait: portrait != nil))
      view.ink = accent
      if fresh {
        view.lastJump = nil
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.scroll(.zero)
      }
    }
    let recolor = view.ink != accent
    if recolor {
      view.ink = accent
      view.textStorage?.beginEditing()
      for span in article.styles where span.kind == .speaker {
        view.textStorage?.addAttribute(.foregroundColor, value: NSColor(accent), range: span.range)
      }
      view.textStorage?.endEditing()
    }
    let marksChanged = rebuilt || recolor || view.knownMarks != article.marks
    if marksChanged {
      let all = NSRange(location: 0, length: article.text.utf16.count)
      let manager = view.layoutManager
      for key: NSAttributedString.Key in [.underlineStyle, .underlineColor, .backgroundColor] {
        manager?.removeTemporaryAttribute(key, forCharacterRange: all)
      }
      for mark in article.marks {
        manager?.addTemporaryAttributes(
          [
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .underlineColor: NSColor(accent),
          ], forCharacterRange: mark.range)
      }
      view.knownMarks = article.marks
    }
    view.updateLookup(active, reset: marksChanged)
    scroll.reduceMotion = reduceMotion
    if let jump, jump.articleID == article.id, view.lastJump != jump {
      view.lastJump = jump
      scroll.pendingJump = jump
      scroll.needsLayout = true
    }
  }

  /// SwiftUI can create the text view before the split view has a width. Locate
  /// the glyphs after layout so an initial jump is not lost to the first resize.
  final class ReadingScroll: NSScrollView {
    var pendingJump: ReadingJump?
    var reduceMotion = false
    private typealias Anchor = (article: UUID, range: NSRange, offset: CGFloat)
    private var anchor: Anchor?
    private var lastReflow: (anchor: Anchor, top: CGFloat)?
    private var preservedTop: (article: UUID, y: CGFloat)?
    private var lastMeasure: CGFloat?

    fileprivate func resetPosition() {
      pendingJump = nil
      anchor = nil
      lastReflow = nil
      preservedTop = nil
    }

    // A pixel offset points at a different sentence after line wrapping changes.
    // Keep the first visible line's character and its distance from the top.
    override func setFrameSize(_ size: NSSize) {
      if let view = documentView as? PassageView {
        // A sidebar toggle changes only the gutters. Do not snap a partial
        // first line to a glyph boundary when the text never rewrapped.
        if let id = view.articleID, let measure = view.measure, measure == lastMeasure,
          min(frame.width, size.width) >= measure, size.width != frame.width,
          pendingJump == nil, anchor == nil, preservedTop == nil
        {
          preservedTop = (id, contentView.bounds.minY)
        }
        lastMeasure = view.measure
      }
      if size.width != frame.width { prepareReflow() }
      super.setFrameSize(size)
    }

    fileprivate func prepareReflow() {
      if anchor == nil, preservedTop == nil,
        pendingJump == nil, let view = documentView as? PassageView, let id = view.articleID,
        let manager = view.layoutManager, let container = view.textContainer
      {
        // A newly wrapped line can start several words before the original
        // character. Reuse that character until the reader actually scrolls.
        if let lastReflow, lastReflow.anchor.article == id, lastReflow.top == contentView.bounds.minY {
          anchor = lastReflow.anchor
        } else if contentView.bounds.minY > 0 {
          let top = contentView.bounds.minY - view.textContainerOrigin.y
          let glyph = manager.glyphIndex(for: CGPoint(x: 0, y: top + 1), in: container)
          if glyph < manager.numberOfGlyphs {
            let rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            anchor = (
              id, NSRange(location: manager.characterIndexForGlyph(at: glyph), length: 1),
              rect.minY - top
            )
          }
        }
        lastReflow = nil
      }
    }

    override func layout() {
      if let view = documentView as? PassageView { view.updateMargin(view.frame.width) }
      super.layout()
      if let saved = preservedTop {
        preservedTop = nil
        if pendingJump == nil, let view = documentView as? PassageView,
          view.articleID == saved.article
        {
          let y = min(max(0, saved.y), max(0, view.frame.height - contentSize.height))
          contentView.scroll(to: CGPoint(x: 0, y: y))
          reflectScrolledClipView(contentView)
        }
      }
      guard let view = documentView as? PassageView, let manager = view.layoutManager,
        let container = view.textContainer,
        contentSize.width > 80, contentSize.height > 80, container.size.width > 50,
        pendingJump != nil || anchor != nil
      else { return }
      let jump = pendingJump
      let saved = anchor
      lastReflow = nil
      pendingJump = nil
      anchor = nil
      let range: NSRange
      if let jump, view.lastJump == jump {
        range = jump.range
      } else if let saved, saved.article == view.articleID {
        range = saved.range
      } else {
        return
      }
      guard range.upperBound <= view.string.utf16.count else { return }
      manager.ensureLayout(forCharacterRange: range)
      let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
      let lineY: CGFloat
      if jump == nil, let saved, glyphs.location < manager.numberOfGlyphs {
        lineY =
          manager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil).minY
          - saved.offset
      } else {
        lineY =
          manager.boundingRect(forGlyphRange: glyphs, in: container).midY - contentSize.height
          * 0.38
      }
      let y = max(0, lineY + view.textContainerOrigin.y)
      let top = min(y, max(0, view.frame.height - contentSize.height))
      contentView.scroll(to: NSPoint(x: 0, y: top))
      reflectScrolledClipView(contentView)
      if jump == nil, let saved { lastReflow = (saved, contentView.bounds.minY) }
      if jump?.indicate == true && !reduceMotion { view.showFindIndicator(for: range) }
    }
  }

  private func styledText(portrait: Bool) -> NSAttributedString {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = size * 0.33
    style.paragraphSpacing = size * 0.68
    let body =
      NSFont(name: "Iowan Old Style", size: size) ?? NSFont(name: "Georgia", size: size)
      ?? .systemFont(ofSize: size)
    let text = NSMutableAttributedString(
      string: article.text,
      attributes: [
        .font: body, .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
      ])
    for span in article.styles {
      let r = span.range
      switch span.kind {
      case .title, .heading:
        let bold = NSFont.systemFont(
          ofSize: span.kind == .title ? size * 2.1 : size * 1.16, weight: .semibold)
        let font =
          bold.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: 0) } ?? bold
        let header = style.mutableCopy() as! NSMutableParagraphStyle
        header.paragraphSpacingBefore = span.kind == .title ? 0 : size * 0.85
        header.paragraphSpacing = size * 0.55
        if portrait && span.kind == .title {
          header.tailIndent = -105
          header.paragraphSpacing = max(14, 68 - size * 2.4)
        }
        text.addAttributes([.font: font, .paragraphStyle: header], range: r)
      case .emphasis:
        text.addAttribute(
          .font, value: NSFontManager.shared.convert(body, toHaveTrait: .italicFontMask), range: r)
      case .aside, .speaker, .divider:
        text.addAttributes(
          [
            .font: NSFont.systemFont(ofSize: size * 0.76, weight: .medium),
            .foregroundColor: span.kind == .speaker ? NSColor(accent) : NSColor.secondaryLabelColor,
          ], range: r)
      case .image:
        if portrait {
          let hidden = NSMutableParagraphStyle()
          hidden.maximumLineHeight = 1
          text.addAttributes(
            [
              .paragraphStyle: hidden, .foregroundColor: NSColor.clear,
              .font: NSFont.systemFont(ofSize: 1),
            ], range: r)
          continue
        }
        guard let data = span.image, let image = NSImage(data: data),
          image.size.width > 0, image.size.height > 0
        else { continue }
        let ratio = min(1, 320 / image.size.width, 128 / image.size.height)
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = CGRect(
          x: 0, y: 0, width: image.size.width * ratio, height: image.size.height * ratio)
        text.addAttribute(.attachment, value: attachment, range: r)
      }
    }
    return text
  }

  final class PassageView: NSTextView {
    let portrait = NSImageView()
    override func layout() {
      super.layout()
      portrait.frame = NSRect(
        x: bounds.width - textContainerInset.width - 100, y: 16, width: 94, height: 82)
    }
    var articleID: UUID?
    var ink: Color?
    var knownMarks = [ReadingMark]()
    var fontSize: Double = 0
    private var active: ReadingMark?
    private var highlighted: [NSRange] = []
    private var selectedLookup: NSRange?
    var lastJump: ReadingJump?
    var choose: ((NSRange) -> Void)?
    private var pending: Int?

    fileprivate func updateLookup(_ mark: ReadingMark?, reset: Bool) {
      guard reset || active != mark else { return }
      if reset { highlighted = [] }
      let dismissSelection =
        active != mark && selectedLookup != nil && selectedLookup != mark?.range
      active = mark
      if dismissSelection {
        setSelectedRange(NSRange(location: selectedRange().location, length: 0))
      }
      updateHighlight()
    }

    override func setSelectedRanges(
      _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool
    ) {
      super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
      selectedLookup = nil
      updateHighlight()
    }

    private func updateHighlight() {
      guard let ink, let manager = layoutManager, let text = textStorage?.mutableString
      else { return }
      var ranges = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
      if let selectedLookup {
        ranges = [selectedLookup]
      } else if ranges.isEmpty, let active {
        ranges = [active.range]
      }
      guard ranges != highlighted else { return }
      for old in highlighted where old.upperBound <= text.length {
        manager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: old)
      }
      highlighted = ranges
      let color = NSColor(ink).withAlphaComponent(0.17)
      // Do not fill the empty space after a line break or between paragraphs.
      for range in ranges where range.upperBound <= text.length {
        text.enumerateSubstrings(in: range, options: [.byLines, .substringNotRequired]) {
          _, line, _, _ in
          manager.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: line)
        }
      }
    }

    var measure: CGFloat? {
      didSet {
        guard measure != oldValue else { return }
        if let scroll = enclosingScrollView as? ReadingScroll {
          // SwiftUI delivers the new measure before AppKit delivers the new
          // frame. Avoid rewrapping at the old width in between.
          scroll.prepareReflow()
          scroll.needsLayout = true
        } else {
          updateMargin(frame.width)
        }
      }
    }

    fileprivate func updateMargin(_ width: CGFloat) {
      let column = min(width, measure ?? width)
      let inset = (width - column) / 2 + max(24, min(34, column * 0.055), (column - 710) / 2)
      if textContainerInset.width != inset { textContainerInset = NSSize(width: inset, height: 18) }
    }

    override func setFrameSize(_ size: NSSize) {
      updateMargin(size.width)
      super.setFrameSize(size)
    }

    override func mouseDown(with event: NSEvent) {
      let hit = convert(event.locationInWindow, from: nil)
      pending = nil
      if let manager = layoutManager, let container = textContainer {
        let origin = textContainerOrigin
        let point = NSPoint(x: hit.x - origin.x, y: hit.y - origin.y)
        let glyph = manager.glyphIndex(for: point, in: container)
        if glyph < manager.numberOfGlyphs,
          manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
            .insetBy(dx: -1, dy: -3).contains(point)
        {
          pending = manager.characterIndexForGlyph(at: glyph)
        }
      }
      super.mouseDown(with: event)
      // Some versions of AppKit track the entire gesture inside mouseDown.
      if NSEvent.pressedMouseButtons & 1 == 0 { finishSelection() }
    }

    override func mouseUp(with event: NSEvent) {
      super.mouseUp(with: event)
      finishSelection()
    }

    override func keyUp(with event: NSEvent) {
      super.keyUp(with: event)
      if selectedRange().length > 0 && event.modifierFlags.contains(.shift) { finishSelection() }
    }

    private func finishSelection() {
      let offset = pending
      pending = nil
      let selected = selectedRange()
      if selected.length == 0 {
        guard let offset else { return }
        let hits = knownMarks.filter { NSLocationInRange(offset, $0.range) }
        if !hits.isEmpty {
          let next =
            hits.firstIndex(where: { $0.id == active?.id }).map { ($0 + 1) % hits.count } ?? 0
          choose?(hits[next].range)
          return
        }
      }
      let initial = selected.length > 0 ? selected : NSRange(location: offset ?? 0, length: 1)
      if let range = ReadingText.wordRange(initial, in: string) {
        if selected.length > 0, selectedRanges.count == 1 {
          // Show the complete words used for lookup without moving the copy
          // range or the anchor for the next Shift-arrow.
          selectedLookup = range
          updateHighlight()
        }
        choose?(range)
      }
    }
  }

  static func wordRange(_ selected: NSRange, in text: String) -> NSRange? {
    let body = text as NSString
    guard selected.length > 0, selected.location >= 0, selected.location < body.length,
      selected.length <= body.length - selected.location
    else {
      return nil
    }
    let paragraph = body.paragraphRange(for: selected)
    let pattern = try? NSRegularExpression(
      pattern: #"[\p{L}\p{M}\p{N}]+(?:['’\-][\p{L}\p{M}\p{N}]+)*"#)
    let words =
      pattern?.matches(in: text, range: paragraph).map(\.range).filter {
        NSIntersectionRange($0, selected).length > 0
      } ?? []
    guard let first = words.first, let last = words.last else { return nil }
    let range = NSUnionRange(first, last)
    guard range.length <= 1024, !body.substring(with: range).contains("\u{fffc}") else {
      return nil
    }
    return range
  }
}
