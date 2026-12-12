import Foundation
import Testing
@testable import NotchJamCore

private let speeds = [0.5, 1, 2]

@Test func correctedTempoFitsWhateverIsDetected() {
    let fast = SongCorrection(tempo: 150, flipsBeat: false)
    #expect(fast.speed(for: 75, among: speeds) == 2)
    #expect(fast.speed(for: 149, among: speeds) == 1)
    #expect(SongCorrection(tempo: 70, flipsBeat: false).speed(for: 140.5, among: speeds) == 0.5)
    #expect(SongCorrection(tempo: nil, flipsBeat: true).speed(for: 140, among: speeds) == 1)
}

@Test func memoryKeepsTheLatestSongsWithoutTheirNames() throws {
    var memory = SongMemory()
    for song in 0...SongMemory.limit { memory["song \(song)"] = SongCorrection(tempo: 100, flipsBeat: true) }
    #expect(memory["song 0"] == nil && memory["song 1"] != nil)
    memory["song 1"] = nil
    #expect(memory["song 1"] == nil)
    let data = try JSONEncoder().encode(memory)
    #expect(!String(decoding: data, as: UTF8.self).contains("song"))
    #expect(try JSONDecoder().decode(SongMemory.self, from: data) == memory)
}
