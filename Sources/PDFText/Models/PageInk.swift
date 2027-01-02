//
//  PageInk.swift
//  PDFText
//
//  Created by David Sherlock on 2027.
//

import CoreGraphics
import Foundation

/// What a page's instructions draw, in the page's own space.
public struct PageInk {

    /// Words set by one instruction. What they say is not known here, only where and how.
    public struct Words {
        public var start: CGPoint
        public var end: CGPoint
        public var size: Double
        public var face: Face
        public var color: PageColor
        /// Which way they run: 0 along the page, and then anticlockwise.
        public var angle: Double
        public var isInvisible: Bool
        /// Marked as the page's furniture: a header, a footer, a page number.
        public var isArtifact: Bool
        /// The piece of the document's structure they belong to.
        public var tag: Int?
        /// What of them is to be seen: nothing outside this.
        public var clip = CGRect.infinite
        /// A letter as the page draws it: how far it is from where the words start to where it begins and ends, without any room left
        /// after it, and its number in the font.
        public struct Glyph: Sendable, Equatable {
            public var from: Double
            public var to: Double
            public var code: Int
            public var isSpace = false
            /// The room its instruction asks for after it, often only to take it back before the next.
            public var room = 0.0
        }

        /// Its letters, without the spaces at the end.
        public var glyphs: [Glyph] = []

        /// Whether the same letter comes twice in a row.
        public var hasDoubles: Bool { zip(glyphs, glyphs.dropFirst()).contains { $0.code == $1.code && !$0.isSpace } }

        /// Whether PDFKit will take two of them for one.
        ///
        /// It counts the room after a letter as part of it. Where that is taken back again, the next letter seems to lie over the one
        /// before, and when it is the same one it is left out, as if it had been drawn twice to make it bold.
        public var losesDoubles: Bool {
            zip(glyphs, glyphs.dropFirst()).contains { one, next in
                let width = one.to - one.from, step = next.from - one.from
                return one.code == next.code && !one.isSpace && step > width * 0.5 && width + one.room > step * 2
            }
        }

        /// How far along they go. Spaces at their end, which may reach under the next words, are left out where that is known.
        public var width: Double { glyphs.isEmpty ? hypot(end.x - start.x, end.y - start.y) : glyphs.last!.to - glyphs[0].from }
    }

    /// A straight line along the page or down it.
    public struct Line {
        public var start: CGPoint
        public var end: CGPoint
        public var width: Double
        public var color: PageColor
    }

    public struct Box {
        public var rect: CGRect
        public var color: PageColor
    }

    /// An image, as the square it fills.
    public struct Image {
        public var rect: CGRect
        /// The picture in the file. Nil for one written among the drawing commands, which is gone once they have been run.
        public let stream: CGPDFStreamRef?
        /// How many dots it has across.
        public let width: Double?
        /// Neither turned, mirrored nor leaning, so that its own pixels will do.
        public var isPlain: Bool
    }

    public var words: [Words] = []
    public var lines: [Line] = []
    /// Filled rectangles that are more than lines.
    public var boxes: [Box] = []
    /// Everything else drawn with paths: curves, slopes, letters made into shapes.
    public var shapes: [CGRect] = []
    public var images: [Image] = []

    /// - Parameter onlyWords: Leaves out everything but where the words are, which is quicker.
    public init(_ page: CGPDFPage, onlyWords: Bool = false) { self = PageScanner.scan(page, onlyWords: onlyWords) }

    init() {}
}
