import SwiftUI

/// Own the scroll proxy and dictionary anchors together. Reset the lookup when a
/// headword changes, but keep its containing editor alive while a note is saved.
struct WordDetail<Content: View>: View {
  enum Layout { case standard, inspector }

  @Environment(\.wordColumns) private var columns
  @Environment(\.wordTextOffset) private var offset
  let word: String
  var layout: Layout = .standard
  var showsHeadword = true
  @ViewBuilder let content: Content

  private var measure: CGFloat? {
    layout == .inspector ? columns?.definition : columns?.detail
  }

  var body: some View {
    TextColumn {
      document
    }
    .environment(\.textColumnWidth, measure)
    .offset(x: offset)
  }

  private var document: some View {
    let padding = layout == .inspector ? ColumnLayout.inspectorPadding : ColumnLayout.detailPadding
    let contentWidth = max(0, min(680, (measure ?? 756) - 2 * padding))
    return ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          content
          Divider()
          ReferencePane(word: word, scroll: proxy, showsHeadword: showsHeadword).id(word)
        }
        .frame(maxWidth: contentWidth, alignment: .leading)
        .padding(.horizontal, padding)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
      }
    }
  }
}

struct Headword: View {
  enum Size: CGFloat {
    case reference = 32
    case compact = 38
    case standard = 42
    case study = 66

    var minimumScale: CGFloat {
      switch self {
      case .standard: 1  // Wrap the same entry at its natural size in both columns.
      case .study: 0.55
      case .compact, .reference: 0.7
      }
    }
  }

  let word: String
  let size: Size

  init(_ word: String, size: Size = .standard) {
    self.word = word
    self.size = size
  }

  var body: some View {
    Text(word)
      .font(
        .system(size: size.rawValue, weight: size == .reference ? .bold : .semibold, design: .serif)
      )
      .minimumScaleFactor(size.minimumScale)
      .fixedSize(horizontal: false, vertical: true)
      .textSelection(.enabled)
      .accessibilityAddTraits(.isHeader)
  }
}

/// Keep both accents and all five rating buttons available at narrow widths.
struct RatedHeadword: View {
  let word: String
  let size: Headword.Size
  var showsPronunciation = true

  @ViewBuilder private var pronunciation: some View {
    if showsPronunciation { Pronunciation(text: word).fixedSize() }
  }

  private var rating: some View { PersonalStars(word: word).fixedSize() }

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) {
        Headword(word, size: size).fixedSize()
        pronunciation
        Spacer(minLength: 0)
        rating
      }
      VStack(alignment: .leading, spacing: 7) {
        Headword(word, size: size)
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 10) {
            pronunciation
            Spacer(minLength: 0)
            rating
          }
          VStack(alignment: .leading, spacing: 5) {
            pronunciation
            rating
          }
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

struct PronunciationRow: View {
  let word: String
  let ipa: String
  enum Size: CGFloat {
    case standard = 17
    case study = 21
  }
  var size: Size = .standard

  var body: some View {
    HStack(spacing: 12) {
      if !ipa.isEmpty {
        Text(ipa).font(.system(size: size.rawValue)).foregroundStyle(.secondary)
          .minimumScaleFactor(size == .study ? 0.75 : 1)
      }
      Pronunciation(text: word)
    }
  }
}

struct WordListRow<Badges: View, Subtitle: View>: View {
  let word: String
  var lines = 1
  @ViewBuilder let badges: Badges
  @ViewBuilder let subtitle: Subtitle

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(word).font(.system(size: 15, weight: .medium)).lineLimit(lines)
        Spacer()
        badges
      }
      subtitle.foregroundStyle(.secondary).lineLimit(1).font(.system(size: 12))
    }
    .padding(.vertical, 7).listRowSeparator(.hidden)
  }
}
