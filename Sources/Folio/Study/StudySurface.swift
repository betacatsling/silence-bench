import SwiftUI

/// The live page stays at its final reading width. Only the layers covering
/// the library move, so neither scroll views nor text are laid out per frame.
struct StudySurface: NSViewRepresentable {
  let session: Session?
  let run: UUID?
  let sidebar: CGFloat?
  let didCover: (UUID) -> Void
  @Environment(\.colorScheme) private var scheme

  func makeNSView(context: Context) -> Host { Host() }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: Host, context: Context) -> CGSize? {
    proposal.replacingUnspecifiedDimensions()
  }

  func updateNSView(_ host: Host, context: Context) {
    var values = context.environment
    values.colorScheme = scheme
    let page = session.flatMap { session in
      run.map { Input(session: session, run: $0, values: values) }
    }
    host.present(
      page, sidebar: sidebar, reduced: values.accessibilityReduceMotion, didCover: didCover)
  }

  struct Input {
    let session: Session
    let run: UUID
    let values: EnvironmentValues
  }

  // Replacing NSHostingView.rootView resets in-flight SwiftUI transitions in
  // the toolbar and footer. Keep one root for the lifetime of this sheet.
  @Observable final class Model {
    var input: Input
    init(_ input: Input) { self.input = input }
  }

  struct Page: View {
    let model: Model
    var body: some View {
      let input = model.input
      input.session.id(input.run).environment(\.self, input.values)
    }
  }

  final class Host: NSView {
    private let paper = NSView()
    private let tint = CALayer()
    private let mask = CALayer()
    private let shade = CALayer()
    private var page: NSHostingView<Page>?
    private var run: UUID?
    private var completion: ((UUID) -> Void)?
    private var generation = 0
    private let key = StudyMotion.key
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      shade.backgroundColor = NSColor.black.cgColor
      shade.shadowColor = NSColor.black.cgColor
      shade.shadowOffset = CGSize(width: 0, height: 5)
      shade.shadowRadius = 18
      shade.shadowOpacity = 1
      shade.opacity = 0
      shade.cornerCurve = .continuous
      mask.cornerCurve = .continuous
      mask.backgroundColor = NSColor.black.cgColor
      tint.opacity = 0
      tint.zPosition = 1
      paper.wantsLayer = true
      paper.autoresizingMask = [.width, .height]
      layer?.addSublayer(shade)
      addSubview(paper)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
      super.layout()
      if completion != nil, mask.bounds.size != bounds.size { finish() }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      run == nil ? nil : super.hitTest(point)
    }

    func present(
      _ next: Input?, sidebar: CGFloat?, reduced: Bool, didCover: @escaping (UUID) -> Void
    ) {
      let previous = run
      let changed = previous != next?.run
      run = next?.run
      if let next {
        if let page {
          page.rootView.model.input = next
        } else {
          let view = NSHostingView(rootView: Page(model: Model(next)))
          view.sizingOptions = []
          view.safeAreaRegions = []
          view.frame = paper.bounds
          view.autoresizingMask = [.width, .height]
          paper.addSubview(view)
          page = view
        }
      }
      guard changed || (reduced && completion != nil) else { return }
      completion = didCover
      guard !reduced, previous == nil || next == nil else {
        finish()
        return
      }
      if mask.animation(forKey: key) != nil {
        // Installing the returning page can take several refreshes. Sample the
        // outgoing mask after that layout, immediately before retargeting it.
        generation += 1
        let request = generation
        Task { @MainActor [weak self] in
          guard let self, self.generation == request else { return }
          self.page?.layoutSubtreeIfNeeded()
          self.animate(sidebar: sidebar)
        }
      } else {
        animate(sidebar: sidebar)
      }
    }

    private func animate(sidebar: CGFloat?) {
      guard let page, let screen = window?.screen, !bounds.isEmpty,
        let document = page.layer, let clip = paper.layer
      else {
        finish()
        return
      }
      let interrupted = mask.animation(forKey: key) != nil
      let start = StudyCover(sidebar: sidebar, progress: 0).opening(in: bounds)
      var from: CGFloat = run == nil ? 1 : 0
      if interrupted, let current = mask.presentation(), bounds.width > start.width {
        from = min(1, max(0, (current.bounds.width - start.width) / (bounds.width - start.width)))
      }
      let to: CGFloat = run == nil ? 0 : 1
      let steps = (0...32).map {
        StudyCover(sidebar: sidebar, progress: from + (to - from) * CGFloat($0) / 32)
      }
      let frames = steps.map { $0.opening(in: bounds) }
      generation += 1
      let ticket = generation
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      CATransaction.setCompletionBlock { [weak self] in
        Task { @MainActor in
          guard let self, ticket == self.generation else { return }
          self.finish()
        }
      }
      defer { CATransaction.commit() }
      mask.frame = bounds
      shade.frame = bounds
      tint.frame = bounds
      tint.backgroundColor = NSColor(page.rootView.model.input.values.benchTheme.button).cgColor
      clip.mask = mask
      clip.addSublayer(tint)

      func animate(_ layer: CALayer, _ tracks: [CAAnimation]) {
        StudyMotion.animate(layer, tracks, on: screen, motion: .pane, interrupted: interrupted)
      }
      // The paper is an unflipped AppKit view inside the flipped window.
      func outline(flipped: Bool) -> [CAAnimation] {
        [
          Motion.track("bounds.size", frames.map { NSValue(size: $0.size) }),
          Motion.track(
            "position",
            frames.map {
              NSValue(point: CGPoint(x: $0.midX, y: flipped ? $0.midY : bounds.height - $0.midY))
            }),
          Motion.track("cornerRadius", steps.map(\.corner)),
        ]
      }
      animate(mask, outline(flipped: paper.isFlipped))
      animate(
        shade,
        outline(flipped: true) + [
          Motion.track(
            "opacity", steps.map { (1 - $0.progress) * 0.16 * (sidebar == nil ? $0.progress : 1) })
        ])
      animate(tint, [Motion.track("opacity", steps.map(\.tint))])
      let transforms = frames.map { rect in
        StudyMotion.transform(
          document, scale: rect.width / bounds.width,
          x: rect.midX - bounds.midX, y: bounds.midY - rect.midY)
      }
      var tracks: [CAAnimation] = [Motion.track("transform", transforms)]
      if sidebar == nil { tracks.append(Motion.track("opacity", steps.map(\.progress))) }
      animate(document, tracks)
    }

    private func finish() {
      generation += 1
      paper.layer?.mask = nil
      tint.removeFromSuperlayer()
      for layer in [tint, shade, mask, page?.layer] { layer?.removeAnimation(forKey: key) }
      let done = completion
      completion = nil
      if let run {
        Task { @MainActor in done?(run) }
      } else {
        page?.removeFromSuperview()
        page = nil
      }
    }
  }
}
