import SwiftUI

struct RecallButtonStyle: PrimitiveButtonStyle {
  let remembered: Bool

  func makeBody(configuration: Configuration) -> some View {
    Button(role: configuration.role, action: configuration.trigger) {
      HStack(spacing: 6) {
        Image(systemName: remembered ? "checkmark.circle" : "questionmark.circle")
          .font(.system(size: 16, weight: .medium, design: .rounded))
          .frame(width: 17, height: 20)
          .accessibilityHidden(true)
        configuration.label.font(.system(size: 15, weight: .medium))
      }
      .fixedSize()
      .frame(minWidth: 72, minHeight: 46)
      .padding(.horizontal, 22)
    }
    .buttonStyle(ActionStyle(prominent: remembered))
  }
}
