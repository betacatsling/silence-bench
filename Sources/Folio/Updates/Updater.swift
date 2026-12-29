import Sparkle
import SwiftUI

/// Sparkle schedules checks, authenticates the feed and archive, and replaces the app.
@MainActor
final class UpdateController: NSObject, ObservableObject {
  enum Phase: Equatable {
    case idle, checking, current
    case available(String)
    case downloading(Int)
    case extracting, ready, installing
    case failed(String)
    var needsRow: Bool { actionable || (busy && self != .checking) }
    var needsRetry: Bool {
      if case .failed = self { return true }
      return false
    }
    var menuTitle: String {
      self == .current ? L("已是最新版本 · 再次检查", "Up to Date · Check Again") : title
    }
    var busy: Bool {
      switch self {
      case .checking, .downloading, .extracting, .installing: true
      default: false
      }
    }
    var actionable: Bool {
      switch self {
      case .available, .ready: true
      default: false
      }
    }
    var title: String {
      switch self {
      case .idle: L("检查更新", "Check for Updates")
      case .checking: L("正在检查…", "Checking…")
      case .current: L("已是最新版本", "Up to Date")
      case .available(let v): L("更新至 \(v)", "Update to \(v)")
      case .downloading(let n): L("正在下载 \(n)%", "Downloading \(n)%")
      case .extracting: L("正在准备更新…", "Preparing Update…")
      case .ready: L("重启并更新", "Restart and Update")
      case .installing: L("正在重启…", "Restarting…")
      case .failed: L("重试更新", "Retry Update")
      }
    }
  }

  @Published private(set) var phase = Phase.idle
  private var updater: SPUUpdater?
  private var respond: ((SPUUserUpdateChoice) -> Void)?
  private var expected: UInt64 = 0
  private var received: UInt64 = 0
  private weak var store: Store?

  init(store: Store? = nil) {
    self.store = store
    super.init()
  }
  private var requested = false
  static let version =
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

  func start(_ store: Store, checkOnLaunch: Bool = true) {
    guard updater == nil else { return }
    self.store = store
    let engine = SPUUpdater(
      hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
    // Ask caches to revalidate GitHub's moving /latest/ redirect.
    engine.httpHeaders = ["Cache-Control": "no-cache"]
    do {
      try engine.start()
      updater = engine
      // Check once even on a quick relaunch. Sparkle owns all subsequent scheduling.
      if checkOnLaunch && engine.automaticallyChecksForUpdates {
        engine.checkForUpdatesInBackground()
      }
    } catch { phase = .failed(error.localizedDescription) }
  }

  func perform() {
    guard !phase.busy, let store else { return }
    if phase.actionable {
      guard store.canRestart, let reply = respond else { return }
      if case .available = phase {
        do { try VoicePack.preserve() } catch {
          store.error =
            L("无法保留离线语音，已暂停更新。", "Could not save the voice pack. Update paused.")
            + error.localizedDescription
          return
        }
      }
      respond = nil
      requested = true
      phase = phase == .ready ? .installing : .downloading(0)
      reply(.install)
    } else {
      if updater == nil { start(store, checkOnLaunch: false) }
      guard let updater else { return }
      if updater.canCheckForUpdates {
        phase = .checking
        updater.checkForUpdates()
      } else if updater.sessionInProgress {
        // A manual click during the silent feed request should get its result too.
        phase = .checking
      }
    }
  }

  var help: String {
    if case .failed(let message) = phase { return message }
    if phase.actionable {
      return L("更新后会自动重新打开 \(appDisplayName)", "\(appDisplayName) will restart after updating.")
    }
    return "\(appDisplayName) \(Self.version)"
  }
}

extension UpdateController: SPUUpdaterDelegate {
  func updater(
    _ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?
  ) {
    guard updateCheck == .updatesInBackground else { return }
    finishBackgroundCheck(error: error)
  }

  func finishBackgroundCheck(error: Error?) {
    // Never replace an install choice or progress with a late check result.
    guard !phase.needsRow else { return }
    guard let error = error as NSError? else {
      if phase == .checking { phase = .idle }
      return
    }
    if error.domain == SUSparkleErrorDomain && error.code == SUError.noUpdateError.rawValue {
      // A silent check can clear a stale failure. Only show success for a manual click.
      if phase == .checking { phase = .current } else if phase.needsRetry { phase = .idle }
    } else {
      phase = .failed(error.localizedDescription)
    }
  }
}

extension Store {
  var canRestart: Bool {
    newWordDraft == nil && wordEdits.isEmpty && !indexing && !importingBook && !studying
      && panel == nil && pendingRemoval == nil
      && error == nil && NSApp?.modalWindow == nil
      && NSApp?.windows.contains { $0.attachedSheet != nil } != true
  }
}

extension UpdateController: SPUUserDriver {
  func show(
    _ request: SPUUpdatePermissionRequest,
    reply: @escaping (SUUpdatePermissionResponse) -> Void
  ) {
    reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
  }
  func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) { phase = .checking }
  func showUpdateFound(
    with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
    reply: @escaping (SPUUserUpdateChoice) -> Void
  ) {
    guard appcastItem.signingValidationStatus == .succeeded, !appcastItem.isInformationOnlyUpdate,
      appcastItem.fileURL?.scheme == "https"
    else {
      phase = .failed(L("无法验证更新信息", "Cannot verify this update."))
      reply(.dismiss)
      return
    }
    offer(version: appcastItem.displayVersionString, reply: reply)
  }
  func offer(version: String, reply: @escaping (SPUUserUpdateChoice) -> Void) {
    respond = reply
    phase = .available(version)
  }
  func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
  func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}
  func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
    phase = .current
    acknowledgement()
  }
  func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
    phase = .failed(error.localizedDescription)
    acknowledgement()
  }
  func showDownloadInitiated(cancellation: @escaping () -> Void) {
    expected = 0
    received = 0
    phase = .downloading(0)
  }
  func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
    expected = expectedContentLength
  }
  func showDownloadDidReceiveData(ofLength length: UInt64) {
    received += length
    guard expected > 0 else { return }
    let next = Phase.downloading(Int(100 * min(1, Double(received) / Double(expected))))
    if phase != next { phase = next }
  }
  func showDownloadDidStartExtractingUpdate() { phase = .extracting }
  func showExtractionReceivedProgress(_ progress: Double) {}
  func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
    if requested && store?.canRestart == true {
      phase = .installing
      reply(.install)
    } else {
      respond = reply
      phase = .ready
    }
  }
  func showInstallingUpdate(
    withApplicationTerminated applicationTerminated: Bool,
    retryTerminatingApplication: @escaping () -> Void
  ) {
    phase = .installing
  }
  func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
    acknowledgement()
  }
  func dismissUpdateInstallation() {
    requested = false
    respond = nil
    if phase.busy || phase.actionable { phase = .idle }
  }
}
