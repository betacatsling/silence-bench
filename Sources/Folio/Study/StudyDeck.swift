import SwiftUI

/// A turn moves an entire card. A reveal moves the title, supporting text
/// and dictionary on that card. Keeping these two levels separate lets the
/// user answer while the word is still settling, or undo during a turn.
struct StudyDeck: NSViewRepresentable {
  let entry: Entry
  let position: Int
  let revealed: Bool
  @Environment(\.colorScheme) private var scheme

  func makeNSView(context: Context) -> Stage<Card> { Stage() }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: Stage<Card>, context: Context) -> CGSize?
  {
    proposal.replacingUnspecifiedDimensions()
  }

  func updateNSView(_ host: Stage<Card>, context: Context) {
    var values = context.environment
    values.colorScheme = scheme
    let screen = values.accessibilityReduceMotion ? nil : host.window?.screen
    let card =
      [host.current, host.previous].compactMap { $0 }.first {
        $0.position == position && $0.entryID == entry.id
      } ?? Card(entryID: entry.id, position: position)
    let face =
      [card.current, card.previous].compactMap { $0 }.first {
        $0.revealed == revealed
      } ?? Face(revealed: revealed)
    face.update(entry, values: values)
    card.install(face, on: screen) { old, new, screen in
      guard old.liftTitle(), new.liftTitle() else { return false }
      let start = new.visibility
      let steps = StudyMotion.reveal.samples.map { start + (1 - start) * $0 }
      old.reveal(toward: new, visibility: steps.map { 1 - $0 }, screen: screen)
      new.reveal(toward: old, visibility: steps, screen: screen)
      return true
    }
    host.install(card, on: screen) { old, new, screen in
      let start = new.turnVisibility
      let steps = (0...32).map { start + (1 - start) * Double($0) / 32 }
      old.turn(visibility: steps.map { 1 - $0 }, screen: screen)
      new.turn(visibility: steps, screen: screen)
      return true
    }
  }

  /// Retain just the outgoing view until the compositor has finished. Ignore
  /// callbacks from superseded animations, including a rapid A → B → A → B.
  class Stage<Child: NSView>: NSView {
    private(set) var current: Child?
    private(set) var previous: Child?
    private var ticket = 0
    override var isFlipped: Bool { true }

    func install(
      _ child: Child, on screen: NSScreen?, transition: (Child, Child, NSScreen) -> Bool
    ) {
      if child === current {
        if screen == nil, previous != nil { finish() }
        return
      }
      wantsLayer = true
      ticket += 1
      let request = ticket
      if previous !== child { previous?.removeFromSuperview() }
      previous = current
      previous?.setAccessibilityHidden(true)
      current = child
      child.setAccessibilityHidden(false)
      child.frame = bounds
      child.autoresizingMask = [.width, .height]
      addSubview(child, positioned: .above, relativeTo: previous)
      guard let previous, let screen, !bounds.isEmpty else {
        finish()
        return
      }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      CATransaction.setCompletionBlock { [weak self] in
        Task { @MainActor in
          guard let self, self.ticket == request else { return }
          self.finish()
        }
      }
      if !transition(previous, child, screen) { finish() }
      CATransaction.commit()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      guard let current, !isHidden, let superview else { return nil }
      return current.hitTest(convert(point, from: superview))
    }

    override func setFrameSize(_ size: NSSize) {
      if previous != nil, size != frame.size { finish() }
      super.setFrameSize(size)
    }

    func finish() {
      ticket += 1
      previous?.removeFromSuperview()
      previous = nil
      current?.layer?.removeAnimation(forKey: StudyMotion.key)
    }
  }

  final class Card: Stage<Face> {
    let entryID: UUID
    let position: Int

    init(entryID: UUID, position: Int) {
      self.entryID = entryID
      self.position = position
      super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func finish() {
      super.finish()
      current?.settle()
    }

    var turnVisibility: Double {
      guard let layer, layer.animation(forKey: StudyMotion.key) != nil,
        let scale = layer.presentation()?.transform.m11
      else { return 0 }
      return StudyMotion.visibility(scale: scale, hiddenScale: 0.965)
    }

    func turn(visibility: [Double], screen: NSScreen) {
      guard let layer else { return }
      let travel: CGFloat = current?.revealed == true ? -64 : 64
      let transforms = visibility.map {
        StudyMotion.transform(layer, scale: 0.965 + $0 * 0.035, x: travel * (1 - $0), y: 0)
      }
      StudyMotion.animate(
        layer,
        [
          Motion.track("transform", transforms),
          Motion.track("opacity", visibility.map { Motion.progress($0, from: 0.34, to: 0.84) }),
        ], on: screen, motion: .selection,
        interrupted: layer.animation(forKey: StudyMotion.key) != nil)
    }
  }

  typealias Root<Content: View> = PaneMotion<Content>.Root

  final class Face: NSView {
    let revealed: Bool
    let title = StudyTitle()
    private var document: NSHostingView<Root<StudyFace>>?
    private var dictionary: NSHostingView<Root<StudyDictionary>>?
    override var isFlipped: Bool { true }

    init(revealed: Bool) {
      self.revealed = revealed
      super.init(frame: .zero)
      wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    func update(_ entry: Entry, values: EnvironmentValues) {
      func host<Content: View>(_ view: inout NSHostingView<Root<Content>>?, _ content: Content) {
        let root = Root(content: content, values: values)
        if let view {
          view.rootView = root
          return
        }
        let new = NSHostingView(rootView: root)
        new.sizingOptions = []
        new.safeAreaRegions = []
        addSubview(new)
        view = new
      }
      host(&document, StudyFace(entry: entry, title: title, revealed: revealed))
      if revealed { host(&dictionary, StudyDictionary(word: entry.word)) }
    }

    override func layout() {
      super.layout()
      let width = min(1360, bounds.width)
      let area = bounds.insetBy(dx: (bounds.width - width) / 2, dy: 0)
      let (left, right) = area.divided(atDistance: ceil(width / 2), from: .minXEdge)
      document?.frame = revealed ? left : bounds
      dictionary?.frame = right
    }

    /// The title normally lives in its own scroll view, selectable and at the
    /// natural line breaks for that column. Only lift it while crossing columns.
    func liftTitle() -> Bool {
      layoutSubtreeIfNeeded()
      guard let slot = title.slot, !slot.bounds.isEmpty else { return false }
      if slot.label.superview !== self {
        let frame = slot.convert(slot.bounds, to: self)
        addSubview(slot.label)
        slot.label.frame = frame
      }
      return true
    }

    func settle() {
      for layer in [document?.layer, dictionary?.layer, title.slot?.label.layer] {
        layer?.removeAnimation(forKey: StudyMotion.key)
      }
      title.slot?.restore()
    }

    var visibility: Double {
      guard let layer = title.slot?.label.layer, layer.animation(forKey: StudyMotion.key) != nil,
        let scale = layer.presentation()?.transform.m11
      else { return 0 }
      return StudyMotion.visibility(
        scale: scale, hiddenScale: StudyMotion.scale(answer: revealed, visibility: 0))
    }

    func reveal(toward other: Face, visibility: [Double], screen: NSScreen) {
      guard let label = title.slot?.label, let layer = label.layer,
        let target = other.title.slot?.label.frame
      else { return }
      let dx = target.midX - label.frame.midX
      let dy = target.midY - label.frame.midY
      let positions = visibility.map { t in
        StudyMotion.transform(
          layer, scale: StudyMotion.scale(answer: revealed, visibility: t),
          x: dx * (1 - t), y: (dy - 100 * t) * (1 - t))
      }
      StudyMotion.animate(
        layer,
        [
          Motion.track("transform", positions),
          Motion.track("opacity", visibility.map { Motion.progress($0, from: 0.38, to: 0.62) }),
        ], on: screen)

      func rise(_ layer: CALayer?, from: Double, to: Double, distance: Double) {
        guard let layer else { return }
        let opacity = visibility.map { Motion.progress($0, from: from, to: to) }
        StudyMotion.animate(
          layer,
          [
            Motion.track("opacity", opacity),
            Motion.track("transform.translation.y", opacity.map { (1 - $0) * distance }),
          ], on: screen)
      }
      rise(document?.layer, from: 0.38, to: 0.93, distance: 12)
      rise(dictionary?.layer, from: 0.55, to: 1, distance: 20)
    }
  }
}

@MainActor final class StudyTitle {
  weak var slot: StudyHeadword.Slot?
}

struct StudyHeadword: View {
  let entry: Entry
  let title: StudyTitle
  var answer = false

  var body: some View {
    let text = Headword(entry.word, size: answer ? .standard : .study)
    text.multilineTextAlignment(answer ? .leading : .center)
      .hidden().overlay { Anchor(text: text, title: title, answer: answer) }
  }

  private struct Anchor: NSViewRepresentable {
    let text: Headword
    let title: StudyTitle
    let answer: Bool

    func makeNSView(context: Context) -> Slot {
      let slot = Slot(root: StudyDeck.Root(content: text, values: context.environment))
      title.slot = slot
      return slot
    }

    func updateNSView(_ slot: Slot, context: Context) {
      var values = context.environment
      values.multilineTextAlignment = answer ? .leading : .center
      slot.label.rootView = StudyDeck.Root(content: text, values: values)
    }
  }

  final class Slot: NSView {
    let label: NSHostingView<StudyDeck.Root<Headword>>

    init(root: StudyDeck.Root<Headword>) {
      label = NSHostingView(rootView: root)
      super.init(frame: .zero)
      label.sizingOptions = []
      label.safeAreaRegions = []
      restore()
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
      super.layout()
      if label.superview === self { label.frame = bounds }
    }

    func restore() {
      guard label.superview !== self else { return }
      addSubview(label)
      label.frame = bounds
    }
  }
}
