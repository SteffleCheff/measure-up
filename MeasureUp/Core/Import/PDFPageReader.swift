import CoreGraphics
import CoreText
import Foundation

/// What a PDF page draws: each text glyph with its font and position, and each painted path.
/// Coordinates are in PDF points with y going up. PDFKit gives text but not paths, so this reads the content stream.
nonisolated struct PDFPageContent: Sendable {
    struct Glyph: Sendable {
        /// The font name without the subset prefix, like "OpusStd" or "Bravura".
        let font: String
        /// Height of 1 em on the page.
        let size: CGFloat
        let text: String
        /// The glyph origin: on the baseline, at the left.
        let origin: CGPoint
        /// How far the glyph moves the next one to the right.
        let width: CGFloat
    }

    /// One subpath: what a single `m` starts. A stroked line has a width or height of 0.
    struct Path: Sendable {
        /// Corner and control points, in drawing order.
        private(set) var points: [CGPoint] = []
        var hasCurves = false
        /// Kept with the points, because reading the music asks for it many times per path.
        private(set) var bounds = CGRect.null

        mutating func add(_ point: CGPoint) {
            points.append(point)
            bounds = bounds.union(CGRect(origin: point, size: .zero))
        }
    }

    var glyphs: [Glyph] = []
    var paths: [Path] = []

    static func read(_ page: CGPDFPage) -> PDFPageContent {
        let reader = Reader()
        reader.scan(CGPDFContentStreamCreateWithPage(page), matrix: .identity)
        return reader.content
    }
}

/// Follows the graphics and text state of the content stream: the PDF 1.7 operators for paths, text and form XObjects.
private nonisolated final class Reader {
    struct State {
        var matrix = CGAffineTransform.identity
        var font: Font?
        var fontSize: CGFloat = 1
        var characterSpacing: CGFloat = 0
        var wordSpacing: CGFloat = 0
        var horizontalScale: CGFloat = 1
        var leading: CGFloat = 0
        var rise: CGFloat = 0
    }

    var content = PDFPageContent()
    var state = State()
    var saved: [State] = []
    var textMatrix = CGAffineTransform.identity
    var lineMatrix = CGAffineTransform.identity
    var subpaths: [PDFPageContent.Path] = []
    var fonts: [CGPDFContentStreamRef: [String: Font]] = [:]
    var stream: CGPDFContentStreamRef?

    func scan(_ stream: CGPDFContentStreamRef, matrix: CGAffineTransform) {
        let outerStream = self.stream, outerState = state
        self.stream = stream
        state.matrix = matrix.concatenating(state.matrix)
        let scanner = CGPDFScannerCreate(stream, Self.operators, Unmanaged.passUnretained(self).toOpaque())
        CGPDFScannerScan(scanner)
        CGPDFScannerRelease(scanner)
        self.stream = outerStream
        state = outerState
    }

    // MARK: Paths

    func move(to point: CGPoint) {
        subpaths.append(.init())
        addPoint(point)
    }

    /// Without a point, only makes sure there is a subpath to add to.
    func addPoint(_ point: CGPoint?) {
        if subpaths.isEmpty { subpaths.append(.init()) }
        if let point { subpaths[subpaths.count - 1].add(point.applying(state.matrix)) }
    }

    /// The control points and end point of a Bézier curve, as x, y pairs.
    func addCurve(_ values: [CGFloat]) {
        addPoint(nil)
        stride(from: 0, to: values.count - 1, by: 2).forEach { addPoint(CGPoint(x: values[$0], y: values[$0 + 1])) }
        subpaths[subpaths.count - 1].hasCurves = true
    }

    func paint() {
        content.paths += subpaths.filter { !$0.points.isEmpty }
        subpaths = []
    }

    // MARK: Text

    func show(_ string: CGPDFStringRef) {
        guard let font = state.font, let bytes = CGPDFStringGetBytePtr(string) else { return }
        let data = Data(bytes: bytes, count: CGPDFStringGetLength(string))
        for code in font.codes(in: data) {
            let rendering = CGAffineTransform(translationX: 0, y: state.rise).concatenating(textMatrix).concatenating(state.matrix)
            let origin = CGPoint.zero.applying(rendering)
            let size = state.fontSize * hypot(rendering.c, rendering.d)
            let spacing = state.characterSpacing + (code == 32 && font.bytesPerCode == 1 ? state.wordSpacing : 0)
            let distance = (font.width(of: code) * state.fontSize + spacing) * state.horizontalScale
            let width = CGPoint(x: distance, y: 0).applying(textMatrix.concatenating(state.matrix)).x - CGPoint.zero.applying(textMatrix.concatenating(state.matrix)).x
            content.glyphs.append(.init(font: font.name, size: size, text: font.text(of: code), origin: origin, width: width))
            advance(by: distance)
        }
    }

    func advance(by distance: CGFloat) {
        textMatrix = CGAffineTransform(translationX: distance, y: 0).concatenating(textMatrix)
    }

    func moveLine(_ x: CGFloat, _ y: CGFloat) {
        lineMatrix = CGAffineTransform(translationX: x, y: y).concatenating(lineMatrix)
        textMatrix = lineMatrix
    }

    func setFont(named name: String) {
        guard let stream else { return }
        if let font = fonts[stream]?[name] {
            state.font = font
            return
        }
        guard let object = CGPDFContentStreamGetResource(stream, "Font", name) else { return }
        var dictionary: CGPDFDictionaryRef?
        guard CGPDFObjectGetValue(object, .dictionary, &dictionary), let dictionary else { return }
        let font = Font(dictionary)
        fonts[stream, default: [:]][name] = font
        state.font = font
    }

    func drawForm(named name: String) {
        guard let stream, let object = CGPDFContentStreamGetResource(stream, "XObject", name) else { return }
        var form: CGPDFStreamRef?
        guard CGPDFObjectGetValue(object, .stream, &form), let form, let dictionary = CGPDFStreamGetDictionary(form),
              PDF.name(dictionary, "Subtype") == "Form" else { return }
        var resources: CGPDFDictionaryRef?
        CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources)
        let numbers = PDF.numbers(dictionary, "Matrix")
        let matrix = numbers.count == 6 ? CGAffineTransform(a: numbers[0], b: numbers[1], c: numbers[2], d: numbers[3], tx: numbers[4], ty: numbers[5]) : .identity
        let formStream = CGPDFContentStreamCreateWithStream(form, resources ?? dictionary, stream)
        scan(formStream, matrix: matrix)
        CGPDFContentStreamRelease(formStream)
    }

    // MARK: Operators

    static func reader(_ info: UnsafeMutableRawPointer?) -> Reader { Unmanaged<Reader>.fromOpaque(info!).takeUnretainedValue() }

    static func pop(_ scanner: CGPDFScannerRef, _ count: Int) -> [CGFloat] {
        var values = [CGFloat](repeating: 0, count: count)
        for index in values.indices.reversed() {
            CGPDFScannerPopNumber(scanner, &values[index])
        }
        return values
    }

    static func popName(_ scanner: CGPDFScannerRef) -> String? {
        var name: UnsafePointer<CChar>?
        guard CGPDFScannerPopName(scanner, &name), let name else { return nil }
        return String(cString: name)
    }

    /// Built once and only read after that.
    nonisolated(unsafe) static let operators: CGPDFOperatorTableRef = {
        let table = CGPDFOperatorTableCreate()!
        func add(_ name: String, _ callback: CGPDFOperatorCallback) { CGPDFOperatorTableSetCallback(table, name, callback) }

        add("q") { _, info in let reader = reader(info); reader.saved.append(reader.state) }
        add("Q") { _, info in let reader = reader(info); if let state = reader.saved.popLast() { reader.state = state } }
        add("cm") { scanner, info in
            let v = pop(scanner, 6), reader = reader(info)
            reader.state.matrix = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]).concatenating(reader.state.matrix)
        }
        add("m") { scanner, info in let v = pop(scanner, 2); reader(info).move(to: CGPoint(x: v[0], y: v[1])) }
        add("l") { scanner, info in let v = pop(scanner, 2); reader(info).addPoint(CGPoint(x: v[0], y: v[1])) }
        add("c") { scanner, info in reader(info).addCurve(pop(scanner, 6)) }
        add("v") { scanner, info in reader(info).addCurve(pop(scanner, 4)) }
        add("y") { scanner, info in reader(info).addCurve(pop(scanner, 4)) }
        add("re") { scanner, info in
            let v = pop(scanner, 4), reader = reader(info)
            reader.move(to: CGPoint(x: v[0], y: v[1]))
            for point in [(v[0] + v[2], v[1]), (v[0] + v[2], v[1] + v[3]), (v[0], v[1] + v[3])] {
                reader.addPoint(CGPoint(x: point.0, y: point.1))
            }
        }
        for paint in ["S", "s", "f", "F", "f*", "B", "B*", "b", "b*"] { add(paint) { _, info in reader(info).paint() } }
        add("n") { _, info in reader(info).subpaths = [] }

        add("BT") { _, info in let reader = reader(info); reader.textMatrix = .identity; reader.lineMatrix = .identity }
        add("Tf") { scanner, info in
            let size = pop(scanner, 1)[0], reader = reader(info)
            if let name = popName(scanner) { reader.setFont(named: name) }
            reader.state.fontSize = size
        }
        add("Tc") { scanner, info in reader(info).state.characterSpacing = pop(scanner, 1)[0] }
        add("Tw") { scanner, info in reader(info).state.wordSpacing = pop(scanner, 1)[0] }
        add("Tz") { scanner, info in reader(info).state.horizontalScale = pop(scanner, 1)[0] / 100 }
        add("TL") { scanner, info in reader(info).state.leading = pop(scanner, 1)[0] }
        add("Ts") { scanner, info in reader(info).state.rise = pop(scanner, 1)[0] }
        add("Td") { scanner, info in let v = pop(scanner, 2); reader(info).moveLine(v[0], v[1]) }
        add("TD") { scanner, info in
            let v = pop(scanner, 2), reader = reader(info)
            reader.state.leading = -v[1]
            reader.moveLine(v[0], v[1])
        }
        add("Tm") { scanner, info in
            let v = pop(scanner, 6), reader = reader(info)
            reader.lineMatrix = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
            reader.textMatrix = reader.lineMatrix
        }
        add("T*") { _, info in let reader = reader(info); reader.moveLine(0, -reader.state.leading) }
        add("Tj") { scanner, info in
            var string: CGPDFStringRef?
            if CGPDFScannerPopString(scanner, &string), let string { reader(info).show(string) }
        }
        add("'") { scanner, info in
            var string: CGPDFStringRef?
            let reader = reader(info)
            reader.moveLine(0, -reader.state.leading)
            if CGPDFScannerPopString(scanner, &string), let string { reader.show(string) }
        }
        add("\"") { scanner, info in
            var string: CGPDFStringRef?
            let popped = CGPDFScannerPopString(scanner, &string)
            let v = pop(scanner, 2), reader = reader(info)
            reader.state.wordSpacing = v[0]
            reader.state.characterSpacing = v[1]
            reader.moveLine(0, -reader.state.leading)
            if popped, let string { reader.show(string) }
        }
        add("TJ") { scanner, info in
            var array: CGPDFArrayRef?
            guard CGPDFScannerPopArray(scanner, &array), let array else { return }
            let reader = reader(info)
            for index in 0..<CGPDFArrayGetCount(array) {
                var string: CGPDFStringRef?, number: CGFloat = 0
                if CGPDFArrayGetString(array, index, &string), let string {
                    reader.show(string)
                } else if CGPDFArrayGetNumber(array, index, &number) {
                    reader.advance(by: -number / 1000 * reader.state.fontSize * reader.state.horizontalScale)
                }
            }
        }
        add("Do") { scanner, info in
            if let name = popName(scanner) { reader(info).drawForm(named: name) }
        }
        return table
    }()
}

/// A font as far as reading needs it: its name, how its codes turn into text, and how wide each glyph is.
private nonisolated struct Font {
    let name: String
    let bytesPerCode: Int
    let unicode: [Int: String]
    let widths: [Int: CGFloat]
    let defaultWidth: CGFloat

    init(_ dictionary: CGPDFDictionaryRef) {
        let baseFont = PDF.name(dictionary, "BaseFont") ?? ""
        // "ABCDEF+OpusStd": the six letters only mark a subset.
        name = baseFont.count > 7 && baseFont.dropFirst(6).first == "+" ? String(baseFont.dropFirst(7)) : baseFont
        var unicode: [Int: String] = [:], widths: [Int: CGFloat] = [:]
        if PDF.name(dictionary, "Subtype") == "Type0" {
            bytesPerCode = 2
            var descendants: CGPDFArrayRef?, descendant: CGPDFDictionaryRef?
            CGPDFDictionaryGetArray(dictionary, "DescendantFonts", &descendants)
            if let descendants, CGPDFArrayGetDictionary(descendants, 0, &descendant), let descendant {
                var number: CGFloat = 1000
                CGPDFDictionaryGetNumber(descendant, "DW", &number)
                defaultWidth = number / 1000
                widths = Self.cidWidths(descendant)
            } else {
                defaultWidth = 1
            }
        } else {
            bytesPerCode = 1
            defaultWidth = 0
            var firstChar: CGPDFInteger = 0
            CGPDFDictionaryGetInteger(dictionary, "FirstChar", &firstChar)
            for (index, width) in PDF.numbers(dictionary, "Widths").enumerated() {
                widths[Int(firstChar) + index] = width / 1000
            }
            unicode = Self.simpleEncoding(dictionary)
        }
        var toUnicode: CGPDFStreamRef?
        if CGPDFDictionaryGetStream(dictionary, "ToUnicode", &toUnicode), let toUnicode {
            unicode.merge(Self.cmap(toUnicode)) { _, fromCMap in fromCMap }
        } else if name.hasPrefix("Opus"), bytesPerCode == 2 {
            unicode = Self.opusText(dictionary, codes: widths.keys)
        }
        self.unicode = unicode
        self.widths = widths
    }

    func codes(in data: Data) -> [Int] {
        bytesPerCode == 1 ? data.map(Int.init) : stride(from: 0, to: data.count - 1, by: 2).map { Int(data[$0]) << 8 | Int(data[$0 + 1]) }
    }

    func text(of code: Int) -> String { unicode[code] ?? "" }

    func width(of code: Int) -> CGFloat { widths[code] ?? defaultWidth }

    /// The base encoding with the glyph names of /Differences on top. Without a base encoding we take WinAnsi,
    /// which matches the music fonts we know (Opus: "œ" is a notehead).
    static func simpleEncoding(_ dictionary: CGPDFDictionaryRef) -> [Int: String] {
        var base = PDF.name(dictionary, "Encoding")
        var differences: [Int: String] = [:]
        var encoding: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(dictionary, "Encoding", &encoding), let encoding {
            base = PDF.name(encoding, "BaseEncoding")
            var array: CGPDFArrayRef?
            if CGPDFDictionaryGetArray(encoding, "Differences", &array), let array {
                var code = 0
                for index in 0..<CGPDFArrayGetCount(array) {
                    var number: CGPDFInteger = 0, name: UnsafePointer<CChar>?
                    if CGPDFArrayGetInteger(array, index, &number) {
                        code = Int(number)
                    } else if CGPDFArrayGetName(array, index, &name), let name {
                        if let text = GlyphNames.text(of: String(cString: name)) { differences[code] = text }
                        code += 1
                    }
                }
            }
        }
        let stringEncoding: String.Encoding = base == "MacRomanEncoding" ? .macOSRoman : .windowsCP1252
        var unicode: [Int: String] = [:]
        for code in 32...255 {
            unicode[code] = String(bytes: [UInt8(code)], encoding: stringEncoding)
        }
        return unicode.merging(differences) { _, difference in difference }
    }

    /// Reads the bfchar and bfrange sections of a ToUnicode CMap. A range maps to a first value that counts up, or to an
    /// array with the text of each code, as Qt writes it (Sibelius on Windows exports PDFs through Qt).
    static func cmap(_ stream: CGPDFStreamRef) -> [Int: String] {
        var format = CGPDFDataFormat.raw
        guard let data = CGPDFStreamCopyData(stream, &format) as Data?, let text = String(data: data, encoding: .isoLatin1) else { return [:] }
        func string(_ hex: Substring) -> String {
            let units = stride(from: 0, to: hex.count - 3, by: 4).compactMap { offset in
                UInt16(hex.dropFirst(offset).prefix(4), radix: 16)
            }
            return String(decoding: units, as: UTF16.self)
        }
        /// The hex strings and array brackets of a section, in order.
        func tokens(after keyword: String) -> [[Substring]] {
            text.split(separator: keyword).dropFirst().map { block in
                block.prefix(upTo: block.range(of: "endbf")?.lowerBound ?? block.endIndex).matches(of: /<[0-9a-fA-F]*>|\[|\]/).map(\.output)
            }
        }
        func hex(_ token: Substring) -> Substring? { token.first == "<" ? token.dropFirst().dropLast() : nil }
        var unicode: [Int: String] = [:]
        for block in tokens(after: "beginbfchar") {
            for pair in stride(from: 0, to: block.count - 1, by: 2) {
                if let code = hex(block[pair]).flatMap({ Int($0, radix: 16) }), let value = hex(block[pair + 1]) { unicode[code] = string(value) }
            }
        }
        for block in tokens(after: "beginbfrange") {
            var index = 0
            while index + 2 < block.count {
                guard let low = hex(block[index]).flatMap({ Int($0, radix: 16) }), let high = hex(block[index + 1]).flatMap({ Int($0, radix: 16) }) else {
                    index += 1
                    continue
                }
                index += 2
                if block[index] == "[" {
                    index += 1
                    var code = low
                    while index < block.count, let value = hex(block[index]) {
                        if code <= high { unicode[code] = string(value) }
                        code += 1
                        index += 1
                    }
                    index += 1
                } else if let value = hex(block[index]) {
                    index += 1
                    guard low <= high, let last = string(value).unicodeScalars.last else { continue }
                    let prefix = String(string(value).unicodeScalars.dropLast())
                    for code in low...high {
                        unicode[code] = prefix + (Unicode.Scalar(last.value + UInt32(code - low)).map(String.init) ?? "")
                    }
                }
            }
        }
        return unicode
    }

    /// The text of each code of an Opus CID font that has no ToUnicode map, as the simple Opus font writes it.
    /// Its glyphs are numbered anew in each PDF, so the shape of the outlines, in font units, tells which symbol a glyph is.
    static func opusText(_ dictionary: CGPDFDictionaryRef, codes: some Sequence<Int>) -> [Int: String] {
        var descendants: CGPDFArrayRef?, descendant: CGPDFDictionaryRef?, descriptor: CGPDFDictionaryRef?, file: CGPDFStreamRef?
        var format = CGPDFDataFormat.raw
        guard CGPDFDictionaryGetArray(dictionary, "DescendantFonts", &descendants), let descendants,
              CGPDFArrayGetDictionary(descendants, 0, &descendant), let descendant,
              CGPDFDictionaryGetDictionary(descendant, "FontDescriptor", &descriptor), let descriptor,
              CGPDFDictionaryGetStream(descriptor, "FontFile3", &file), let file,
              let data = CGPDFStreamCopyData(file, &format), let provider = CGDataProvider(data: data),
              let font = CGFont(provider) else { return [:] }
        let ctFont = CTFontCreateWithGraphicsFont(font, CGFloat(font.unitsPerEm), nil, nil)
        var unicode: [Int: String] = [:]
        for code in codes {
            // Core Graphics names the glyphs of a CID font "cid<number>". An unknown name gives glyph 0, which matches no symbol.
            var glyph = font.getGlyphWithGlyphName(name: "cid\(code)" as CFString), box = CGRect.zero
            font.getGlyphBBoxes(glyphs: &glyph, count: 1, bboxes: &box)
            var outlines: CGFloat = 0
            CTFontCreatePathForGlyph(ctFont, glyph, nil)?.applyWithBlock { if $0.pointee.type == .moveToPoint { outlines += 1 } }
            // Glyph outlines round to whole units a little differently from PDF to PDF.
            unicode[code] = OpusOutlines.shapes.first { _, known in
                zip(known, [box.minX, box.minY, box.maxX, box.maxY]).allSatisfy { abs($0 - $1) <= 1 } && known[4] == outlines
            }?.key
        }
        return unicode
    }

    /// The /W array of a CID font: `c [w1 w2 ...]` or `cFirst cLast w`.
    static func cidWidths(_ dictionary: CGPDFDictionaryRef) -> [Int: CGFloat] {
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, "W", &array), let array else { return [:] }
        var widths: [Int: CGFloat] = [:], index = 0
        let count = CGPDFArrayGetCount(array)
        while index + 1 < count {
            var first: CGPDFInteger = 0, list: CGPDFArrayRef?
            CGPDFArrayGetInteger(array, index, &first)
            if CGPDFArrayGetArray(array, index + 1, &list), let list {
                for offset in 0..<CGPDFArrayGetCount(list) {
                    var width: CGFloat = 0
                    CGPDFArrayGetNumber(list, offset, &width)
                    widths[Int(first) + offset] = width / 1000
                }
                index += 2
            } else {
                var last: CGPDFInteger = 0, width: CGFloat = 0
                CGPDFArrayGetInteger(array, index + 1, &last)
                CGPDFArrayGetNumber(array, index + 2, &width)
                for code in Int(first)...max(Int(first), Int(last)) { widths[code] = width / 1000 }
                index += 3
            }
        }
        return widths
    }
}

/// The Adobe glyph names that /Differences arrays of music fonts use.
private nonisolated enum GlyphNames {
    static func text(of name: String) -> String? {
        if name.count == 1 { return name }
        if name.hasPrefix("uni"), let value = UInt32(name.dropFirst(3), radix: 16), let scalar = Unicode.Scalar(value) { return String(scalar) }
        return known[name]
    }

    static let known = [
        "space": " ", "exclam": "!", "quotedbl": "\"", "numbersign": "#", "dollar": "$", "percent": "%", "ampersand": "&",
        "quotesingle": "'", "parenleft": "(", "parenright": ")", "asterisk": "*", "plus": "+", "comma": ",", "hyphen": "-",
        "period": ".", "slash": "/", "zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6",
        "seven": "7", "eight": "8", "nine": "9", "colon": ":", "semicolon": ";", "less": "<", "equal": "=", "greater": ">",
        "question": "?", "at": "@", "bracketleft": "[", "backslash": "\\", "bracketright": "]", "asciicircum": "^",
        "underscore": "_", "grave": "`", "braceleft": "{", "bar": "|", "braceright": "}", "asciitilde": "~",
        "oe": "œ", "OE": "Œ", "dotaccent": "˙", "trademark": "™", "perthousand": "‰", "dieresis": "¨", "copyright": "©",
        "cent": "¢", "degree": "°", "quoteright": "’", "quoteleft": "‘", "endash": "–", "emdash": "—", "bullet": "•",
        "minus": "−", "fraction": "⁄", "breve": "˘", "caron": "ˇ", "dotlessi": "ı", "hungarumlaut": "˝", "ogonek": "˛",
        "ring": "˚", "fi": "ﬁ", "fl": "ﬂ", "Lslash": "Ł", "lslash": "ł",
    ]
}

/// The outline box (min x, min y, max x, max y) and the number of outlines of the Opus music symbols, by their text in
/// the simple Opus fonts. Measured from the OpusStd and OpusSpecialStd fonts in some Finale lead sheets. The outlines tell
/// the hollow diamond from the black one.
/// shortcut: the bass clef and common time are missing, as no lead sheet uses them; such a PDF fails with no clef or time signature.
private nonisolated enum OpusOutlines {
    static let shapes: [String: [CGFloat]] = [
        "œ": [0, -130, 342, 131, 1], "˙": [0, -135, 352, 136, 2], "w": [0, -135, 466, 135, 2],
        "‚": [0, -138, 304, 139, 1], "O": [0, -138, 304, 139, 2], "~": [0, -167, 405, 168, 2],
        "∑": [0, 130, 281, 250, 1], "Ó": [0, 0, 281, 120, 1], "Œ": [0, -371, 263, 403, 1], "‰": [0, -249, 265, 201, 1], "≈": [1, -474, 368, 204, 1],
        "&": [2, -641, 727, 1240, 4], "#": [0, -343, 250, 344, 2], "b": [0, -183, 229, 419, 2], "n": [0, -341, 178, 343, 2], "™": [-46, -45, 48, 48, 1],
        "j": [10, -417, 262, 250, 1], "J": [10, -249, 304, 479, 1], "r": [10, -515, 274, 250, 2], "R": [10, -249, 304, 576, 2], "C": [0, -309, 375, 305, 2],
        "1": [-1, -230, 264, 234, 1], "2": [5, -239, 384, 241, 1], "3": [13, -234, 361, 240, 1], "4": [0, -233, 392, 234, 1], "5": [0, -228, 370, 238, 1],
        "6": [0, -234, 375, 238, 2], "7": [1, -238, 374, 242, 1], "8": [2, -234, 363, 238, 3], "9": [1, -237, 377, 241, 2],
    ]
}

private nonisolated enum PDF {
    static func name(_ dictionary: CGPDFDictionaryRef, _ key: String) -> String? {
        var name: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(dictionary, key, &name), let name else { return nil }
        return String(cString: name)
    }

    static func numbers(_ dictionary: CGPDFDictionaryRef, _ key: String) -> [CGFloat] {
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, key, &array), let array else { return [] }
        return (0..<CGPDFArrayGetCount(array)).map { index in
            var number: CGFloat = 0
            CGPDFArrayGetNumber(array, index, &number)
            return number
        }
    }
}
