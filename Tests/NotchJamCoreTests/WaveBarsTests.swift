import NotchJamCore
import XCTest

final class WaveBarsTests: XCTestCase {
    func testAllBandsGiveTheLevelsBack() {
        let levels: [Float] = (0..<12).map { Float($0) / 11 }
        XCTAssertEqual(AudioAnalyzer.bars(levels, count: 12), levels)
    }

    func testFewerBarsAverageTheirBands() {
        let levels: [Float] = [0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1]
        for value in AudioAnalyzer.bars(levels, count: 6) { XCTAssertEqual(value, 0.5, accuracy: 1e-6) }
        // Three bands each: 0, 1, 0 then 1, 0, 1.
        for (index, value) in AudioAnalyzer.bars(levels, count: 4).enumerated() {
            XCTAssertEqual(value, index.isMultiple(of: 2) ? 1.0 / 3 : 2.0 / 3, accuracy: 1e-6)
        }
    }

    func testUnevenSharesKeepTheShape() {
        let levels: [Float] = (0..<12).map { $0 < 6 ? 1 : 0 }
        let bars = AudioAnalyzer.bars(levels, count: 5)
        XCTAssertEqual(bars.count, 5)
        XCTAssertEqual(bars[0], 1, accuracy: 1e-6)
        XCTAssertEqual(bars[2], 0.5, accuracy: 1e-6)
        XCTAssertEqual(bars[4], 0, accuracy: 1e-6)
    }
}
