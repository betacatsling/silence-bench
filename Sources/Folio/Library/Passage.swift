import SwiftUI

/// Keep the quotation in the text layer. Only its navigation action varies by context.
struct Passage<Actions: View>: View {
  @Environment(\.benchAccent) private var accent: Color
  let source: String
  let example: String
  let translation: String
  var compact = false
  @ViewBuilder let actions: Actions

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        if !source.isEmpty {
          Text(source).lineLimit(2).foregroundStyle(.secondary).help(source)
        }
        Spacer(minLength: 0)
        actions.fixedSize().buttonStyle(.plain).foregroundStyle(accent)
      }.font(.system(size: 13, weight: .medium))
      if !example.isEmpty { SpokenExample(text: example, compact: compact) }
      if !translation.isEmpty {
        Text(translation).font(.system(size: compact ? 14 : 15)).foregroundStyle(.secondary)
          .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
      }
    }
    .textSelection(.enabled)
    .padding(.leading, 16).padding(.vertical, 2)
    .frame(maxWidth: .infinity, alignment: .leading)
    .overlay(alignment: .leading) {
      Capsule().fill(accent.opacity(0.54)).frame(width: 2.5).allowsHitTesting(false)
    }
  }
}
