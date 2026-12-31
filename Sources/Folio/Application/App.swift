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
        // Keep the native window controls available without covering the in-content bar.
        .windowToolbarFullScreenVisibility(.onHover)
        .ignoresSafeArea(.container, edges: .top)
    }
    .defaultWindowPlacement { [frame = Self.motionTestFrame] _, _ in
      WindowPlacement(frame?.origin, size: frame?.size ?? CGSize(width: 1150, height: 740))
    }
    .windowStyle(.hiddenTitleBar)
    .windowBackgroundDragBehavior(.disabled)
    .commands { AppCommands(store: store, updates: updates, settings: settings) }

    Settings { configured(Preferences()) }
  }

  // A disposable recording window should open at its target size. Moving and
  // resizing it after launch flashes a second layout and can mask launch bugs.
  private static var motionTestFrame: CGRect? {
    guard Bundle.main.bundleIdentifier?.hasSuffix(".FolioQA") == true,
      let args = ProcessInfo.processInfo.environment["FOLIO_TEST_WINDOW"]?.split(separator: ","),
      args.count == 3, let w = Int(args[0]), let h = Int(args[1]), let index = Int(args[2]),
      NSScreen.screens.indices.contains(index)
    else { return nil }
    let screen = NSScreen.screens[index].visibleFrame
    return CGRect(
      x: (screen.midX - CGFloat(w) / 2).rounded(),
      y: (NSScreen.screens[0].frame.maxY - screen.midY - CGFloat(h) / 2).rounded(),
      width: CGFloat(w), height: CGFloat(h))
  }

  private func configured(_ content: some View) -> some View {
    content
      .environmentObject(store)
      .environmentObject(settings)
      .environmentObject(store.voicePlayer)
      .environment(\.locale, settings.uiLocale)
      .environment(\.benchTheme, settings.theme)
      .environment(\.themeIllustrations, settings.themeIllustrations)
      .environment(\.backgroundStrength, settings.backgroundStrength)
      .environment(\.customBackdrop, settings.useCustomBackground ? settings.backgroundImage : nil)
      .environment(\.fitBackground, settings.fitBackground)
      .modifier(ThemeTint(theme: settings.theme))
      .preferredColorScheme(settings.colorScheme)
      .modifier(GlassTheme(level: settings.glassLevel))
  }
}

struct WindowAppearance: NSViewRepresentable {
  @Binding var fullScreen: Bool

  func makeNSView(context: Context) -> NSView {
    let host = Host()
    host.fullScreen = $fullScreen
    return host
  }
  func updateNSView(_ view: NSView, context: Context) {}
  final class Host: NSView {
    var fullScreen: Binding<Bool>?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      let center = NotificationCenter.default
      center.removeObserver(self)
      guard let window else { return }
      window.titlebarAppearsTransparent = true
      window.titlebarSeparatorStyle = .none
      for event in [
        NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification,
      ] {
        center.addObserver(self, selector: #selector(syncFullScreen), name: event, object: window)
      }
      // A restored window may already be full screen when SwiftUI attaches the view.
      Task { @MainActor [weak self] in self?.syncFullScreen() }
    }

    @objc private func syncFullScreen(_ notification: Notification? = nil) {
      guard let window else { return }
      fullScreen?.wrappedValue = window.styleMask.contains(.fullScreen)
    }
  }
}
