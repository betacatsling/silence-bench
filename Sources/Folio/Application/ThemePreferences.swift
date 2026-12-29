import SwiftUI
import UniformTypeIdentifiers

struct ThemePreferences: View {
  @EnvironmentObject private var settings: AppSettings
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.paperImage) private var paperImage
  @LocalState private var importing = false
  @LocalState private var error: String?

  var body: some View {
    Form {
      Section {
        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12
        ) {
          ForEach([BenchTheme.classic] + settings.installedThemes, id: \.self) { theme in
            sample(theme)
          }
        }.padding(.vertical, 4)
      } header: {
        Text(L("主题", "Theme"))
      }
      Section {
        HStack(spacing: 10) {
          if let image = settings.backgroundImage {
            Image(nsImage: image).resizable().scaledToFill().frame(width: 44, height: 30)
              .clipShape(.rect(cornerRadius: 6)).accessibilityHidden(true)
            Toggle(L("使用自定义图片", "Use custom image"), isOn: $settings.useCustomBackground)
              .toggleStyle(.checkbox)
          } else {
            Label(L("自定义背景", "Custom background"), systemImage: "photo")
          }
          Spacer()
          if importing { ProgressView().controlSize(.small) }
          Button(
            settings.backgroundImage == nil ? L("选择图片…", "Choose Image…") : L("更换…", "Replace…")
          ) {
            chooseImage()
          }
          .accessibilityIdentifier("theme.import")
          if settings.backgroundImage != nil {
            Button {
              do { try settings.removeBackground() } catch {
                self.error = error.localizedDescription
              }
            } label: {
              Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help(L("移除本地副本", "Remove local copy"))
            .accessibilityLabel(L("移除本地副本", "Remove local copy"))
          }
        }.disabled(importing)
        if settings.useCustomBackground {
          Picker(L("图片布局", "Image layout"), selection: $settings.fitBackground) {
            Text(L("铺满", "Fill")).tag(false)
            Text(L("完整显示", "Fit")).tag(true)
          }.pickerStyle(.segmented)
        }
        HStack(spacing: 10) {
          Text(L("背景浓度", "Intensity"))
          Slider(value: $settings.backgroundStrength, in: 0...1)
            .accessibilityLabel(L("背景浓度", "Background intensity"))
          PreferenceReset(title: L("恢复默认浓度", "Reset intensity")) {
            settings.backgroundStrength = BenchTheme.defaultStrength
          }.disabled(settings.backgroundStrength == BenchTheme.defaultStrength)
        }
        .disabled(contrast == .increased || paperImage == nil)
      } footer: {
        if contrast == .increased {
          Text(L("已开启「增强对比度」，暂时隐藏背景图片。", "Increase Contrast hides background images."))
        } else if settings.useCustomBackground {
          Text(
            L(
              "自定义图片仅保存在本机。取消勾选可恢复主题插画。",
              "Your image is stored locally. Uncheck to restore the theme artwork."))
        } else {
          Text(
            L(
              "背景用于词汇、阅读和学习。将浓度调至最左可只保留配色。",
              "Applies to words, reading and study. Slide all the way left for colors only."))
        }
      }
    }
    .formStyle(.grouped)
    .alert(
      L("无法更新背景", "Couldn’t update background"),
      isPresented: Binding(
        get: { error != nil }, set: { if !$0 { error = nil } }
      )
    ) {
      Button(L("好", "OK"), role: .cancel) {}
    } message: {
      Text(error ?? "")
    }
  }

  private func sample(_ theme: BenchTheme) -> some View {
    let illustrated = theme != .classic
    let selected = theme == settings.theme
    let shape = RoundedRectangle(cornerRadius: 10)
    return Button {
      settings.theme = theme
    } label: {
      VStack(spacing: 5) {
        BenchPaper(swatch: true)
          .environment(\.benchTheme, theme)
          .environment(\.backgroundStrength, 1)
          .environment(\.customBackdrop, nil)
          .frame(height: 76)
          .overlay(alignment: illustrated ? .leading : .center) {
            Text("Aa").font(.system(size: illustrated ? 21 : 25, weight: .medium, design: .serif))
              .foregroundStyle(theme.ink(scheme))
              .padding(.leading, illustrated ? 13 : 0)
          }
          .clipShape(shape)
          .overlay {
            shape.strokeBorder(
              selected ? theme.ink(scheme) : Color.primary.opacity(0.15),
              lineWidth: selected ? 2 : 1)
          }
          .overlay(alignment: illustrated ? .bottomLeading : .topTrailing) {
            if selected {
              Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                .foregroundStyle(.white, theme.button).padding(illustrated ? 5 : 6)
                .transition(.scale(scale: 0.45).combined(with: .opacity))
            }
          }
          .animation(Motion.Response.release.animation(reduced: reduced), value: selected)
        Text(theme.title).font(.callout).fontWeight(selected ? .semibold : .regular)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain)
      .accessibilityLabel(theme.title)
      .accessibilityAddTraits(selected ? .isSelected : [])
      .accessibilityIdentifier("theme." + theme.rawValue)
  }

  private func chooseImage() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.jpeg, .png, .heic, .tiff, .webP]
    panel.allowsMultipleSelection = false
    panel.begin { result in
      guard result == .OK, let url = panel.url else { return }
      importing = true
      Task {
        defer { importing = false }
        do { try await settings.importBackground(url) } catch {
          self.error = error.localizedDescription
        }
      }
    }
  }
}
