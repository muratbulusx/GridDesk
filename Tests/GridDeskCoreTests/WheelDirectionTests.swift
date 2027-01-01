import CoreGraphics
import XCTest
@testable import GridDeskCore

final class WheelDirectionTests: XCTestCase {
    private func scroll(_ unit: CGScrollEventUnit, _ vertical: Int32, _ horizontal: Int32 = 0) throws -> CGEvent {
        try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: unit, wheelCount: 2, wheel1: vertical, wheel2: horizontal, wheel3: 0))
    }

    private func values(_ event: CGEvent) -> [Double] {
        [CGEventField.scrollWheelEventDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventPointDeltaAxis1,
         .scrollWheelEventDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventPointDeltaAxis2].map { event.getDoubleValueField($0) }
    }

    func testWheelIsTurnedAround() throws {
        let event = try scroll(.line, 3, -2)
        let before = values(event)
        WheelDirection.correct(event, naturalScrolling: true)
        XCTAssertEqual(values(event), before.map { -$0 })
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis1), -3)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis2), 2)
    }

    /// A fast wheel moves further than its lines say.
    func testAccelerationIsKept() throws {
        let event = try scroll(.line, 1)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 7.5)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 75)
        WheelDirection.correct(event, naturalScrolling: true)
        XCTAssertEqual(Array(values(event).prefix(3)), [-1, -7.5, -75])
    }

    /// A slowly turned fine wheel reports less than a line.
    func testPartOfALine() throws {
        let event = try scroll(.line, 0)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0.25)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 2)
        WheelDirection.correct(event, naturalScrolling: true)
        XCTAssertEqual(Array(values(event).prefix(3)), [0, -0.25, -2])
    }

    func testTrackpadIsLeftAlone() throws {
        let event = try scroll(.pixel, 30, 12)
        let before = values(event)
        XCTAssertFalse(WheelDirection.isWheel(event))
        WheelDirection.correct(event, naturalScrolling: true)
        XCTAssertEqual(values(event), before)
    }

    /// Without natural scrolling the wheel already turns the way it does in Windows.
    func testNothingToDoWithoutNaturalScrolling() throws {
        let event = try scroll(.line, 3)
        let before = values(event)
        WheelDirection.correct(event, naturalScrolling: false)
        XCTAssertEqual(values(event), before)
    }
}
