//
//  Search.swift
//  PDFTools
//
//  Created by David Sherlock on 2027.
//
//  Finding words, for everything that is placed by what a page says.
//  PDFKit's own search goes by a text that can lack letters (see PDFText):
//  it does not find 1,772 where it reads 1,72, and finds 1,72 where there
//  is none. Both are put right here, in one place for every caller.
//

import Foundation
import PDFKit
import PDFText

extension PDFTools {

    /// A place some words were found.
    struct Found {
        let page: PDFPage
        /// Zero-based.
        let index: Int
        /// In the page's own space.
        let bounds: CGRect
        let text: String
        /// The same line by line, for what is drawn over the words. They can go on over the page.
        let lines: [Line]
    }

    /// One line of what was found.
    struct Line {
        let page: PDFPage
        let index: Int
        let bounds: CGRect
        let text: String
    }

    /// Every match of `query`, case-insensitively, in the order of the pages.
    static func found(_ query: String, in document: PDFDocument) -> [Found] {
        var texts: [Int: PageText] = [:]
        func text(_ page: PDFPage, _ index: Int) -> PageText {
            if let known = texts[index] { return known }
            let text = PageText(page)
            texts[index] = text
            return text
        }
        var all: [(place: Int, found: Found)] = []
        for selection in document.findString(query, withOptions: .caseInsensitive) {
            guard let page = selection.pages.first, let index = pageIndex(of: page, in: document) else { continue }
            var range = selection.numberOfTextRanges(on: page) > 0 ? selection.range(at: 0, on: page) : NSRange(location: 0, length: 0)
            // It counts a letter it has left out in the length, and not in the words.
            range.length = min(range.length, selection.string?.utf16.count ?? range.length)
            if selection.pages.count == 1, text(page, index).isBroken(range) { continue }
            let lines = selection.selectionsByLine().compactMap { line -> Line? in
                guard let page = line.pages.first, let index = pageIndex(of: page, in: document) else { return nil }
                return Line(page: page, index: index, bounds: line.bounds(for: page), text: line.string ?? query)
            }
            all.append((range.location, Found(page: page, index: index, bounds: selection.bounds(for: page), text: selection.string ?? query, lines: lines)))
        }
        // Only of two equal letters is one left out. Words without any are found at least by halves, on a page that has been read.
        let small = query.lowercased(), hasDoubles = zip(small, small.dropFirst()).contains { $0 == $1 }
        for index in hasDoubles ? Array(0..<document.pageCount) : Array(texts.keys) {
            guard let page = document.page(at: index) else { continue }
            let text = text(page, index)
            for range in text.missed(query) {
                guard let bounds = text.bounds(of: range) else { continue }
                let words = (text.string as NSString).substring(with: range)
                all.append((text.original(range).location, Found(page: page, index: index, bounds: bounds, text: words, lines: [Line(page: page, index: index, bounds: bounds, text: words)])))
            }
        }
        return all.sorted { ($0.found.index, $0.place) < ($1.found.index, $1.place) }.map(\.found)
    }
}
