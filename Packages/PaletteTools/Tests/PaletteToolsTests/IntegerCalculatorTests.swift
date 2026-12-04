import Testing
@testable import PaletteTools

private func eval(_ text: String) -> IntegerResult? { IntegerCalculator.evaluate(text) }
private func r(_ value: Int64, _ base: NumberBase = .dec) -> IntegerResult { IntegerResult(value: value, base: base) }

struct IntegerCalculatorTests {
    @Test func changesTheBase() {
        #expect(eval("10 dec in bin") == r(10, .bin))
        #expect(eval("35 dec in hex") == r(35, .hex))
        #expect(eval("ff hex in dec") == r(255))
        #expect(eval("FF HEX to oct") == r(255, .oct))
        #expect(eval("1010 bin") == r(10))
        #expect(eval("17 oct na dec") == r(15))
        #expect(eval("255 w hex") == r(255, .hex))
        #expect(eval("255 in hex") == r(255, .hex))
    }

    @Test func literalsWithPrefixes() {
        #expect(eval("0xff") == r(255))
        #expect(eval("0b1010 + 0o17") == r(25))
        #expect(eval("0x1F in bin") == r(31, .bin))
        #expect(eval("0xFFFFFFFFFFFFFFFF") == r(-1))
    }

    @Test func bitwiseOperatorsWithCPrecedence() {
        #expect(eval("6 and 3") == r(2))
        #expect(eval("6 & 3") == r(2))
        #expect(eval("6 or 3") == r(7))
        #expect(eval("6 | 3") == r(7))
        #expect(eval("6 xor 3") == r(5))
        #expect(eval("not 0") == r(-1))
        #expect(eval("~0 in hex") == r(-1, .hex))
        #expect(eval("1 << 4 in hex") == r(16, .hex))
        #expect(eval("-16 >> 2") == r(-4))
        #expect(eval("1 or 2 and 3") == r(3))
        #expect(eval("1 + 2 << 1") == r(6))
        #expect(eval("(1 or 2) and 3") == r(3))
        #expect(eval("0xff and 0x0f") == r(15))
    }

    @Test func integerArithmetic() {
        #expect(eval("7 / 2 in hex") == r(3, .hex))
        #expect(eval("-7 / 2 in dec") == r(-3))
        #expect(eval("7 mod 3 in bin") == r(1, .bin))
        #expect(eval("7 % 3 in bin") == r(1, .bin))
        #expect(eval("2^10 in hex") == r(1024, .hex))
        #expect(eval("-2^2 in dec") == r(-4))
        #expect(eval("3 * (2 + 1) in oct") == r(9, .oct))
    }

    @Test func noResult() {
        for text in [
            "2+2", "10", "sqrt(4)", "12 usd in pln", "rock and roll", "not", "and", "1.5 in hex", "1,5 in bin",
            "1 / 0 in hex", "1 mod 0 in hex", "1 << 64", "1 << -1", "9223372036854775807 + 1 in hex",
            "0x", "0xg", "2 bin", "12 hex in", "10 dec in", "in hex", "2^-1 in hex", "2^63 in hex", "1 2 in hex",
            "", "0x10000000000000000",
        ] {
            #expect(eval(text) == nil, "\(text)")
        }
    }

    @Test func formats() {
        #expect(IntegerFormat.digits(-1, base: .hex) == "FFFFFFFFFFFFFFFF")
        #expect(IntegerFormat.digits(-5, base: .dec) == "-5")
        #expect(IntegerFormat.display(r(10, .bin), grouping: "") == "1010")
        #expect(IntegerFormat.display(r(0b1_0110_1010, .bin), grouping: "") == "1 0110 1010")
        #expect(IntegerFormat.display(r(1_234_567), grouping: ",") == "1,234,567")
        #expect(IntegerFormat.display(r(-1_234), grouping: ",") == "-1,234")
        #expect(IntegerFormat.display(r(35, .hex), grouping: ",") == "23")
        #expect(IntegerFormat.prefixed(r(35, .hex)) == "0x23")
        #expect(IntegerFormat.prefixed(r(10, .bin)) == "0b1010")
        #expect(IntegerFormat.prefixed(r(15, .oct)) == "0o17")
        #expect(IntegerFormat.prefixed(r(15)) == "15")
    }
}
