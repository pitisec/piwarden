import CoreGraphics
import XCTest

final class PointerGateTests: XCTestCase {
    func testAStillPointerDoesNotSelect() {
        var gate = PointerGate()
        gate.hold(at: CGPoint(x: 100, y: 200))
        XCTAssertFalse(gate.allows(at: CGPoint(x: 100, y: 200)))
        XCTAssertFalse(gate.allows(at: CGPoint(x: 100.4, y: 200.3)))
    }

    func testAMovedPointerSelectsAndStaysOpen() {
        var gate = PointerGate()
        gate.hold(at: CGPoint(x: 100, y: 200))
        XCTAssertTrue(gate.allows(at: CGPoint(x: 103, y: 200)))
        XCTAssertTrue(gate.allows(at: CGPoint(x: 103, y: 200)))
    }

    func testHoldingAgainClosesIt() {
        var gate = PointerGate()
        gate.hold(at: .zero)
        XCTAssertTrue(gate.allows(at: CGPoint(x: 5, y: 5)))
        gate.hold(at: CGPoint(x: 5, y: 5))
        XCTAssertFalse(gate.allows(at: CGPoint(x: 5, y: 5)))
    }

    func testWithoutAHoldItAllows() {
        var gate = PointerGate()
        XCTAssertTrue(gate.allows(at: .zero))
    }
}
