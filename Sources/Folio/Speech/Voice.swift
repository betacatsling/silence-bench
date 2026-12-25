import AVFoundation
import SwiftUI

@MainActor
final class VoicePlayer: ObservableObject {
  private lazy var fallback = AVSpeechSynthesizer()
  private var player: AVAudioPlayer?
  private var request: Task<Void, Never>?
  private let engine = SpeechEngine()
  private let cache = NSCache<NSString, NSData>()
  @Published private(set) var preparing: String?
  init() { cache.totalCostLimit = 12 * 1024 * 1024 }

  func stop() {
    request?.cancel()
    player?.stop()
    fallback.stopSpeaking(at: .immediate)
    preparing = nil
  }

  func play(_ raw: String, code: String, speed: Double) {
    let text = raw.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "’", with: "'")
      .clean
    guard !text.isEmpty else { return }
    stop()
    let key = "\(code)|\(speed)|\(text)" as NSString
    if let audio = cache.object(forKey: key), playWAV(audio as Data) { return }
    preparing = code + "|" + raw
    let rate = (code == "GB" ? 0.93 : 1.03) * speed
    let engine = self.engine
    request = Task(priority: .userInitiated) { [weak self] in
      let sound = await engine.generateIfActive(text, code: code, speed: rate)
      guard !Task.isCancelled, let self else { return }
      preparing = nil
      if let sound, playWAV(sound) {
        cache.setObject(sound as NSData, forKey: key, cost: sound.count)
      } else {
        let u = AVSpeechUtterance(string: text)
        let lang = code == "GB" ? "en-GB" : "en-US"
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
          $0.language == lang && $0.quality.rawValue > 1
        }
        u.voice =
          voices.max { $0.quality.rawValue < $1.quality.rawValue }
          ?? AVSpeechSynthesisVoice(language: lang)
        u.rate = Float(0.47 * speed)
        fallback.speak(u)
      }
    }
  }
  private func playWAV(_ data: Data) -> Bool {
    guard let audio = try? AVAudioPlayer(data: data), audio.duration > 0.06 else { return false }
    player = audio
    return audio.play()
  }
}

private actor SpeechEngine {
  // Serialize model loads and skip superseded clicks while an earlier request finishes.
  func generateIfActive(_ text: String, code: String, speed: Double) -> Data? {
    if Task.isCancelled { return nil }
    return try? generate(text, code: code, speed: speed)
  }
  private func generate(_ text: String, code: String, speed: Double) throws -> Data? {
    guard text.utf8.count <= 4096, let pack = VoicePack.current else { return nil }
    let proc = Process()
    let input = Pipe()
    let output = Pipe()
    proc.executableURL = pack.helper
    proc.currentDirectoryURL = pack.voices
    proc.arguments = [code, String(speed)]
    proc.standardInput = input
    proc.standardOutput = output
    proc.standardError = FileHandle.nullDevice
    try proc.run()
    let phrase = text.last.map({ $0.isLetter }) == true ? text + "." : text
    try input.fileHandleForWriting.write(contentsOf: Data(phrase.utf8))
    try input.fileHandleForWriting.close()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    return proc.terminationStatus == 0 && data.starts(with: "RIFF".utf8) ? data : nil
  }
}

struct SpokenExample: View {
  @Environment(\.benchAccent) private var accent: Color
  let text: String
  var centered = false
  var compact = false

  private var sentence: Text {
    text.components(separatedBy: "**").enumerated().reduce(Text("")) { result, part in
      let segment = Text(verbatim: part.element)
      return result
        + (part.offset.isMultiple(of: 2) ? segment : segment.bold().foregroundColor(accent))
    }
  }

  var body: some View {
    // Leave room for a native button at the end of the last line, even when text wraps.
    sentence.font(.system(size: centered ? 27 : compact ? 18 : 21, design: .serif))
      .multilineTextAlignment(centered ? .center : .leading)
      .lineSpacing(centered ? 6 : 5).textSelection(.enabled)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.trailing, 32)
      .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
        GeometryReader { proxy in
          let anchor = layouts.first
          let origin = anchor.map { proxy[$0.origin] } ?? .zero
          let last = anchor?.layout.last?.typographicBounds.rect
          Pronunciation(text: text, sentence: true)
            .position(
              x: last.map { origin.x + $0.maxX + 18 } ?? (proxy.size.width - 14),
              y: last.map { origin.y + $0.midY } ?? (proxy.size.height - 13))
        }
      }
  }
}

struct Pronunciation: View {
  @Environment(\.benchAccent) private var accent: Color
  @EnvironmentObject private var settings: AppSettings
  @EnvironmentObject private var voice: VoicePlayer
  let text: String
  var sentence = false

  var body: some View {
    HStack(spacing: 10) {
      ForEach(sentence ? [settings.accentCode] : ["US", "GB"], id: \.self) { code in
        voiceButton(code)
      }
    }.fixedSize()
      .contextMenu {
        Button(L("美式发音", "American English")) { play("US") }
        Button(L("英式发音", "British English")) { play("GB") }
      }
  }

  private func play(_ code: String) {
    voice.play(text, code: code, speed: settings.speed)
  }

  private func voiceButton(_ code: String) -> some View {
    let dialect = code == "US" ? L("美式发音", "American English") : L("英式发音", "British English")
    let label = sentence ? ShortcutAction.readExample.title : dialect
    let help = sentence ? label + L(" · 右键切换口音", " · Right-click for accents") : label
    return Button {
      play(code)
    } label: {
      HStack(spacing: 4) {
        if !sentence {
          Text(code == "US" ? L("美", "US") : L("英", "UK")).font(ControlMetrics.label)
        }
        Image(systemName: voice.preparing == code + "|" + text ? "waveform" : "speaker.wave.2.fill")
          .font(.system(size: sentence ? 15 : 13, weight: .medium)).frame(width: sentence ? 26 : 17)
      }.foregroundStyle(accent).frame(minHeight: 24).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(label).help(help)
  }
}
