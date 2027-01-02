//
//  PageFont.swift
//  PDFText
//
//  Created by David Sherlock on 2027.
//

import CoreGraphics
import CoreText
import Foundation

/// A font in a PDF: what it is called, and how far each of its letters reaches.
final class PageFont {

    /// What it looks like, worked out when asked: that may take a list of every font on this Mac.
    private(set) lazy var face = makeFace()
    private let makeFace: () -> Face
    private let isWide: Bool
    private var widths: [Int: Double] = [:]
    private var otherwise: Double
    /// From the font's units to one letter's height.
    private var scale = 0.001
    /// Which of its numbers are spaces.
    private let spaces: Set<Int>

    init(_ dictionary: CGPDFDictionaryRef) {
        let kind = PDFObjects.name(dictionary, "Subtype")
        let isWide = kind == "Type0"
        self.isWide = isWide
        // Where the font does not say, a wide one is numbered as in its own file, and the space there is nearly always the third.
        spaces = Self.spaces(dictionary) ?? [isWide ? 3 : 32]
        let inner = PDFObjects.array(dictionary, "DescendantFonts").flatMap { PDFObjects.dictionary($0, 0) } ?? dictionary
        let descriptor = PDFObjects.dictionary(inner, "FontDescriptor")
        let name = PDFObjects.name(dictionary, "BaseFont") ?? PDFObjects.name(descriptor, "FontName")
        makeFace = { FontNames.face(name, flags: Int(PDFObjects.number(descriptor, "Flags") ?? 0), angle: PDFObjects.number(descriptor, "ItalicAngle") ?? 0, weight: PDFObjects.number(descriptor, "FontWeight")) }
        otherwise = PDFObjects.number(descriptor, "MissingWidth") ?? 0
        if isWide {
            otherwise = PDFObjects.number(inner, "DW") ?? 1000
            if let list = PDFObjects.array(inner, "W") { readWide(list) }
            return
        }
        if kind == "Type3" { scale = abs(Double(PDFObjects.transform(dictionary, "FontMatrix")?.a ?? 0.001)) }
        let first = Int(PDFObjects.number(dictionary, "FirstChar") ?? 0)
        for (offset, width) in PDFObjects.numbers(PDFObjects.array(dictionary, "Widths")).enumerated() { widths[first + offset] = width }
        if widths.isEmpty, let name { measure(name) }
    }

    /// The numbers a font says stand for a space, from its table of what each letter is. Nil without one, or when it names none.
    private static func spaces(_ dictionary: CGPDFDictionaryRef) -> Set<Int>? {
        var format = CGPDFDataFormat.raw
        guard let stream = PDFObjects.stream(dictionary, "ToUnicode"), let data = CGPDFStreamCopyData(stream, &format) as Data?, data.count < 2_000_000 else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        var found: Set<Int> = []
        for part in text.matches(of: /beginbfchar(.*?)endbfchar/.dotMatchesNewlines()) {
            for pair in part.1.matches(of: /<\s*([0-9A-Fa-f]+)\s*>\s*<\s*([0-9A-Fa-f]+)\s*>/) where isSpace(pair.2) { if let code = Int(pair.1, radix: 16) { found.insert(code) } }
        }
        for part in text.matches(of: /beginbfrange(.*?)endbfrange/.dotMatchesNewlines()) {
            for range in part.1.matches(of: /<\s*([0-9A-Fa-f]+)\s*>\s*<\s*([0-9A-Fa-f]+)\s*>\s*(?:<\s*([0-9A-Fa-f]+)\s*>|\[([^\]]*)\])/) {
                guard let first = Int(range.1, radix: 16), let last = Int(range.2, radix: 16), first <= last, last - first < 70_000 else { continue }
                if let start = range.3.flatMap({ Int($0, radix: 16) }) { for space in [0x20, 0xA0] where space >= start && space - start <= last - first { found.insert(first + space - start) } }
                if let list = range.4 { for (offset, one) in list.matches(of: /<\s*([0-9A-Fa-f]+)\s*>/).enumerated() where isSpace(one.1) && first + offset <= last { found.insert(first + offset) } }
            }
        }
        return found.isEmpty ? nil : found
    }

    private static func isSpace(_ digits: Substring) -> Bool { [0x20, 0xA0].contains(Int(digits, radix: 16)) }

    /// Those of the fourteen that every Mac has under the same name.
    private static let standard: Set<String> = ["Helvetica", "Helvetica-Bold", "Helvetica-Oblique", "Helvetica-BoldOblique", "Times-Roman", "Times-Bold", "Times-Italic", "Times-BoldItalic", "Courier", "Courier-Bold", "Courier-Oblique", "Courier-BoldOblique"]

    /// One of the fourteen fonts every reader has comes without its widths.
    private func measure(_ name: String) {
        // Asking for a font this Mac has not got would put a question on the screen.
        let plain = FontNames.face(name), isSerif = plain.family == "Times New Roman"
        let known = Self.standard.contains(name) || FontNames.installed[name] != nil ? name : (plain.isFixed ? "Courier" : isSerif ? "Times-Roman" : "Helvetica") + (plain.isBold ? "-Bold" : "")
        let font = CTFontCreateWithName((known == "Times-Roman-Bold" ? "Times-Bold" : known) as CFString, 1000, nil)
        for code in 32..<256 {
            guard let text = String(bytes: [UInt8(code)], encoding: .windowsCP1252)?.utf16.first else { continue }
            var letter = text, glyph = CGGlyph()
            guard CTFontGetGlyphsForCharacters(font, &letter, &glyph, 1) else { continue }
            widths[code] = CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, nil, 1)
        }
        otherwise = 500
    }

    /// `c [w1 w2 …]` and `first last w`, one after the other.
    private func readWide(_ list: CGPDFArrayRef) {
        let count = CGPDFArrayGetCount(list)
        var index = 0
        func number(_ index: Int) -> Double? { var found: CGPDFReal = 0; return CGPDFArrayGetNumber(list, index, &found) ? Double(found) : nil }
        while index + 1 < count, let first = number(index).map({ Int($0) }) {
            var inner: CGPDFArrayRef?
            if CGPDFArrayGetArray(list, index + 1, &inner) {
                for (offset, width) in PDFObjects.numbers(inner).enumerated() { widths[first + offset] = width }
                index += 2
            } else if index + 2 < count, let last = number(index + 1).map({ Int($0) }), let width = number(index + 2) {
                if last >= first, last - first < 70_000 { for code in first...last { widths[code] = width } }
                index += 3
            } else { break }
        }
    }

    /// How far these bytes move along, for letters one unit high.
    ///
    /// - Parameter each: Called for each letter with how far it is to where it begins and ends, its number in the font, and whether that is a space.
    func advance(_ bytes: UnsafeBufferPointer<UInt8>, letterSpace: Double, wordSpace: Double, each: (Double, Double, Int, Bool) -> Void = { _, _, _, _ in }) -> Double {
        var total = 0.0
        if isWide {
            var index = 0
            while index + 1 < bytes.count {
                let code = Int(bytes[index]) << 8 | Int(bytes[index + 1])
                let width = (widths[code] ?? otherwise) * scale
                each(total, total + width, code, spaces.contains(code))
                total += width + letterSpace
                index += 2
            }
        } else {
            for byte in bytes {
                let width = (widths[Int(byte)] ?? otherwise) * scale
                each(total, total + width, Int(byte), spaces.contains(Int(byte)))
                total += width + letterSpace + (byte == 32 ? wordSpace : 0)
            }
        }
        return total
    }
}
