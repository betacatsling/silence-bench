import SwiftUI

let accent = Color(
  nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.30, green: 0.83, blue: 0.79, alpha: 1)
      : NSColor(srgbRed: 0.02, green: 0.42, blue: 0.43, alpha: 1)
  })

/// The slider changes the backing fill. SwiftUI owns the optics of each material.
struct GlassAppearance: Equatable, Sendable {
  static let defaultLevel = 0.6
  let level: Double

  init(_ value: Double, reduceTransparency: Bool = false) {
    let safe = value.isFinite ? min(1, max(0, value)) : Self.defaultLevel
    level = reduceTransparency ? 0 : safe
  }

  var backingOpacity: Double { 1 - level }
  var isClear: Bool { level >= 0.8 }
}

private enum GlassKey: EnvironmentKey {
  static let defaultValue = GlassAppearance(GlassAppearance.defaultLevel)
}

extension EnvironmentValues {
  var benchGlass: GlassAppearance {
    get { self[GlassKey.self] }
    set { self[GlassKey.self] = newValue }
  }
}

struct GlassTheme: ViewModifier {
  let level: Double
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  func body(content: Content) -> some View {
    content.environment(
      \.benchGlass, GlassAppearance(level, reduceTransparency: reduceTransparency))
  }
}

enum SurfaceRole {
  case neutral, accent, primary
}

private struct ControlSurface<S: InsettableShape>: ViewModifier {
  let role: SurfaceRole
  let shape: S
  let interactive: Bool
  @Environment(\.benchGlass) private var glass
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorSchemeContrast) private var contrast

  private var fill: Color {
    role == .primary ? launchTint : Color(nsColor: .controlBackgroundColor)
  }

  @available(macOS 26.0, *)
  private var material: Glass {
    guard glass.level > 0 else { return .identity }
    // Keep the white text on primary actions legible even at maximum transparency.
    let variant: Glass = glass.isClear && role != .primary ? .clear : .regular
    let tint: Color? =
      switch role {
      case .primary: launchTint
      case .accent: accent.opacity(0.08)
      case .neutral: nil
      }
    return variant.tint(tint).interactive(interactive && enabled && !reduceMotion)
  }

  func body(content: Content) -> some View {
    // Apply the fill to the surface only. The label, focus ring and hit target stay intact.
    let backed =
      content
      .background(role == .accent ? accent.opacity(0.08) : Color.clear, in: shape)
      .background(
        fill.opacity(role == .primary ? max(0.52, glass.backingOpacity) : glass.backingOpacity),
        in: shape)
    Group {
      if #available(macOS 26.0, *) {
        backed.glassEffect(material, in: shape)
      } else {
        backed.background {
          if glass.level > 0 { shape.fill(.regularMaterial) }
        }
      }
    }
    .overlay {
      let border = contrast == .increased ? 0.45 : 0.14 * glass.backingOpacity
      shape.strokeBorder(Color.primary.opacity(border), lineWidth: 1).allowsHitTesting(false)
    }
  }
}

extension View {
  func controlSurface(_ role: SurfaceRole = .neutral, interactive: Bool = true) -> some View {
    modifier(ControlSurface(role: role, shape: Capsule(), interactive: interactive))
  }

  func panelSurface(_ role: SurfaceRole = .neutral, radius: CGFloat = 16) -> some View {
    modifier(
      ControlSurface(
        role: role, shape: RoundedRectangle(cornerRadius: radius),
        interactive: false))
  }

  @ViewBuilder func glassGroup() -> some View {
    if #available(macOS 26.0, *) {
      // Separate hit targets always have separate outlines, even at full transparency.
      GlassEffectContainer(spacing: 0) { self }
    } else {
      self
    }
  }
}
