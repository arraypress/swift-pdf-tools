//
//  TinyPDF.swift
//  TestPages
//
//  Created by David Sherlock on 2027.
//

import CoreText
import Foundation
import PDFKit

/// PDFs written by hand, so that what each instruction says can be seen in the test.
public enum TinyPDF {

    /// A page with these instructions. `/F1` is Helvetica, whose digits are 0.556 of its size wide.
    public static func page(_ instructions: String) throws -> PDFPage {
        let parts = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> >> >> >>",
            "<< /Length \(instructions.utf8.count) >>\nstream\n\(instructions)\nendstream",
        ]
        var text = "%PDF-1.4\n", places: [Int] = []
        for (index, part) in parts.enumerated() {
            places.append(text.utf8.count)
            text += "\(index + 1) 0 obj\n\(part)\nendobj\n"
        }
        let start = text.utf8.count
        text += "xref\n0 \(parts.count + 1)\n0000000000 65535 f \n" + places.map { String(format: "%010d 00000 n \n", $0) }.joined()
        text += "trailer << /Size \(parts.count + 1) /Root 1 0 R >>\nstartxref\n\(start)\n%%EOF\n"
        return try first(Data(text.utf8))
    }

    /// A page is gone with its document, so that is kept. Tests run side by side, so one at a time.
    nonisolated(unsafe) private static var kept: [PDFDocument] = []
    private static let lock = NSLock()

    private static func first(_ data: Data) throws -> PDFPage {
        guard let document = PDFDocument(data: data), let page = document.page(at: 0) else { throw CocoaError(.fileReadCorruptFile) }
        lock.withLock { kept.append(document) }
        return page
    }

    /// Letters set one after the other, each with room after it that is taken back before the next, as macOS writes them.
    public static func set(_ text: String, x: Double = 72, y: Double = 700, size: Double = 10, room: Double = 30, matrix: String? = nil) -> String {
        let back = room / size * 1000
        return "BT /F1 \(size) Tf \(room) Tc \(matrix ?? "1 0 0 1 \(x) \(y)") Tm [" + text.map { "(\($0)) \(back) " }.joined() + "] TJ ET\n"
    }

    /// Rows of a table as a program on the Mac draws them: all of a row's letters in one call, with a gap between the columns.
    ///
    /// - Parameter columns: How far in each column begins.
    public static func drawn(_ rows: [[String]], columns: [Double]? = nil) throws -> PDFPage {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!, font = CTFontCreateWithName("Helvetica" as CFString, 10, nil)
        context.beginPDFPage(nil)
        for (row, words) in rows.enumerated() {
            var glyphs: [CGGlyph] = [], places: [CGPoint] = []
            for (column, word) in words.enumerated() {
                var letters = Array(word.utf16), own = [CGGlyph](repeating: 0, count: letters.count), x = 72 + (columns?[column] ?? Double(column) * 60)
                CTFontGetGlyphsForCharacters(font, &letters, &own, letters.count)
                for var glyph in own {
                    glyphs.append(glyph)
                    places.append(CGPoint(x: x, y: 700 - Double(row) * 20))
                    x += CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, nil, 1)
                }
            }
            CTFontDrawGlyphs(font, glyphs, places, glyphs.count, context)
        }
        context.endPDFPage()
        context.closePDF()
        return try first(data as Data)
    }
}
