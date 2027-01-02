//
//  RunFollower.swift
//  PDFText
//
//  Created by David Sherlock on 2027.
//

import CoreGraphics
import Foundation

/// Knows which words a letter is one of where some lie unseen under others, as a long cell's do under the next cell.
///
/// PDFKit reads them one after the other, in the right order, but gives wrong places to the letters around the change. The page's
/// own instructions say where each letter of a run begins, so the letters are counted off along it.
public struct RunFollower {

    private let words: [PageInk.Words]
    /// Where the letters of those along the page stand on it.
    private let glyphs: [[PageInk.Words.Glyph]]
    /// The runs that lie over or under another.
    private let shared: Set<Int>
    /// The same by how far up the page they are.
    private let lines: [Int: [Int]]
    private static let step = 12.0
    /// How many letters of each have been read.
    private var read: [Int: Int] = [:]
    private var last: Int?

    public init(_ words: [PageInk.Words]) {
        self.words = words
        let glyphs = words.map { word in word.clip.isInfinite || abs(word.angle) > 0.01 ? [] : word.glyphs.map { PageInk.Words.Glyph(from: word.start.x + $0.from, to: word.start.x + $0.to, code: $0.code) } }
        self.glyphs = glyphs
        var shared: Set<Int> = []
        // Only what is cut off can lie under something without being a fault to see.
        let cut = words.indices.filter { !glyphs[$0].isEmpty }
        for (_, line) in Dictionary(grouping: cut, by: { Int((words[$0].start.y * 2).rounded()) }) where line.count > 1 && line.count < 2000 {
            var furthest: (to: Double, index: Int)?
            for index in line.sorted(by: { glyphs[$0][0].from < glyphs[$1][0].from }) {
                let (from, to) = (glyphs[index][0].from, glyphs[index].last!.to)
                if let before = furthest, before.to > from + 0.5, words[before.index].clip != words[index].clip { shared.formUnion([before.index, index]) }
                if to > furthest?.to ?? -.infinity { furthest = (to, index) }
            }
        }
        self.shared = shared
        lines = Dictionary(grouping: shared.sorted()) { Int((words[$0].start.y / Self.step).rounded()) }
    }

    /// - Parameter found: The run its place speaks for.
    /// - Returns: The run it is of, and where it stands when that is known better than PDFKit does.
    public mutating func follow(_ box: CGRect, found: Int?, isAfterSpace: Bool) -> (index: Int, box: CGRect)? {
        guard !shared.isEmpty, found.map(shared.contains) == true || last.map(shared.contains) == true else { last = found; return found.map { ($0, box) } }
        // Where its place is beyond doubt, that is where it is.
        if let (index, letter) = sure(box) { return take(index, letter, box) }
        if let last, shared.contains(last) {
            let next = (read[last] ?? 0) + (isAfterSpace ? 1 : 0), glyphs = self.glyphs[last]
            if next < glyphs.count, abs(box.midX - (glyphs[next].from + glyphs[next].to) / 2) < words[last].size * 4, isLevel(box, last) { return take(last, next, box) }
        }
        // The one before has given all it had, so another begins.
        let fresh = near(box).filter { index in
            let first = glyphs[index][0]
            return read[index] == nil && box.maxX > first.from - 0.5 && box.minX < first.to + 0.5
        }
        if let next = fresh.min(by: { abs(glyphs[$0][0].from - box.minX) < abs(glyphs[$1][0].from - box.minX) }) { return take(next, 0, box) }
        last = found
        return found.map { ($0, box) }
    }

    private mutating func take(_ index: Int, _ letter: Int, _ box: CGRect) -> (index: Int, box: CGRect) {
        read[index] = letter + 1
        last = index
        let glyph = glyphs[index][letter]
        return (index, glyph.to > glyph.from ? CGRect(x: glyph.from, y: box.minY, width: glyph.to - glyph.from, height: box.height) : box)
    }

    /// The letter that begins and ends where a box does: the next of the same run, the first of another, or else any not yet read.
    private func sure(_ box: CGRect) -> (index: Int, letter: Int)? {
        var best: (rank: Int, index: Int, letter: Int)?
        for index in near(box) {
            let glyphs = self.glyphs[index]
            guard box.minX > glyphs[0].from - 0.3, box.maxX < glyphs.last!.to + 0.3, let letter = glyphs.firstIndex(where: { abs($0.from - box.minX) < 0.3 && abs($0.to - box.maxX) < 0.3 }), letter >= read[index] ?? 0 else { continue }
            let rank = index == last ? letter - (read[index] ?? 0) : letter == 0 ? 2 : 3
            if rank < best?.rank ?? .max { best = (rank, index, letter) }
        }
        return best.map { ($0.index, $0.letter) }
    }

    /// The runs on the same line.
    private func near(_ box: CGRect) -> [Int] {
        let row = Int((box.midY / Self.step).rounded())
        return (row - 2...row + 2).flatMap { lines[$0] ?? [] }.filter { isLevel(box, $0) }
    }

    /// Whether a box stands on the line of a run, and not on the next one up or down, which in a table looks just the same.
    private func isLevel(_ box: CGRect, _ index: Int) -> Bool { abs(box.midY - words[index].start.y - words[index].size * 0.3) < words[index].size * 0.45 }
}
