import SwiftUI

let launchTint = Color(red: 0.01, green: 0.45, blue: 0.44)

struct ActionStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  var prominent = true
  var compact = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .padding(.horizontal, compact ? 14 : 0)
      .frame(minHeight: compact ? 30 : nil)
      .foregroundStyle(prominent ? Color.white : Color.primary)
      .contentShape(Capsule())
      .controlSurface(prominent ? .primary : .neutral)
      .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.84 : 1)
  }
}
