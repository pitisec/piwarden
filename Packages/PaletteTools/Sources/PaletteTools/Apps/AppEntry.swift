import Foundation

/// One installed application, as found by `AppScanner`.
public struct AppEntry: Sendable, Equatable {
    /// Path of the `.app` bundle, without a trailing "/".
    public let path: String
    /// Display name (localized when the system shows localized names), without ".app".
    public let name: String
    /// Other names worth matching (file name, bundle names): distinct, never equal to `name`.
    public let alternateNames: [String]
    public let bundleID: String?

    public init(path: String, name: String, alternateNames: [String] = [], bundleID: String? = nil) {
        self.path = path
        self.name = name
        self.alternateNames = alternateNames
        self.bundleID = bundleID
    }
}
