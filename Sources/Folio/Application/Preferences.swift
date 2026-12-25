import SwiftUI

struct Preferences: View {
  @EnvironmentObject private var settings: AppSettings

  var body: some View {
    TabView(selection: $settings.settingsTab) {
      GeneralPreferences()
        .tabItem { Label(L("通用", "General"), systemImage: "gearshape") }.tag(SettingsTab.general)
      ThemePreferences()
        .tabItem { Label(L("主题", "Themes"), systemImage: "paintpalette") }.tag(SettingsTab.themes)
      AudioPreferences()
        .tabItem { Label(L("发音", "Audio"), systemImage: "waveform") }.tag(SettingsTab.audio)
      DictionaryPreferences()
        .tabItem { Label(L("词典", "Dictionaries"), systemImage: "character.book.closed") }
        .tag(SettingsTab.dictionaries)
      ShortcutPreferences()
        .tabItem { Label(L("快捷键", "Shortcuts"), systemImage: "keyboard") }.tag(
          SettingsTab.shortcuts)
    }.frame(width: 500, height: 460)
  }
}

private struct GeneralPreferences: View {
  @EnvironmentObject private var settings: AppSettings

  var body: some View {
    Form {
      Section(L("界面", "Interface")) {
        Picker(L("界面语言", "Language"), selection: $settings.uiLanguage) {
          Text("简体中文").tag("zh")
          Text("English").tag("en")
        }.pickerStyle(.menu)
        Picker(L("外观", "Appearance"), selection: $settings.appearance) {
          Text(L("跟随系统", "System")).tag(AppSettings.Appearance.system)
          Text(L("浅色", "Light")).tag(AppSettings.Appearance.light)
          Text(L("深色", "Dark")).tag(AppSettings.Appearance.dark)
        }.pickerStyle(.segmented).frame(maxWidth: 360)
      }
      GlassPreferences(level: $settings.glassLevel)
      Section(L("学习", "Study")) {
        Toggle(
          L("翻面前显示英文例句", "Show the example before revealing the answer"),
          isOn: $settings.showExample)
      }
    }.formStyle(.grouped)
  }
}

private struct AudioPreferences: View {
  @EnvironmentObject private var settings: AppSettings
  @EnvironmentObject private var voice: VoicePlayer
  private let neuralVoices = VoicePack.current != nil

  var body: some View {
    Form {
      Section {
        Picker(L("默认口音", "Default accent"), selection: $settings.accentCode) {
          Text(L("美式英语", "American English")).tag("US")
          Text(L("英式英语", "British English")).tag("GB")
        }
        HStack {
          Text(L("语速", "Speed"))
          Slider(value: $settings.speed, in: AppSettings.speedRange, step: 0.05)
            .accessibilityLabel(L("语速", "Speed"))
          Text(String(format: "%.2f×", settings.speed)).monospacedDigit()
          PreferenceReset(title: L("还原语速", "Reset speed")) { settings.speed = 1 }
            .disabled(settings.speed == 1)
        }
      } header: {
        Text(L("朗读", "Pronunciation"))
      } footer: {
        Text(
          L(
            "例句和快捷键使用默认口音。单词旁的「美」「英」可分别试听。",
            "Examples and shortcuts use the default accent. Use US or UK next to a word to compare."
          ))
      }
      Section(neuralVoices ? L("离线语音", "Offline voices") : L("系统语音", "System voices")) {
        ForEach(["US", "GB"], id: \.self) { code in
          LabeledContent(
            neuralVoices
              ? (code == "US"
                ? L("美式 · Amy", "American · Amy") : L("英式 · Cori", "British · Cori"))
              : (code == "US" ? L("美式英语", "American English") : L("英式英语", "British English"))
          ) {
            Button {
              voice.play("The water in the glass is cold.", code: code, speed: settings.speed)
            } label: {
              Label(L("试听", "Listen"), systemImage: "play.fill")
            }.buttonStyle(.sheetSecondary)
          }
        }
      }
    }.formStyle(.grouped)
  }
}

struct PreferenceReset: View {
  let title: String
  var help: String? = nil
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "arrow.counterclockwise")
        .frame(width: 22, height: 24).contentShape(Rectangle())
    }.buttonStyle(.borderless).help(help ?? title).accessibilityLabel(title)
  }
}
