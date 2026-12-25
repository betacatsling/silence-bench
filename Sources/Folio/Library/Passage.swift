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
    HStack(alignment: .top, spacing: compact ? 8 : 11) {
      if !example.isEmpty {
        Image(systemName: "quote.opening")
          .font(.system(size: compact ? 18 : 23, weight: .medium, design: .serif))
          .foregroundStyle(accent.opacity(0.48)).padding(.top, 3).accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: compact ? 7 : 9) {
        if !example.isEmpty {
          ExampleSentence(text: example)
            .font(.system(size: compact ? 18 : 23, design: .serif))
            .lineSpacing(6).fixedSize(horizontal: false, vertical: true)
        } else {
          // With no quotation, the source can be a heading such as “Translation”.
          attribution
        }
        if !translation.isEmpty {
          Text(translation).font(.system(size: compact ? 14 : 15.5))
            .foregroundStyle(.primary.opacity(0.73))
            .lineSpacing(5).fixedSize(horizontal: false, vertical: true)
        }
        if !example.isEmpty { attribution }
      }
    }
    .textSelection(.enabled)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var attribution: some View {
    HStack(spacing: 10) {
      if !source.isEmpty {
        if !example.isEmpty {
          Rectangle().fill(accent.opacity(0.45)).frame(width: compact ? 14 : 20, height: 1)
        }
        Text(source).font(.system(size: 12.5, weight: .medium))
          .foregroundStyle(.primary.opacity(0.60)).lineSpacing(3)
          .fixedSize(horizontal: false, vertical: true).help(source)
      }
      Spacer(minLength: 0)
      if !example.isEmpty { Pronunciation(text: example, sentence: true) }
      Group(subviews: actions) { links in
        if !links.isEmpty {
          if !example.isEmpty {
            Rectangle().fill(accent.opacity(0.23)).frame(width: 1, height: 12)
          }
          HStack(spacing: 6) { links }.fixedSize()
        }
      }.buttonStyle(.plain).foregroundStyle(accent)
    }.font(.system(size: 13, weight: .medium))
  }
}

struct PassageReadLabel: View {
  var body: some View {
    Label(L("原文", "Read"), systemImage: "text.viewfinder").labelStyle(.iconOnly)
      .frame(width: 24, height: 24).contentShape(Rectangle())
  }
}
