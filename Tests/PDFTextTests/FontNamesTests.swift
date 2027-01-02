//
//  FontNamesTests.swift
//  PDFTextTests
//
//  Created by David Sherlock on 2027.
//

import Testing
@testable import PDFText

struct FontNamesTests {

    /// Any of a family's fonts would do for its name, but bold lines are not as far apart as plain ones.
    @Test(arguments: ["Helvetica": "Helvetica", "Helvetica Neue": "HelveticaNeue", "Arial": "ArialMT", "Times New Roman": "TimesNewRomanPSMT", "Courier New": "CourierNewPSMT", "Georgia": "Georgia", "Verdana": "Verdana", "Menlo": "Menlo-Regular", "Avenir Next": "AvenirNext-Regular"])
    func thePlainOneOfAFamily(_ family: String, _ name: String) {
        #expect(FontNames.regular(of: family) == name)
    }

    /// Asking macOS for a font it has not got can put a question on the screen.
    @Test func aFamilyThisMacHasNotGot() {
        #expect(FontNames.regular(of: "Nobody's Grotesk") == nil)
    }
}
