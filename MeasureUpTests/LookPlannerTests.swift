import Foundation
import Testing
@testable import MeasureUp

nonisolated struct LookPlannerTests {
    let rate = NoteRecognizer.sampleRate

    func room(_ seconds: Double) -> [Float] { (0..<Int(seconds * rate)).map { _ in Float.random(in: -0.001...0.001) } }

    /// A struck note: a click and a ringing tone that dies away.
    func note(_ seconds: Double) -> [Float] {
        (0..<Int(seconds * rate)).map { index in
            let time = Double(index) / rate
            return Float(0.3 * exp(-time * 3) * sin(2 * Double.pi * 440 * time)) + (index < 40 ? Float.random(in: -0.3...0.3) : 0)
        }
    }

    /// Feeds the sound in 10 ms buffers and returns where each look ended, as `ListeningStream` would.
    func looks(_ sound: [Float], planner: LookPlanner, isSounding: (Int) -> Bool = { _ in false }) -> [Int] {
        var planner = planner
        var heard = 0, lookedUntil = 0
        var looks: [Int] = []
        while heard < sound.count {
            let chunk = Array(sound[heard..<min(heard + 220, sound.count)])
            heard += chunk.count
            planner.add(chunk)
            if planner.shouldLook(heard: heard, lookedUntil: lookedUntil, isSounding: isSounding(heard)) {
                lookedUntil = heard
                looks.append(heard)
            }
        }
        return looks
    }

    @Test func doesNotLookInAQuietRoom() {
        let looks = looks(room(10), planner: LookPlanner())
        // Only until the second look has read past the start.
        #expect(looks.allSatisfy { $0 < Int(1.0 * rate) }, "\(looks)")
    }

    @Test func looksAsSoonAsAStrikeCanBeRead() throws {
        let planner = LookPlanner(lookahead: 0.09)
        let strike = Int(3 * rate)
        let looks = looks(room(3) + note(1), planner: planner)
        let first = try #require(looks.first { $0 > strike })
        // The planner hears the strike in the model's frame that holds it.
        let readable = strike / LookPlanner.frame * LookPlanner.frame + planner.lookahead + 2 * LookPlanner.frame
        #expect(first >= readable && first < readable + 221, "\(first - strike)")
    }

    @Test func keepsLookingWhileAKeySounds() {
        let looks = looks(room(1) + room(4), planner: LookPlanner(), isSounding: { _ in true })
        let restHop = LookPlanner().restHop
        #expect(looks.count >= Int(5 * rate) / restHop - 2, "\(looks.count)")
    }

    @Test func everyHopLooksEveryTwentiethOfASecond() {
        let looks = looks(room(2), planner: .everyHop)
        let gaps = zip(looks.dropFirst(), looks).map { $0 - $1 }
        #expect(!gaps.isEmpty && gaps.allSatisfy { $0 >= 1_102 && $0 < 1_102 + 220 }, "\(gaps)")
    }
}
