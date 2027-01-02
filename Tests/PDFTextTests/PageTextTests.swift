//
//  PageTextTests.swift
//  PDFTextTests
//
//  Created by David Sherlock on 2027.
//

import Foundation
import PDFKit
import TestPages
import Testing
@testable import PDFText

/// Letters PDFKit leaves out, and what goes by them.
@Suite(.serialized)
struct PageTextTests {

    /// A digit of Helvetica at 10 points.
    private let digit = 5.56

    private func lines(_ text: String) -> [String] { text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) } }

    /// The fault itself. When macOS mends it this fails, and all of this can go.
    @Test func macOSStillLeavesLettersOut() throws {
        #expect(try TinyPDF.page(TinyPDF.set("1,772")).string == "1,72")
        #expect(try lines(TinyPDF.drawn([["0", "1,772"]]).string ?? "") == ["0 1,72"])
    }

    @Test func figuresAreWhole() throws {
        for figure in ["1,772", "11,925", "130,333", "1,000,000.00", "77777", "100", "22", "4,455,566"] {
            let text = PageText(try TinyPDF.page(TinyPDF.set(figure)))
            #expect(text.string == figure)
        }
    }

    @Test func aTableDrawnByMacOSIsWhole() throws {
        let rows = [["0", "1,772", "55"], ["3", "18,433", "6"], ["12", "11,925", "1,001"], ["7", "130,333", "88,800"]]
        let text = PageText(try TinyPDF.drawn(rows))
        #expect(lines(text.string) == rows.map { $0.joined(separator: " ") })
    }

    /// PDFKit stretches a letter over the gap beside it: the first of the last column, and the first of the second where that is near.
    @Test func lettersStretchedOverAGapAreNotInTheWay() throws {
        for card in ["4111111111111111", "5500000000000004", "4012888888881881", "6011000990139424"] {
            #expect(PageText(try TinyPDF.drawn([["1", card, "OK"]], columns: [0, 100, 200])).string.contains(card))
        }
        #expect(PageText(try TinyPDF.drawn([["A", "110001.00", "OK"]], columns: [0, 20, 105])).string.contains("110001.00"))
    }

    /// The last of a column and the first of the next are the same, and are not side by side.
    @Test func columnsThatMeetInTheSameLetterStayApart() throws {
        for row in [["1", "1151", "OK"], ["A", "4715", "55", "5066"], ["H", "17511", "1", "1051411"], ["3", "5454", "4505"]] {
            #expect(lines(PageText(try TinyPDF.drawn([row])).string) == [row.joined(separator: " ")])
        }
        // So near that PDFKit reads no space.
        #expect(PageText(try TinyPDF.drawn([["1", "1100", "OK"]], columns: [0, 13, 105])).string.filter { $0 != " " } == "11100OK")
        let near = PageText(try TinyPDF.drawn([["K", "5110414", "1", "110405.00"]], columns: [0, 30, 100.7, 118.6])).string
        #expect(near.contains("5110414") && near.contains("110405.00"))
    }

    @Test func wordsAreWholeToo() throws {
        #expect(PageText(try TinyPDF.page(TinyPDF.set("committee feed"))).string == "committee feed")
    }

    /// Up the page, down it, upside down, larger, smaller, and drawn through the matrix instead of the size.
    @Test func turnedAndSizedWordsAreWhole() throws {
        for matrix in ["0 1 -1 0 300 300", "0 -1 1 0 300 300", "-1 0 0 -1 300 300", "2 0 0 2 72 700", "0.5 0 0 0.5 72 700"] {
            #expect(PageText(try TinyPDF.page(TinyPDF.set("1,772", matrix: matrix))).string == "1,772", "\(matrix)")
        }
        #expect(PageText(try TinyPDF.page("BT /F1 1 Tf 3 Tc 10 0 0 10 72 700 Tm [(1)3000(7)3000(7)3000(2)] TJ ET\n")).string == "1772")
        // Half as wide as they are.
        #expect(PageText(try TinyPDF.page("BT /F1 10 Tf 50 Tz 30 Tc 1 0 0 1 72 700 Tm [(1)3000(7)3000(7)3000(2)] TJ ET\n")).string == "1772")
    }

    /// The same letter drawn twice nearly in the same place is bold, and is one.
    @Test func boldMadeByDrawingTwiceIsOneLetter() throws {
        let back = 3000 + 0.53 * 1000
        let text = PageText(try TinyPDF.page("BT /F1 10 Tf 30 Tc 1 0 0 1 72 700 Tm [(1)3000(7)\(back)(7)3000(2)] TJ ET\n"))
        #expect(text.string == "172" && text.restored.isEmpty)
    }

    /// Two lines, one of each kind: what PDFKit reads rightly is not touched.
    @Test func everythingElseStaysAsPDFKitReadsIt() throws {
        let page = try TinyPDF.page("BT /F1 10 Tf 1 0 0 1 72 720 Tm (Sales of 1,772 boats, 33 of them new) Tj ET\n" + TinyPDF.set("1,772"))
        #expect(lines(PageText(page).string) == ["Sales of 1,772 boats, 33 of them new", "1,772"])
        let plain = try TinyPDF.page("BT /F1 10 Tf 1 0 0 1 72 720 Tm (Sales of 1,772 boats, 33 of them new) Tj ET\n")
        #expect(PageText(plain).string == plain.string && PageText(plain).restored.isEmpty)
        #expect(PageText(PDFPage()).string == "")
    }

    // MARK: Places

    @Test func placesCountTheLettersPutBack() throws {
        let text = PageText(try TinyPDF.page(TinyPDF.set("1,772") + TinyPDF.set("3,664", y: 680)))
        #expect(lines(text.string) == ["1,772", "3,664"])
        #expect(text.restored.map(\.location) == [3, 9])
        // The line after stands one letter further on than PDFKit thinks.
        let second = (text.string as NSString).range(of: "3,6")
        #expect(text.original(second) == NSRange(location: second.location - 1, length: 3))
        #expect(text.original(NSRange(location: 0, length: 5)) == NSRange(location: 0, length: 4))
        #expect(text.original(NSRange(location: 3, length: 1)).length == 0)
    }

    @Test func wordsStandWhereTheyAreDrawn() throws {
        let text = PageText(try TinyPDF.page(TinyPDF.set("1,772")))
        let comma = 2.78, all = try #require(text.bounds(of: NSRange(location: 0, length: 5))), back = try #require(text.bounds(of: NSRange(location: 3, length: 1)))
        #expect(abs(all.minX - 72) < 0.1 && abs(all.width - (4 * digit + comma)) < 0.1)
        #expect(abs(back.minX - (72 + 2 * digit + comma)) < 0.1 && abs(back.width - digit) < 0.1)
        #expect(back.minY < 703 && back.maxY > 703)
    }

    /// Turned, a figure is as long up the page as it would be along it.
    @Test func turnedWordsStandWhereTheyAreDrawn() throws {
        let text = PageText(try TinyPDF.page(TinyPDF.set("1,772", matrix: "0 1 -1 0 300 300")))
        let all = try #require(text.bounds(of: NSRange(location: 0, length: 5)))
        #expect(abs(all.minY - 300) < 0.1 && abs(all.height - (4 * digit + 2.78)) < 0.1)
    }

    // MARK: Search

    @Test func whatPDFKitCannotFindIsFound() throws {
        let text = PageText(try TinyPDF.page(TinyPDF.set("1,772") + TinyPDF.set("Committee", y: 680)))
        #expect(text.missed("1,772") == [NSRange(location: 0, length: 5)])
        #expect(text.missed("77") == [NSRange(location: 2, length: 2)])
        #expect(text.missed("COMMITTEE").count == 1)
        // PDFKit has these itself.
        #expect(text.missed("1,7").isEmpty && text.missed("2").isEmpty && text.missed("").isEmpty && text.missed("9").isEmpty)
    }

    @Test func whatIsNotThereIsKnownAsBroken() throws {
        let page = try TinyPDF.page(TinyPDF.set("1,772")), text = PageText(page)
        let found = (page.string! as NSString).range(of: "1,72")
        #expect(found.length == 4 && text.isBroken(found))
        #expect(!text.isBroken((page.string! as NSString).range(of: "1,7")))
        #expect(!text.isBroken((page.string! as NSString).range(of: "2")))
    }
}
