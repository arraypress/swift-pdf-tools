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
            let word = words[run]
            var drawn = groups(word.glyphs.indices.filter { !word.glyphs[$0].isSpace }) { word.glyphs[$0].code }, read = groups(indices) { letters[$0].text }
            // The same letters in the same order, but for some that come more than once.
            guard drawn.count == read.count, zip(drawn, read).contains(where: { $0.count > $1.count }), zip(drawn, read).allSatisfy({ $0.count >= $1.count }), isOneToOne(drawn.map { word.glyphs[$0[0]].code }, read.map { letters[$0[0]].text }) else { continue }
            // A column can end with the letter the next one begins with. Those are two groups, where PDFKit has read a space between them.
            func isGap(_ one: Int, _ next: Int) -> Bool { word.glyphs[next].from - word.glyphs[one].to >= word.size * 0.15 }
            let parts = zip(drawn, read).map { group, found -> (drawn: [[Int]], read: [[Int]]) in
                guard group.count > found.count else { return ([group], [found]) }
                let columns = split(group, where: isGap), spaced = split(found) { letters[$1].isAfterSpace }
                return columns.count > 1 && columns.count == spaced.count ? (columns, spaced) : ([group], [found])
            }
            (drawn, read) = (parts.flatMap(\.drawn), parts.flatMap(\.read))
            guard zip(drawn, read).allSatisfy({ $0.count >= $1.count }) else { continue }
            // Only side by side does one get lost. Drawn over each other they are one, and made bold.
            guard zip(drawn, read).allSatisfy({ group, found in
                if group.count == found.count { return true }
                // Columns read without a space between them: there has to be a letter of each.
                let isOfEach = found.count >= split(group, where: isGap).count && !found.dropFirst().contains { letters[$0].isAfterSpace }
                return zip(group, group.dropFirst()).allSatisfy { one, next in
                    word.glyphs[next].from - word.glyphs[one].from > (word.glyphs[one].to - word.glyphs[one].from) * 0.5 && (isOfEach || !isGap(one, next))
                }
            }) else { continue }
            let angle = word.angle * .pi / 180, along = (x: cos(angle), y: sin(angle))
            func place(_ glyph: Int) -> ClosedRange<Double> {
                let ends = [word.glyphs[glyph].from, word.glyphs[glyph].to].map { CGPoint(x: word.start.x + $0 * along.x, y: word.start.y + $0 * along.y).applying(toPage).x }
                return min(ends[0], ends[1])...max(ends[0], ends[1])
            }
            // Each has to be near where it is drawn, or they have been matched the wrong way. PDFKit may stretch one over the gaps beside it.
            guard zip(drawn, read).allSatisfy({ group, found in
                let place = place(group[0]), box = letters[found[0]].box
                return abs(place.lowerBound - box.minX) < word.size * 0.45 || box.minX < place.lowerBound && place.upperBound < box.maxX + word.size * 0.1
            }) else { continue }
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

    /// A group cut between two where that is so.
    private static func split(_ group: [Int], where isCut: (Int, Int) -> Bool) -> [[Int]] {
        var parts = [[group[0]]]
        for (one, next) in zip(group, group.dropFirst()) { if isCut(one, next) { parts.append([next]) } else { parts[parts.count - 1].append(next) } }
        return parts
    }

    /// Whether a number in the font always stands for the same letter.
    private static func isOneToOne(_ codes: [Int], _ texts: [String]) -> Bool {
        var known: [Int: String] = [:]
        for (code, text) in zip(codes, texts) { guard known.updateValue(text, forKey: code) ?? text == text else { return false } }
        return true
    }
}
