//
//  Face.swift
//  PDFText
//
//  Created by David Sherlock on 2027.
//

import Foundation

/// A font, as far as Word needs to know it.
public struct Face: Hashable, Sendable {
    /// The family as Word lists it: `Times New Roman`. Nil when the page does not say.
    public var family: String?
    /// The name in the file, without the letters a part of a font is marked with: `TimesNewRomanPS-BoldMT`.
    public var name = ""
    public var isBold = false
    public var isItalic = false
    public var isFixed = false

    public init(family: String? = nil, name: String = "", isBold: Bool = false, isItalic: Bool = false, isFixed: Bool = false) {
        (self.family, self.name, self.isBold, self.isItalic, self.isFixed) = (family, name, isBold, isItalic, isFixed)
    }
}
