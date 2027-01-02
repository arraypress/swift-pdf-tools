//
//  PageText.swift
//  PDFText
//
//  Created by David Sherlock on 2027.
//

import CoreGraphics
import Foundation
import PDFKit

/// What a page says, with the letters PDFKit leaves out put back.
///
/// Of two equal letters side by side `PDFPage.string` can have only one: 1,772 comes out as 1,72. Files that macOS itself has
/// written are like that, where a row of a table was drawn in one go. Nothing says that a letter is missing, so for figures
/// that matter this is what to ask.
///
/// Places in the text are counted in UTF-16, as PDFKit counts them.
public struct PageText {

    public let page: PDFPage
    /// The page's words in the order PDFKit reads them.
    public let string: String
    /// The letters that were put back, as places in `string`.
    public let restored: [NSRange]
    /// Where letters stand that PDFKit gives the wrong places, by where they begin in `string`.
    private let boxes: [Int: CGRect]

    public init(_ page: PDFPage) {
        let plain = page.string ?? ""
        self.page = page
        guard !plain.isEmpty, let reference = page.pageRef else { (string, restored, boxes) = (plain, [], [:]); return }
        let words = PageInk(reference, onlyWords: true).words
        // Nearly every page is whole, and to know that is quick.
        guard words.contains(where: \.losesDoubles) else { (string, restored, boxes) = (plain, [], [:]); return }
        let letters = Self.letters(of: page, plain as NSString, words)
        var string = "", restored: [NSRange] = [], boxes: [Int: CGRect] = [:], length = 0, done = 0
        let text = plain as NSString
        for letter in letters {
            guard letter.isMoved else { continue }
            // What PDFKit has before it. A letter that was put back has the place of its twin.
            if letter.range.location >= done {
                string += text.substring(with: NSRange(location: done, length: letter.range.location - done))
                length += letter.range.location - done
                done = letter.range.upperBound
            } else { restored.append(NSRange(location: length, length: letter.range.length)) }
            string += letter.text
            boxes[length] = letter.box
            length += letter.range.length
        }
        (self.string, self.restored, self.boxes) = (string + text.substring(from: done), restored, boxes)
    }

    // MARK: Places

    /// The same words in `page.string`, for what PDFKit has to be asked. Nothing is left of a letter it does not have.
    public func original(_ range: NSRange) -> NSRange {
        func place(_ place: Int) -> Int { place - restored.reduce(0) { $0 + max(0, min($1.length, place - $1.location)) } }
        let start = place(range.location)
        return NSRange(location: start, length: place(range.upperBound) - start)
    }

    /// What words stand on, in the page's own space. Nil where the page has nothing to show for them, as for a space.
    public func bounds(of range: NSRange) -> CGRect? {
        func known(_ range: NSRange) -> CGRect? {
            let box = range.length > 0 ? page.selection(for: original(range))?.bounds(for: page) : nil
            return box.flatMap { $0.isNull || $0.isInfinite || $0.width <= 0 && $0.height <= 0 ? nil : $0 }
        }
        guard !boxes.isEmpty else { return known(range) }
        var all: CGRect?, from = range.location
        func add(_ box: CGRect?) { if let box { all = all?.union(box) ?? box } }
        for place in range.location..<range.upperBound {
            guard let box = boxes[place] else { continue }
            if from < place { add(known(NSRange(location: from, length: place - from))) }
            add(box)
            from = place + (string as NSString).rangeOfComposedCharacterSequence(at: place).length
        }
        if from < range.upperBound { add(known(NSRange(location: from, length: range.upperBound - from))) }
        return all
    }

    // MARK: Search

    /// Whether PDFKit found words that are not there: 1,72 where the page says 1,772.
    ///
    /// - Parameter range: Where it found them, in `page.string`.
    public func isBroken(_ range: NSRange) -> Bool {
        restored.contains { letter in let place = original(letter).location; return place > range.location && place < range.upperBound }
    }

    /// Where the page says something with one of the letters PDFKit does not have, so that PDFKit cannot find it. In capitals or not.
    public func missed(_ query: String) -> [NSRange] {
        guard !restored.isEmpty, !query.isEmpty else { return [] }
        let text = string as NSString
        var found: [NSRange] = [], from = 0
        while from < text.length {
            let range = text.range(of: query, options: .caseInsensitive, range: NSRange(location: from, length: text.length - from))
            guard range.length > 0 else { break }
            if restored.contains(where: { NSIntersectionRange($0, range).length > 0 }) { found.append(range) }
            from = range.upperBound
        }
        return found
    }

    // MARK: Letters

    private struct Letter: PlacedLetter {
        let text: String
        let range: NSRange
        var box: CGRect { didSet { isMoved = true } }
        var isAfterSpace: Bool
        /// One of words where a letter was put back.
        var isMoved = false
    }

    /// Everything PDFKit reads, and what it does not, in order.
    private static func letters(of page: PDFPage, _ text: NSString, _ words: [PageInk.Words]) -> [Letter] {
        let near = NearWords(words)
        var index = 0, isAfterSpace = true, runs = RunFollower(words), turns: [Int: (letters: [Letter], runs: [Int?])] = [:]
        while index < text.length {
            let range = text.rangeOfComposedCharacterSequence(at: index), piece = text.substring(with: range)
            index = range.upperBound
            if piece.allSatisfy(\.isWhitespace) { isAfterSpace = true; continue }
            guard let box = page.selection(for: range)?.bounds(for: page), box.width.isFinite, box.height > 0 else { continue }
            let run = runs.follow(box, found: near.words(under: box), isAfterSpace: isAfterSpace)
            let turn = run.map { Int((words[$0.index].angle / 90).rounded()) } ?? 0
            turns[turn, default: ([], [])].letters.append(Letter(text: piece, range: range, box: (run?.box ?? box).applying(upright(turn)), isAfterSpace: isAfterSpace))
            turns[turn]!.runs.append(run?.index)
            isAfterSpace = false
        }
        return turns.flatMap { turn, all in
            LostLetters.restored(all.letters, runs: all.runs, words: words, toPage: upright(turn)).map { letter in
                guard letter.isMoved else { return letter }
                var letter = letter
                letter.box = letter.box.applying(upright(turn).inverted())
                return letter
            }
        }.enumerated().sorted { ($0.element.range.location, $0.offset) < ($1.element.range.location, $1.offset) }.map(\.element)
    }

    /// Turns the page so that words that run up or down it, or upside down, run along it.
    private static func upright(_ turn: Int) -> CGAffineTransform {
        switch ((turn % 4) + 4) % 4 {
        case 1: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
        case 2: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
        case 3: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
        default: .identity
        }
    }
}
