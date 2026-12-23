import SwiftUI

let launchTint = Color(red: 0.01, green: 0.45, blue: 0.44)
struct PrimaryActionStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.foregroundStyle(.white)
      .background(launchTint, in: Capsule())
      .contentShape(Capsule())
      .shadow(color: launchTint.opacity(configuration.isPressed ? 0.05 : 0.17), radius: 8, y: 3)
      .scaleEffect(configuration.isPressed ? 0.975 : 1)
      .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.84 : 1)
  }
}
