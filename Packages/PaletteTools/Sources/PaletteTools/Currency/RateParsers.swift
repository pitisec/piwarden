import Foundation

/// Turns the raw bytes of a rates response into `ExchangeRates`. Throws on anything that does not
/// have the expected shape or has no usable rate; individual rates that are not positive (and PLN
/// itself) are dropped.
public enum RateParsers {
    public struct MalformedResponse: Error, Equatable {}

    /// An NBP table (`/api/exchangerates/tables/{A,B}/?format=json`):
    /// `[{"table","no","effectiveDate":"YYYY-MM-DD","rates":[{"currency","code","mid"}]}]`,
    /// `mid` being złoty per 1 unit. The effective date is read as midnight UTC.
    public static func nbp(_ data: Data, table: RateSource) throws -> ExchangeRates {
        struct Table: Decodable {
            struct Rate: Decodable {
                let code: String
                let mid: Double
            }
            let effectiveDate: String
            let rates: [Rate]
        }
        guard let tables = try? JSONDecoder().decode([Table].self, from: data),
              let first = tables.first,
              let date = day(first.effectiveDate)
        else { throw MalformedResponse() }
        var rates: [String: ExchangeRate] = [:]
        for rate in first.rates {
            let code = rate.code.uppercased()
            guard code != ExchangeRates.base, rate.mid.isFinite, rate.mid > 0 else { continue }
            rates[code] = ExchangeRate(plnPerUnit: rate.mid, source: table, date: date)
        }
        guard !rates.isEmpty else { throw MalformedResponse() }
        return ExchangeRates(rates: rates)
    }

    /// open.er-api.com (`/v6/latest/PLN`):
    /// `{"result":"success","time_last_update_unix":<s>,"rates":{"USD":0.245,...}}`, rates being
    /// units per 1 złoty, so they are inverted.
    public static func openER(_ data: Data) throws -> ExchangeRates {
        struct Response: Decodable {
            let result: String
            let time_last_update_unix: Double
            let rates: [String: Double]
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              response.result == "success", response.time_last_update_unix.isFinite
        else { throw MalformedResponse() }
        let date = Date(timeIntervalSince1970: response.time_last_update_unix)
        var rates: [String: ExchangeRate] = [:]
        for (rawCode, perPLN) in response.rates {
            let code = rawCode.uppercased()
            guard code != ExchangeRates.base, perPLN.isFinite, perPLN > 0 else { continue }
            let plnPerUnit = 1 / perPLN
            guard plnPerUnit.isFinite else { continue }
            rates[code] = ExchangeRate(plnPerUnit: plnPerUnit, source: .openER, date: date)
        }
        guard !rates.isEmpty else { throw MalformedResponse() }
        return ExchangeRates(rates: rates)
    }

    // MARK: - Implementation

    /// `YYYY-MM-DD` as midnight UTC; nil for anything else.
    private static func day(_ text: String) -> Date? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let components = DateComponents(year: year, month: month, day: day)
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
    }
}
