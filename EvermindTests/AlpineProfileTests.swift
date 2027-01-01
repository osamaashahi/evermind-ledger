import Foundation
import XCTest
@testable import Evermind

final class AlpineProfileTests: XCTestCase {
    func testAllTimeScalesPreserveMeasurementsAndMakeNoAdditionalPeaks() throws {
        for count in [4, 7, 12, 28, 29, 30, 31] {
            for width: CGFloat in [320, 393, 430, 768] {
                let values: [Double?] = (0..<count).map { [0.0, 0.3, 1.0, 1.0, 0.7][$0 % 5] }
                let profile = AlpineProfile(fractions: values, width: width)
                let area = try XCTUnwrap(profile.slopes.first)
                let anchors = profile.samples.compactMap { $0 }
                XCTAssertEqual(anchors.count, count)
                XCTAssertEqual(area.line.first, anchors.first)
                XCTAssertEqual(area.line.last, anchors.last)
                XCTAssertLessThanOrEqual(try XCTUnwrap(area.skyline.first).x, 0)
                XCTAssertGreaterThanOrEqual(try XCTUnwrap(area.skyline.last).x, width)
                XCTAssertEqual(area.line, profile.slopes.first?.line)
                XCTAssertEqual(anchors[0].x, 22 + (width - 44) / CGFloat(2 * count), accuracy: 0.0001)
                XCTAssertEqual(anchors[0].y, 70)
                XCTAssertEqual(anchors[2].y, 14)
                for (first, last) in zip(anchors, anchors.dropFirst()) {
                    let span = area.line.filter { first.x <= $0.x && $0.x <= last.x }
                    XCTAssertEqual(span.first, first)
                    XCTAssertEqual(span.last, last)
                    XCTAssertTrue(zip(span, span.dropFirst()).allSatisfy { a, b in
                        a.x < b.x && (first.y <= last.y ? a.y <= b.y : a.y >= b.y)
                    })
                }
            }
        }
    }

    func testUnfinishedRangeFadesAtLastMeasurementWithoutDroppingToZero() throws {
        let profile = AlpineProfile(fractions: [0, 0.5, 1, nil, nil], width: 390)
        let slope = try XCTUnwrap(profile.slopes.first)
        XCTAssertTrue(slope.fadeRight)
        XCTAssertFalse(slope.fadeLeft)
        XCTAssertEqual(slope.line.last, profile.samples[2])
        XCTAssertEqual(slope.skyline.last?.y, slope.line.last?.y)
        XCTAssertLessThan(try XCTUnwrap(slope.skyline.last).x, 22 + profile.step * 3)
    }

    func testMissingSlotsSplitTheLineAndOneObservationHasNoInventedSlope() {
        let profile = AlpineProfile(fractions: [nil, 1, nil, 0.3, 0.5, nil], width: 393)
        let runs = profile.slopes
        XCTAssertEqual(runs.count, 2)
        XCTAssertEqual(runs.first?.line.count, 1)
        XCTAssertTrue(runs.first?.skyline.allSatisfy { $0.y == 14 } == true)
        XCTAssertEqual(runs.last?.line.first, profile.samples[3])
    }

    func testEmptyOrZeroPeriodsHaveNoPeaks() {
        XCTAssertTrue(AlpineProfile(fractions: [], width: 390).slopes.isEmpty)
        XCTAssertTrue(AlpineProfile(fractions: [nil, nil], width: 390).slopes.isEmpty)
        XCTAssertTrue(AlpineProfile(fractions: [1], width: 0).slopes.isEmpty)
        let slope = AlpineProfile(fractions: [0, 0, 0], width: 390).slopes.first
        XCTAssertTrue(slope?.peaks.isEmpty == true)
        XCTAssertTrue(slope?.skyline.allSatisfy { $0.y == 70 } == true)
    }
}
