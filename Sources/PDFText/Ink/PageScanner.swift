//
//  PageScanner.swift
//  PDFText
//
//  Created by David Sherlock on 2027.
//

import CoreGraphics
import Foundation

/// Follows a page's instructions and notes what each one draws, and where.
///
/// PDFKit says what a page's words are, and not the names of the fonts they are set in, nor anything
/// about the lines and boxes around them.
final class PageScanner {

    private struct State {
        var place = CGAffineTransform.identity
        var fill = PageColor.rgb(0, 0, 0)
        var stroke = PageColor.rgb(0, 0, 0)
        /// How many numbers a colour takes, and whether they are ink rather than light.
        var fillSpace = Space.gray
        var strokeSpace = Space.gray
        var lineWidth = 1.0
        var font: PageFont?
        var size = 0.0
        var letterSpace = 0.0
        var wordSpace = 0.0
        var stretch = 1.0
        var leading = 0.0
        var rise = 0.0
        var mode = 0
        var clip = CGRect.infinite
    }

    private enum Space { case gray, rgb, cmyk, other }

    private struct Trail {
        var points: [CGPoint]
        var isCurved = false
        var isClosed = false
        var isBox = false
    }

    private(set) var ink = PageInk()
    private var state = State()
    private var saved: [State] = []
    private var text = CGAffineTransform.identity
    private var line = CGAffineTransform.identity
    private var trails: [Trail] = []
    private var clips = false
    private var fonts: [CGPDFDictionaryRef: PageFont] = [:]
    private var depth = 0
    private var marks: [(isArtifact: Bool, tag: Int?)] = []
    /// A page can draw a great deal. Past this it is a picture.
    private var left = 400_000

    private let onlyWords: Bool

    private init(onlyWords: Bool) { self.onlyWords = onlyWords }

    static func scan(_ page: CGPDFPage, onlyWords: Bool) -> PageInk {
        let scanner = PageScanner(onlyWords: onlyWords)
        scanner.run(CGPDFContentStreamCreateWithPage(page))
        return scanner.ink
    }

    private func run(_ stream: CGPDFContentStreamRef) {
        let scanner = CGPDFScannerCreate(stream, Self.table, Unmanaged.passUnretained(self).toOpaque())
        CGPDFScannerScan(scanner)
        CGPDFScannerRelease(scanner)
        CGPDFContentStreamRelease(stream)
    }

    // MARK: Operators

    private typealias Action = (PageScanner, CGPDFScannerRef) -> Void

    private static func scanner(_ info: UnsafeMutableRawPointer?) -> PageScanner { Unmanaged<PageScanner>.fromOpaque(info!).takeUnretainedValue() }

    /// Operands come off the stack last first.
    private static func numbers(_ scanner: CGPDFScannerRef, _ count: Int) -> [Double]? {
        var values = [Double](repeating: 0, count: count)
        for index in (0..<count).reversed() {
            var value: CGPDFReal = 0
            guard CGPDFScannerPopNumber(scanner, &value) else { return nil }
            values[index] = Double(value)
        }
        return values
    }

    private static func name(_ scanner: CGPDFScannerRef) -> String? {
        var name: UnsafePointer<CChar>?
        return CGPDFScannerPopName(scanner, &name) ? name.map { String(cString: $0) } : nil
    }

    private static func resource(_ scanner: CGPDFScannerRef, _ kind: String, _ name: String) -> CGPDFObjectRef? {
        CGPDFContentStreamGetResource(CGPDFScannerGetContentStream(scanner), kind, name)
    }

    nonisolated(unsafe) private static let table: CGPDFOperatorTableRef = {
        let table = CGPDFOperatorTableCreate()!
        func on(_ name: String, _ callback: @escaping CGPDFOperatorCallback) { CGPDFOperatorTableSetCallback(table, name, callback) }

        // Where things are, and what is remembered.
        on("q") { _, info in let it = scanner(info); if it.saved.count < 200 { it.saved.append(it.state) } }
        on("Q") { _, info in let it = scanner(info); if let last = it.saved.popLast() { it.state = last } }
        on("cm") { s, info in
            guard let n = numbers(s, 6) else { return }
            let it = scanner(info)
            it.state.place = CGAffineTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5]).concatenating(it.state.place)
        }
        on("w") { s, info in if let n = numbers(s, 1) { scanner(info).state.lineWidth = n[0] } }

        // Colours.
        on("g") { s, info in if let n = numbers(s, 1) { let it = scanner(info); it.state.fill = .gray(n[0]); it.state.fillSpace = .gray } }
        on("G") { s, info in if let n = numbers(s, 1) { let it = scanner(info); it.state.stroke = .gray(n[0]); it.state.strokeSpace = .gray } }
        on("rg") { s, info in if let n = numbers(s, 3) { let it = scanner(info); it.state.fill = .rgb(n[0], n[1], n[2]); it.state.fillSpace = .rgb } }
        on("RG") { s, info in if let n = numbers(s, 3) { let it = scanner(info); it.state.stroke = .rgb(n[0], n[1], n[2]); it.state.strokeSpace = .rgb } }
        on("k") { s, info in if let n = numbers(s, 4) { let it = scanner(info); it.state.fill = .cmyk(n[0], n[1], n[2], n[3]); it.state.fillSpace = .cmyk } }
        on("K") { s, info in if let n = numbers(s, 4) { let it = scanner(info); it.state.stroke = .cmyk(n[0], n[1], n[2], n[3]); it.state.strokeSpace = .cmyk } }
        on("cs") { s, info in let it = scanner(info); it.state.fillSpace = space(s, name(s)); it.state.fill = it.state.fillSpace == .other ? .unknown : .gray(0) }
        on("CS") { s, info in let it = scanner(info); it.state.strokeSpace = space(s, name(s)); it.state.stroke = it.state.strokeSpace == .other ? .unknown : .gray(0) }
        on("sc") { s, info in let it = scanner(info); it.state.fill = color(s, it.state.fillSpace) }
        on("scn") { s, info in let it = scanner(info); it.state.fill = color(s, it.state.fillSpace) }
        on("SC") { s, info in let it = scanner(info); it.state.stroke = color(s, it.state.strokeSpace) }
        on("SCN") { s, info in let it = scanner(info); it.state.stroke = color(s, it.state.strokeSpace) }

        // Paths.
        on("m") { s, info in if let n = numbers(s, 2) { scanner(info).move(CGPoint(x: n[0], y: n[1])) } }
        on("l") { s, info in if let n = numbers(s, 2) { scanner(info).draw([CGPoint(x: n[0], y: n[1])], isCurved: false) } }
        on("c") { s, info in if let n = numbers(s, 6) { scanner(info).draw([CGPoint(x: n[0], y: n[1]), CGPoint(x: n[2], y: n[3]), CGPoint(x: n[4], y: n[5])], isCurved: true) } }
        on("v") { s, info in if let n = numbers(s, 4) { scanner(info).draw([CGPoint(x: n[0], y: n[1]), CGPoint(x: n[2], y: n[3])], isCurved: true) } }
        on("y") { s, info in if let n = numbers(s, 4) { scanner(info).draw([CGPoint(x: n[0], y: n[1]), CGPoint(x: n[2], y: n[3])], isCurved: true) } }
        on("h") { _, info in scanner(info).close() }
        on("re") { s, info in
            guard let n = numbers(s, 4) else { return }
            let it = scanner(info), rect = CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), place = it.state.place
            it.trails.append(Trail(points: [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)].map { $0.applying(place) }, isClosed: true, isBox: true))
        }
        on("W") { _, info in scanner(info).clips = true }
        on("W*") { _, info in scanner(info).clips = true }
        on("n") { _, info in scanner(info).paint(fills: false, strokes: false) }
        on("S") { _, info in scanner(info).paint(fills: false, strokes: true) }
        on("s") { _, info in let it = scanner(info); it.close(); it.paint(fills: false, strokes: true) }
        for name in ["f", "F", "f*"] { on(name) { _, info in scanner(info).paint(fills: true, strokes: false) } }
        for name in ["B", "B*"] { on(name) { _, info in scanner(info).paint(fills: true, strokes: true) } }
        for name in ["b", "b*"] { on(name) { _, info in let it = scanner(info); it.close(); it.paint(fills: true, strokes: true) } }
        on("sh") { _, info in let it = scanner(info); if !it.state.clip.isInfinite { it.ink.shapes.append(it.state.clip) } }

        // Words.
        on("BT") { _, info in let it = scanner(info); it.text = .identity; it.line = .identity }
        on("Tc") { s, info in if let n = numbers(s, 1) { scanner(info).state.letterSpace = n[0] } }
        on("Tw") { s, info in if let n = numbers(s, 1) { scanner(info).state.wordSpace = n[0] } }
        on("Tz") { s, info in if let n = numbers(s, 1) { scanner(info).state.stretch = n[0] / 100 } }
        on("TL") { s, info in if let n = numbers(s, 1) { scanner(info).state.leading = n[0] } }
        on("Ts") { s, info in if let n = numbers(s, 1) { scanner(info).state.rise = n[0] } }
        on("Tr") { s, info in if let n = numbers(s, 1) { scanner(info).state.mode = Int(n[0]) } }
        on("Tf") { s, info in
            guard let n = numbers(s, 1), let name = name(s) else { return }
            let it = scanner(info)
            it.state.size = n[0]
            it.state.font = nil
            var dictionary: CGPDFDictionaryRef?
            if let object = resource(s, "Font", name), CGPDFObjectGetValue(object, .dictionary, &dictionary), let dictionary { it.state.font = it.font(dictionary) }
        }
        on("gs") { s, info in
            guard let name = name(s), let object = resource(s, "ExtGState", name) else { return }
            var dictionary: CGPDFDictionaryRef?
            guard CGPDFObjectGetValue(object, .dictionary, &dictionary), let list = PDFObjects.array(dictionary, "Font"), let font = PDFObjects.dictionary(list, 0) else { return }
            let it = scanner(info)
            it.state.font = it.font(font)
            it.state.size = PDFObjects.numbers(list).last ?? it.state.size
        }
        on("Td") { s, info in if let n = numbers(s, 2) { scanner(info).next(n[0], n[1]) } }
        on("TD") { s, info in if let n = numbers(s, 2) { let it = scanner(info); it.state.leading = -n[1]; it.next(n[0], n[1]) } }
        on("T*") { _, info in let it = scanner(info); it.next(0, -it.state.leading) }
        on("Tm") { s, info in
            guard let n = numbers(s, 6) else { return }
            let it = scanner(info)
            it.line = CGAffineTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5])
            it.text = it.line
        }
        on("Tj") { s, info in var string: CGPDFStringRef?; if CGPDFScannerPopString(s, &string), let string { scanner(info).show([.string(string)]) } }
        on("'") { s, info in var string: CGPDFStringRef?; if CGPDFScannerPopString(s, &string), let string { let it = scanner(info); it.next(0, -it.state.leading); it.show([.string(string)]) } }
        on("\"") { s, info in
            var string: CGPDFStringRef?
            guard CGPDFScannerPopString(s, &string), let string, let n = numbers(s, 2) else { return }
            let it = scanner(info)
            (it.state.wordSpace, it.state.letterSpace) = (n[0], n[1])
            it.next(0, -it.state.leading)
            it.show([.string(string)])
        }
        on("TJ") { s, info in
            var array: CGPDFArrayRef?
            guard CGPDFScannerPopArray(s, &array), let array else { return }
            scanner(info).show((0..<CGPDFArrayGetCount(array)).compactMap { index in
                var string: CGPDFStringRef?, number: CGPDFReal = 0
                if CGPDFArrayGetString(array, index, &string), let string { return .string(string) }
                return CGPDFArrayGetNumber(array, index, &number) ? .move(Double(number)) : nil
            })
        }

        // Pictures, and pages within the page.
        on("Do") { s, info in
            guard let name = name(s), let object = resource(s, "XObject", name) else { return }
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream else { return }
            scanner(info).draw(stream, in: CGPDFScannerGetContentStream(s))
        }
        on("EI") { s, info in var stream: CGPDFStreamRef?; if CGPDFScannerPopStream(s, &stream), let stream { scanner(info).image(stream, isInline: true) } }

        // What the writer says each part is.
        on("BMC") { s, info in scanner(info).mark(name(s), nil) }
        on("BDC") { s, info in
            var object: CGPDFObjectRef?
            guard CGPDFScannerPopObject(s, &object), let object else { return }
            var dictionary: CGPDFDictionaryRef?, label: UnsafePointer<CChar>?
            if !CGPDFObjectGetValue(object, .dictionary, &dictionary), CGPDFObjectGetValue(object, .name, &label), let label, let found = resource(s, "Properties", String(cString: label)) { CGPDFObjectGetValue(found, .dictionary, &dictionary) }
            scanner(info).mark(name(s), PDFObjects.number(dictionary, "MCID").map { Int($0) })
        }
        on("EMC") { _, info in _ = scanner(info).marks.popLast() }
        return table
    }()

    private func mark(_ name: String?, _ tag: Int?) {
        let outer = marks.last
        marks.append((name == "Artifact" || outer?.isArtifact == true, tag ?? outer?.tag))
    }

    // MARK: Colours

    private static func space(_ scanner: CGPDFScannerRef, _ name: String?) -> Space {
        switch name {
        case "DeviceGray", "CalGray", "G": return .gray
        case "DeviceRGB", "CalRGB", "RGB": return .rgb
        case "DeviceCMYK", "CMYK": return .cmyk
        default: break
        }
        guard let name, let object = resource(scanner, "ColorSpace", name) else { return .other }
        var label: UnsafePointer<CChar>?, array: CGPDFArrayRef?
        if CGPDFObjectGetValue(object, .name, &label), let label { return space(scanner, String(cString: label) == name ? nil : String(cString: label)) }
        guard CGPDFObjectGetValue(object, .array, &array), let array, let kind = PDFObjects.name(array, 0) else { return .other }
        switch kind {
        case "ICCBased":
            switch PDFObjects.number(PDFObjects.stream(array, 1).flatMap(CGPDFStreamGetDictionary), "N") {
            case 1: return .gray
            case 3: return .rgb
            case 4: return .cmyk
            default: return .other
            }
        case "CalGray", "DeviceGray": return .gray
        case "CalRGB", "DeviceRGB": return .rgb
        case "DeviceCMYK": return .cmyk
        default: return .other
        }
    }

    private static func color(_ scanner: CGPDFScannerRef, _ space: Space) -> PageColor {
        switch space {
        case .gray: numbers(scanner, 1).map { .gray($0[0]) } ?? .unknown
        case .rgb: numbers(scanner, 3).map { .rgb($0[0], $0[1], $0[2]) } ?? .unknown
        case .cmyk: numbers(scanner, 4).map { .cmyk($0[0], $0[1], $0[2], $0[3]) } ?? .unknown
        case .other: .unknown
        }
    }

    // MARK: Paths

    private func move(_ point: CGPoint) { trails.append(Trail(points: [point.applying(state.place)])) }

    private func draw(_ points: [CGPoint], isCurved: Bool) {
        guard !trails.isEmpty, left > 0 else { return }
        left -= 1
        trails[trails.count - 1].points += points.map { $0.applying(state.place) }
        if isCurved { trails[trails.count - 1].isCurved = true }
    }

    private func close() { if !trails.isEmpty { trails[trails.count - 1].isClosed = true } }

    private static func bounds(_ points: [CGPoint]) -> CGRect {
        var (left, right, bottom, top) = (Double.infinity, -Double.infinity, Double.infinity, -Double.infinity)
        for point in points { left = min(left, point.x); right = max(right, point.x); bottom = min(bottom, point.y); top = max(top, point.y) }
        return left <= right ? CGRect(x: left, y: bottom, width: right - left, height: top - bottom) : .null
    }

    private func paint(fills: Bool, strokes: Bool) {
        defer { trails = []; clips = false }
        if clips {
            let inside = trails.map { Self.bounds($0.points) }.reduce(CGRect.null) { $0.union($1) }
            if !inside.isNull { state.clip = state.clip.intersection(inside) }
        }
        guard fills || strokes, left > 0, !onlyWords else { return }
        let width = state.lineWidth * sqrt(abs(state.place.a * state.place.d - state.place.b * state.place.c))
        for trail in trails where !trail.points.isEmpty {
            left -= 1
            let whole = Self.bounds(trail.points), seen = whole.intersection(state.clip.insetBy(dx: -1, dy: -1))
            guard !seen.isNull else { continue }
            let isBox = !trail.isCurved && trail.points.count >= 4 && Self.isBox(trail.points, whole)
            if fills {
                // A line is often a rectangle nobody would call one.
                if isBox, min(whole.width, whole.height) <= 3, max(whole.width, whole.height) > 3 * min(whole.width, whole.height) { add(whole.intersection(state.clip), state.fill) }
                else if isBox { let box = whole.intersection(state.clip); if box.width > 0, box.height > 0 { ink.boxes.append(PageInk.Box(rect: box, color: state.fill)) } }
                else if !strokes || trail.isCurved { ink.shapes.append(seen) }
            }
            guard strokes else { continue }
            let points = trail.isClosed ? trail.points + [trail.points[0]] : trail.points
            let isStraight = !trail.isCurved && zip(points, points.dropFirst()).allSatisfy { abs($0.x - $1.x) < 0.6 || abs($0.y - $1.y) < 0.6 }
            guard isStraight else { ink.shapes.append(seen); continue }
            for (start, end) in zip(points, points.dropFirst()) where start != end {
                let piece = Self.bounds([start, end]).insetBy(dx: -0.01, dy: -0.01).intersection(state.clip)
                guard !piece.isNull else { continue }
                let level = piece.width >= piece.height
                ink.lines.append(PageInk.Line(start: CGPoint(x: level ? piece.minX : piece.midX, y: level ? piece.midY : piece.minY), end: CGPoint(x: level ? piece.maxX : piece.midX, y: level ? piece.midY : piece.maxY), width: max(width, 0.25), color: state.stroke))
            }
        }
    }

    private func add(_ thin: CGRect, _ color: PageColor) {
        guard !thin.isNull, max(thin.width, thin.height) > 0 else { return }
        let level = thin.width >= thin.height
        ink.lines.append(PageInk.Line(start: CGPoint(x: level ? thin.minX : thin.midX, y: level ? thin.midY : thin.minY), end: CGPoint(x: level ? thin.maxX : thin.midX, y: level ? thin.midY : thin.maxY), width: max(min(thin.width, thin.height), 0.25), color: color))
    }

    /// Whether every corner is a corner of the whole.
    private static func isBox(_ points: [CGPoint], _ whole: CGRect) -> Bool {
        points.count <= 6 && points.allSatisfy { point in
            (abs(point.x - whole.minX) < 0.5 || abs(point.x - whole.maxX) < 0.5) && (abs(point.y - whole.minY) < 0.5 || abs(point.y - whole.maxY) < 0.5)
        }
    }

    // MARK: Words

    private enum Piece { case string(CGPDFStringRef), move(Double) }

    private func font(_ dictionary: CGPDFDictionaryRef) -> PageFont {
        if let known = fonts[dictionary] { return known }
        let font = PageFont(dictionary)
        fonts[dictionary] = font
        return font
    }

    private func next(_ x: Double, _ y: Double) {
        line = CGAffineTransform(translationX: x, y: y).concatenating(line)
        text = line
    }

    private func show(_ pieces: [Piece]) {
        guard left > 0 else { return }
        left -= 1
        let place = text.concatenating(state.place), size = state.size
        let scale = size * state.stretch, long = hypot(place.a, place.b)
        var along = 0.0, glyphs: [PageInk.Words.Glyph] = [], ending = 0
        for piece in pieces {
            switch piece {
            case .move(let back): along -= back / 1000 * size * state.stretch
            case .string(let string):
                guard let bytes = CGPDFStringGetBytePtr(string) else { continue }
                let reach = state.font?.advance(UnsafeBufferPointer(start: bytes, count: CGPDFStringGetLength(string)), letterSpace: size == 0 ? 0 : state.letterSpace / size, wordSpace: size == 0 ? 0 : state.wordSpace / size) { from, to, code, isSpace in
                    // Drawn from right to left they are left as they are.
                    guard scale > 0 else { return }
                    glyphs.append(.init(from: (along + from * scale) * long, to: (along + to * scale) * long, code: code, isSpace: isSpace, room: state.letterSpace * state.stretch * long))
                    if !isSpace { ending = glyphs.count }
                } ?? 0
                along += reach * size * state.stretch
            }
        }
        text = CGAffineTransform(translationX: along, y: 0).concatenating(text)
        let start = CGPoint(x: 0, y: state.rise).applying(place), end = CGPoint(x: along, y: state.rise).applying(place)
        let height = hypot(place.c, place.d) * abs(size)
        guard height > 0.1, start.x.isFinite, start.y.isFinite, end.x.isFinite, end.y.isFinite else { return }
        let angle = atan2(place.b, place.a) * 180 / .pi
        ink.words.append(PageInk.Words(start: start, end: end, size: height, face: state.font?.face ?? Face(), color: state.mode == 1 || state.mode == 5 ? state.stroke : state.fill, angle: size < 0 ? angle + 180 : angle, isInvisible: state.mode == 3 || state.mode == 7, isArtifact: marks.last?.isArtifact ?? false, tag: marks.last?.tag, clip: state.clip, glyphs: Array(glyphs.prefix(ending))))
    }

    // MARK: Pictures

    private func draw(_ stream: CGPDFStreamRef, in outer: CGPDFContentStreamRef) {
        let dictionary = CGPDFStreamGetDictionary(stream)
        guard PDFObjects.name(dictionary, "Subtype") == "Form" else { image(stream); return }
        // A page within a page within a page is a trap, or near enough.
        guard depth < 12, left > 0 else { return }
        depth += 1
        left -= 10
        let outside = (state, saved, text, line, trails)
        saved = []
        if let matrix = PDFObjects.transform(dictionary, "Matrix") { state.place = matrix.concatenating(state.place) }
        if let box = PDFObjects.rect(dictionary, "BBox") { state.clip = state.clip.intersection(box.applying(state.place)) }
        let inner: CGPDFContentStreamRef
        if let resources = PDFObjects.dictionary(dictionary, "Resources") { inner = CGPDFContentStreamCreateWithStream(stream, resources, outer) }
        else { inner = CGPDFContentStreamCreateWithStream(stream, CGPDFStreamGetDictionary(stream)!, outer) }
        run(inner)
        (state, saved, text, line, trails) = outside
        depth -= 1
    }

    private func image(_ stream: CGPDFStreamRef, isInline: Bool = false) {
        let place = state.place, whole = CGRect(x: 0, y: 0, width: 1, height: 1).applying(place), seen = whole.intersection(state.clip)
        guard !seen.isNull, seen.width > 0, seen.height > 0 else { return }
        // A background often hangs a little over the edge of its page, and is whole all the same.
        func isWhole(_ seen: CGFloat, _ whole: CGFloat) -> Bool { abs(seen - whole) < max(1, whole * 0.015) }
        let isPlain = abs(place.b) < 0.01 && abs(place.c) < 0.01 && place.a > 0 && place.d > 0 && isWhole(seen.width, whole.width) && isWhole(seen.height, whole.height)
        ink.images.append(PageInk.Image(rect: seen, stream: isInline ? nil : stream, width: PDFObjects.number(CGPDFStreamGetDictionary(stream), "Width") ?? PDFObjects.number(CGPDFStreamGetDictionary(stream), "W"), isPlain: isPlain))
    }
}
