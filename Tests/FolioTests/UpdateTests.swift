import Sparkle
import XCTest

@testable import Folio

final class UpdateTests: XCTestCase {
  func testOnlyAvailableOrInstallingUpdatesUseSidebarSpace() {
    typealias Phase = UpdateController.Phase
    for state in [Phase.idle, .checking, .current, .failed("Offline")] {
      XCTAssertFalse(state.needsRow)
    }
    for state in [Phase.available("2.0"), .downloading(20), .extracting, .ready, .installing] {
      XCTAssertTrue(state.needsRow)
    }
  }

  @MainActor
  func testBackgroundFailureStaysRetryableUntilSuccessfulCheck() {
    let driver = UpdateController()
    let offline = URLError(.notConnectedToInternet)
    driver.finishBackgroundCheck(error: offline)
    XCTAssertTrue(driver.phase.needsRetry)
    XCTAssertFalse(driver.phase.needsRow)
    XCTAssertEqual(driver.help, offline.localizedDescription)
    let current = NSError(domain: SUSparkleErrorDomain, code: Int(SUError.noUpdateError.rawValue))
    driver.finishBackgroundCheck(error: current)
    XCTAssertEqual(driver.phase, .idle)
    driver.finishBackgroundCheck(error: NSError(domain: "Other", code: current.code))
    XCTAssertTrue(driver.phase.needsRetry)
  }

  @MainActor
  func testManualCheckDuringBackgroundRequestGetsFeedback() {
    let driver = UpdateController()
    let current = NSError(domain: SUSparkleErrorDomain, code: Int(SUError.noUpdateError.rawValue))
    driver.finishBackgroundCheck(error: current)
    XCTAssertEqual(driver.phase, .idle)
    driver.showUserInitiatedUpdateCheck {}
    driver.finishBackgroundCheck(error: current)
    XCTAssertEqual(driver.phase, .current)
    driver.showUserInitiatedUpdateCheck {}
    driver.finishBackgroundCheck(error: nil)
    XCTAssertEqual(driver.phase, .idle)
  }

  @MainActor
  func testLateBackgroundResultDoesNotDiscardOfferOrProgress() {
    let driver = UpdateController()
    let error = URLError(.timedOut)
    driver.offer(version: "2.0") { _ in XCTFail("Must wait for a click") }
    driver.finishBackgroundCheck(error: error)
    XCTAssertEqual(driver.phase, .available("2.0"))
    driver.showDownloadInitiated {}
    driver.finishBackgroundCheck(error: error)
    XCTAssertEqual(driver.phase, .downloading(0))
  }

  @MainActor
  func testOfferRequiresClickAndOnlyInstallsOnce() throws {
    let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    let store = Store(folder: temp)
    let driver = UpdateController(store: store)
    var choices: [SPUUserUpdateChoice] = []
    driver.offer(version: "2.0") { choices.append($0) }
    XCTAssertEqual(driver.phase, .available("2.0"))
    store.indexing = true
    driver.perform()
    XCTAssertTrue(choices.isEmpty)
    store.indexing = false
    driver.perform()
    driver.perform()
    XCTAssertEqual(choices, [.install])
    driver.showDownloadInitiated {}
    driver.showDownloadDidReceiveExpectedContentLength(500)
    driver.showDownloadDidReceiveData(ofLength: 200)
    XCTAssertEqual(driver.phase, .downloading(40))
    driver.showDownloadDidStartExtractingUpdate()
    driver.showReady { choices.append($0) }
    XCTAssertEqual(choices, [.install, .install])
    XCTAssertEqual(driver.phase, .installing)
  }

  @MainActor
  func testRestartWaitsDuringStudy() throws {
    let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    let store = Store(folder: temp)
    let driver = UpdateController(store: store)
    driver.offer(version: "2.0") { _ in }
    driver.perform()
    try store.commit(Library(entries: [Entry(book: "Book", data: ["word": "tide"])]))
    store.openBook("Book")
    XCTAssertTrue(store.studying)
    var installed = false
    driver.showReady { installed = $0 == .install }
    driver.perform()
    XCTAssertFalse(installed)
    XCTAssertEqual(driver.phase, .ready)
    store.browse()
    driver.perform()
    XCTAssertTrue(installed)
  }

  @MainActor
  func testFailureClearsPendingChoice() {
    let driver = UpdateController()
    driver.offer(version: "2.0") { _ in XCTFail("Should not install") }
    let error = URLError(.notConnectedToInternet)
    driver.showUpdaterError(error) {}
    driver.dismissUpdateInstallation()
    XCTAssertEqual(driver.phase, .failed(error.localizedDescription))
  }
}
