import SwiftUI
import XCTest

@testable import Folio

/// Host the actual split view and deliver drags only to this test window.
/// No global pointer or preferences belonging to the installed app are used.
final class SharedSplitTests: XCTestCase {
  @MainActor func testDraggingEitherTabAndSwitchingWithTheRightPaneClosed() async throws {
    _ = NSApplication.shared
    guard let screen = NSScreen.main else { throw XCTSkip("Requires a display") }
    let name = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 1150, height: 660), styleMask: .borderless,
      backing: .buffered, defer: false, screen: screen)
    defer { window.orderOut(nil) }
    let page = NSView()
    let definition = NSView()
    func content(reading: Bool, open: Bool = true) -> some View {
      ReadingSplit(reading: reading, inspecting: open, sidebarHidden: false) {
        Color.gray
      } detail: {
        Probe(view: page)
      } text: {
        Color.white
      } inspector: {
        Probe(view: definition)
      }
      .environment(\.sidebarInset, 222)
      .environment(\.expandedSidebarWidth, 222)
      .defaultAppStorage(defaults)
    }
    let host = NSHostingView(rootView: content(reading: false))
    window.contentView = host
    window.alphaValue = 0
    window.orderBack(nil)
    try await Task.sleep(for: .milliseconds(150))
    host.layoutSubtreeIfNeeded()
    func left(_ view: NSView) -> CGFloat {
      host.layoutSubtreeIfNeeded()
      return view.convert(view.bounds, to: nil).minX
    }
    func drag(from x: CGFloat, to end: CGFloat) async throws {
      for (type, point) in [
        (NSEvent.EventType.leftMouseDown, x), (.leftMouseDragged, x + 3),
        (.leftMouseDragged, end), (.leftMouseUp, end),
      ] {
        let event = try XCTUnwrap(
          NSEvent.mouseEvent(
            with: type, location: NSPoint(x: point, y: 360), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 0))
        window.sendEvent(event)
        try await Task.sleep(for: .milliseconds(20))
      }
    }
    XCTAssertEqual(left(page), 622)
    try await drag(from: 622, to: 969)
    XCTAssertEqual(left(page), 854)
    host.rootView = content(reading: true)
    XCTAssertEqual(left(definition), 854)
    try await drag(from: 854, to: 544)
    XCTAssertEqual(left(definition), 544)
    host.rootView = content(reading: false)
    XCTAssertEqual(left(page), 544)
    host.rootView = content(reading: false, open: false)
    XCTAssertEqual(left(page), 1150)
    host.rootView = content(reading: true, open: false)
    XCTAssertEqual(left(definition), 1150)
    host.rootView = content(reading: true)
    XCTAssertEqual(left(definition), 544)
    XCTAssertEqual(defaults.double(forKey: "wordListWidth"), 322)
  }

  private struct Probe: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
  }
}
