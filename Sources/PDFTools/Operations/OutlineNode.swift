//
//  OutlineNode.swift
//  PDFTools
//
//  Created by David Sherlock on 2027.
//
//  An entry of a table of contents and everything under it, in the form
//  Core Graphics writes one from.
//

import CoreGraphics
import Foundation
import PDFKit

struct OutlineNode {

    var title: String
    /// Zero-based. Nil for an entry that leads nowhere or out of the document.
    var page: Int?
    /// How far up that page, as it is re-rendered. Nil for the top of it.
    var point: CGPoint?
    var url: URL?
    var children: [OutlineNode] = []

    /// A document's own, every level of it.
    static func all(in document: PDFDocument) -> [OutlineNode] {
        // A damaged file can hold an entry inside itself.
        func under(_ node: PDFOutline, depth: Int) -> [OutlineNode] {
            guard depth < 32 else { return [] }
            return (0..<node.numberOfChildren).compactMap { index in
                guard let child = node.child(at: index) else { return nil }
                var made = OutlineNode(title: child.label ?? "", url: (child.action as? PDFActionURL)?.url)
                let place = child.destination ?? (child.action as? PDFActionGoTo)?.destination
                if let place, let page = place.page {
                    let number = document.index(for: page)
                    if number < document.pageCount {
                        made.page = number
                        if place.point.y != kPDFDestinationUnspecifiedValue {
                            let x = place.point.x == kPDFDestinationUnspecifiedValue ? page.bounds(for: .mediaBox).minX : place.point.x
                            made.point = CGPoint(x: x, y: place.point.y).applying(page.transform(for: .mediaBox))
                        }
                    }
                }
                made.children = under(child, depth: depth + 1)
                return made
            }
        }
        return document.outlineRoot.map { under($0, depth: 0) } ?? []
    }

    /// Core Graphics writes no outline at all when one entry has nowhere to
    /// go, or when the root has a title. An entry with no place of its own
    /// is given that of what comes after it, or failing that, before it.
    static func dictionary(_ nodes: [OutlineNode]) -> CFDictionary {
        var last = 0
        func first(_ nodes: [OutlineNode]) -> Int? {
            for node in nodes { if let page = node.page ?? first(node.children) { return page } }
            return nil
        }
        func write(_ node: OutlineNode) -> [String: Any] {
            var made: [String: Any] = [kCGPDFOutlineTitle as String: node.title]
            if let url = node.url, node.page == nil {
                made[kCGPDFOutlineDestination as String] = url as CFURL
            } else {
                last = node.page ?? first(node.children) ?? last
                made[kCGPDFOutlineDestination as String] = last + 1
                if let point = node.point, node.page != nil {
                    made[kCGPDFOutlineDestinationRect as String] = CGRect(origin: point, size: .zero).dictionaryRepresentation
                }
            }
            if !node.children.isEmpty { made[kCGPDFOutlineChildren as String] = node.children.map(write) }
            return made
        }
        return [kCGPDFOutlineChildren as String: nodes.map(write)] as CFDictionary
    }
}
