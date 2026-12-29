import SwiftUI

struct RecallButtonStyle: PrimitiveButtonStyle {
  let remembered: Bool

  func makeBody(configuration: Configuration) -> some View {
    Button(role: configuration.role, action: configuration.trigger) {
      RecallLabel(remembered: remembered) { configuration.label }
    }
    .buttonStyle(ActionStyle(prominent: remembered))
  }
}

struct RecallLabel<Title: View>: View {
  let remembered: Bool
  @ViewBuilder let title: Title

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: remembered ? "checkmark.circle" : "questionmark.circle")
        .font(.system(size: 16, weight: .medium, design: .rounded))
        .frame(width: 17, height: 20)
        .accessibilityHidden(true)
      title.font(.system(size: 15, weight: .medium))
    }
    .fixedSize()
    .frame(minWidth: 72, minHeight: 46)
    .padding(.horizontal, 22)
  }
}
