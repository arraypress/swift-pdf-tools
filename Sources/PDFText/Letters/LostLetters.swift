//
//  LostLetters.swift
//  PDFText
//
//  Created by David Sherlock on 2027.
//

import CoreGraphics
import Foundation

/// Puts back letters PDFKit leaves out.
///
/// Of two that are the same and stand side by side it sometimes reads only one, as if the second had been drawn over the first to
/// make it bold: 1,772 comes out as 1,72. The page's own instructions say how many there are and where, so they are counted.
public enum LostLetters {

    /// - Parameters:
    ///   - letters: What PDFKit has read.
    ///   - runs: The run each of them is of.
    ///   - toPage: To how the letters are given, which is so that they stand upright.
    public static func restored<Letter: PlacedLetter>(_ letters: [Letter], runs: [Int?], words: [PageInk.Words], toPage: CGAffineTransform) -> [Letter] {
        var own: [Int: [Int]] = [:]
        for (index, run) in runs.enumerated() { if let run, words[run].hasDoubles { own[run, default: []].append(index) } }
        var new: [Int: [Letter]] = [:]
        for (run, indices) in own {
            let word = words[run], drawn = groups(word.glyphs.indices.filter { !word.glyphs[$0].isSpace }) { word.glyphs[$0].code }, read = groups(indices) { letters[$0].text }
            // The same letters in the same order, but for some that come more than once.
            guard drawn.count == read.count, zip(drawn, read).contains(where: { $0.count > $1.count }), zip(drawn, read).allSatisfy({ $0.count >= $1.count }), isOneToOne(drawn.map { word.glyphs[$0[0]].code }, read.map { letters[$0[0]].text }) else { continue }
            // Only side by side does one get lost. Drawn over each other they are one, and made bold.
            guard zip(drawn, read).allSatisfy({ group, found in
                group.count == found.count || zip(group, group.dropFirst()).allSatisfy { let width = word.glyphs[$0].to - word.glyphs[$0].from, step = word.glyphs[$1].from - word.glyphs[$0].from; return step > width * 0.5 && step < width + word.size * 0.15 }
            }) else { continue }
            let angle = word.angle * .pi / 180, along = (x: cos(angle), y: sin(angle))
            func place(_ glyph: Int) -> ClosedRange<Double> {
                let ends = [word.glyphs[glyph].from, word.glyphs[glyph].to].map { CGPoint(x: word.start.x + $0 * along.x, y: word.start.y + $0 * along.y).applying(toPage).x }
                return min(ends[0], ends[1])...max(ends[0], ends[1])
            }
            // Each has to be near where it is drawn, or they have been matched the wrong way.
            guard zip(drawn, read).allSatisfy({ abs(place($0[0]).lowerBound - letters[$1[0]].box.minX) < word.size * 0.45 }) else { continue }
            // And where one is missing there has to be nothing, not even of other words: it may have been taken for one of those.
            let missing = zip(drawn, read).filter { $0.count > $1.count }.flatMap { $0.0.map(place) }, level = letters[indices[0]].box.midY, mine = Set(indices)
            guard !letters.indices.contains(where: { index in
                let box = letters[index].box
                return abs(box.midY - level) < word.size * 0.6 && !mine.contains(index) && missing.contains { min(box.maxX, $0.upperBound) - max(box.minX, $0.lowerBound) > ($0.upperBound - $0.lowerBound) * 0.3 }
            }) else { continue }
            for (group, found) in zip(drawn, read) {
                // Places next to one that is missing are wrong as well, so all are taken from the page.
                let all = group.enumerated().map { number, glyph -> Letter in
                    var letter = letters[found[min(number, found.count - 1)]]
                    let place = place(glyph)
                    if place.lowerBound < place.upperBound { letter.box = CGRect(x: place.lowerBound, y: letter.box.minY, width: place.upperBound - place.lowerBound, height: letter.box.height) }
                    if number >= found.count { letter.isAfterSpace = false }
                    return letter
                }
                for (number, index) in found.enumerated() { new[index] = number == found.count - 1 ? Array(all[number...]) : [all[number]] }
            }
        }
        return new.isEmpty ? letters : letters.indices.flatMap { new[$0] ?? [letters[$0]] }
    }

    /// Those that follow each other and are the same, together.
    private static func groups<Kind: Equatable>(_ indices: [Int], by kind: (Int) -> Kind) -> [[Int]] {
        var groups: [[Int]] = []
        for index in indices { if let last = groups.last?.last, kind(last) == kind(index) { groups[groups.count - 1].append(index) } else { groups.append([index]) } }
        return groups
    }

    /// Whether a number in the font always stands for the same letter.
    private static func isOneToOne(_ codes: [Int], _ texts: [String]) -> Bool {
        var known: [Int: String] = [:]
        for (code, text) in zip(codes, texts) { guard known.updateValue(text, forKey: code) ?? text == text else { return false } }
        return true
    }
}
