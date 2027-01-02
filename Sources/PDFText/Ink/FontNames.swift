//
//  FontNames.swift
//  PDFText
//
//  Created by David Sherlock on 2027.
//

import CoreText
import Foundation

/// What the fonts named in a PDF are called in Word's list.
public enum FontNames {

    /// Fonts that come with programs rather than with computers, and what stands nearest to them everywhere.
    private static let relatives: [(start: String, family: String)] = [
        ("TimesNewRoman", "Times New Roman"), ("Times-", "Times New Roman"), ("Times", "Times New Roman"), ("NimbusRom", "Times New Roman"), ("LiberationSerif", "Times New Roman"),
        ("Arial-Black", "Arial Black"), ("ArialNarrow", "Arial Narrow"), ("ArialUnicode", "Arial Unicode MS"), ("Arial", "Arial"), ("NimbusSan", "Arial"), ("LiberationSans", "Arial"), ("Helvetica-", "Helvetica"),
        ("CourierNew", "Courier New"), ("Courier", "Courier New"), ("NimbusMon", "Courier New"), ("LiberationMono", "Courier New"),
        ("Carlito", "Calibri"), ("Caladea", "Cambria"), ("CMTT", "Courier New"), ("CMSS", "Arial"), ("SFTT", "Courier New"), ("SFSS", "Arial"), ("LMMono", "Courier New"), ("LMSans", "Arial"), ("LMRoman", "Times New Roman"),
        ("CMMI", "Cambria Math"), ("CMSY", "Cambria Math"), ("CMEX", "Cambria Math"), ("MSAM", "Cambria Math"), ("MSBM", "Cambria Math"), ("CM", "Times New Roman"), ("SFRM", "Times New Roman"), ("SFBX", "Times New Roman"), ("SFTI", "Times New Roman"),
        ("URWPalladio", "Palatino Linotype"), ("Palatino", "Palatino Linotype"), ("URWBookman", "Bookman Old Style"), ("URWGothic", "Century Gothic"), ("CenturySchL", "Century Schoolbook"),
        ("SymbolMT", "Symbol"), ("Symbol", "Symbol"), ("ZapfDingbats", "Zapf Dingbats"),
    ]

    private static let stylish: [String] = ["regular", "roman", "book", "normal", "bold", "semibold", "demibold", "extrabold", "demi", "black", "heavy", "italic", "oblique", "slanted", "medium", "light", "thin", "ital", "obli", "regu", "medi", "psmt", "ps", "mt"]

    static func face(_ name: String?, flags: Int = 0, angle: Double = 0, weight: Double? = nil) -> Face {
        guard var name, !name.isEmpty else { return Face(isBold: flags & 1 << 18 != 0, isItalic: flags & 1 << 6 != 0, isFixed: flags & 1 != 0) }
        if let plus = name.firstIndex(of: "+"), name.distance(from: name.startIndex, to: plus) == 6 { name = String(name[name.index(after: plus)...]) }
        name = name.replacingOccurrences(of: "#20", with: " ")
        let small = name.lowercased()
        var face = Face(name: name)
        face.isBold = ["bold", "black", "heavy", "demi", "-bd", "medi"].contains { small.contains($0) } && !small.contains("medium") || small.hasPrefix("cmbx") || small.hasPrefix("sfbx") || small.hasPrefix("cmssbx")
            || flags & 1 << 18 != 0 || weight ?? 400 >= 600
        face.isItalic = ["italic", "oblique", "slanted", "-it", "ital", "kursiv"].contains { small.contains($0) } || small.hasPrefix("cmti") || small.hasPrefix("sfti") || small.hasPrefix("cmsl") || flags & 1 << 6 != 0 || abs(angle) > 2 && abs(angle) < 45
        // Mathematics leans by nature.
        if small.hasPrefix("cmmi") { face.isItalic = true }
        face.isFixed = flags & 1 != 0 || ["courier", "mono", "consolas", "menlo", "cmtt", "sftt", "code"].contains { small.contains($0) }
        face.family = family(name)
        return face
    }

    private static func family(_ name: String) -> String? {
        let tight = name.filter { $0 != " " && $0 != "," }
        for relative in relatives where tight.hasPrefix(relative.start) { return relative.family }
        // A font this Mac has knows what it is called.
        if let known = installed[name] { return known }
        // "OpenSans-SemiBoldItalic" is Open Sans.
        var base = String(name.prefix { $0 != "-" && $0 != "," && $0 != "_" })
        var changed = true
        while changed {
            changed = false
            for word in stylish where base.lowercased().hasSuffix(word) && base.count > word.count + 2 {
                // "Roboto" does not end in a style; "RobotoBold" does.
                let start = base.index(base.endIndex, offsetBy: -word.count)
                guard base[start].isUppercase || base[base.index(before: start)] == " " else { continue }
                base = String(base[..<start]).trimmingCharacters(in: .whitespaces)
                changed = true
            }
        }
        guard base.contains(where: \.isLetter) else { return nil }
        // A name that is only a label: F1, T3_0, TT2.
        if base.count <= 3 || base.range(of: #"^(T3|F|TT|C\d|R)[\d_]*F?\d*$"#, options: .regularExpression) != nil { return nil }
        var spaced = ""
        for (index, letter) in zip(base.indices, base) {
            if letter.isUppercase, index > base.startIndex, base[base.index(before: index)].isLowercase { spaced += " " }
            spaced.append(letter)
        }
        return spaced
    }

    /// PostScript names of the fonts on this Mac, and their families.
    ///
    /// Nothing here may ask for a font by a name a file gives. macOS has fonts it can fetch, and asks
    /// whoever is at the screen whether to, in the name of this program.
    public static let installed: [String: String] = {
        let fonts = CTFontCollectionCreateMatchingFontDescriptors(CTFontCollectionCreateFromAvailableFonts(nil)) as? [CTFontDescriptor] ?? []
        var names: [String: String] = [:]
        for font in fonts {
            guard let name = CTFontDescriptorCopyAttribute(font, kCTFontNameAttribute) as? String, let family = CTFontDescriptorCopyAttribute(font, kCTFontFamilyNameAttribute) as? String, !family.hasPrefix(".") else { continue }
            names[name] = family
        }
        return names
    }()

    /// The plain font of a family on this Mac: upright, and neither light nor bold. It is always the same one.
    public static func regular(of family: String) -> String? {
        func rank(_ name: String) -> (Double, Double, Double, String) {
            let traits = CTFontCopyTraits(CTFontCreateWithName(name as CFString, 12, nil)) as NSDictionary
            func trait(_ key: CFString) -> Double { abs((traits[key] as? NSNumber)?.doubleValue ?? 0) }
            return (trait(kCTFontSlantTrait), trait(kCTFontWeightTrait), trait(kCTFontWidthTrait), name)
        }
        return installed.filter { $0.value == family }.map { rank($0.key) }.min { $0 < $1 }?.3
    }
}
