import AppKit
import Testing
@testable import Tickdial

private func pixels(_ image: NSImage) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(image.size.width * 2), pixelsHigh: Int(image.size.height * 2),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = image.size
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(origin: .zero, size: image.size))
    return Data(bytes: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh)
}

@Test func theIdleGlyphIsATemplatePageThatFitsTheMenuBar() {
    let glyph = menuBarIcon(on: t("04 22:00"), calendar: utc)
    #expect(glyph.isTemplate)   // the menu bar tints it for light and dark
    #expect(glyph.size.width <= 20 && glyph.size.height <= 18)
    #expect(glyph.accessibilityDescription == "No meetings left today")
}

@Test func theGlyphCarriesTheDayAndTurnsOverAtMidnight() {
    func glyph(_ when: String) -> Data { pixels(menuBarIcon(on: t(when), calendar: utc)) }
    #expect(glyph("04 00:00") == glyph("04 23:59"))
    #expect(glyph("04 23:59") != glyph("05 00:00"))
    #expect(glyph("05 12:00") != glyph("28 12:00"))   // one and two digits
}
