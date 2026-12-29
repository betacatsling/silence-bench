import SwiftUI

/// Both a mode switch and a line break move between two measured passages.
/// Keep the outgoing line lengths fixed while the other layer takes over.
struct PassageFrame: Equatable {
  let reading: Bool
  let width: CGFloat
}

struct PassageFrames {
  var first: PassageFrame
  var second: PassageFrame
  var showingSecond = false

  var visible: PassageFrame { showingSecond ? second : first }

  mutating func move(to next: PassageFrame, rewrapped: Bool = true) {
    guard visible != next else { return }
    if rewrapped || visible.reading != next.reading { showingSecond.toggle() }
    if showingSecond { second = next } else { first = next }
  }
}

private struct PassageMeasurement: Equatable {
  let frame: PassageFrame
  let height: CGFloat
  let breaks: [[Text.Layout.CharacterIndex]]
}

extension EnvironmentValues {
  @Entry var passageMotion: PassageMotion?
}

struct PassageTransition<Content: View>: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @LocalState private var frames: PassageFrames?
  @LocalState private var showingSecond = false
  let columns: ColumnLayout
  let reading: Bool
  let initial: Bool
  @ViewBuilder let content: (Bool) -> Content

  private func frame(_ lookup: Bool) -> PassageFrame {
    let width =
      lookup
      ? columns.definition - 2 * ColumnLayout.inspectorPadding
      : columns.detail - 2 * ColumnLayout.detailPadding
    return PassageFrame(reading: lookup, width: max(0, width))
  }

  var body: some View {
    let target = frame(reading)
    let pair = frames ?? PassageFrames(first: frame(initial), second: target)
    let switching = pair.first.reading != pair.second.reading
    // The same-mode case always follows the pointer, independent of which
    // text layer is fading in. Mode changes also interpolate the glass width.
    let width = frame(showingSecond ? pair.second.reading : pair.first.reading).width
    let animation =
      switching
      ? Motion.pane.animation(reduced: reduceMotion)?.delay(-1.0 / 60)
      : Motion.selection.animation(reduced: reduceMotion)
    PassageLayout(progress: showingSecond ? 1 : 0) {
      layer(pair.first, width: width, visible: !showingSecond)
      // A fresh word usually has a single layout. Build the outgoing and
      // incoming pair only when a real rewrap or a mode change occurs.
      if pair.first != pair.second || showingSecond {
        layer(pair.second, width: width, visible: showingSecond)
      }
    }
    .frame(width: width, alignment: .topLeading)
    .padding(.horizontal, 16)
    .clipped()
    .background { PassageGlass().allowsHitTesting(false) }
    .padding(.horizontal, -16)
    .animation(animation, value: showingSecond)
    .frame(width: target.width.rounded(.down), alignment: .topLeading)
    // Install the next line layout before starting the fade. Otherwise SwiftUI
    // also interpolates the hidden layer's old width and wraps it mid-slide.
    .onChange(of: pair.showingSecond, initial: true) { showingSecond = pair.showingSecond }
    .background(alignment: .topLeading) {
      // Prefer actual line starts over a width threshold. A word can move
      // to the next line even when the number of lines stays the same.
      content(reading)
        .environment(\.passageMotion, PassageMotion(offset: 0, visible: true))
        .frame(width: target.width)
        .fixedSize(horizontal: false, vertical: true)
        .backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
          let breaks = layouts.map { text in
            text.layout.dropFirst().compactMap { $0.first?.characterIndices.first }
          }
          Color.clear.onGeometryChange(for: PassageMeasurement.self) { [reading] geometry in
            PassageMeasurement(
              frame: PassageFrame(reading: reading, width: geometry.size.width),
              height: geometry.size.height, breaks: breaks)
          } action: { old, new in
            // Take the width and the line breaks from the same layout pass.
            // A drag with unchanged breaks updates only the active layer.
            var updated = frames ?? pair
            updated.move(
              to: new.frame, rewrapped: old.breaks != new.breaks || old.height != new.height)
            frames = updated
          }
        }
        .hidden().allowsHitTesting(false).accessibilityHidden(true)
    }
  }

  private func layer(_ frame: PassageFrame, width: CGFloat, visible: Bool) -> some View {
    content(frame.reading)
      .environment(\.passageMotion, PassageMotion(offset: width - frame.width, visible: visible))
      .frame(width: frame.width)
      .opacity(visible ? 1 : 0)
      .allowsHitTesting(visible).accessibilityHidden(!visible)
  }
}

struct PassageLayout: Layout {
  var progress: CGFloat

  nonisolated var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    if subviews.count == 1 || progress == 0 { return subviews[0].sizeThatFits(.unspecified) }
    if progress == 1 { return subviews[1].sizeThatFits(.unspecified) }
    let start = subviews[0].sizeThatFits(.unspecified)
    let end = subviews[1].sizeThatFits(.unspecified)
    return CGSize(
      width: start.width + (end.width - start.width) * progress,
      height: start.height + (end.height - start.height) * progress)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for view in subviews {
      view.place(at: bounds.origin, anchor: .topLeading, proposal: .unspecified)
    }
  }
}

struct PassageMotion {
  let offset: CGFloat
  let visible: Bool

  // Below the first baseline the two layouts can show entirely different
  // words. Only the dominant layout draws there, in either direction.
  static func lowerOpacity(_ visibility: Double, line: Int = 1) -> Double {
    let delay = Double(min(3, max(0, line - 1))) * 0.045
    return Motion.progress(visibility, from: 0.5 + delay, to: 0.86 + delay)
  }
}

/// Give the second English line room before fading the translation back in.
struct PassageCaption: ViewModifier, Animatable {
  var visibility: Double

  nonisolated var animatableData: Double {
    get { visibility }
    set { visibility = newValue }
  }

  func body(content: Content) -> some View {
    let t = PassageMotion.lowerOpacity(visibility, line: 3)
    content.opacity(t).offset(y: (1 - t) * 7)
  }
}

/// Keep the first baseline fixed. Wrapped lines rise slightly into place as
/// the space below the first line changes hands with the translation.
struct PassageLines: TextRenderer {
  var visibility: Double

  var animatableData: Double {
    get { visibility }
    set { visibility = newValue }
  }

  func draw(layout: Text.Layout, in context: inout GraphicsContext) {
    for (index, line) in layout.enumerated() {
      var ink = context
      if index > 0 {
        let t = PassageMotion.lowerOpacity(visibility, line: index)
        ink.opacity *= t
        ink.translateBy(x: 0, y: (1 - t) * 6)
      }
      ink.draw(line)
    }
  }
}
