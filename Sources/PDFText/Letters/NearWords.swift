//
//  NearWords.swift
//  PDFText
//
//  Created by David Sherlock on 2027.
//

import CoreGraphics
import Foundation

/// The words that start near a height, so that not every letter asks every word.
public struct NearWords {
    private static let step = 6.0
    private var level: [Int: [Int]] = [:]
    private var slanted: [Int] = []
    public let words: [PageInk.Words]

    public init(_ words: [PageInk.Words]) {
        self.words = words
        for (index, word) in words.enumerated() {
            if abs(word.start.y - word.end.y) < 0.5 { level[Int((word.start.y / Self.step).rounded()), default: []].append(index) } else { slanted.append(index) }
        }
    }

    /// The words a letter is one of: the line that passes under it, where it stands between that line's ends.
    public func words(under box: CGRect) -> Int? {
        var best: (off: Double, index: Int)?
        let middle = CGPoint(x: box.midX, y: box.midY)
        func look(_ index: Int) {
            let word = words[index], angle = word.angle * .pi / 180, along = (x: cos(angle), y: sin(angle))
            let offset = (x: middle.x - word.start.x, y: middle.y - word.start.y), length = word.width
            let forward = offset.x * along.x + offset.y * along.y, up = offset.y * along.x - offset.x * along.y
            guard up > -word.size * 0.5, up < word.size * 1.1 else { return }
            let outside = max(-forward, forward - length, 0)
            guard outside < word.size * 0.6 else { return }
            let off = abs(up - word.size * 0.3) + outside * 3
            if off < (best?.off ?? .infinity) { best = (off, index) }
        }
        let reach = Int(max(box.height, 8) / Self.step) + 2, row = Int((box.minY / Self.step).rounded())
        for near in (row - reach)...(row + reach) { level[near]?.forEach(look) }
        slanted.forEach(look)
        return best?.index
    }
}
