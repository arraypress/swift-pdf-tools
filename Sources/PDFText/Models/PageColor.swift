//
//  PageColor.swift
//  PDFText
//
//  Created by David Sherlock on 2027.
//

import Foundation

/// A colour as an instruction gives it.
public enum PageColor: Hashable, Sendable {
    case rgb(Int, Int, Int)
    /// In a colour space only drawing it can settle.
    case unknown

    public static func gray(_ value: Double) -> PageColor { rgb(value, value, value) }
    public static func rgb(_ red: Double, _ green: Double, _ blue: Double) -> PageColor {
        func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return .rgb(byte(red), byte(green), byte(blue))
    }
    public static func cmyk(_ cyan: Double, _ magenta: Double, _ yellow: Double, _ black: Double) -> PageColor {
        rgb((1 - cyan) * (1 - black), (1 - magenta) * (1 - black), (1 - yellow) * (1 - black))
    }

    /// `RRGGBB`.
    public var hex: String? {
        guard case .rgb(let red, let green, let blue) = self else { return nil }
        return String(format: "%02X%02X%02X", red, green, blue)
    }

    public var isNearWhite: Bool { if case .rgb(let red, let green, let blue) = self { min(red, green, blue) > 249 } else { false } }
}
