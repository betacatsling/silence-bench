import SwiftUI

// Use the property wrapper on Command Line Tools without the SwiftUI macro plug-in.
typealias LocalState<T> = SwiftUI.State<T>

var appDisplayName: String { L("空椅默录", "Silence Bench") }

@main
struct FolioApp: App {
  @StateObject private var store = Store()
  @StateObject private var updates = UpdateController()

  var body: some Scene {
    FolioWindows(store: store, updates: updates, settings: store.settings)
  }
}

private struct FolioWindows: Scene {
  let store: Store
  let updates: UpdateController
  @ObservedObject var settings: AppSettings

  var body: some Scene {
    Window(appDisplayName, id: "main") {
      configured(MainWindow())
        .environmentObject(updates)
        .frame(minWidth: 920, minHeight: 590)
        .onAppear {
          NSApp.servicesProvider = store
          updates.start(store)
        }
        .background(WindowAppearance())
        // Keep the native window controls available without covering the in-content bar.
        .windowToolbarFullScreenVisibility(.onHover)
        .ignoresSafeArea(.container, edges: .top)
    }
    .defaultSize(width: 1150, height: 740)
    .windowStyle(.hiddenTitleBar)
    .windowBackgroundDragBehavior(.disabled)
    .commands { AppCommands(store: store, updates: updates, settings: settings) }

    Settings { configured(Preferences()) }
  }

  private func configured(_ content: some View) -> some View {
    content
      .environmentObject(store)
      .environmentObject(settings)
      .environmentObject(store.voicePlayer)
      .environment(\.locale, settings.uiLocale)
      .environment(\.benchTheme, settings.theme)
      .environment(\.backgroundStrength, settings.backgroundStrength)
      .environment(\.customBackdrop, settings.useCustomBackground ? settings.backgroundImage : nil)
      .environment(\.fitBackground, settings.fitBackground)
      .modifier(ThemeTint(theme: settings.theme))
      .preferredColorScheme(settings.colorScheme)
      .modifier(GlassTheme(level: settings.glassLevel))
  }
}

private struct WindowAppearance: NSViewRepresentable {
  func makeNSView(context: Context) -> NSView { Host() }
  func updateNSView(_ view: NSView, context: Context) {}
  final class Host: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      window?.titlebarAppearsTransparent = true
      window?.titlebarSeparatorStyle = .none
    }
  }
}
