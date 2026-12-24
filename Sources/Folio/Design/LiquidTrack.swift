import SwiftUI

/// Position is measured in segments, not points. The leading edge pulls ahead
/// halfway between two buttons. Both edges settle inside the group's capsule.
struct LiquidTrack {
  let count: Int
  let width: CGFloat
  let inset: CGFloat

  var stride: CGFloat { max(0, width - 2 * inset) / CGFloat(max(1, count)) }

  func position(at x: CGFloat) -> CGFloat {
    guard stride > 0 else { return 0 }
    return min(CGFloat(max(0, count - 1)), max(0, (x - inset) / stride - 0.5))
  }

  func bounds(at position: CGFloat) -> ClosedRange<CGFloat> {
    let index = min(CGFloat(max(0, count - 1)), max(0, position))
    let left = inset + index * stride
    let extensionWidth = stride * 0.20 * pow(sin(.pi * index), 2)
    return max(
      inset, left - extensionWidth)...min(max(inset, width - inset), left + stride + extensionWidth)
  }
}

/// One native glass surface per tool group. Its moving highlight lives under
/// the labels, so the menu, buttons and accessibility hit regions never move.
struct LiquidHighlight: View, Animatable {
  let track: LiquidTrack
  nonisolated var position: CGFloat
  var selected = false
  nonisolated var animatableData: CGFloat {
    get { position }
    set { position = newValue }
  }
  @Environment(\.benchGlass) private var glass
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    let bounds = track.bounds(at: position)
    let tint = selected ? accent : Color.primary
    let plain = glass.level == 0
    let dark = scheme == .dark
    Capsule()
      .fill(tint.opacity(selected ? (dark ? 0.23 : 0.16) : 0.10))
      .overlay {
        if !plain {
          Capsule().fill(
            .linearGradient(
              colors: [.white.opacity(dark ? 0.13 : 0.49), .clear, .white.opacity(0.10)],
              startPoint: .topLeading, endPoint: .bottomTrailing))
          Capsule().strokeBorder(.white.opacity(dark ? 0.20 : 0.65), lineWidth: 0.8)
        }
      }
      .overlay {
        if contrast == .increased { Capsule().strokeBorder(tint, lineWidth: 1) }
      }
      .shadow(color: .black.opacity(plain ? 0 : 0.12), radius: 1.5, y: 1)
      .frame(width: bounds.upperBound - bounds.lowerBound, height: ControlMetrics.height - 6)
      .offset(x: bounds.lowerBound)
      .allowsHitTesting(false).accessibilityHidden(true)
  }
}
