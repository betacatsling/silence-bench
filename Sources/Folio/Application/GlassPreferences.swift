import SwiftUI

struct GlassPreferences: View {
  @Binding var level: Double
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @LocalState private var reading = true
  @LocalState private var bookmarked = false

  private var title: String {
    if #available(macOS 26.0, *) { return L("液态玻璃", "Liquid Glass") }
    return L("控件透明度", "Control transparency")
  }

  var body: some View {
    Section {
      VStack(spacing: 12) {
        HStack(spacing: 8) {
          ReadingTabs(reading: reading) { reading.toggle() }
          IconAction(
            symbol: bookmarked ? "bookmark.fill" : "bookmark",
            title: L("预览收藏", "Preview bookmark")
          ) { bookmarked.toggle() }
          .foregroundStyle(bookmarked ? Color.indigo : .primary)
          .controlSurface()
        }
        .glassGroup()
        .frame(maxWidth: .infinity, minHeight: 68)
        .background { GlassLandscape().clipShape(RoundedRectangle(cornerRadius: 12)) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("效果预览", "Preview"))
        HStack(spacing: 10) {
          Text(L("实色", "Solid"))
          Slider(value: $level, in: 0...1)
            .labelsHidden().accessibilityLabel(title)
            .accessibilityIdentifier("folio.glass.level")
          Text(L("清透", "Clear"))
          Text(level.formatted(.percent.precision(.fractionLength(0))))
            .monospacedDigit().frame(width: 46, alignment: .trailing)
          Button {
            level = GlassAppearance.defaultLevel
          } label: {
            Image(systemName: "arrow.counterclockwise").frame(width: 22, height: 22)
          }
          .buttonStyle(.plain).disabled(level == GlassAppearance.defaultLevel)
          .help(L("恢复默认强度", "Reset intensity"))
          .accessibilityLabel(L("恢复默认强度", "Reset intensity"))
          .accessibilityIdentifier("folio.glass.reset")
        }
        .disabled(reduceTransparency)
      }.padding(.vertical, 4)
    } header: {
      Text(title)
    } footer: {
      if reduceTransparency {
        Text(
          L("系统已开启「降低透明度」，暂时使用实色。", "Reduce Transparency is on. Controls use solid backgrounds."))
      } else if #unavailable(macOS 26.0) {
        Text(
          L(
            "此版本使用系统磨砂材质。液态玻璃需要 macOS 26 或更高版本。",
            "Using standard materials. Liquid Glass requires macOS 26 or later."))
      }
    }
  }
}

// A fixed scene makes changes in transparency visible against light and dark areas.
private struct GlassLandscape: View {
  var body: some View {
    Canvas { context, size in
      let w = size.width
      let h = size.height
      let sky = Gradient(colors: [.indigo.opacity(0.55), .orange.opacity(0.45), .mint.opacity(0.4)])
      context.fill(
        Path(CGRect(origin: .zero, size: size)),
        with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
      let sun = CGRect(x: w * 0.78, y: h * 0.2, width: 24, height: 24)
      context.fill(Path(ellipseIn: sun), with: .color(Color(red: 1, green: 0.91, blue: 0.69)))
      for i in 0...2 {
        let y = h * (0.42 + 0.17 * CGFloat(i))
        var ridge = Path()
        ridge.move(to: CGPoint(x: 0, y: y))
        ridge.addCurve(
          to: CGPoint(x: w, y: y - 6),
          control1: CGPoint(x: w * 0.33, y: y + (i == 1 ? 52 : -54)),
          control2: CGPoint(x: w * 0.70, y: y + (i == 1 ? -46 : 65)))
        ridge.addLine(to: CGPoint(x: w, y: h))
        ridge.addLine(to: CGPoint(x: 0, y: h))
        context.fill(
          ridge,
          with: .color(
            Color(red: 0.02, green: 0.36, blue: 0.41)
              .opacity(0.32 + 0.16 * Double(i))))
      }
    }
    .accessibilityHidden(true)
  }
}
