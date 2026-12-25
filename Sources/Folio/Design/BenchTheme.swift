import SwiftUI

enum BenchTheme: String, CaseIterable, Sendable {
  case classic, parchment, iris, mist, vigil, silk

  static let defaultStrength = 0.55

  var title: String {
    switch self {
    case .classic: L("原色", "Classic")
    case .parchment: L("麦纸", "Parchment")
    case .iris: L("鸢尾", "Iris")
    case .mist: L("烟雨江南", "Misty Lake")
    case .vigil: L("空椅微光", "Lamplight")
    case .silk: L("绯丝之歌", "Silksong")
    }
  }

  // Text accents have separate day and night inks. Primary buttons always carry white type.
  private var colors: (paper: Int, night: Int, ink: Int, bright: Int, button: Int) {
    switch self {
    case .classic: (0xffffff, 0x1e1e1e, 0x056b6e, 0x4dd4c9, 0x037370)
    case .parchment: (0xfbf4e6, 0x28231e, 0x854917, 0xf1bd82, 0x8c5025)
    case .iris: (0xf4f2fc, 0x22212e, 0x5c4994, 0xcab6ff, 0x66529d)
    case .mist: (0xfbf9f0, 0x182624, 0x29634f, 0x9ed9ba, 0x356b59)
    case .vigil: (0xf0f7fb, 0x12212f, 0x16587c, 0x86dbf2, 0x1a6381)
    case .silk: (0xfff6f2, 0x2b1e26, 0x96304a, 0xffabb9, 0xa23751)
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

  var artwork: NSImage? {
    switch self {
    case .mist: Self.lake
    case .vigil: Self.lamp
    case .silk: Self.thread
    default: nil
    }
  }

  private static let lake = illustration("Mist")
  private static let lamp = illustration("Vigil")
  private static let thread = illustration("Silk")

  private static func illustration(_ name: String) -> NSImage? {
    Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Themes")
      .flatMap(NSImage.init(contentsOf:))
  }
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
  @Environment(\.benchTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.backgroundStrength) private var strength
  @Environment(\.fitBackground) private var fit
  @Environment(\.customBackdrop) private var custom

  var body: some View {
    theme.paper(scheme, list: list)
      .overlay(alignment: .leading) {
        if strength > 0, contrast != .increased, let art = custom ?? theme.artwork {
          GeometryReader { size in
            let width = size.size.width
            let height = size.size.height
            let image = Image(nsImage: art).resizable()
            if custom != nil {
              image.aspectRatio(contentMode: fit ? .fit : .fill)
                .frame(width: width, height: height)
                .opacity(strength * (scheme == .dark ? 0.21 : 0.28))
            } else {
              // Preserve the corner motifs at every split width. Reverse the paper
              // luminance at night, retaining the illustration's original hues.
              Group {
                if scheme == .dark {
                  image.colorInvert().hueRotation(.degrees(180))
                } else {
                  image
                }
              }
              .frame(width: width, height: height)
              .opacity(strength * (scheme == .dark ? 0.38 : 0.54))
              .mask(
                LinearGradient(
                  colors: [
                    .black.opacity(0.90), .black.opacity(0.34), .black.opacity(0.32), .black,
                  ],
                  startPoint: .top, endPoint: .bottom)
              )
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
