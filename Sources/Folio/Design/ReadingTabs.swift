import SwiftUI

/// A single control follows the active pane. Both panes reserve its space,
/// but only the overlay presents buttons and owns the moving selection.
struct ReadingTabSlot: View {
  let reading: Bool
  var body: some View {
    Color.clear.frame(width: ReadingTabs.width, height: ControlMetrics.height)
      .anchorPreference(key: ReadingTabAnchors.self, value: .center) { [reading: $0] }
      .allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct ReadingTabAnchors: PreferenceKey {
  static var defaultValue: [Bool: Anchor<CGPoint>] { [:] }
  static func reduce(value: inout [Bool: Anchor<CGPoint>], nextValue: () -> [Bool: Anchor<CGPoint>])
  {
    value.merge(nextValue()) { _, next in next }
  }
}

struct ReadingTabs: View {
  let reading: Bool
  let switchMode: () -> Void
  static let width: CGFloat = 114
  private let track = LiquidTrack(count: 2, width: width, inset: 3)
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isEnabled) private var enabled
  @LocalState private var drag: CGFloat?

  private func tab(_ title: String, active: Bool) -> some View {
    Button {
      if !active { switchMode() }
    } label: {
      Text(title).font(.system(size: 13, weight: active ? .semibold : .medium))
        .foregroundStyle(active ? accent : .secondary)
        .frame(width: track.stride, height: ControlMetrics.height - 6)
        .contentShape(Capsule())
    }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
  }

  var body: some View {
    let target: CGFloat = reading ? 0 : 1
    HStack(spacing: 0) {
      tab(L("阅读", "Read"), active: reading)
      tab(L("词汇", "Words"), active: !reading)
    }
    .padding(3)
    .background(alignment: .leading) {
      LiquidHighlight(track: track, position: drag ?? target, selected: true)
        .animation(reduceMotion || drag != nil ? nil : .snappy(duration: 0.32), value: target)
    }
    .contentShape(Capsule())
    .controlSurface()
    .overlay {
      // The top part of the bar sits in the macOS title-bar drag region.
      // Keep the native buttons for keyboard and accessibility actions.
      TabPointer { x in
        if enabled && !reduceMotion { drag = x.map(track.position) }
      } commit: { x in
        guard enabled else { return }
        if track.position(at: x).rounded() != target { switchMode() }
      }
      .accessibilityHidden(true)
    }
  }
}

/// Claim only this capsule's pointer sequence. A SwiftUI drag alone can move
/// a hidden-titlebar window before the gesture recognizer reaches its threshold.
private struct TabPointer: NSViewRepresentable {
  let slide: (CGFloat?) -> Void
  let commit: (CGFloat) -> Void

  func makeNSView(context: Context) -> Surface { Surface() }
  func updateNSView(_ view: Surface, context: Context) {
    view.slide = slide
    view.commit = commit
  }

  final class Surface: NSView {
    var slide: ((CGFloat?) -> Void)?
    var commit: ((CGFloat) -> Void)?
    private weak var heldWindow: NSWindow?
    private var dragging = false

    override var mouseDownCanMoveWindow: Bool { false }

    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      guard trackingAreas.isEmpty else { return }
      let area = NSTrackingArea(
        rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
        owner: self, userInfo: nil)
      addTrackingArea(area)
    }

    // macOS decides whether to drag a title-bar window before mouseDown.
    // Temporarily opt out while the pointer is over this one control.
    override func mouseEntered(with event: NSEvent) {
      guard let window, window.isMovable else { return }
      heldWindow = window
      window.isMovable = false
    }

    override func mouseExited(with event: NSEvent) {
      if !dragging { releaseWindow() }
    }

    func releaseWindow() {
      heldWindow?.isMovable = true
      heldWindow = nil
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
      releaseWindow()
      super.viewWillMove(toWindow: newWindow)
    }

    override func mouseDown(with event: NSEvent) { dragging = true }
    override func mouseDragged(with event: NSEvent) {
      slide?(convert(event.locationInWindow, from: nil).x)
    }
    override func mouseUp(with event: NSEvent) {
      dragging = false
      let point = convert(event.locationInWindow, from: nil)
      slide?(nil)
      if !bounds.contains(point) { releaseWindow() }
      if bounds.insetBy(dx: -8, dy: -8).contains(point) { commit?(point.x) }
    }
  }

  static func dismantleNSView(_ view: Surface, coordinator: ()) { view.releaseWindow() }
}
