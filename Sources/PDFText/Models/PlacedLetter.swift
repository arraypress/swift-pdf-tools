//
//  PlacedLetter.swift
//  PDFText
//
//  Created by David Sherlock on 2027.
//

import CoreGraphics

/// A letter and where it stands, which is all `LostLetters` has to know of one.
public protocol PlacedLetter {
    var text: String { get }
    var box: CGRect { get set }
    /// Whether PDFKit reads a space before it.
    var isAfterSpace: Bool { get set }
}
