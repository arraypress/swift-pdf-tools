//
//  Outline.swift
//  PDFTools
//
//  Created by David Sherlock on 2026.
//
//  The table of contents: reading the outline tree, and building one.
//  Building goes through a Core Graphics re-render, because PDFKit's own
//  save DROPS a changed `outlineRoot` on current macOS — probed in every
//  permutation (assign before or after building, `write(to:)` and
//  `dataRepresentation()`, documents from URL and from data; the outline
//  survives none of them). `CGPDFContextSetOutline` survives, at the
//  overlay engine's usual price: the output is a re-rendered document.
//  What a document already had is kept at every level. What is added is
//  flat, or one level down ("Parent>Child") — deep hierarchies are an
//  authoring-tool job.
//

import Foundation
import PDFKit

public extension PDFTools {

    /// One line of the table of contents.
    struct TOCEntry: Sendable, Equatable {
        /// The label as the reader shows it.
        public let title: String
        /// One-based destination page, 0 when the entry points nowhere.
        public let page: Int
        /// 0 for top level, 1 for a child, and so on.
        public let depth: Int
    }

    /// The document's outline, walked depth-first.
    static func outline(_ document: PDFDocument) -> [TOCEntry] {
        var out: [TOCEntry] = []
        func walk(_ node: PDFOutline, depth: Int) {
            for index in 0..<node.numberOfChildren {
                guard let child = node.child(at: index) else { continue }
                let page = child.destination?.page.flatMap { pageIndex(of: $0, in: document) }
                out.append(TOCEntry(title: child.label ?? "", page: (page ?? -1) + 1, depth: depth))
                walk(child, depth: depth + 1)
            }
        }
        if let root = document.outlineRoot { walk(root, depth: 0) }
        return out
    }

    /// A copy of the document carrying the given outline entries on top of
    /// what it already had.
    ///
    /// Entries are `(title, page)` flat, or a title of `"Parent>Child"` to
    /// nest one level under `Parent` (created on the child's page when it
    /// does not exist yet). The copy is RE-RENDERED — same trade as the
    /// overlay verbs, and the reason the outline actually persists.
    static func addOutline(_ document: PDFDocument, entries: [(title: String, page: Int)]) throws -> PDFDocument {
        var top = OutlineNode.all(in: document)
        for entry in entries {
            guard (0..<document.pageCount).contains(entry.page) else {
                throw PDFToolsError.badPages("The document has \(document.pageCount) pages; page \(entry.page + 1) does not exist")
            }
            let parts = entry.title.split(separator: ">", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard let leaf = parts.last, !leaf.isEmpty else {
                throw PDFToolsError.badValue("An outline entry needs a title")
            }
            if parts.count == 2 {
                if let index = top.firstIndex(where: { $0.title == parts[0] }) {
                    top[index].children.append(OutlineNode(title: leaf, page: entry.page))
                } else {
                    top.append(OutlineNode(title: parts[0], page: entry.page, children: [OutlineNode(title: leaf, page: entry.page)]))
                }
            } else {
                top.append(OutlineNode(title: leaf, page: entry.page))
            }
        }

        return try overlay(document, outline: top) { _, _, _ in }
    }
}
