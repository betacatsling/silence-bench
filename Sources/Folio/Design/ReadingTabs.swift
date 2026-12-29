import SwiftUI

struct ReadingTabs: View {
  @Environment(\.benchAccent) private var accent: Color
  let reading: Bool
  let switchMode: () -> Void
  nonisolated static let width: CGFloat = 114
  // The toggle is fixed in the window. Leave room for it when the sidebar closes.
  nonisolated static func leadingInset(sidebarHidden: Bool) -> CGFloat {
    sidebarHidden
      ? ControlMetrics.windowInset + ControlMetrics.height + ControlMetrics.spacing
      : ControlMetrics.inset
  }

  nonisolated static func minimumListWidth(sidebarHidden: Bool) -> CGFloat {
    leadingInset(sidebarHidden: sidebarHidden) + width + ControlMetrics.height + 2
      * ControlMetrics.spacing
      + ControlMetrics.inset
  }

  nonisolated static func minimumReaderWidth(sidebarHidden: Bool) -> CGFloat {
    minimumListWidth(sidebarHidden: sidebarHidden) + 2 * ControlMetrics.height + 8
      + ControlMetrics.spacing
  }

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
        .animation(Motion.selection.animation(reduced: reduceMotion), value: active)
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
      LiquidHighlight(track: track, position: drag ?? target, selected: true, dragging: drag != nil)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    .contentShape(Capsule())
    .controlSurface()
    .overlay {
      // The top part of the bar sits in the macOS title-bar drag region.
      // Keep the native buttons for keyboard and accessibility actions.
      TabPointer { x in
        guard enabled, !reduceMotion else { return }
        let next = x.map(track.position)
        if next != drag { drag = next }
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
