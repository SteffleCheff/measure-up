import Foundation

/// How large written music is drawn and how many of its lines show at once, so a line is never cut.
struct MusicFit: Hashable {
    /// 1 is the usual size of the screen.
    let size: CGFloat
    let lineCount: Int
    /// All lines are as high as the highest.
    let lineHeight: CGFloat
    var visibleLines: Int

    init(size: CGFloat, lineCount: Int, lineHeight: CGFloat) {
        self.size = size
        self.lineCount = lineCount
        self.lineHeight = lineHeight
        visibleLines = lineCount
    }

    var height: CGFloat { CGFloat(visibleLines) * lineHeight }
    var showsAll: Bool { visibleLines == lineCount }

    /// The largest size that shows the whole piece. If none does, the size that shows the most lines, and the rest scrolls.
    /// `choices` holds the whole piece at each size, the largest size first.
    static func best(of choices: [MusicFit], room: CGFloat) -> MusicFit? {
        if let whole = choices.first(where: { $0.height <= room }) { return whole }
        let parts = choices.map { choice in
            var part = choice
            part.visibleLines = min(max(Int(room / choice.lineHeight), 1), choice.lineCount)
            return part
        }
        guard let most = parts.map(\.visibleLines).max() else { return nil }
        // Where not even one line fits, the smallest is cut the least.
        return parts.first { $0.visibleLines == most && $0.height <= room } ?? parts.last
    }
}
