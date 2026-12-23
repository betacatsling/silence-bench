import SwiftUI

struct UpdateButton: View {
  @EnvironmentObject private var updates: UpdateController
  @EnvironmentObject private var store: Store
  @LocalState private var hovering = false

  private var symbol: String {
    switch updates.phase {
    case .current: "checkmark.circle"
    case .available, .ready: "arrow.down.circle.fill"
    case .failed: "exclamationmark.arrow.circlepath"
    default: "arrow.triangle.2.circlepath"
    }
  }
  var body: some View {
    let phase = updates.phase
    Button(action: updates.perform) {
      HStack(spacing: 8) {
        if phase.busy {
          ProgressView().controlSize(.small).frame(width: 16)
        } else {
          Image(systemName: symbol).frame(width: 16)
        }
        Text(phase.title).lineLimit(1).monospacedDigit()
        Spacer(minLength: 0)
        if phase == .idle {
          Text(UpdateController.version).font(.caption).foregroundStyle(.secondary)
        } else if phase.actionable {
          Image(systemName: "arrow.right").font(.caption.bold())
        }
      }
      .foregroundStyle(phase.actionable ? Color.white : Color.primary)
      .fontWeight(phase.actionable ? .semibold : .regular)
      .padding(.horizontal, 8).frame(height: 32)
      .background(
        phase.actionable ? launchTint : Color.primary.opacity(hovering ? 0.06 : 0),
        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
      )
      .contentShape(Rectangle())
    }
    .padding(.horizontal, -8).buttonStyle(.plain)
    .help(updates.help).accessibilityIdentifier("folio.update")
    .onHover { hovering = $0 }
    .disabled(phase.busy || (phase.actionable && !store.canRestart))
  }
}
