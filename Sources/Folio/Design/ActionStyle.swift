import SwiftUI

struct ActionStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  var prominent = true
  var compact = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .padding(.horizontal, compact ? 14 : 0)
      .frame(minHeight: compact ? ControlMetrics.compactHeight : nil)
      .foregroundStyle(prominent ? Color.white : Color.primary)
      .contentShape(Capsule())
      .controlSurface(prominent ? .primary : .neutral)
      .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.84 : 1)
      .pressResponse(configuration.isPressed, scale: compact ? 0.96 : 0.975)
      .contentShape(Capsule())
  }
}

extension ButtonStyle where Self == ActionStyle {
  static var sheetPrimary: Self { ActionStyle(compact: true) }
  static var sheetSecondary: Self { ActionStyle(prominent: false, compact: true) }
}

/// Owns button order, sizing and keyboard equivalents for both footer and inline forms.
struct SheetActions: View {
  let confirmTitle: String
  var disabled = false
  var shortcut: KeyboardShortcut = .defaultAction
  let cancel: () -> Void
  let confirm: () -> Void

  var body: some View {
    HStack(spacing: 8) {
      Button(L("取消", "Cancel"), action: cancel)
        .keyboardShortcut(.cancelAction).buttonStyle(.sheetSecondary)
      Button(confirmTitle, action: confirm)
        .keyboardShortcut(shortcut).buttonStyle(.sheetPrimary).disabled(disabled)
    }
    .fixedSize()
    .glassGroup()
  }
}
