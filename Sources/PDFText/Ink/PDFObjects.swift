//
//  PDFObjects.swift
//  PDFText
//
//  Created by David Sherlock on 2027.
//

import CoreGraphics
import Foundation

/// Short ways of asking Core Graphics for what is in a PDF's dictionaries.
public enum PDFObjects {

    public static func dictionary(_ dictionary: CGPDFDictionaryRef?, _ key: String) -> CGPDFDictionaryRef? {
        guard let dictionary else { return nil }
        var found: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(dictionary, key, &found) { return found }
        // A stream is asked for by its dictionary too.
        return stream(dictionary, key).flatMap(CGPDFStreamGetDictionary)
    }

    public static func stream(_ dictionary: CGPDFDictionaryRef?, _ key: String) -> CGPDFStreamRef? {
        guard let dictionary else { return nil }
        var found: CGPDFStreamRef?
        return CGPDFDictionaryGetStream(dictionary, key, &found) ? found : nil
    }

    public static func array(_ dictionary: CGPDFDictionaryRef?, _ key: String) -> CGPDFArrayRef? {
        guard let dictionary else { return nil }
        var found: CGPDFArrayRef?
        return CGPDFDictionaryGetArray(dictionary, key, &found) ? found : nil
    }

    public static func name(_ dictionary: CGPDFDictionaryRef?, _ key: String) -> String? {
        guard let dictionary else { return nil }
        var found: UnsafePointer<CChar>?
        return CGPDFDictionaryGetName(dictionary, key, &found) ? found.map { String(cString: $0) } : nil
    }

    public static func number(_ dictionary: CGPDFDictionaryRef?, _ key: String) -> Double? {
        guard let dictionary else { return nil }
        var found: CGPDFReal = 0
        return CGPDFDictionaryGetNumber(dictionary, key, &found) ? Double(found) : nil
    }

    public static func flag(_ dictionary: CGPDFDictionaryRef?, _ key: String) -> Bool {
        guard let dictionary else { return false }
        var found: CGPDFBoolean = 0
        return CGPDFDictionaryGetBoolean(dictionary, key, &found) && found != 0
    }

    public static func numbers(_ array: CGPDFArrayRef?) -> [Double] {
        guard let array else { return [] }
        return (0..<CGPDFArrayGetCount(array)).map { index in
            var found: CGPDFReal = 0
            return CGPDFArrayGetNumber(array, index, &found) ? Double(found) : 0
        }
    }

    public static func name(_ array: CGPDFArrayRef, _ index: Int) -> String? {
        var found: UnsafePointer<CChar>?
        return CGPDFArrayGetName(array, index, &found) ? found.map { String(cString: $0) } : nil
    }

    public static func dictionary(_ array: CGPDFArrayRef, _ index: Int) -> CGPDFDictionaryRef? {
        var found: CGPDFDictionaryRef?
        if CGPDFArrayGetDictionary(array, index, &found) { return found }
        return stream(array, index).flatMap(CGPDFStreamGetDictionary)
    }

    public static func stream(_ array: CGPDFArrayRef, _ index: Int) -> CGPDFStreamRef? {
        var found: CGPDFStreamRef?
        return CGPDFArrayGetStream(array, index, &found) ? found : nil
    }

    public static func rect(_ dictionary: CGPDFDictionaryRef?, _ key: String) -> CGRect? {
        let sides = numbers(array(dictionary, key))
        return sides.count == 4 ? CGRect(x: min(sides[0], sides[2]), y: min(sides[1], sides[3]), width: abs(sides[2] - sides[0]), height: abs(sides[3] - sides[1])) : nil
    }

    public static func transform(_ dictionary: CGPDFDictionaryRef?, _ key: String) -> CGAffineTransform? {
        let values = numbers(array(dictionary, key))
        return values.count == 6 ? CGAffineTransform(a: values[0], b: values[1], c: values[2], d: values[3], tx: values[4], ty: values[5]) : nil
    }
}
