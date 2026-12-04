import Foundation
import Synchronization
import Testing
@testable import PaletteTools

private final class SettingsBox: Sendable {
    private let value = Mutex((CurrencySettings.default, CalculatorSettings.default))
    var current: (CurrencySettings, CalculatorSettings) {
        get { value.withLock { $0 } }
        set { value.withLock { $0 = newValue } }
    }
}

private let pl = CalculatorFormat.Separators(decimal: ",", grouping: "\u{00A0}")
private let noon = rateDay.addingTimeInterval(12 * 3600)

private func filledStore() async -> RateStore {
    let store = RateStore(fileURL: nil, fetcher: FakeRateFetcher(allSources()))
    await store.refresh()
    return store
}

@MainActor private func makeTool(_ store: RateStore, box: SettingsBox = SettingsBox(),
                                 clipboard: FakeClipboardText = FakeClipboardText(nil), now: Date = noon) -> CurrencyTool {
    CurrencyTool(store: store, fetchesRates: false, settings: { box.current }, access: clipboard, separators: pl, now: { now })
}

private extension CurrencyTool {
    func results(for text: String, prefix: String? = nil) async -> [ToolResult] {
        await results(for: ToolQuery(prefix: prefix, text: text.trimmingCharacters(in: .whitespacesAndNewlines))).rows
    }
}

@MainActor
struct CurrencyToolTests {
    @Test func identity() async {
        let tool = makeTool(await filledStore())
        #expect(tool.id == "currency")
        #expect(tool.prefixes.isEmpty && tool.answersWithoutPrefix)
        #expect(tool.symbol == "dollarsign.arrow.circlepath")
        #expect(tool.name == "Currency")
    }

    @Test func convertsToPLN() async {
        let tool = makeTool(await filledStore())
        let section = await tool.results(for: ToolQuery(prefix: nil, text: "12 usd in pln"))
        #expect(section.title == "Currency")
        #expect(section.rows.count == 1)
        let r = section.rows[0]
        #expect(r.id == "result")
        #expect(r.title == "48,98 PLN")
        #expect(r.subtitle == "1 USD = 4,0819 PLN · NBP, 24.11.2026")
        #expect(r.symbol == "dollarsign.arrow.circlepath")
        #expect(r.returnTitle == "Copy")
        #expect(r.alternate?.title == "Copy with currency code")
    }

    @Test func fromPLNTakesTheLabelOfTheOtherSide() async {
        let results = await makeTool(await filledStore()).results(for: "100 zł to usd")
        #expect(results.first?.title == "24,50 USD")
        #expect(results.first?.subtitle == "1 PLN = 0,2450 USD · NBP, 24.11.2026")
    }

    @Test func symbolBeforeTheAmountAndAnExpression() async {
        let tool = makeTool(await filledStore())
        #expect(await tool.results(for: "$12").first?.title == "48,98 PLN")
        #expect(await tool.results(for: "4*3 usd").first?.title == "48,98 PLN")
    }

    @Test func missingTargetUsesDefaultTarget() async {
        let store = await filledStore()
        let box = SettingsBox()
        let tool = makeTool(store, box: box)
        #expect(await tool.results(for: "12 usd").first?.title == "48,98 PLN")
        box.current = (CurrencySettings(defaultTarget: "EUR"), .default)
        let r = await tool.results(for: "12 usd").first
        #expect(r?.title == "11,52 EUR")
        #expect(r?.subtitle == "1 USD = 0,9602 EUR · NBP, 24.11.2026")
    }

    @Test func openERSourceLabel() async {
        let r = await makeTool(await filledStore()).results(for: "10 btn in pln").first
        #expect(r?.title == "0,50 PLN")
        #expect(r?.subtitle == "1 BTN = 0,0500 PLN · open.er-api.com, 24.11.2026")
    }

    @Test func crossPairWithMixedSourcesUsesBothLabelsAndTheOlderDate() async {
        let r = await makeTool(await filledStore()).results(for: "1 afn in btn").first
        #expect(r?.title == "1,16 BTN")
        #expect(r?.subtitle == "1 AFN = 1,1620 BTN · NBP + open.er-api.com, 19.11.2026")
        let reversed = await makeTool(await filledStore()).results(for: "1 btn in afn").first
        #expect(reversed?.subtitle?.contains("· NBP + open.er-api.com, 19.11.2026") == true)
    }

    @Test func staleRateGetsSuffix() async {
        let store = await filledStore()
        let fresh = await makeTool(store, now: rateDay.addingTimeInterval(7 * 86_400)).results(for: "1 usd")
        #expect(fresh.first?.subtitle == "1 USD = 4,0819 PLN · NBP, 24.11.2026")
        let stale = await makeTool(store, now: rateDay.addingTimeInterval(8 * 86_400)).results(for: "1 usd")
        #expect(stale.first?.subtitle == "1 USD = 4,0819 PLN · NBP, 24.11.2026 · rate out of date")
        // A cross pair is stale when either side is (AFN, table B of 19.11, at 10 days old).
        let cross = await makeTool(store, now: rateDay.addingTimeInterval(5 * 86_400)).results(for: "1 afn in usd")
        #expect(cross.first?.subtitle?.hasSuffix("19.11.2026 · rate out of date") == true)
    }

    @Test func tableARateIsStaleAfterSevenDays() async {
        let store = await filledStore()
        let edge = await makeTool(store, now: rateDay.addingTimeInterval(7 * 86_400)).results(for: "1 usd")
        #expect(edge.first?.subtitle?.hasSuffix("rate out of date") == false)
        let past = await makeTool(store, now: rateDay.addingTimeInterval(7 * 86_400 + 1)).results(for: "1 usd")
        #expect(past.first?.subtitle?.hasSuffix(" · rate out of date") == true)
    }

    @Test func tableBRateIsStaleAfterNineDays() async {
        let store = await filledStore()
        let tableBDay = rateDay.addingTimeInterval(-5 * 86_400)   // AFN, 19.11
        let eightDays = await makeTool(store, now: tableBDay.addingTimeInterval(8 * 86_400)).results(for: "1 afn")
        #expect(eightDays.first?.subtitle == "1 AFN = 0,0581 PLN · NBP, 19.11.2026")
        let edge = await makeTool(store, now: tableBDay.addingTimeInterval(9 * 86_400)).results(for: "1 afn")
        #expect(edge.first?.subtitle == "1 AFN = 0,0581 PLN · NBP, 19.11.2026")
        let past = await makeTool(store, now: tableBDay.addingTimeInterval(9 * 86_400 + 1)).results(for: "1 afn")
        #expect(past.first?.subtitle == "1 AFN = 0,0581 PLN · NBP, 19.11.2026 · rate out of date")
    }

    @Test func captionRateKeepsFourSignificantDigitsBelowOne() async {
        let store = await filledStore()
        let tool = makeTool(store)
        // AMD is 0,010612 PLN; a rate this small would read 0,0106 with four decimals.
        #expect(await tool.results(for: "1 amd").first?.subtitle?.hasPrefix("1 AMD = 0,01061 PLN") == true)
        #expect(await tool.results(for: "1 jpy").first?.subtitle?.hasPrefix("1 JPY = 0,02643 PLN") == true)
        // A weak currency (IRR-like) must not collapse to zero.
        let weak = RateStore(fileURL: nil, fetcher: FakeRateFetcher([
            RateStore.openERURL: Data(#"{"result":"success","time_last_update_unix":1795478401,"rates":{"IRR":10440.5}}"#.utf8),
        ]))
        await weak.refresh()
        #expect(await makeTool(weak).results(for: "1 irr").first?.subtitle?.hasPrefix("1 IRR = 0,00009578 PLN") == true)
        // At 1 and above: four decimals, trailing zeros kept.
        #expect(await tool.results(for: "1 usd").first?.subtitle?.hasPrefix("1 USD = 4,0819 PLN") == true)
        #expect(await tool.results(for: "1 pln in btn").first?.subtitle?.hasPrefix("1 PLN = 20,0000 BTN") == true)
        // Below one, at least four decimals stay.
        #expect(await tool.results(for: "1 btn").first?.subtitle?.hasPrefix("1 BTN = 0,0500 PLN") == true)
    }

    @Test func usesCalculatorSeparatorsAndGrouping() async {
        let store = await filledStore()
        let box = SettingsBox()
        let tool = makeTool(store, box: box)
        #expect(await tool.results(for: "10000 usd").first?.title == "40\u{00A0}819,00 PLN")
        box.current = (.default, CalculatorSettings(numberFormat: .dot, angleUnit: .degrees))
        let r = await tool.results(for: "12 usd").first
        #expect(r?.title == "48.98 PLN")
        #expect(r?.subtitle == "1 USD = 4.0819 PLN · NBP, 24.11.2026")
    }

    @Test func returnCopiesTheNumberOptionReturnWithTheCode() async {
        let clipboard = FakeClipboardText(nil)
        let tool = makeTool(await filledStore(), clipboard: clipboard)
        let r = await tool.results(for: "10000 usd in pln")
        #expect(r.count == 1)
        #expect(await r[0].perform?() == .dismiss(flash: "Copied"))
        #expect(await r[0].alternate?.perform() == .dismiss(flash: "Copied"))
        #expect(clipboard.written == ["40819,00", "40819,00 PLN"])
    }

    @Test func sameCurrencyGivesTheAmount() async {
        let r = await makeTool(await filledStore()).results(for: "12 pln in pln").first
        #expect(r?.title == "12,00 PLN")
        #expect(r?.perform != nil && r?.alternate != nil)
    }

    @Test func sameCurrencyCaptionHasNoSourceOrDate() async {
        let r = await makeTool(await filledStore()).results(for: "12 usd in usd").first
        #expect(r?.title == "12,00 USD")
        #expect(r?.subtitle == "1 USD = 1,0000 USD")
    }

    @Test func sameCurrencyWorksWithoutRates() async {
        let empty = RateStore(fileURL: nil, fetcher: FakeRateFetcher())
        for text in ["12 pln in pln", "12 kpw in kpw", "12 pln"] {
            let r = await makeTool(empty).results(for: text).first
            #expect(r?.title == (text.contains("kpw") ? "12,00 KPW" : "12,00 PLN"))
            #expect(r?.subtitle == (text.contains("kpw") ? "1 KPW = 1,0000 KPW" : "1 PLN = 1,0000 PLN"))
            #expect(r?.perform != nil && r?.alternate != nil)
        }
        await empty.refresh()   // failed
        #expect(empty.snapshot.status == .failed)
        #expect(await makeTool(empty).results(for: "12 pln in pln").first?.title == "12,00 PLN")
        let fetcher = FakeRateFetcher(allSources(), hold: true)
        let fetching = RateStore(fileURL: nil, fetcher: fetcher)
        let refresh = Task { await fetching.refresh() }
        while fetching.snapshot.status != .fetching { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(await makeTool(fetching).results(for: "12 kpw in kpw").first?.title == "12,00 KPW")
        fetcher.release()
        _ = await refresh.value
    }

    @Test func noRatesWhileFetchingSaysSo() async {
        let fetcher = FakeRateFetcher(allSources(), hold: true)
        let store = RateStore(fileURL: nil, fetcher: fetcher)
        let refresh = Task { await store.refresh() }
        while store.snapshot.status != .fetching { try? await Task.sleep(for: .milliseconds(2)) }
        let r = await makeTool(store).results(for: "12 usd in pln")
        #expect(r.count == 1)
        #expect(r.first?.title == "Fetching rates…")
        #expect(r.first?.perform == nil && r.first?.alternate == nil)
        fetcher.release()
        _ = await refresh.value
    }

    @Test func noRatesBeforeTheFirstFetchSaysFetching() async {
        let store = RateStore(fileURL: nil, fetcher: FakeRateFetcher())
        #expect(await makeTool(store).results(for: "12 usd").first?.title == "Fetching rates…")
    }

    @Test func noRatesAfterFailureSaysCheckConnection() async {
        let store = RateStore(fileURL: nil, fetcher: FakeRateFetcher())
        await store.refresh()
        let r = await makeTool(store).results(for: "12 usd in pln")
        #expect(r.count == 1)
        #expect(r.first?.title == "No exchange rates, check the connection")
        #expect(r.first?.perform == nil && r.first?.alternate == nil)
    }

    @Test(arguments: ["safari", "2+2", "12", "12 abc", "12 abc in pln", "$uuid", "", "usd"])
    func nonConversionsGiveNothing(_ text: String) async {
        #expect(await makeTool(await filledStore()).results(for: text).isEmpty)
    }

    @Test func nonConversionsGiveNothingEvenWithoutRates() async {
        let store = RateStore(fileURL: nil, fetcher: FakeRateFetcher())
        #expect(await makeTool(store).results(for: "safari").isEmpty)
    }

    @Test func codeWithoutRateSaysWhichOne() async {
        let tool = makeTool(await filledStore())
        for (text, title) in [("12 kpw in pln", "No rate for KPW"), ("12 usd in kpw", "No rate for KPW"),
                              ("12 kpw in kzt", "No rate for KPW"), ("12 kzt", "No rate for KZT")] {
            let r = await tool.results(for: text)
            #expect(r.count == 1)
            #expect(r.first?.title == title)
            #expect(r.first?.subtitle == nil)
            #expect(r.first?.perform == nil && r.first?.alternate == nil)
        }
    }

    @Test func defaultTargetWithoutRateSaysSo() async {
        let box = SettingsBox()
        box.current = (CurrencySettings(defaultTarget: "KPW"), .default)
        let r = await makeTool(await filledStore(), box: box).results(for: "12 usd")
        #expect(r.map(\.title) == ["No rate for KPW"])
        #expect(r.first?.perform == nil)
    }

    @Test func prefixedQueryGivesNothing() async {
        #expect(await makeTool(await filledStore()).results(for: "12 usd", prefix: "tr").isEmpty)
    }

    @Test func firstUseOfToolsStartsFetchingAndOnlyThen() async {
        let fetcher = FakeRateFetcher(allSources())
        let store = RateStore(fileURL: nil, fetcher: fetcher)
        let changes = Mutex(0)
        let tool = CurrencyTool(store: store, onRatesChange: { changes.withLock { $0 += 1 } }, access: FakeClipboardText(nil),
                                separators: pl, now: { noon })
        try? await Task.sleep(for: .milliseconds(30))
        #expect(fetcher.requests.isEmpty)
        tool.toolsDidOpen()
        let deadline = ContinuousClock.now + .seconds(5)
        while fetcher.requests.count < 3 || changes.withLock({ $0 }) < 2, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(2))
        }
        #expect(fetcher.requests.count == 3)
        #expect(changes.withLock { $0 } == 2)   // the file read and the refresh
        tool.toolsDidOpen()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(fetcher.requests.count == 3)
        tool.stopRefreshing()
        #expect(await tool.results(for: "12 usd").first?.title == "48,98 PLN")
    }

    /// As in nextsol, the calculator and the currency never both answer: the calculator gives nothing for a conversion.
    @Test(arguments: ["12 usd in pln", "$12", "12*3 eur to gbp", "12 usd", "100 zł to usd", "€5"])
    func calculatorLeavesConversionsAlone(_ text: String) async {
        let calculator = CalculatorTool(access: FakeClipboardText(nil), system: pl)
        #expect(await calculator.results(for: ToolQuery(prefix: nil, text: text)).rows.isEmpty)
        #expect(await makeTool(await filledStore()).results(for: text).count == 1)
    }
}

struct CurrencySettingsTests {
    @Test func defaultsToPLN() {
        #expect(CurrencySettings.default.defaultTarget == "PLN")
    }

    @Test func initValidatesLikeTheDecoder() {
        #expect(CurrencySettings(defaultTarget: "eur").defaultTarget == "EUR")
        #expect(CurrencySettings(defaultTarget: "euro").defaultTarget == "PLN")
        #expect(CurrencySettings(defaultTarget: "").defaultTarget == "PLN")
        #expect(CurrencySettings(defaultTarget: "e1r").defaultTarget == "PLN")
        #expect(CurrencySettings(defaultTarget: "żół").defaultTarget == "PLN")
    }
}
