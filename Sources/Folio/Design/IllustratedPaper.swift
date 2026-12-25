import SwiftUI

/// Every pane shares one window-sized composition.
struct IllustratedPaper: View {
  let theme: BenchTheme
  let image: Image
  let size: CGSize
  let swatch: Bool
  @Environment(\.colorScheme) private var scheme

  private var landscape: Bool { theme == .rosefall }
  private var sketch: Bool { theme == .crayon }
  private var dark: Bool { scheme == .dark }

  var body: some View {
    if landscape && !swatch {
      // Keep the sky and roses visible, with less contrast behind the reading area.
      image.scaledToFill()
        .frame(width: size.width, height: size.height)
        .clipped()
        .opacity(dark ? 0.33 : 0.36)
        .mask {
          LinearGradient(
            stops: [
              .init(color: .black, location: 0),
              .init(color: .black.opacity(0.61), location: 0.42),
              .init(color: .black.opacity(0.72), location: 0.65),
              .init(color: .black, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
    } else {
      corner
    }
  }

  private var corner: some View {
    let width = size.width * (swatch ? (landscape ? 1 : 0.63) : 0.38)
    let height = size.height * (swatch ? 1 : 0.53)
    return ZStack(alignment: .bottomTrailing) {
      if dark && !landscape {
        // Light the corner behind the original white paper without inverting the faces.
        RadialGradient(
          colors: [.white.opacity(swatch ? 0.85 : 0.38), .clear],
          center: UnitPoint(x: swatch ? 0.83 : 0.90, y: swatch ? 0.55 : 0.81),
          startRadius: 0, endRadius: height * (swatch ? 0.87 : 1.06))
      } else {
        LinearGradient(
          colors: [.clear, theme.ink(scheme).opacity(dark ? 0.09 : 0.065)],
          startPoint: .topLeading, endPoint: .bottomTrailing)
      }
      image.scaledToFit()
        .mask { feather }
        .frame(width: width, height: height, alignment: .bottomTrailing)
        .opacity(swatch ? 0.9 : dark ? 0.8 : 0.52)
        .blendMode(landscape ? .normal : .multiply)
    }
    .frame(width: size.width, height: size.height)
  }

  @ViewBuilder private var feather: some View {
    if landscape || sketch {
      fade(from: .leading, to: .trailing, distance: landscape ? 0.45 : 0.33)
        .mask { fade(from: .top, to: .bottom, distance: landscape ? 0.32 : 0.22) }
    } else {
      Color.black
    }
  }

  private func fade(from start: UnitPoint, to end: UnitPoint, distance: CGFloat) -> some View {
    LinearGradient(
      stops: [
        .init(color: .clear, location: 0),
        .init(color: .black.opacity(0.12), location: distance * 0.25),
        .init(color: .black, location: distance),
      ], startPoint: start, endPoint: end)
  }
}
