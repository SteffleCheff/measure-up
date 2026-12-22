import CoreGraphics
import Foundation
import Testing
@testable import MeasureUp

/// Builds small one-page PDFs like notation programs export them. The fonts are not embedded: reading needs only
/// their names, encodings and widths. /M is a SMuFL music font, /T a text font with every glyph 0.6 em wide,
/// /TI the same in italics, /O the Opus font of Finale songbooks, /OT its text font.
enum TestPDF {
    /// The SMuFL code points that /M draws: code 1 is the first, and so on.
    static let music = ["\u{E0A4}", "\u{E0A3}", "\u{E0A2}", "\u{E050}", "\u{E062}", "\u{E262}", "\u{E260}", "\u{E084}",
                        "\u{E1E7}", "\u{E240}", "\u{E4E5}", "\u{E083}"]

    /// With `qtCMap`, the ToUnicode map gives the music glyphs as one range that maps to an array, like the PDFs of Qt
    /// (Sibelius on Windows).
    static func document(_ content: String, qtCMap: Bool = false) -> CGPDFDocument {
        let values = music.map { String(format: "<%04X>", $0.unicodeScalars.first!.value) }
        let cmap = "/CIDInit /ProcSet findresource begin 12 dict begin begincmap\n"
            + (qtCMap
                ? String(format: "2 beginbfrange\n<0000> <0000> <0000>\n<0001> <%04X> [", music.count) + values.joined(separator: " ") + "]\nendbfrange\n"
                : "\(music.count) beginbfchar\n" + values.enumerated().map { String(format: "<%04X> ", $0.offset + 1) + $0.element }.joined(separator: "\n") + "\nendbfchar\n")
            + "endcmap end end"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 842] /Resources << /Font << /M 4 0 R /T 6 0 R /O 9 0 R /OT 10 0 R /TI 11 0 R >> >> /Contents 7 0 R >>",
            "<< /Type /Font /Subtype /Type0 /BaseFont /ABCDEF+Bravura /Encoding /Identity-H /DescendantFonts [5 0 R] /ToUnicode 8 0 R >>",
            "<< /Type /Font /Subtype /CIDFontType2 /BaseFont /Bravura /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> /DW 0 >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding /FirstChar 32 /LastChar 126 /Widths [\(Array(repeating: "600", count: 95).joined(separator: " "))] >>",
            "<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream",
            "<< /Length \(cmap.utf8.count) >>\nstream\n\(cmap)\nendstream",
            "<< /Type /Font /Subtype /Type1 /BaseFont /OpusStd /Encoding /WinAnsiEncoding >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /OpusTextStd /Encoding /WinAnsiEncoding >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Oblique /Encoding /WinAnsiEncoding /FirstChar 32 /LastChar 126 /Widths [\(Array(repeating: "600", count: 95).joined(separator: " "))] >>",
        ]
        var pdf = "%PDF-1.4\n", offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(pdf.utf8.count)
            pdf += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let xref = pdf.utf8.count
        pdf += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n" + offsets.map { String(format: "%010d 00000 n \n", $0) }.joined()
        pdf += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return CGPDFDocument(CGDataProvider(data: Data(pdf.utf8) as CFData)!)!
    }

    static func glyph(_ symbol: String, _ x: Double, _ y: Double, size: Double = 20) -> String {
        String(format: "BT /M %g Tf 1 0 0 1 %g %g Tm <%04X> Tj ET\n", size, x, y, music.firstIndex(of: symbol)! + 1)
    }

    static func text(_ string: String, _ x: Double, _ y: Double, size: Double = 10, italic: Bool = false) -> String {
        "BT /T\(italic ? "I" : "") \(size) Tf 1 0 0 1 \(x) \(y) Tm (\(string)) Tj ET\n"
    }

    static func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> String { "\(x1) \(y1) m \(x2) \(y2) l S\n" }

    /// Five lines 5 points apart, starting at `bottom`.
    static func staff(bottom: Double, from x1: Double = 50, to x2: Double = 550) -> String {
        (0..<5).map { line(x1, bottom + Double($0) * 5, x2, bottom + Double($0) * 5) }.joined()
    }

    /// The beams over stems that end at `y`, one under the other.
    static func beams(_ count: Int, from x1: Double, to x2: Double, y: Double) -> String {
        (0..<count).map { "\(x1) \(y - 2.5 - Double($0) * 4) \(x2 - x1) 2.5 re f\n" }.joined()
    }

    /// A black or half notehead with its stem going up from the right edge of the head.
    static func note(_ head: String, _ x: Double, _ y: Double, stemTo top: Double? = nil) -> String {
        glyph(head, x, y) + line(x + 5.9, y, x + 5.9, top ?? y + 17.5)
    }
}

struct PDFPageReaderTests {
    func content(_ stream: String) -> PDFPageContent { PDFPageContent.read(TestPDF.document(stream).page(at: 1)!) }

    @Test func readsMusicGlyphsThroughTheToUnicodeMap() {
        let glyphs = content(TestPDF.glyph("\u{E0A4}", 100, 200)).glyphs
        #expect(glyphs.count == 1)
        #expect(glyphs[0].text == "\u{E0A4}")
        #expect(glyphs[0].font == "Bravura")
        #expect(glyphs[0].origin == CGPoint(x: 100, y: 200))
        #expect(glyphs[0].size == 20)
    }

    @Test func readsAToUnicodeRangeThatMapsToAnArray() {
        let stream = TestPDF.glyph("\u{E050}", 50, 100) + TestPDF.glyph("\u{E0A4}", 70, 100) + TestPDF.glyph("\u{E083}", 90, 100)
        let glyphs = PDFPageContent.read(TestPDF.document(stream, qtCMap: true).page(at: 1)!).glyphs
        #expect(glyphs.map(\.text) == ["\u{E050}", "\u{E0A4}", "\u{E083}"])
    }

    @Test func readsAWinAnsiFontLikeOpus() {
        #expect(content("BT /O 16 Tf 10 20 Td (\\234w) Tj ET").glyphs.map(\.text) == ["œ", "w"])
    }

    @Test func movesEachGlyphByItsWidthAndTheTJAdjustment() {
        let glyphs = content("BT /T 10 Tf 2 0 0 2 50 50 Tm [(AB) -1000 (C)] TJ ET").glyphs
        #expect(glyphs.map(\.text) == ["A", "B", "C"])
        // 0.6 em at 10 points, doubled by the text matrix. The adjustment of -1000 moves one more em.
        #expect(glyphs.map(\.origin.x) == [50, 62, 94])
        #expect(glyphs[0].size == 20)
    }

    @Test func readsEachSubpathWithTheCurrentMatrix() {
        let paths = content("q 2 0 0 2 0 0 cm 10 10 m 20 10 l 10 30 m 10 40 l S Q 5 5 10 10 re f").paths
        #expect(paths.map(\.points) == [
            [CGPoint(x: 20, y: 20), CGPoint(x: 40, y: 20)],
            [CGPoint(x: 20, y: 60), CGPoint(x: 20, y: 80)],
            [CGPoint(x: 5, y: 5), CGPoint(x: 15, y: 5), CGPoint(x: 15, y: 15), CGPoint(x: 5, y: 15)],
        ])
        #expect(paths.map(\.hasCurves) == [false, false, false])
    }

    @Test func readsACurveWithoutNumbersLeftByOtherOperators() {
        // "g" is not handled, so its 0 stays on the operand stack.
        let paths = content("0 g 10 10 m 20 20 30 30 40 40 c f").paths
        #expect(paths.map(\.points) == [[CGPoint(x: 10, y: 10), CGPoint(x: 20, y: 20), CGPoint(x: 30, y: 30), CGPoint(x: 40, y: 40)]])
        #expect(paths[0].hasCurves)
    }
}
