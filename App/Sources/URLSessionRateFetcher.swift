import Foundation
import PaletteTools

/// Fetches the rate tables over HTTPS for the currency tool. An ephemeral session (no cookies, cache or credentials
/// kept), 10 s at most per request, and generic headers (`User-Agent: piWarden`, `Accept-Language: en`) in place of the
/// system's, which would name the build and the user's languages; anything but HTTP 200 is a failure. Requests carry
/// nothing from the user; nothing is logged. From nextsol.
final class URLSessionRateFetcher: RateFetching {
    struct BadStatus: Error {}

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 10
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = ["User-Agent": "piWarden", "Accept-Language": "en"]
        session = URLSession(configuration: configuration)
    }

    func data(from url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw BadStatus() }
        return data
    }
}
