import SwiftUI

struct SidebarSettings: View {
  @EnvironmentObject private var updates: UpdateController
  @EnvironmentObject private var store: Store
  @Environment(\.benchTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @LocalState private var hovering = false
  @LocalState private var showingResult = false

  var body: some View {
    let phase = updates.phase
    HStack(spacing: 6) {
      SettingsLink { Label(L("设置", "Settings"), systemImage: "gearshape") }
      Spacer(minLength: 0)
      if !phase.needsRow {
        Button(action: updates.perform) {
          Group {
            if phase == .checking {
              ProgressView().controlSize(.small)
            } else if phase.needsRetry {
              Label(phase.title, systemImage: "exclamationmark.circle")
                .font(.caption).lineLimit(1)
            } else if showingResult && phase == .current {
              Label(phase.title, systemImage: "checkmark").font(.caption).lineLimit(1)
            } else {
              Image(systemName: "arrow.triangle.2.circlepath").font(
                .system(size: 12, weight: .medium))
            }
          }
          .frame(minWidth: 22, minHeight: 20).contentShape(Rectangle())
        }
        .labelStyle(.automatic).buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(phase == .idle ? "\(phase.title) · \(updates.help)" : updates.help)
        .accessibilityIdentifier("folio.update")
        .accessibilityLabel(
          phase == .current && !showingResult ? UpdateController.Phase.idle.title : phase.menuTitle
        )
        .disabled(phase.busy)
        .opacity(hovering || phase.busy || showingResult || phase.needsRetry ? 1 : 0)
        .allowsHitTesting(hovering || showingResult || phase.needsRetry)
      }
    }
    .frame(minHeight: 20).contentShape(Rectangle())
    .onHover { hovering = $0 }
    .animation(Motion.feedback.animation(reduced: reduceMotion), value: hovering)
    .task(id: phase) {
      showingResult = phase == .current
      guard showingResult else { return }
      do { try await Task.sleep(for: .seconds(3)) } catch { return }
      withAnimation(Motion.feedback.animation(reduced: reduceMotion)) { showingResult = false }
    }
    if phase.needsRow {
      Button(action: updates.perform) {
        HStack(spacing: 8) {
          if phase.busy {
            ProgressView().controlSize(.small).frame(width: 16)
          } else {
            Image(systemName: "arrow.down.circle.fill")
          }
          Text(phase.title).lineLimit(1).monospacedDigit()
          Spacer(minLength: 0)
          if phase.actionable { Image(systemName: "arrow.right").font(.caption.bold()) }
        }
        .foregroundStyle(phase.actionable ? Color.white : Color.secondary)
        .fontWeight(phase.actionable ? .semibold : .regular)
        .padding(.horizontal, 8).frame(height: 32)
        .background(
          phase.actionable ? theme.button : Color.clear,
          in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help(updates.help).accessibilityIdentifier("folio.update")
      .disabled(phase.busy || !store.canRestart)
    }
  }
}
