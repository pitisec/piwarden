import Foundation
import Testing
@testable import PaletteTools

/// 2026-11-24 00:00 UTC.
let rateDay = Date(timeIntervalSince1970: 1_795_478_400)

let nbpTableASample = #"""
[{"table":"A","no":"228/A/NBP/2026","effectiveDate":"2026-11-24","rates":[
{"currency":"dolar amerykański","code":"USD","mid":4.0819},
{"currency":"euro","code":"EUR","mid":4.2512},
{"currency":"jen (Japonia)","code":"JPY","mid":0.026431}
]}]
"""#

let nbpTableBSample = #"""
[{"table":"B","no":"047/B/NBP/2026","effectiveDate":"2026-11-19","rates":[
{"currency":"afgani (Afganistan)","code":"AFN","mid":0.0581},
{"currency":"dram (Armenia)","code":"AMD","mid":0.010612}
]}]
"""#

let openERSample = #"""
{"result":"success","time_last_update_unix":1795478401,"base_code":"PLN","rates":{
"PLN":1,"USD":0.245,"BTN":20,"XXX":0,"NEG":-3
}}
"""#

struct RateParsersTests {
    @Test func parsesNBPTableA() throws {
        let rates = try RateParsers.nbp(Data(nbpTableASample.utf8), table: .nbpA)
        #expect(rates.rates.count == 3)
        #expect(rates.rates["USD"] == ExchangeRate(plnPerUnit: 4.0819, source: .nbpA, date: rateDay))
        #expect(rates.rates["JPY"]?.plnPerUnit == 0.026431)
    }

    @Test func parsesNBPTableB() throws {
        let rates = try RateParsers.nbp(Data(nbpTableBSample.utf8), table: .nbpB)
        #expect(rates.rates.count == 2)
        #expect(rates.rates["AFN"]
            == ExchangeRate(plnPerUnit: 0.0581, source: .nbpB, date: rateDay.addingTimeInterval(-5 * 86_400)))
    }

    @Test func nbpDropsNonPositiveAndPLNAndUppercases() throws {
        let json = #"""
        [{"table":"A","no":"1","effectiveDate":"2026-11-24","rates":[
        {"currency":"a","code":"usd","mid":4.0},{"currency":"b","code":"EUR","mid":0},
        {"currency":"c","code":"GBP","mid":-1},{"currency":"d","code":"PLN","mid":1}]}]
        """#
        let rates = try RateParsers.nbp(Data(json.utf8), table: .nbpA)
        #expect(Array(rates.rates.keys) == ["USD"])
    }

    @Test func parsesOpenERInverted() throws {
        let rates = try RateParsers.openER(Data(openERSample.utf8))
        #expect(Set(rates.rates.keys) == ["USD", "BTN"])
        let usd = try #require(rates.rates["USD"])
        #expect(abs(usd.plnPerUnit - 4.0816) < 0.0001)
        #expect(usd.source == .openER)
        #expect(usd.date == Date(timeIntervalSince1970: 1_795_478_401))
    }

    @Test(arguments: [
        "", "not json", "{}", "[]", #"[{"table":"A","effectiveDate":"24.11.2026","rates":[]}]"#,
        #"[{"table":"A","effectiveDate":"2026-11-24"}]"#,
    ])
    func malformedNBPThrows(_ text: String) {
        #expect(throws: (any Error).self) { try RateParsers.nbp(Data(text.utf8), table: .nbpA) }
    }

    @Test(arguments: [
        "", "[]", #"{"result":"error","error-type":"unsupported-code"}"#,
        #"{"result":"success","rates":{"USD":0.245}}"#,
        #"{"result":"success","time_last_update_unix":1795478401}"#,
    ])
    func malformedOpenERThrows(_ text: String) {
        #expect(throws: (any Error).self) { try RateParsers.openER(Data(text.utf8)) }
    }
}
