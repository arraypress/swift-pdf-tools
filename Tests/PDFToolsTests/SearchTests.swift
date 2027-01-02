//
//  SearchTests.swift
//  PDFToolsTests
//
//  Created by David Sherlock on 2027.
//

import Foundation
import PDFKit
import TestPages
import Testing
@testable import PDFTools

/// What goes by a page's words, on a page PDFKit reads with letters missing: 1,772 as 1,72.
struct SearchTests {

    private func document(_ figures: [String] = ["1,772", "18,433"]) throws -> PDFDocument {
        let page = try TinyPDF.page(figures.enumerated().map { TinyPDF.set($1, y: 700 - Double($0) * 40) }.joined())
        return try #require(page.document)
    }

    @Test func theTextIsWhole() throws {
        #expect(try PDFTools.text(document()).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) } == ["1,772", "18,433"])
    }

    @Test func aFigureIsFoundWhereItStands() throws {
        let document = try document()
        let match = try #require(PDFTools.find("1,772", in: document).first)
        #expect(match.page == 1 && match.text == "1,772")
        // On its line, 92 points from the top, and as wide as four digits and a comma.
        #expect(abs(match.rect.minX - 72) < 0.2 && abs(match.rect.width - 25) < 0.2 && match.rect.minY < 92 && match.rect.maxY > 90)
        #expect(PDFTools.find("433", in: document).count == 1)
    }

    /// PDFKit says it is there.
    @Test func aFigureThatIsNotThereIsNotFound() throws {
        let document = try document()
        #expect(document.findString("1,72", withOptions: []).count == 1)
        #expect(PDFTools.find("1,72", in: document).isEmpty)
    }

    @Test func everyOneIsFoundOnceAndInOrder() throws {
        let found = PDFTools.find("7", in: try document(["1,772", "7", "5,477"]))
        #expect(found.count == 5)
        #expect(found.map { Int($0.rect.midY / 20) } == found.map { Int($0.rect.midY / 20) }.sorted())
        #expect(Set(found.map { "\(Int($0.rect.minX * 10)) \(Int($0.rect.minY))" }).count == 5)
    }

    /// A page without words adds nothing, not even an empty line.
    @Test func anEmptyPageLeavesNoLine() throws {
        let document = PDFDocument()
        for (index, page) in [try TinyPDF.page(TinyPDF.set("First")), PDFPage(), try TinyPDF.page(TinyPDF.set("Last"))].enumerated() { document.insert(page, at: index) }
        #expect(try PDFTools.text(document).split(separator: "\n", omittingEmptySubsequences: false).filter(\.isEmpty).count <= 1)
        #expect(try PDFTools.text(document, pages: [1]).isEmpty)
    }

    /// Every digit of every figure, and every pair, as they are printed.
    @Test func aTableDrawnByMacOSIsSearchedAsItIsPrinted() throws {
        let rows = [["0", "1,772", "55"], ["3", "18,433", "6"], ["12", "11,925", "1,001"], ["7", "130,333", "88,800"]]
        let document = try #require(TinyPDF.drawn(rows).document), figures = rows.joined()
        for query in (0...9).map(String.init) { #expect(PDFTools.find(query, in: document).count == figures.joined().filter { String($0) == query }.count, "\(query)") }
        for query in Set(figures).union(["1,7", "8,43", "30,333", "00", "25"]) {
            #expect(PDFTools.find(query, in: document).count == figures.reduce(0) { $0 + $1.ranges(of: query).count }, "\(query)")
        }
        for query in ["1,72", "18,43", "130,33", "88,80"] where !figures.contains(where: { $0.contains(query) }) { #expect(PDFTools.find(query, in: document).isEmpty, "\(query)") }
    }

    /// What is placed goes to the first match. PDFKit finds only the second.
    @Test func thePagesStayInOrder() throws {
        let document = try document(["1,772"]), next = try TinyPDF.page("BT /F1 10 Tf 1 0 0 1 72 400 Tm (Paid: 1,772) Tj ET\n")
        document.insert(next, at: 1)
        #expect(document.findString("1,772", withOptions: []).count == 1)
        #expect(PDFTools.find("1,772", in: document).map(\.page) == [1, 2])
        #expect(try PDFTools.note(document, text: "Here", placement: .above("1,772")).page == 1)
    }

    @Test func notesMarksLinksAndSignaturesGoToIt() throws {
        let document = try document()
        #expect(try PDFTools.markup(document, query: "1,772").count == 1)
        #expect(try PDFTools.link(document, query: "18,433", url: URL(string: "https://example.com")!).count == 1)
        #expect(try PDFTools.note(document, text: "Check this", placement: .above("18,433")).page == 1)
        let marks = try #require(document.page(at: 0)).annotations.compactMap(\.type)
        #expect(marks.filter { ["Highlight", "Link", "Text"].contains($0) }.sorted() == ["Highlight", "Link", "Text"])
        #expect(throws: PDFToolsError.self) { try PDFTools.markup(document, query: "1,72") }
    }

    /// A query without a double is asked of the pages PDFKit found it on, and still gets the letter that was missing there.
    @Test func wordsPDFKitReadsRightlyAreFoundAsBefore() throws {
        let page = try TinyPDF.page("BT /F1 10 Tf 1 0 0 1 72 720 Tm (Sales of 1,772 boats, 33 new) Tj ET\n"), document = try #require(page.document)
        for query in ["boats", "1,772", "33", "SALES"] {
            let own = document.findString(query, withOptions: .caseInsensitive), ours = PDFTools.find(query, in: document)
            #expect(ours.count == 1 && ours.count == own.count && ours[0].text == own[0].string)
            #expect(abs(ours[0].rect.minX - own[0].bounds(for: page).minX) < 0.01)
        }
    }
}
