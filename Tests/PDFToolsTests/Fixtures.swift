//
//  Fixtures.swift
//  PDFToolsTests
//
//  Created by David Sherlock on 2026.
//
//  Synthetic documents with exactly the content the assertions probe:
//  labelled pages, a signature label at a known spot, a noise image that
//  only JPEG can shrink, and a live form.
//

import CoreText
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
@testable import PDFTools

enum Fixtures {

    static func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pdftools-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Letter pages, "<label> N" near the top; page 1 also carries
    /// "Authorized signature" with its baseline at (72, 144) in PDF space.
    static func textPDF(pages: Int, label: String = "Hello page", in dir: URL, name: String = "text.pdf") throws -> URL {
        let url = dir.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(url as CFURL, mediaBox: &box, nil)!
        let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        for page in 1...pages {
            context.beginPDFPage(nil)
            let line = PDFTools.line("\(label) \(page)", font: font, color: CGColor(gray: 0, alpha: 1))
            context.textPosition = CGPoint(x: 72, y: 700)
            CTLineDraw(line, context)
            if page == 1 {
                let sig = PDFTools.line("Authorized signature", font: font, color: CGColor(gray: 0, alpha: 1))
                context.textPosition = CGPoint(x: 72, y: 144)
                CTLineDraw(sig, context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }

    /// One page filled edge to edge with random noise, stored losslessly —
    /// the document JPEG re-rendering exists to shrink.
    static func noisePDF(in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent("noise.pdf")
        let width = 800, height = 1000
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        var state: UInt64 = 0x9E3779B97F4A7C15
        for index in bytes.indices {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            bytes[index] = UInt8(truncatingIfNeeded: state >> 33)
        }
        let data = Data(bytes)
        let provider = CGDataProvider(data: data as CFData)!
        let noise = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(url as CFURL, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.draw(noise, in: box)
        context.endPDFPage()
        context.closePDF()
        return url
    }

    /// Two pages that each hold words and a large lossless picture, as a slide deck does. The first has a
    /// link and a form field, and the document has a title.
    static func deckPDF(in dir: URL) throws -> URL {
        let noise = PDFDocument(url: try noisePDF(in: dir))!
        let picture = try PDFTools.render(noise, page: 0, dpi: 200)
        let url = dir.appendingPathComponent("deck.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(url as CFURL, mediaBox: &box, nil)!
        let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
        for page in 1...2 {
            context.beginPDFPage(nil)
            context.draw(picture, in: CGRect(x: 72, y: 72, width: 400, height: 500))
            context.textPosition = CGPoint(x: 72, y: 700)
            CTLineDraw(PDFTools.line("Selectable words, slide \(page)", font: font, color: CGColor(gray: 0, alpha: 1)), context)
            context.endPDFPage()
        }
        context.closePDF()
        let document = PDFDocument(url: url)!
        let link = PDFAnnotation(bounds: CGRect(x: 72, y: 690, width: 200, height: 24), forType: .link, withProperties: nil)
        link.url = URL(string: "https://example.com/")
        document.page(at: 0)!.addAnnotation(link)
        let field = PDFAnnotation(bounds: CGRect(x: 72, y: 620, width: 200, height: 24), forType: .widget, withProperties: nil)
        field.widgetFieldType = .text
        field.fieldName = "Name"
        field.widgetStringValue = "Ada"
        document.page(at: 0)!.addAnnotation(field)
        document.documentAttributes = [PDFDocumentAttribute.titleAttribute: "Quarterly"]
        let finished = dir.appendingPathComponent("deck-finished.pdf")
        document.write(to: finished)
        return finished
    }

    /// A solid red 200×80 "signature" PNG.
    static func signaturePNG(in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent("sig.png")
        let ctx = CGContext(data: nil, width: 200, height: 80, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.85, green: 0.05, blue: 0.05, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 80))
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, ctx.makeImage()!, nil)
        _ = CGImageDestinationFinalize(destination)
        return url
    }

    /// A one-page form: a text field "Name" and a checkbox "Agree".
    static func formPDF(in dir: URL) throws -> URL {
        let base = try textPDF(pages: 1, in: dir, name: "form-base.pdf")
        let document = PDFDocument(url: base)!
        let page = document.page(at: 0)!
        let name = PDFAnnotation(bounds: CGRect(x: 300, y: 600, width: 200, height: 24),
                                 forType: .widget, withProperties: nil)
        name.widgetFieldType = .text
        name.fieldName = "Name"
        page.addAnnotation(name)
        let agree = PDFAnnotation(bounds: CGRect(x: 300, y: 560, width: 18, height: 18),
                                  forType: .widget, withProperties: nil)
        agree.widgetFieldType = .button
        agree.widgetControlType = .checkBoxControl
        agree.fieldName = "Agree"
        page.addAnnotation(agree)
        let url = dir.appendingPathComponent("form.pdf")
        _ = document.write(to: url)
        return url
    }

    /// A pixel of a rendered page, bottom-left page coordinates in points.
    static func probe(_ document: PDFDocument, page: Int, atPDF point: CGPoint, dpi: Double = 144) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        let image = try PDFTools.render(document, page: page, dpi: dpi)
        let width = image.width, height = image.height
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let data = ctx.data!.assumingMemoryBound(to: UInt8.self)
        let scale = dpi / 72
        let x = min(width - 1, max(0, Int(point.x * scale)))
        let row = min(height - 1, max(0, height - 1 - Int(point.y * scale)))
        let i = (row * width + x) * 4
        return (data[i], data[i + 1], data[i + 2])
    }

    /// Twenty-odd pages of dense vector content — fat enough that a
    /// kilobyte of mid-file damage lands inside one page's stream and
    /// nowhere near the cross-reference table.
    static func fatPDF(pages: Int, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent("fat.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(url as CFURL, mediaBox: &box, nil)!
        for page in 1...pages {
            context.beginPDFPage(nil)
            for index in 0..<600 {
                context.setFillColor(CGColor(red: Double(index % 13) / 13, green: Double(index % 7) / 7,
                                             blue: Double(page) / Double(pages), alpha: 1))
                context.fill(CGRect(x: Double(index % 24) * 25, y: Double(index / 24) * 30, width: 22, height: 26))
            }
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }

    /// One pixel of a rendered page as 0–255 RGB, counted from the top left.
    static func pixel(_ image: CGImage, x: Int, y: Int) -> [Int] {
        var bytes = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return bytes.prefix(3).map(Int.init)
    }
}
