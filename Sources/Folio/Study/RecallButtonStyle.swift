import SwiftUI

struct RecallButtonStyle: PrimitiveButtonStyle {
  let remembered: Bool

  func makeBody(configuration: Configuration) -> some View {
    let button = Button(role: configuration.role, action: configuration.trigger) {
      HStack(spacing: 6) {
        Image(systemName: remembered ? "checkmark.circle" : "questionmark.circle")
          .font(.system(size: 16, weight: .medium, design: .rounded))
          .frame(width: 17, height: 20)
          .accessibilityHidden(true)
        configuration.label.font(.system(size: 15, weight: .medium))
      }
      .fixedSize()
      .frame(minWidth: 61, minHeight: 26)
    }
    Group {
      if #available(macOS 26.0, *) {
        if remembered {
          button.buttonStyle(.glassProminent).tint(launchTint)
        } else {
          button.buttonStyle(.glass).tint(nil as Color?).foregroundStyle(.primary.opacity(0.84))
        }
      } else if remembered {
        button.buttonStyle(.borderedProminent).tint(launchTint)
      } else {
        button.buttonStyle(.bordered)
      }
    }
    .buttonBorderShape(.capsule)
    .controlSize(.extraLarge)
  }
}
