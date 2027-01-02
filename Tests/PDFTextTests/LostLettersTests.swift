//
//  LostLettersTests.swift
//  PDFTextTests
//
//  Created by David Sherlock on 2027.
//

import CoreGraphics
import Foundation
import Testing
@testable import PDFText

/// What PDFKit reads, put right by what the page's own instructions say.
struct LostLettersTests {

    private struct Letter: PlacedLetter {
        var text: String
        var box: CGRect
        var isAfterSpace: Bool
    }

    /// Words drawn letter by letter, each 5 wide unless it says where. The letter is its own number in the font.
    private func run(_ text: String, x: Double = 0, y: Double = 100, at places: [Double]? = nil, clip: CGRect = .infinite) -> PageInk.Words {
        let glyphs = text.enumerated().map { index, letter in
            let from = places?[index] ?? Double(index) * 5
            return PageInk.Words.Glyph(from: from, to: from + 5, code: Int(letter.unicodeScalars.first!.value), isSpace: letter == " ")
        }
        return PageInk.Words(start: CGPoint(x: x, y: y), end: CGPoint(x: x + (glyphs.last?.to ?? 0), y: y), size: 10, face: Face(name: "Helvetica"), color: .rgb(0, 0, 0), angle: 0, isInvisible: false, isArtifact: false, clip: clip, glyphs: glyphs)
    }

    /// Letters as they were read, each in a box of its own.
    private func read(_ text: String, _ boxes: [(Double, Double)], y: Double = 100) -> [Letter] {
        zip(text, boxes).enumerated().map { index, one in
            Letter(text: String(one.0), box: CGRect(x: one.1.0, y: y - 7, width: one.1.1 - one.1.0, height: 10), isAfterSpace: index == 0)
        }
    }

    private func restored(_ letters: [Letter], of runs: [Int?]? = nil, in words: [PageInk.Words]) -> [Letter] { LostLetters.restored(letters, runs: runs ?? letters.map { _ in 0 }, words: words, toPage: .identity) }

    // MARK: Lost letters

    @Test func aLostLetterComesBackInItsPlace() {
        let letters = restored(read("11925", [(0, 7), (7, 12), (12, 17), (17, 22), (22, 30)]), in: [run("111925")])
        #expect(letters.map(\.text).joined() == "111925")
        #expect(letters.map { Double($0.box.minX) } == [0, 5, 10, 15, 20, 25])
        #expect(letters.map(\.isAfterSpace) == [true, false, false, false, false, false])
        // The one put back starts no word of its own.
        #expect(restored(read("1925", [(0, 7), (7, 15), (15, 20), (20, 25)]), in: [run("11925")]).map(\.isAfterSpace) == [true, false, false, false, false])
    }

    /// 44, of which the second was taken for one of the words beside it. It is not lost.
    @Test func aLetterThatOtherWordsHaveIsNotLost() {
        var letters = read("4", [(0, 5)]) + read("4-", [(5, 30), (30, 35)])
        letters[1].isAfterSpace = false
        #expect(restored(letters, of: [0, 1, 1], in: [run("44"), run("-", x: 30)]).map(\.text).joined() == "44-")
        // On another line it has nothing to do with it.
        let below = read("4", [(0, 5)]) + read("4-", [(5, 30), (30, 35)], y: 140)
        #expect(restored(below, of: [0, 1, 1], in: [run("44"), run("-", x: 30)]).map(\.text).joined() == "444-")
    }

    /// As many kinds of letters on both sides, but not the same ones: what is left over was a row of spaces nobody knew as such.
    @Test func lettersFarFromWhereTheyAreDrawnAreNotMatched() {
        #expect(restored(read("abc", [(0, 5), (5, 10), (10, 15)]), in: [run("abxxx", at: [0, 5, 20, 25, 30])]).map(\.text).joined() == "abc")
    }

    @Test func aLetterDrawnTwiceToMakeItBoldIsOne() {
        #expect(restored(read("ab", [(0, 5), (5, 10)]), in: [run("aabb", at: [0, 0.3, 5, 5.3])]).map(\.text).joined() == "ab")
    }

    /// Only side by side does one get lost. The dots of a leader, or two letters far apart, were left out for some other reason.
    @Test func lettersFarApartAreLeftAsTheyWereRead() {
        #expect(restored(read("e", [(0, 5)]), in: [run("ee", at: [0, 12])]).map(\.text).joined() == "e")
    }

    @Test func whatIsAllThereStaysAsItWasRead() {
        let letters = read("1772", [(0, 4), (4, 11), (11, 15), (15, 20)])
        #expect(restored(letters, in: [run("1772")]).map(\.box) == letters.map(\.box))
    }

    // MARK: Words under others

    /// The rest of the first is never read. What stands exactly where the next begins is the next's.
    @Test func wordsThatAreNotReadToTheEndDoNotTakeTheNext() throws {
        let words = [run("long name", clip: CGRect(x: 0, y: 90, width: 20, height: 20)), run("125", x: 22, clip: CGRect(x: 20, y: 90, width: 40, height: 20))]
        var follower = RunFollower(words)
        let boxes = [0.0, 5, 10, 22, 27, 32].map { CGRect(x: $0, y: 98, width: 5, height: 10) }
        let found = boxes.enumerated().map { follower.follow($0.element, found: 0, isAfterSpace: [0, 3].contains($0.offset))?.index }
        #expect(found == [0, 0, 0, 1, 1, 1])
    }
}
