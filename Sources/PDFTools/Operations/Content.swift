//
//  Content.swift
//  PDFTools
//
//  Created by David Sherlock on 2026.
//
//  What the document says and where it says it. `find` is the anchor
//  primitive: it turns "above the signature line" into a page and a
//  rectangle, which is what lets a robot handle documents that arrive
//  laid out differently every time.
//

import Foundation
import PDFKit
import PDFText

public extension PDFTools {

    /// One place a query matched.
    struct Match: Sendable, Equatable {
        /// One-based page.
        public let page: Int
        /// The match's box in points, top-left origin, page-relative.
        public let rect: CGRect
        /// The matched text as it appears.
        public let text: String
    }

    /// The document's text, optionally only from `pages` (zero-based).
    ///
    /// With the letters `PDFPage.string` leaves out, 1,772 as 1,72: see `PageText`.
    static func text(_ document: PDFDocument, pages: [Int]? = nil) throws -> String {
        try indices(pages, in: document)
            .compactMap { document.page(at: $0).map { PageText($0).string } }
            // A page without words leaves no empty line.
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// Every match of `query`, case-insensitively, with page and box.
    static func find(_ query: String, in document: PDFDocument) -> [Match] {
        found(query, in: document).map { found in
            let media = found.page.bounds(for: .mediaBox), bounds = found.bounds
            return Match(page: found.index + 1,
                         rect: CGRect(x: bounds.minX - media.minX, y: media.maxY - bounds.maxY,
                                      width: bounds.width, height: bounds.height),
                         text: found.text)
        }
    }
}
