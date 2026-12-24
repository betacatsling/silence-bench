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
