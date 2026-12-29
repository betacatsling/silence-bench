import SwiftUI

extension EnvironmentValues {
  @Entry var changingWord = false
  @Entry var tracksWordSelection = false
}

/// Own the scroll proxy and dictionary anchors together. Reset the lookup when a
/// headword changes, but keep its containing editor alive while a note is saved.
struct WordDetail<Content: View>: View {
  enum Layout { case standard, inspector }

  @Environment(\.changingWord) private var changing
  @Environment(\.wordColumns) private var columns
  let word: String
  var entryID: UUID?
  var layout: Layout = .standard
  var showsHeadword = true
  @ViewBuilder let content: Content

  private var measure: CGFloat? {
    layout == .inspector ? columns?.definition : columns?.detail
  }

  var body: some View {
    let entrance =
      changing
      ? WordEntrance(id: entryID, word: word, inspector: layout == .inspector) : nil
    TextColumn(entrance: entrance) {
      document
        // Reset scroll, editor and lookup together without rebuilding the
        // outer AppKit host and its column measurement on every key press.
        .id(entryID)
        .scrollClipDisabled(layout == .inspector)
        .clipShape(WordViewport(extraWidth: columns?.detail ?? 0))
    }
    .environment(\.textColumnWidth, measure)
  }

  private var document: some View {
    let padding = layout == .inspector ? ColumnLayout.inspectorPadding : ColumnLayout.detailPadding
    let contentWidth = max(0, min(680, (measure ?? 756) - 2 * padding))
    return ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          content
          Divider()
          ReferencePane(
            word: word, scroll: proxy, showsHeadword: showsHeadword,
            usesPreview: layout == .standard
          ).id(word)
        }
        .frame(maxWidth: contentWidth, alignment: .topLeading)
        .padding(.horizontal, padding)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .top)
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
  @Environment(\.benchAccent) private var accent
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.tracksWordSelection) private var tracksSelection
  let word: String
  let selected: Bool
  var lines = 1
  @ViewBuilder let badges: Badges
  @ViewBuilder let subtitle: Subtitle

  private var ink: Color {
    if contrast == .increased { return .primary }
    return selected ? accent : Color(nsColor: .labelColor)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(word).font(.system(size: 15, weight: selected ? .semibold : .medium))
          .lineLimit(lines)
          .foregroundStyle(ink)
          .animation(Motion.feedback.animation(reduced: reduced), value: selected)
        Spacer()
        badges
      }
      subtitle.lineLimit(1).font(.system(size: 12))
        .foregroundStyle(
          contrast == .increased ? Color.secondary : Color(nsColor: .secondaryLabelColor))
    }
    .padding(.vertical, 7)
    .background {
      if contrast != .increased {
        // AppKit highlights on mouse-down, before the selection binding changes.
        // Prepare every visible row, but draw glass only on the selected one.
        WordSelectionBackground().allowsHitTesting(false)
        if selected && !tracksSelection {
          WordSelectionSurface().padding(.horizontal, -7).allowsHitTesting(false)
        }
      }
    }
    .anchorPreference(key: WordSelectionBounds.self, value: .bounds) { selected ? $0 : nil }
    .listRowSeparator(.hidden)
  }
}

private struct WordSelectionBounds: PreferenceKey {
  static let defaultValue: Anchor<CGRect>? = nil
  static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
    value = value ?? nextValue()
  }
}

/// Resolve the selected row in the list's own coordinates. Scroll and
/// resize follow the row directly. Only a new selection moves the glass.
struct WordSelectionTrack<ID: Equatable>: ViewModifier {
  @Environment(\.colorSchemeContrast) private var contrast
  let selection: ID

  func body(content: Content) -> some View {
    content.environment(\.tracksWordSelection, true)
      .backgroundPreferenceValue(WordSelectionBounds.self) { anchor in
        GeometryReader { geo in
          if let anchor, contrast != .increased {
            let rect = geo[anchor].insetBy(dx: -7, dy: 0)
            MovingSelection(selection: selection, rect: rect)
          }
        }
        .clipped().allowsHitTesting(false).accessibilityHidden(true)
      }
  }
}

/// Keep the live glass at the row's final bounds. Scrolling moves those
/// bounds directly, independently of any remaining selection displacement.
private struct MovingSelection<ID: Equatable>: NSViewRepresentable {
  let selection: ID
  let rect: CGRect
  @Environment(\.colorScheme) private var scheme
  typealias Root = PaneMotion<WordSelectionSurface>.Root

  func makeNSView(context: Context) -> Host {
    Host(root: Root(content: WordSelectionSurface(), values: context.environment))
  }

  func updateNSView(_ host: Host, context: Context) {
    var values = context.environment
    values.colorScheme = scheme
    host.glass.rootView = Root(content: WordSelectionSurface(), values: values)
    host.move(selection, rect: rect, reduced: values.accessibilityReduceMotion)
  }

  final class Host: NSView {
    let glass: NSHostingView<Root>
    private var last: ID?
    override var isFlipped: Bool { true }

    init(root: Root) {
      glass = NSHostingView(rootView: root)
      super.init(frame: .zero)
      wantsLayer = true
      glass.sizingOptions = []
      glass.safeAreaRegions = []
      addSubview(glass)
    }

    required init?(coder: NSCoder) { nil }

    func move(_ id: ID, rect: CGRect, reduced: Bool) {
      let key = "bench.selection"
      let previous = glass.frame
      let switched = last != nil && last != id
      last = id
      let inFlight = switched && glass.layer?.animation(forKey: key) != nil
      let current = inFlight ? glass.layer?.presentation()?.frame ?? previous : previous
      glass.frame = rect
      guard !reduced else {
        glass.layer?.removeAnimation(forKey: key)
        return
      }
      guard switched, let layer = glass.layer, let screen = window?.screen, rect.height > 0 else {
        return
      }
      let transforms = Motion.disclosure.samples.map { t in
        var transform = CATransform3DIdentity
        transform.m22 = 1 + (current.height / rect.height - 1) * (1 - t)
        let shift = (current.height - rect.height) * layer.anchorPoint.y
        transform.m42 = (current.minY - rect.minY + shift) * (1 - t)
        return NSValue(caTransform3D: transform)
      }
      layer.add(
        Motion.disclosure.group([Motion.track("transform", transforms)], on: screen), forKey: key)
    }
  }
}

private struct WordSelectionSurface: View {
  @Environment(\.benchAccent) private var accent
  @Environment(\.benchGlass) private var glass
  @Environment(\.colorScheme) private var scheme

  @ViewBuilder var body: some View {
    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    if #available(macOS 26.0, *), glass.level > 0 {
      // Blend only the glass layer, leaving the lettering and badges at full contrast.
      let shine = Color.white.opacity(scheme == .dark ? 0.09 : 0.33)
      shape.fill(Color.clear)
        .glassEffect(.clear, in: shape)
        .opacity(0.43 + 0.35 * glass.backingOpacity)
        .overlay {
          shape.fill(accent.opacity(0.13))
          shape.fill(LinearGradient(colors: [shine, .clear], startPoint: .top, endPoint: .bottom))
          shape.strokeBorder(
            LinearGradient(
              colors: [.white.opacity(0.56), .clear, .white.opacity(0.2)],
              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
        }
    } else {
      shape.fill(accent.opacity(0.11))
    }
  }
}

/// Keep the table's selection, keyboard navigation and accessibility. Only
/// disable native painting while this row uses the custom selection style.
private struct WordSelectionBackground: NSViewRepresentable {
  func makeNSView(context: Context) -> Host { Host() }
  func updateNSView(_ view: Host, context: Context) { view.attach() }
  static func dismantleNSView(_ view: Host, coordinator: ()) { view.detach() }

  final class Host: NSView {
    private weak var row: NSTableRowView?
    private var previous = NSTableView.SelectionHighlightStyle.regular

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if window == nil { detach() } else { attach() }
    }

    func attach() {
      var ancestor = superview
      while let parent = ancestor {
        if let target = parent as? NSTableRowView {
          if row !== target {
            detach()
            row = target
            previous = target.selectionHighlightStyle
          }
          if target.selectionHighlightStyle != .none { target.selectionHighlightStyle = .none }
          return
        }
        ancestor = parent.superview
      }
    }

    func detach() {
      row?.selectionHighlightStyle = previous
      row = nil
    }
  }
}

/// The inspector is already narrow when the quote starts to shrink.
/// Clip vertical scrolling, but leave space for the outgoing line on the right.
private struct WordViewport: Shape {
  let extraWidth: CGFloat

  func path(in rect: CGRect) -> Path {
    Path(
      CGRect(origin: rect.origin, size: CGSize(width: rect.width + extraWidth, height: rect.height))
    )
  }
}
