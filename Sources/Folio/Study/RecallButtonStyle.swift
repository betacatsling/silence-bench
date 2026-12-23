import SwiftUI

struct RecallButtonStyle: ButtonStyle {
  let remembered: Bool
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @LocalState private var hovering = false

  func makeBody(configuration: Configuration) -> some View {
    let pressed = configuration.isPressed
    let tint = remembered ? accent : Color.primary
    let opacity = remembered ? 0.105 : 0.055
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    configuration.label
      .font(.system(size: 16, weight: .medium))
      .foregroundStyle(remembered && contrast != .increased ? accent : Color.primary)
      .frame(width: 146, height: 44)
      .background(tint.opacity(opacity + (pressed ? 0.10 : hovering ? 0.055 : 0)), in: shape)
      .overlay {
        if contrast == .increased { shape.strokeBorder(Color.primary.opacity(0.5)) }
      }
      .contentShape(shape)
      .onHover { hovering = $0 }
      .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: pressed)
  }
}
