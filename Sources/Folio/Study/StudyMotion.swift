import SwiftUI

/// Grow the paper from the study button, or from the middle of the window
/// for a keyboard launch with the sidebar hidden. Clip the finished layout
/// instead of reflowing two columns of text as the opening expands.
struct StudyCover {
  let sidebar: CGFloat?
  var progress: CGFloat

  nonisolated static let inset: CGFloat = 14
  nonisolated static let height: CGFloat = 36

  nonisolated func opening(in rect: CGRect) -> CGRect {
    let start =
      sidebar.map { width in
        CGRect(
          x: Self.inset, y: ControlMetrics.barHeight, width: width - 2 * Self.inset,
          height: Self.height)
      } ?? rect.insetBy(dx: rect.width * 0.16, dy: rect.height * 0.16)
    return CGRect(
      x: start.minX * (1 - progress), y: start.minY * (1 - progress),
      width: start.width + (rect.width - start.width) * progress,
      height: start.height + (rect.height - start.height) * progress)
  }

  var corner: CGFloat { (1 - progress) * (18 + 46 * progress) }
  var tint: CGFloat { sidebar == nil ? 0 : 1 - Motion.progress(progress, from: 0, to: 0.48) }
}

enum StudyMotion {
  // Match the two type sizes as well as their centers. Keeping a fixed
  // layout size prevents the word wrapping and moving the text below it.
  static func scale(answer: Bool, visibility: Double) -> CGFloat {
    let large = Headword.Size.study.rawValue
    let small = Headword.Size.standard.rawValue
    let ratio = answer ? large / small : small / large
    return 1 + (ratio - 1) * (1 - visibility)
  }

  /// AppKit owns the anchor point. Compensate for it when scaling about the
  /// center, so that scrolling, hit testing and resize keep their native origin.
  static func transform(_ layer: CALayer, scale: CGFloat, x: CGFloat, y: CGFloat) -> NSValue {
    var transform = CATransform3DMakeScale(scale, scale, 1)
    transform.m41 = x + (0.5 - layer.anchorPoint.x) * layer.bounds.width * (1 - scale)
    transform.m42 = y + (0.5 - layer.anchorPoint.y) * layer.bounds.height * (1 - scale)
    return NSValue(caTransform3D: transform)
  }

  static let reveal = Motion.SpringCurve(duration: 0.34)
  static let key = "bench.study"

  @MainActor static func animate(
    _ layer: CALayer, _ tracks: [CAAnimation], on screen: NSScreen, motion: Motion? = nil,
    interrupted: Bool = false
  ) {
    let group: CAAnimationGroup
    if let motion {
      group = CAAnimationGroup()
      motion.configure(group, on: screen, interrupted: interrupted)
      for track in tracks { track.duration = group.duration }
      group.animations = tracks
    } else {
      group = reveal.group(tracks, on: screen)
    }
    group.fillMode = .both
    group.isRemovedOnCompletion = false
    layer.add(group, forKey: key)
  }

  /// An interrupted turn or reveal can start anywhere on the original path.
  /// Recover the progress from scale, since the fade has flat portions.
  static func visibility(scale: CGFloat, hiddenScale: CGFloat) -> Double {
    min(1, max(0, (scale - hiddenScale) / (1 - hiddenScale)))
  }
}
