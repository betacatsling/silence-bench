import SwiftUI

/// Keep the quotation in the text layer. Only its navigation action varies by context.
struct Passage<Actions: View>: View {
  @Environment(\.benchAccent) private var accent: Color
  let source: String
  let example: String
  let translation: String
  var compact = false
  @Environment(\.passageMotion) private var motion
  private var actionOffset: CGFloat { motion?.offset ?? 0 }
  private var caption: PassageCaption {
    PassageCaption(visibility: motion?.visible == false ? 0 : 1)
  }
  @ViewBuilder let actions: Actions

  private var framed: Bool { !compact && !example.isEmpty }

  var body: some View {
    HStack(alignment: .top, spacing: compact ? 8 : 11) {
      if !example.isEmpty {
        Image(systemName: "quote.opening")
          .font(.system(size: compact ? 18 : 23, weight: .medium, design: .serif))
          .foregroundStyle(accent.opacity(0.48)).padding(.top, 3).accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: compact ? 7 : 9) {
        if !example.isEmpty {
          let sentence = ExampleSentence(text: example)
          Group {
            if let motion {
              sentence.textRenderer(PassageLines(visibility: motion.visible ? 1 : 0))
            } else {
              sentence
            }
          }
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
            .modifier(caption)
        }
        if !example.isEmpty { attribution.modifier(caption) }
      }
    }
    .textSelection(.enabled)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, framed ? 14 : 0)
    .background {
      if framed && motion == nil {
        // Borrow the page margins so the quotation keeps its original line breaks.
        PassageGlass().padding(.horizontal, -16).allowsHitTesting(false)
      }
    }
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
      if !example.isEmpty {
        Pronunciation(text: example, sentence: true).offset(x: actionOffset)
      }
      Group(subviews: actions) { links in
        if !links.isEmpty {
          if !example.isEmpty {
            Rectangle().fill(accent.opacity(0.23)).frame(width: 1, height: 12)
          }
          HStack(spacing: 6) { links }.fixedSize()
        }
      }.buttonStyle(.plain).foregroundStyle(accent).offset(x: actionOffset)
    }.font(.system(size: 13, weight: .medium))
  }
}

struct PassageGlass: View {
  @Environment(\.benchGlass) private var glass
  @Environment(\.benchTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
    if #available(macOS 26, *), glass.level > 0, contrast != .increased {
      let dark = scheme == .dark
      let sheen = Color.white.opacity((dark ? 0.20 : 0.75) * glass.backingOpacity)
      Color.clear.glassEffect(.clear, in: shape)
        .opacity(0.65)
        .overlay {
          shape.fill(
            LinearGradient(
              colors: [sheen, sheen.opacity(0.35)], startPoint: .topLeading,
              endPoint: .bottomTrailing))
          shape.strokeBorder(
            LinearGradient(
              colors: [
                .white.opacity(dark ? 0.42 : 0.90), .white.opacity(0.10),
                .white.opacity(dark ? 0.22 : 0.62),
              ],
              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .shadow(color: .black.opacity(dark ? 0.15 : 0.09), radius: 8, y: 3)
    } else {
      shape.fill(theme.paper(scheme))
        .strokeBorder(Color.primary.opacity(contrast == .increased ? 0.45 : 0.14), lineWidth: 1)
    }
  }
}

struct PassageReadLabel: View {
  var body: some View {
    Label(L("原文", "Read"), systemImage: "text.viewfinder").labelStyle(.iconOnly)
      .frame(width: 24, height: 24).contentShape(Rectangle())
  }
}
