@testable import Aesthetics
import CoreGraphics
import Testing

@MainActor
struct ASCIIGlyphAtlasTests {
    @Test("the atlas is one cell per glyph, at the atlas scale")
    func stripSize() throws {
        let cell = CGSize(width: 8, height: 12)
        let strip = try #require(ASCIIGlyphAtlas.render(ramp: ASCIIGlyphAtlas.defaultRamp, cell: cell))

        #expect(strip.width == Int(8 * 10 * ASCIIGlyphAtlas.scale))
        #expect(strip.height == Int(12 * ASCIIGlyphAtlas.scale))
    }

    @Test("an empty ramp has no atlas, so the effect stays off")
    func emptyRamp() {
        #expect(ASCIIGlyphAtlas.render(ramp: "", cell: CGSize(width: 8, height: 12)) == nil)
    }
}
