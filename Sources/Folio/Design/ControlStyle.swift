import SwiftUI

enum ControlMetrics {
  static let spacing: CGFloat = 6
  static let height: CGFloat = 34
  static let barHeight: CGFloat = 54
  static let inset: CGFloat = 16
  static let windowInset: CGFloat = 92
  static let compactHeight: CGFloat = 30
  static let label = Font.system(size: 13, weight: .medium)
  static let icon = Font.system(size: 15, weight: .medium)
}

/// Reserve the same leading edge in any column touching the window buttons.
struct ControlBar<Content: View>: View {
  var avoidsWindowButtons = false
  @ViewBuilder let content: Content

  var body: some View {
    HStack(spacing: ControlMetrics.spacing) { content }
      .glassGroup()
      .padding(.leading, avoidsWindowButtons ? ControlMetrics.windowInset : ControlMetrics.inset)
      .padding(.trailing, ControlMetrics.inset)
      .frame(height: ControlMetrics.barHeight)
      .background {
        // Drag the window only from empty toolbar space. The tab slider and
        // list divider must receive the complete pointer sequence themselves.
        Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture())
      }
  }
}

extension View {
  func controlIcon() -> some View {
    font(ControlMetrics.icon).frame(width: ControlMetrics.height, height: ControlMetrics.height)
  }

  func controlMenu(_ title: String) -> some View {
    menuStyle(.button).menuIndicator(.hidden).buttonStyle(ToolActionStyle())
      .help(title).accessibilityLabel(title)
  }
}

private struct InToolGroup: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  fileprivate var inToolGroup: Bool {
    get { self[InToolGroup.self] }
    set { self[InToolGroup.self] = newValue }
  }
}

struct ToolActionStyle: ButtonStyle {
  @Environment(\.inToolGroup) private var grouped
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduced
  @LocalState private var hovering = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .pressResponse(configuration.isPressed, scale: grouped ? 0.90 : 0.96)
      .contentShape(Capsule())
      .background(
        Color.primary.opacity(
          configuration.isPressed ? 0.13 : hovering && enabled && !grouped ? 0.07 : 0),
        in: Capsule()
      )
      .animation(Motion.feedback.animation(reduced: reduced), value: hovering)
      .opacity(enabled ? 1 : 0.55)
      .onHover { if !grouped { hovering = $0 } }
  }
}

struct ToolGroup<Content: View>: View {
  @ViewBuilder let content: Content
  @LocalState private var hover: CGFloat = 0
  @LocalState private var inside = false
  @LocalState private var width: CGFloat = 0

  var body: some View {
    // Tool groups contain equally sized controlIcon slots. The pointer crosses
    // their gaps without losing the highlight or invoking adjacent commands.
    let step = ControlMetrics.height + 2
    let count = max(1, Int(((width - 4) / step).rounded()))
    let track = LiquidTrack(count: count, width: width, inset: 2)
    HStack(spacing: 2) { content }.padding(.horizontal, 3)
      .environment(\.inToolGroup, true)
      .onGeometryChange(for: CGFloat.self) {
        $0.size.width
      } action: {
        width = $0
      }
      .background(alignment: .leading) {
        LiquidHighlight(track: track, position: hover, visible: inside)
          .allowsHitTesting(false).accessibilityHidden(true)
      }
      .contentShape(Capsule())
      .controlSurface()
      .onContinuousHover { phase in
        switch phase {
        case .active(let point):
          let next = track.position(at: point.x).rounded()
          if next != hover { hover = next }
          if !inside { inside = true }
        case .ended: inside = false
        }
      }
  }
}

struct IconAction: View {
  @Environment(\.accessibilityReduceMotion) private var reduced
  let symbol: String
  let title: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol).controlIcon()
        .contentTransition(reduced ? .identity : .symbolEffect(.replace))
        .animation(Motion.selection.animation(reduced: reduced), value: symbol)
    }.buttonStyle(ToolActionStyle()).help(title).accessibilityLabel(title)
  }
}

struct ToolMenu<Content: View>: View {
  let symbol: String
  let title: String
  @ViewBuilder let content: Content

  var body: some View {
    Menu {
      content
    } label: {
      Image(systemName: symbol).controlIcon()
    }.controlMenu(title)
  }
}

struct LabeledAction: View {
  @Environment(\.benchAccent) private var accent: Color
  let symbol: String
  let title: String
  var role: SurfaceRole = .neutral
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(title, systemImage: symbol)
        .font(ControlMetrics.label).foregroundStyle(role == .accent ? accent : Color.secondary)
        .padding(.horizontal, 10).frame(height: ControlMetrics.height)
    }.buttonStyle(ToolActionStyle()).controlSurface(role)
  }
}

/// One search field for the vocabulary list and article directory. Each manages
/// its own escape and clear actions so keyboard navigation stays local.
struct SearchControl: View {
  let prompt: String
  @Binding var query: String
  var focused: FocusState<Bool>.Binding
  var alwaysShowClear = false
  var targetWidth: CGFloat?
  let clear: () -> Void
  let close: () -> Void

  private var input: some View {
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField(prompt, text: $query).textFieldStyle(.plain)
        .focused(focused)
        .task {
          // Wait for the newly inserted field to join the window's responder chain.
          await Task.yield()
          guard !Task.isCancelled else { return }
          focused.wrappedValue = true
        }
        .onExitCommand(perform: close)
    }
  }

  var body: some View {
    HStack(spacing: 6) {
      if let width = targetWidth {
        // Pin the editor to the leading edge while the clear button follows
        // the trailing divider. Only the glass needs the intermediate width.
        PaneMotion(reading: false, destination: -width) { input }
      } else {
        input
      }
      if alwaysShowClear || !query.isEmpty {
        Button(action: clear) {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }.buttonStyle(.plain).accessibilityLabel(L("清除搜索", "Clear search"))
      }
    }
    .padding(.horizontal, 10)
    .frame(width: targetWidth, height: ControlMetrics.height)
    .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
    .controlSurface(interactive: false)
  }
}
