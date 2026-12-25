import SwiftUI

// The standalone guide uses the app's actual Design components with Chinese labels.
typealias LocalState<T> = SwiftUI.State<T>
func L(_ chinese: String, _ english: String) -> String { chinese }

@main struct GlassGuide: App {
  var body: some Scene {
    Window("Silence Bench · 玻璃图鉴", id: "guide") { Guide() }
      .windowResizability(.contentSize)
      .windowStyle(.hiddenTitleBar)
  }
}

struct Coast: View {
  var shift: Double
  var body: some View {
    Canvas { context, size in
      let w = size.width
      let h = size.height
      let x = w * (0.18 + 0.64 * shift)
      func rgb(_ n: Int) -> Color {
        Color(
          red: Double((n >> 16) & 255) / 255, green: Double((n >> 8) & 255) / 255,
          blue: Double(n & 255) / 255)
      }
      let rect = Path(CGRect(origin: .zero, size: size))
      context.fill(
        rect,
        with: .linearGradient(
          Gradient(colors: [rgb(0x78bcc4), rgb(0xf5d9b1), rgb(0xf29b74)]), startPoint: .zero,
          endPoint: CGPoint(x: 0, y: h * 0.66)))
      context.fill(
        Path(ellipseIn: CGRect(x: x - 25, y: h * 0.35 - 25, width: 50, height: 50)),
        with: .color(rgb(0xfff1bd)))
      for (i, ink) in [0x76b4ad, 0x45858a, 0x18596a, 0x123f51].enumerated() {
        let j = Double(i)
        var ridge = Path()
        ridge.move(to: CGPoint(x: 0, y: h))
        for k in 0...150 {
          let a = Double(k) / 150
          let u = a + shift * (0.09 + 0.05 * j)
          let wave =
            0.12 * sin(6.6 * u + 1.9 * j) + 0.065 * sin(15 * u + 4.2 * j) + 0.018 * cos(42 * u + j)
          let y = h * (0.34 + j * 0.095 + wave)
          ridge.addLine(to: CGPoint(x: w * a, y: y))
        }
        ridge.addLine(to: CGPoint(x: w, y: h))
        ridge.closeSubpath()
        context.fill(ridge, with: .color(rgb(ink)))
      }
      context.fill(
        Path(CGRect(x: 0, y: h * 0.71, width: w, height: h * 0.29)),
        with: .linearGradient(
          Gradient(colors: [rgb(0x529798), rgb(0x155266)]), startPoint: CGPoint(x: 0, y: h * 0.71),
          endPoint: CGPoint(x: 0, y: h)))
      for i in 0..<45 {
        let y = h * (0.714 + 0.0065 * Double(i))
        let length = 3 + Double((i * 19) % 41)
        let dx = Double((i * 23) % 29) - 14
        let line = Path(
          roundedRect: CGRect(x: x - length / 2 + dx, y: y, width: length, height: 0.9),
          cornerRadius: 0.45)
        context.fill(line, with: .color(rgb(0xffdd9b).opacity(0.78 - Double(i) * 0.014)))
      }
      for i in 0..<4 {
        let px = w * 0.78 + CGFloat(i) * 12 - 20 * shift
        let py = h * 0.2 + 6 * sin(Double(i) * 2)
        var bird = Path()
        bird.move(to: .init(x: px - 4, y: py - 2))
        bird.addQuadCurve(to: .init(x: px, y: py + 1), control: .init(x: px - 1, y: py - 2))
        bird.addQuadCurve(to: .init(x: px + 5, y: py - 2), control: .init(x: px + 2, y: py - 2))
        context.stroke(bird, with: .color(rgb(0x20515b)), lineWidth: 1.1)
      }
    }
  }
}

struct Guide: View {
  @Environment(\.benchAccent) private var accent
  @LocalState private var dark = false
  @LocalState private var position = 0.36
  @LocalState private var reading = true
  @LocalState private var saved = false
  @LocalState private var starred = false
  @LocalState private var score = 3
  @LocalState private var explanation = "拖动「阅读／词汇」，或将鼠标划过右侧的三个图标。这里的操作不会写入词库。"

  func material(clear: Bool) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      ZStack {
        Coast(shift: position)
        Button {
          explanation =
            clear ? "Clear 让更多背景透出来。将应用的玻璃强度调到 80% 或更高，就能看到这种材质。" : "Regular 柔化背景，便于阅读。它是应用的默认液态玻璃。"
        } label: {
          Label("阅读文章", systemImage: "book.pages").font(.system(size: 15, weight: .semibold))
            .frame(width: 148, height: 46)
            .foregroundStyle(clear ? Color.white : Color.primary)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect((clear ? Glass.clear : Glass.regular).interactive(), in: .capsule)
      }.frame(height: 132).clipShape(.rect(cornerRadius: 16))
      HStack(alignment: .firstTextBaseline, spacing: 7) {
        Text(clear ? "高透玻璃" : "常规玻璃").font(.system(size: 15, weight: .semibold))
        Text(clear ? "Clear" : "Regular").font(.system(size: 14, weight: .medium)).foregroundStyle(
          .secondary)
        Spacer()
        Text(clear ? "强度 ≥ 80%" : "默认材质").foregroundStyle(clear ? Color.secondary : accent).font(
          .callout.weight(.medium))
      }
      Text(clear ? "保留更多山脊与日光，适合放在图片上。" : "柔化背后的山脊，正文上方的工具更容易看清。")
        .font(.callout).foregroundStyle(.secondary)
    }
  }

  func sample<Content: View>(
    _ name: String, _ detail: String, @ViewBuilder _ content: () -> Content
  ) -> some View {
    HStack(spacing: 16) {
      Text(name).font(.system(size: 14, weight: .semibold)).frame(width: 103, alignment: .leading)
      HStack(spacing: 10) { content() }.frame(width: 290, alignment: .center).glassGroup()
      Text(detail).font(.system(size: 13)).foregroundStyle(.secondary)
        .lineSpacing(3).fixedSize(horizontal: false, vertical: true).frame(
          maxWidth: .infinity, alignment: .leading)
    }.frame(height: 61)
  }

  var controls: some View {
    VStack(spacing: 0) {
      sample("流动工具组", "点击或拖动切换条，看选中块滑动。鼠标划过右侧工具组时，高光跟随移动，点击才执行操作。") {
        IconAction(symbol: "books.vertical", title: "文章目录") {
          explanation = "文章目录、侧栏开关、新建单词和搜索图标都各有一块常规玻璃。"
        }.controlSurface()
        ReadingTabs(reading: reading) {
          reading.toggle()
          explanation = "松手后选中块滑到对应位置。应用里的文章和词汇列表也会随之切换。"
        }
        ToolGroup {
          IconAction(symbol: "doc.on.doc", title: "复制") {
            explanation = "复制、收藏和更多共用一块液态玻璃。这里只演示按钮，不会修改剪贴板。"
          }
          IconAction(symbol: starred ? "bookmark.fill" : "bookmark", title: "收藏") {
            starred.toggle()
            explanation = "收藏图标可以变色，背后的整块玻璃保持不变。"
          }.foregroundStyle(starred ? Color.indigo : .secondary)
          IconAction(symbol: "ellipsis", title: "更多") {
            explanation = "更多图标位于玻璃组里。点开后的菜单由 macOS 绘制。"
          }
        }
      }
      Divider()
      sample("浅青着色", "加入单词本、收录本句和学习页的回到原句。试着点一下星形按钮，看它退回常规玻璃。") {
        Button {
          saved.toggle()
          explanation = saved ? "已加入会退回无色玻璃。在这里再点一次即可复原。" : "加入单词本在常规玻璃上加了浅青色，和 Clear 无关。"
        } label: {
          HStack(spacing: 5) {
            Image(systemName: saved ? "star.fill" : "star").foregroundStyle(
              saved ? Color.orange : accent)
            Text(saved ? "已加入" : "加入单词本")
          }.font(.system(size: 13, weight: .medium)).foregroundStyle(
            saved ? Color.secondary : accent
          )
          .padding(.horizontal, 11).frame(height: 34)
        }.buttonStyle(ToolActionStyle()).controlSurface(saved ? .neutral : .accent)
        Button {
          explanation = "学习页的回到原句带浅青玻璃。阅读页的定位图标是青色图标配无色玻璃。"
        } label: {
          Label("回到原句", systemImage: "text.viewfinder").font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 10).frame(height: 34)
        }.buttonStyle(ToolActionStyle()).foregroundStyle(accent).controlSurface(.accent)
      }
      Divider()
      sample("青绿主按钮", "开始学习、继续学习和看释义都带有较深的青绿色。按住试试交互效果。") {
        Button {
          explanation = "主按钮用的是着色的 Regular 玻璃，开启了原生交互效果。"
        } label: {
          Label("开始学习", systemImage: "play.fill").font(.headline).frame(width: 168, height: 36)
        }.buttonStyle(ActionStyle())
      }
      Divider()
      sample("复习按钮", "「忘了」保持中性色，「记得」用青绿色强调。两者都是独立的液态玻璃按钮。") {
        Button("忘了") { explanation = "「忘了」使用中性玻璃。这里只展示按压效果。" }.buttonStyle(
          RecallButtonStyle(remembered: false))
        Button("记得") { explanation = "「记得」与「开始学习」使用同一套青绿色玻璃。这里不会提交复习结果。" }.buttonStyle(
          RecallButtonStyle(remembered: true))
      }
      Divider()
      sample("无玻璃底", "美英发音、正文中的朗读、个人星级、笔记和词典目录直接放在内容上。") {
        ForEach(["美", "英"], id: \.self) { code in
          Button {
            explanation = "词头旁边的发音图标是普通按钮。词汇页顶栏的朗读图标则在玻璃组里。"
          } label: {
            HStack(spacing: 3) {
              Text(code)
              Image(systemName: "speaker.wave.2.fill")
            }.font(.callout.bold()).foregroundStyle(accent)
          }.buttonStyle(.plain)
        }
        HStack(spacing: 0) {
          ForEach(1...5, id: \.self) { n in
            Button {
              score = n == score ? 0 : n
              explanation = "星星用橙色表示评分，背后没有玻璃。这次试点不会保存。"
            } label: {
              Image(systemName: n <= score ? "star.fill" : "star").font(
                .system(size: 15, weight: .medium)
              )
              .foregroundStyle(n <= score ? Color.orange : Color.secondary.opacity(0.65)).frame(
                width: 22, height: 28)
            }.buttonStyle(.plain).accessibilityLabel("\(n) 星")
          }
        }.padding(.leading, 10)
      }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 5) {
          Text("SILENCE BENCH").font(.system(size: 11, weight: .bold)).tracking(2.0)
            .foregroundStyle(accent)
          Text("液态玻璃图鉴").font(.system(size: 25, weight: .bold))
        }
        Spacer()
        Picker("外观", selection: $dark) {
          Text("浅色").tag(false)
          Text("深色").tag(true)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 130)
      }.padding(.bottom, 16)
      HStack(spacing: 20) {
        material(clear: false)
        material(clear: true)
      }
      HStack(spacing: 12) {
        Label("拖动背景", systemImage: "sun.max")
        Slider(value: $position, in: 0...1).frame(width: 260).tint(accent).accessibilityLabel(
          "移动两幅图的背景")
        Spacer()
        Text("让太阳经过按钮，比较边缘和透光程度。").foregroundStyle(.secondary)
      }.font(.callout).padding(.vertical, 13)
      Divider()
      controls
      Divider()
      HStack(spacing: 8) {
        Image(systemName: "hand.tap").foregroundStyle(accent)
        Text(explanation).font(.system(size: 13, weight: .medium)).lineLimit(2)
      }.frame(height: 45)
    }.padding(.horizontal, 30).padding(.top, 25).padding(.bottom, 2)
      .frame(width: 872)
      .background(Color(nsColor: .textBackgroundColor))
      .preferredColorScheme(dark ? .dark : .light)
  }
}
