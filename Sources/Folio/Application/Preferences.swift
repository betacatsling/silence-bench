import SwiftUI

var interfaceLanguage: String {
  UserDefaults.standard.string(forKey: "uiLanguage")
    ?? (Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true ? "zh" : "en")
}

func L(_ chinese: String, _ english: String) -> String {
  interfaceLanguage == "en" ? english : chinese
}

struct Preferences: View {
  @Binding var glassLevel: Double
  private let neuralVoices =
    VoicePack.current != nil
  @EnvironmentObject var s: Store
  @AppStorage("appearance") var appearance = "system"
  @AppStorage("showExample") var showExample = true
  var body: some View {
    TabView(selection: $s.settingsTab) {
      Form {
        Section {
          Picker(L("界面语言", "Language"), selection: $s.uiLanguage) {
            Text("简体中文").tag("zh")
            Text("English").tag("en")
          }.pickerStyle(.menu)
          Picker(L("外观", "Appearance"), selection: $appearance) {
            Text(L("跟随系统", "System")).tag("system")
            Text(L("浅色", "Light")).tag("light")
            Text(L("深色", "Dark")).tag("dark")
          }.pickerStyle(.segmented).frame(maxWidth: 360)
        } header: {
          Text(L("界面", "Interface"))
        }
        GlassPreferences(level: $glassLevel)
        Section {
          Toggle(L("翻面前显示英文例句", "Show the example before revealing the answer"), isOn: $showExample)
        } header: {
          Text(L("学习", "Study"))
        }
      }.formStyle(.grouped)
        .tabItem { Label(L("通用", "General"), systemImage: "gearshape") }.tag(0)
      Form {
        Section {
          Picker(L("默认口音", "Default accent"), selection: $s.accentCode) {
            Text(L("美式英语", "American English")).tag("US")
            Text(L("英式英语", "British English")).tag("GB")
          }
          HStack {
            Text(L("语速", "Speed"))
            Slider(value: $s.speed, in: 0.75...1.25, step: 0.05)
            Text(String(format: "%.2f×", s.speed)).monospacedDigit()
            Button {
              s.speed = 1
            } label: {
              Image(systemName: "arrow.counterclockwise")
            }.buttonStyle(.plain).help(L("还原语速", "Reset speed"))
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
        Section {
          ForEach(["US", "GB"], id: \.self) { code in
            LabeledContent(
              neuralVoices
                ? (code == "US"
                  ? L("美式 · Amy", "American · Amy") : L("英式 · Cori", "British · Cori"))
                : (code == "US" ? L("美式英语", "American English") : L("英式英语", "British English"))
            ) {
              Button {
                s.speak("The water in the glass is cold.", accent: code)
              } label: {
                Label(L("试听", "Listen"), systemImage: "play.fill")
              }
            }
          }
        } header: {
          Text(neuralVoices ? L("离线语音", "Offline voices") : L("系统语音", "System voices"))
        }
      }.formStyle(.grouped)
        .tabItem { Label(L("发音", "Audio"), systemImage: "waveform") }.tag(1)
      DictionaryPreferences()
        .tabItem { Label(L("词典", "Dictionaries"), systemImage: "character.book.closed") }.tag(2)
      ShortcutPreferences()
        .tabItem { Label(L("快捷键", "Shortcuts"), systemImage: "keyboard") }.tag(3)
    }.frame(width: 500, height: 460)
  }
}
