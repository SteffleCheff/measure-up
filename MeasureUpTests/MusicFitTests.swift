import Foundation
import Testing
@testable import MeasureUp

struct MusicFitTests {
    /// Four lines at the usual size, three when they are smaller.
    private let choices = [MusicFit(size: 1, lineCount: 4, lineHeight: 100), MusicFit(size: 0.9, lineCount: 4, lineHeight: 90),
                           MusicFit(size: 0.8, lineCount: 3, lineHeight: 80)]

    @Test func showsTheWholePieceAtTheLargestSizeThatFits() throws {
        #expect(try #require(MusicFit.best(of: choices, room: 400)).size == 1)
        #expect(try #require(MusicFit.best(of: choices, room: 399)).size == 0.9)
        let small = try #require(MusicFit.best(of: choices, room: 250))
        #expect(small.size == 0.8 && small.showsAll && small.height == 240)
    }

    @Test func showsAsManyWholeLinesAsFit() throws {
        for room in stride(from: CGFloat(80), to: 240, by: 1) {
            let fit = try #require(MusicFit.best(of: choices, room: room))
            #expect(fit.height <= room && !fit.showsAll)
        }
        // Two lines help to read ahead, so they win over one larger line.
        #expect(try #require(MusicFit.best(of: choices, room: 170)).visibleLines == 2)
        #expect(try #require(MusicFit.best(of: choices, room: 200)).size == 1)
    }

    @Test func keepsOneLineWhereNothingFits() throws {
        let fit = try #require(MusicFit.best(of: choices, room: 40))
        #expect(fit.size == 0.8 && fit.visibleLines == 1)
        #expect(MusicFit.best(of: [], room: 40) == nil)
    }
}
