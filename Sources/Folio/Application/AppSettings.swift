import Observation
import SwiftUI

// Non-view callers, including dictionary renderers, use the same language fallback as the app.
private enum PreferenceKey {
  static let language = "uiLanguage"
  static let appearance = "appearance"
  static let theme = "benchTheme"
  static let strength = "backgroundStrength"
  static let fit = "fitBackground"
  static let custom = "useCustomBackground"
  static let glass = "glassLevel"
  static let showExample = "showExample"
  static let accent = "accentCode"
  static let speed = "voiceRate"
}

private func language(in defaults: UserDefaults) -> String {
  if let language = defaults.string(forKey: PreferenceKey.language),
    ["zh", "en"].contains(language)
  {
    return language
  }
  return Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true ? "zh" : "en"
}

/// Make every call to L() in a SwiftUI body track the language preference,
/// including small controls that have no other reason to observe AppSettings.
/// The value stays in UserDefaults so non-view renderers can read it too.
private final class InterfaceLanguage: Observable, Sendable {
  static let shared = InterfaceLanguage()
  private let observation = ObservationRegistrar()

  var value: String {
    observation.access(self, keyPath: \.value)
    return language(in: .standard)
  }

  func save(_ value: String, in defaults: UserDefaults) {
    guard defaults === UserDefaults.standard else {
      defaults.set(value, forKey: PreferenceKey.language)
      return
    }
    observation.withMutation(of: self, keyPath: \.value) {
      defaults.set(value, forKey: PreferenceKey.language)
    }
  }
}

var interfaceLanguage: String { InterfaceLanguage.shared.value }

func L(_ chinese: String, _ english: String) -> String {
  interfaceLanguage == "en" ? english : chinese
}

enum SettingsTab { case general, themes, audio, dictionaries, shortcuts }

/// Shared by menu commands and both windows. Changing a preference never mutates library state.
@MainActor
final class AppSettings: ObservableObject {
  enum Appearance: String { case system, light, dark }
  static let speedRange = 0.75...1.25
  private let defaults: UserDefaults

  // Which panel to present is transient. All other properties preserve the original defaults keys.
  @Published var settingsTab = SettingsTab.general
  @Published var uiLanguage: String {
    didSet { InterfaceLanguage.shared.save(uiLanguage, in: defaults) }
  }
  @Published var appearance: Appearance {
    didSet { defaults.set(appearance.rawValue, forKey: PreferenceKey.appearance) }
  }
  private let backgroundFile: BackgroundImage
  let themeIllustrations: [BenchTheme: NSImage]
  var installedThemes: [BenchTheme] { BenchTheme.illustratedThemes.filter { themeIllustrations[$0] != nil } }
  @Published private(set) var backgroundImage: NSImage?
  @Published var useCustomBackground: Bool {
    didSet { defaults.set(useCustomBackground, forKey: PreferenceKey.custom) }
  }
  @Published var theme: BenchTheme {
    didSet { defaults.set(theme.rawValue, forKey: PreferenceKey.theme) }
  }
  @Published var fitBackground: Bool {
    didSet { defaults.set(fitBackground, forKey: PreferenceKey.fit) }
  }
  @Published var backgroundStrength: Double {
    didSet { defaults.set(backgroundStrength, forKey: PreferenceKey.strength) }
  }
  @Published var glassLevel: Double {
    didSet { defaults.set(glassLevel, forKey: PreferenceKey.glass) }
  }
  @Published var showExample: Bool {
    didSet { defaults.set(showExample, forKey: PreferenceKey.showExample) }
  }
  @Published var accentCode: String {
    didSet { defaults.set(accentCode, forKey: PreferenceKey.accent) }
  }
  @Published var speed: Double {
    didSet { defaults.set(speed, forKey: PreferenceKey.speed) }
  }
  @Published var shortcuts: Shortcuts {
    didSet { shortcuts.save(to: defaults) }
  }
  @Published private(set) var dictionaries: [String] {
    didSet { defaults.set(dictionaries, forKey: DictionaryOrder.key) }
  }

  init(
    defaults: UserDefaults = .standard, customDictionaries: [String] = Reference.custom,
    folder: URL = Library.folder, resources: URL? = Bundle.main.resourceURL
  ) {
    self.defaults = defaults
    uiLanguage = language(in: defaults)
    appearance =
      defaults.string(forKey: PreferenceKey.appearance).flatMap(Appearance.init(rawValue:))
      ?? .system
    let savedTheme = defaults.string(forKey: PreferenceKey.theme).flatMap(BenchTheme.init) ?? .classic
    themeIllustrations = BenchTheme.loadIllustrations(in: folder, resources: resources)
    theme = themeIllustrations[savedTheme] != nil ? savedTheme : .classic
    fitBackground = defaults.bool(forKey: PreferenceKey.fit)
    let strength =
      defaults.object(forKey: PreferenceKey.strength) as? Double ?? BenchTheme.defaultStrength
    backgroundStrength = strength.isFinite ? min(1, max(0, strength)) : BenchTheme.defaultStrength
    backgroundFile = BackgroundImage(folder: folder)
    let image = backgroundFile.load()
    backgroundImage = image
    useCustomBackground = image != nil && defaults.bool(forKey: PreferenceKey.custom)
    let glass =
      defaults.object(forKey: PreferenceKey.glass) as? Double ?? GlassAppearance.defaultLevel
    glassLevel = GlassAppearance(glass).level
    showExample = defaults.object(forKey: PreferenceKey.showExample) as? Bool ?? true
    accentCode = defaults.string(forKey: PreferenceKey.accent) == "GB" ? "GB" : "US"
    let rate = defaults.double(forKey: PreferenceKey.speed)
    speed = Self.speedRange.contains(rate) ? rate : 1
    shortcuts = Shortcuts.load(from: defaults)
    dictionaries = DictionaryOrder.load(defaults: defaults, custom: customDictionaries)
  }

  var uiLocale: Locale { Locale(identifier: uiLanguage == "en" ? "en_US" : "zh_Hans_CN") }
  var colorScheme: ColorScheme? {
    switch appearance {
    case .system: nil
    case .dark: .dark
    case .light: .light
    }
  }

  func importBackground(_ url: URL) async throws {
    backgroundImage = try await backgroundFile.replace(from: url)
    useCustomBackground = true
  }

  func removeBackground() throws {
    try backgroundFile.remove()
    backgroundImage = nil
    useCustomBackground = false
  }

  func addDictionary(_ name: String) {
    guard !dictionaries.contains(name) else { return }
    // Promote the first import only if the user has never chosen a dictionary order.
    if dictionaries.count == 2 && defaults.stringArray(forKey: DictionaryOrder.key) == nil {
      dictionaries.insert(name, at: 0)
    } else {
      dictionaries.append(name)
    }
  }

  func moveDictionaries(from offsets: IndexSet, to destination: Int) {
    dictionaries.move(fromOffsets: offsets, toOffset: destination)
  }
}
