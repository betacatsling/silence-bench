import SwiftUI

struct ReadingTabs: View {
  let reading: Bool
  let switchMode: () -> Void

  private func tab(_ title: String, active: Bool) -> some View {
    Button {
      if !active { switchMode() }
    } label: {
      Text(title).font(.system(size: 13, weight: active ? .semibold : .medium))
        .foregroundStyle(active ? accent : .secondary)
        .padding(.horizontal, 10).frame(height: ControlMetrics.height - 6)
        .background(active ? accent.opacity(0.11) : Color.clear, in: Capsule())
        .contentShape(Capsule())
    }.buttonStyle(ToolActionStyle()).accessibilityAddTraits(active ? .isSelected : [])
  }
  var body: some View {
    HStack(spacing: 0) {
      tab(L("阅读", "Read"), active: reading)
      tab(L("词汇", "Words"), active: !reading)
    }.padding(3).controlSurface(interactive: false).fixedSize()
  }
}
