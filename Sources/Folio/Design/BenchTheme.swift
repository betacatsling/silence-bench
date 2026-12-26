import SwiftUI

enum BenchTheme: String, CaseIterable, Sendable {
  case classic, ember, lily, rosefall, crayon

  static let illustratedThemes = allCases.filter { $0 != .classic }

  static func loadIllustrations(in folder: URL, resources: URL?) -> [Self: NSImage] {
    var images = [Self: NSImage]()
    // Keep existing user artwork, falling back to the bundle for each missing or invalid file.
    let roots = [folder, resources].compactMap { $0 }
    for theme in illustratedThemes {
      let path = "Themes/\(theme.rawValue.capitalized).png"
      for root in roots {
        if let image = NSImage(contentsOf: root.appending(path: path)), image.isValid {
          images[theme] = image
          break
        }
      }
    }
    return images
  }

  static let defaultStrength = 0.55

  var title: String {
    switch self {
    case .classic: L("原色", "Classic")
    case .ember: L("白绸余烬", "Ivory & Ember")
    case .lily: L("百合双影", "Twin Lilies")
    case .rosefall: L("绯红花海", "Rosefall")
    case .crayon: L("蜡笔午后", "Crayon")
    }
  }

  // Text accents have separate day and night inks. Primary buttons always carry white type.
  private var colors: (paper: Int, night: Int, ink: Int, bright: Int, button: Int) {
    switch self {
    case .classic: (0xffffff, 0x1e1e1e, 0x056b6e, 0x4dd4c9, 0x037370)
    case .ember: (0xfffaf4, 0x291f1c, 0x8c3a20, 0xffb797, 0x914026)
    case .lily: (0xfffcf4, 0x262124, 0x783955, 0xf2b9cd, 0x803e58)
    case .rosefall: (0xfff7f8, 0x291823, 0xac163e, 0xff99ad, 0xb71944)
    case .crayon: (0xf7f9ff, 0x202336, 0x4a5598, 0xbcc8ff, 0x515f9e)
    }
  }

  func paper(_ scheme: ColorScheme, list: Bool = false) -> Color {
    if self == .classic {
      return Color(nsColor: list ? .windowBackgroundColor : .textBackgroundColor)
    }
    return Color(rgb: scheme == .dark ? colors.night : colors.paper)
  }

  func ink(_ scheme: ColorScheme) -> Color {
    Color(rgb: scheme == .dark ? colors.bright : colors.ink)
  }

  var button: Color { Color(rgb: colors.button) }
}

extension Color {
  fileprivate init(rgb: Int) {
    self.init(
      red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
}

extension EnvironmentValues {
  @Entry var benchTheme = BenchTheme.classic
  @Entry var backgroundStrength = BenchTheme.defaultStrength
  @Entry var fitBackground = false
  @Entry var customBackdrop: NSImage?
  @Entry var themeIllustrations: [BenchTheme: NSImage] = [:]
  var paperImage: NSImage? { customBackdrop ?? themeIllustrations[benchTheme] }
  var fullWindowIllustration: Bool {
    benchTheme == .rosefall && customBackdrop == nil && backgroundStrength > 0
      && colorSchemeContrast != .increased && paperImage != nil
  }
  var bookTint: Color { benchTheme == .classic ? .teal : benchAccent }
  var benchAccent: Color { benchTheme.ink(colorScheme) }
}

struct ThemeTint: ViewModifier {
  let theme: BenchTheme
  @Environment(\.colorScheme) private var scheme

  func body(content: Content) -> some View {
    content.tint(theme == .classic ? nil : theme.ink(scheme))
  }
}

/// All sliding panes crop the same composition. Keep each backing opaque so
/// content in the outgoing pane can never show through the incoming page.
struct BenchPaper: View {
  var list = false
  var swatch = false
  @Environment(\.benchTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.backgroundStrength) private var strength
  @Environment(\.fitBackground) private var fit
  @Environment(\.customBackdrop) private var custom
  @Environment(\.paperImage) private var paperImage

  var body: some View {
    theme.paper(scheme, list: list)
      .overlay(alignment: .leading) {
        if strength > 0, contrast != .increased, let art = paperImage {
          GeometryReader { size in
            let width = size.size.width
            let height = size.size.height
            let image = Image(nsImage: art).resizable()
            if custom != nil {
              image.aspectRatio(contentMode: fit ? .fit : .fill)
                .frame(width: width, height: height)
                .opacity(strength * (scheme == .dark ? 0.21 : 0.28))
            } else {
              IllustratedPaper(theme: theme, image: image, size: size.size, swatch: swatch)
                .opacity(swatch ? 1 : strength)
            }
          }
        }
      }
      .overlay {
        if list && theme != .classic { theme.ink(scheme).opacity(0.045) }
      }
      .clipped().allowsHitTesting(false).accessibilityHidden(true)
  }
}
