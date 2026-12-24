import XCTest

@testable import Folio

final class GlassTests: XCTestCase {
  func testMaterialRange() {
    XCTAssertEqual(GlassAppearance(-1).backingOpacity, 1)
    XCTAssertEqual(GlassAppearance(2).backingOpacity, 0)
    XCTAssertEqual(GlassAppearance(.nan).level, GlassAppearance.defaultLevel)
    XCTAssertFalse(GlassAppearance(GlassAppearance.defaultLevel).isClear)
    XCTAssertTrue(GlassAppearance(1).isClear)
    for step in 1...100 {
      let previous = GlassAppearance(Double(step - 1) / 100)
      let current = GlassAppearance(Double(step) / 100)
      XCTAssertLessThan(current.backingOpacity, previous.backingOpacity)
    }
  }

  func testReduceTransparencyAlwaysUsesSolidSurfaces() {
    for level in [0, GlassAppearance.defaultLevel, 1] {
      let solid = GlassAppearance(level, reduceTransparency: true)
      XCTAssertEqual(solid.backingOpacity, 1)
      XCTAssertFalse(solid.isClear)
    }
  }
}

extension GlassTests {
  func testSlidingSelectionStretchesBetweenStopsAndClampsToEnds() {
    let track = LiquidTrack(count: 2, width: 114, inset: 3)
    XCTAssertEqual(track.position(at: -18), 0)
    XCTAssertEqual(track.position(at: 57), 0.5)
    XCTAssertEqual(track.position(at: 135), 1)
    XCTAssertEqual(track.bounds(at: 0), 3...57)
    XCTAssertEqual(track.bounds(at: 1), 57...111)
    let middle = track.bounds(at: 0.5)
    XCTAssertGreaterThan(middle.upperBound - middle.lowerBound, track.stride)
    XCTAssertEqual(middle.lowerBound + middle.upperBound, 114, accuracy: 0.001)
  }

  func testPointerTracksButtonsAcrossTheGaps() {
    let track = LiquidTrack(count: 3, width: 112, inset: 2)
    for (index, x) in [20.0, 56.0, 92.0].enumerated() {
      XCTAssertEqual(track.position(at: x), CGFloat(index), accuracy: 0.001)
    }
    for x in -2...115 {
      let bounds = track.bounds(at: track.position(at: CGFloat(x)))
      XCTAssertGreaterThanOrEqual(bounds.lowerBound, 2)
      XCTAssertLessThanOrEqual(bounds.upperBound, 110)
    }
  }
}
