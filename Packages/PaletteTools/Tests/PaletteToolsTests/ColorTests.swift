import Testing
@testable import PaletteTools

private func c(_ r: Int, _ g: Int, _ b: Int, _ a: Double = 1) -> ColorValue {
    ColorValue(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, alpha: a)
}

struct ColorTests {
    @Test func parsesHex() {
        #expect(ColorParser.parse("#343434") == c(52, 52, 52))
        #expect(ColorParser.parse("#333") == c(51, 51, 51))
        #expect(ColorParser.parse("#FFaa00") == c(255, 170, 0))
        #expect(ColorParser.parse("#34343480") == c(52, 52, 52, 128.0 / 255))
        #expect(ColorParser.parse("#f008") == c(255, 0, 0, 136.0 / 255))
        #expect(ColorParser.parse("  #343434 ") == c(52, 52, 52))
    }

    @Test func parsesRGBAndHSL() {
        #expect(ColorParser.parse("rgb 34 54 120") == c(34, 54, 120))
        #expect(ColorParser.parse("rgb(34, 54, 120)") == c(34, 54, 120))
        #expect(ColorParser.parse("RGB(34,54,120)") == c(34, 54, 120))
        #expect(ColorParser.parse("rgba(34, 54, 120, 0.5)") == c(34, 54, 120, 0.5))
        #expect(ColorParser.parse("rgba 34 54 120 0,5") == c(34, 54, 120, 0.5))
        #expect(ColorParser.parse("hsl 0 0 20") == c(51, 51, 51))
        #expect(ColorParser.parse("hsl(120, 100%, 50%)") == c(0, 255, 0))
        #expect(ColorParser.parse("hsla(240, 100%, 50%, 0.25)") == c(0, 0, 255, 0.25))
        #expect(ColorParser.parse("rgb 34, 54, 120") == c(34, 54, 120))
        #expect(ColorParser.parse("rgb(34 54 120)") == c(34, 54, 120))
        #expect(ColorParser.parse("rgb(34 54 120 / 0.5)") == c(34, 54, 120, 0.5))
        #expect(ColorParser.parse("hsl(120 100% 50%)") == c(0, 255, 0))
    }

    @Test func alphaJustBelowOneReadsTheSameEverywhere() throws {
        let color = try #require(ColorParser.parse("rgba(1, 2, 3, 0.999)"))
        #expect(color.hex == "#010203" && color.rgb == "rgb(1, 2, 3)")
    }

    @Test func rejectsTheRest() {
        for text in [
            "#", "#12", "#12345", "#1234567", "#ggg", "343434", "# 343434", "#343434 x", "rgb 34 54", "rgb 34 54 256",
            "rgb -1 0 0", "rgb 1.5 0 0", "rgb 1 2 3 4", "rgba 1 2 3", "rgba 1 2 3 2", "hsl 361 0 0", "hsl 0 101 0",
            "rgb(1, 2, 3", "rgb 1 2 3)", "rgb", "red", "2+2", "", "rgb(1,,2,3)",
        ] {
            #expect(ColorParser.parse(text) == nil, "\(text)")
        }
    }

    @Test func formats() {
        #expect(c(52, 52, 52).hex == "#343434")
        #expect(c(52, 52, 52, 128.0 / 255).hex == "#34343480")
        #expect(c(34, 54, 120).rgb == "rgb(34, 54, 120)")
        #expect(c(34, 54, 120, 0.5).rgb == "rgba(34, 54, 120, 0.5)")
        #expect(c(52, 52, 52).hsl == "hsl(0, 0%, 20%)")
        #expect(c(34, 54, 120).hsl == "hsl(226, 56%, 30%)")
        #expect(c(0, 0, 255, 0.25).hsl == "hsla(240, 100%, 50%, 0.25)")
    }
}
