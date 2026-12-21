import CoreGraphics
@testable import NotchJamCore
import XCTest

final class WaveShapeTests: XCTestCase {
    private let sizes = [CGSize(width: 22, height: 16), CGSize(width: 76, height: 40), CGSize(width: 196, height: 100)]

    private func assertInside(_ shape: WaveShape, _ size: CGSize, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(shape.parts.isEmpty, label, file: file, line: line)
        let box = CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01)
        for part in shape.parts where !part.path.isEmpty {
            let bounds = part.path.boundingBoxOfPath.insetBy(dx: -part.lineWidth / 2, dy: -part.lineWidth / 2)
            XCTAssertTrue(box.contains(bounds), "\(label): \(bounds) outside \(size)", file: file, line: line)
        }
    }

    func testEveryStyleStaysInItsBox() {
        for origin in WaveOrigin.allCases {
            for size in sizes {
                for count in [4, 6, 12] {
                    let levels = (0..<count).map { Double($0 % 3) / 2 }
                    let label = "\(origin) \(size) \(count)"
                    assertInside(.bars(levels.map { CGFloat($0) }, origin: origin, size: size), size, "bars " + label)
                    assertInside(.dots(heights: levels, trails: levels.map { 1 - $0 }, origin: origin, size: size), size, "dots " + label)
                    let trace = (0..<60).map { Float(sin(Double($0) / 4)) * 1.3 }
                    assertInside(.scope([trace, trace.map { -$0 }], origin: origin, size: size, glow: 1), size, "line " + label)
                }
            }
        }
    }

    func testStillDotsLeaveNoStreak() {
        let shape = WaveShape.dots(heights: [0.5, 0.5], trails: [0.5, 0.5], origin: .bottom, size: CGSize(width: 76, height: 40))
        XCTAssertTrue(shape.parts[0].path.isEmpty)
        let moving = WaveShape.dots(heights: [0.9, 0.5], trails: [0.2, 0.5], origin: .bottom, size: CGSize(width: 76, height: 40))
        XCTAssertFalse(moving.parts[0].path.isEmpty)
    }

    func testSilentScopeIsFlat() {
        let shape = WaveShape.scope([[Float](repeating: 0, count: 40)], origin: .middle, size: CGSize(width: 76, height: 40))
        XCTAssertEqual(shape.parts.last!.path.boundingBoxOfPath.height, 0, accuracy: 0.01)
        XCTAssertEqual(shape.parts.last!.path.boundingBoxOfPath.midY, 20, accuracy: 0.01)
    }
}

final class ScopeTraceTests: XCTestCase {
    func testARepeatingSoundHoldsStill() {
        var trace = ScopeTrace()
        var traces: [[Float]] = []
        // The same tone, caught at different moments.
        for start in [0, 37, 101, 180] {
            let samples = (0..<3072).map { Float(sin(2 * .pi * 110 * Double($0 + start) / 48_000)) * 0.5 }
            traces = trace.add(samples, points: 100, keep: 4, elapsed: 1.0 / 60)
        }
        XCTAssertEqual(traces.count, 4)
        for points in zip(traces[0], traces[3]) { XCTAssertEqual(points.0, points.1, accuracy: 0.08) }
    }

    func testScalesToTheLoudestRecently() {
        var trace = ScopeTrace()
        let quiet = (0..<3072).map { Float(sin(Double($0) / 20)) * 0.01 }
        let loudest = trace.add(quiet, points: 100, keep: 1, elapsed: 1.0 / 60)[0].map(abs).max()!
        XCTAssertGreaterThan(loudest, 0.3)
        XCTAssertLessThanOrEqual(loudest, 1)
    }

    func testFadesToAFlatLine() {
        var trace = ScopeTrace()
        _ = trace.add((0..<3072).map { Float(sin(Double($0) / 20)) }, points: 50, keep: 2, elapsed: 1.0 / 60)
        var traces: [[Float]] = []
        for _ in 0..<60 { traces = trace.fade(points: 50, keep: 2, elapsed: 1.0 / 60) }
        XCTAssertLessThan(traces.last!.map(abs).max()!, 0.001)
    }
}

final class BouncersTests: XCTestCase {
    func testAHitThrowsADotThatFallsBack() {
        var dots = Bouncers(count: 1)
        let frame = 1.0 / 60
        for _ in 0..<60 { dots.step(levels: [0.3], elapsed: frame, gravity: 28) }
        let resting = dots.heights[0]
        dots.step(levels: [1], elapsed: frame, gravity: 28)
        var highest = dots.heights[0]
        for _ in 0..<6 { dots.step(levels: [0.3], elapsed: frame, gravity: 28); highest = max(highest, dots.heights[0]) }
        XCTAssertGreaterThan(highest, resting + 0.4)
        for _ in 0..<30 { dots.step(levels: [0.3], elapsed: frame, gravity: 28) }
        XCTAssertLessThan(dots.heights[0], highest - 0.3)
    }

    func testASteadySoundSettlesLow() {
        var dots = Bouncers(count: 1)
        for _ in 0..<300 { dots.step(levels: [0.8], elapsed: 1.0 / 60, gravity: 28) }
        XCTAssertLessThan(dots.heights[0], 0.35)
    }

    func testSilenceComesToRest() {
        var dots = Bouncers(count: 2)
        dots.step(levels: [1, 1], elapsed: 1.0 / 60, gravity: 28)
        for _ in 0..<120 { dots.step(levels: [0, 0], elapsed: 1.0 / 60, gravity: 28) }
        XCTAssertEqual(dots.heights, [0, 0])
        XCTAssertLessThan(dots.trails.max()!, 0.01)
    }

    func testAKickLiftsEveryDot() {
        var dots = Bouncers(count: 3)
        dots.step(levels: [0, 0, 0], elapsed: 1.0 / 60, gravity: 28, kick: Bouncers.kick(reaching: 0.35, gravity: 28))
        var highest = 0.0
        for _ in 0..<20 { dots.step(levels: [0, 0, 0], elapsed: 1.0 / 60, gravity: 28); highest = max(highest, dots.heights.min()!) }
        XCTAssertEqual(highest, 0.35, accuracy: 0.05)
    }
}

final class SampleRingTests: XCTestCase {
    func testCopiesWhatWasHeardUpToATime() {
        var ring = SampleRing(capacity: 1000)
        let values = (0..<800).map(Float.init)
        values.withUnsafeBufferPointer { ring.append($0, time: 10, sampleRate: 100) }
        var output: [Float] = []
        // Heard at 10.00 to 17.99; up to 15.0 ends with sample 499.
        XCTAssertTrue(ring.copy(endingAt: 15, count: 100, into: &output))
        XCTAssertEqual(output.first, 400)
        XCTAssertEqual(output.last, 499)
        // Later than the newest gives the newest.
        XCTAssertTrue(ring.copy(endingAt: 30, count: 10, into: &output))
        XCTAssertEqual(output.last, 799)
    }

    func testWrapsAround() {
        var ring = SampleRing(capacity: 100)
        for chunk in 0..<5 {
            let values = (0..<60).map { Float(chunk * 60 + $0) }
            values.withUnsafeBufferPointer { ring.append($0, time: Double(chunk * 60) / 100, sampleRate: 100) }
        }
        var output: [Float] = []
        XCTAssertTrue(ring.copy(endingAt: ring.endTime, count: 100, into: &output))
        XCTAssertEqual(output, (200..<300).map(Float.init))
        XCTAssertFalse(ring.copy(endingAt: ring.endTime, count: 101, into: &output))
    }
}
