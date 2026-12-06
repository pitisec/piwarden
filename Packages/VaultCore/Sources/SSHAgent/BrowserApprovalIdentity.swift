import Foundation

/// The name shown in a browser-extension approval prompt, and the key that remembers that grant.
///
/// `tw` already tells the app the launching browser's bundle id (`CLIRequest.browser`). The prompt uses a
/// human-readable name (the running app's localized name, or the title we already know for that browser).
/// The grant key uses the bundle id, not the display name and not the host process `tw`, so Chrome and
/// Firefox do not share a grant, and a process that only shares a display name cannot reuse one.
public enum BrowserApprovalIdentity {
    /// A usable bundle id, or `nil` when the value is missing, blank, or too long to be one.
    public static func normalizedBundleID(_ id: String?) -> String? {
        guard let id else { return nil }
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count < 120 else { return nil }
        return trimmed
    }

    /// `browser:` plus the bundle id when known; otherwise `browser:` plus the native-host process name.
    public static func grantKey(bundleID: String?, processName: String) -> String {
        if let bundleID = normalizedBundleID(bundleID) {
            return "browser:" + bundleID
        }
        return "browser:" + processName
    }

    /// The title listed for a known browser, such as "Google Chrome" or "Firefox".
    public static func knownTitle(forBundleID id: String?) -> String? {
        guard let id = normalizedBundleID(id) else { return nil }
        return NativeHost.browsers.first { $0.bundleID == id }?.title
    }

    /// Prefer the localized app name, then a known title, then the host process name (`tw`).
    public static func displayName(localizedName: String?, knownTitle: String?, fallback: String) -> String {
        if let localizedName, !localizedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return localizedName
        }
        if let knownTitle, !knownTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return knownTitle
        }
        return fallback
    }

    /// The first `.app` bundle walking from `startPID` (the parent of `tw`) that is not `skipBundlePath`.
    ///
    /// `tw` lives inside Triwarden.app, so a walk that starts at `tw` itself would name the app, not the
    /// browser. Callers start at the parent, and pass Triwarden's bundle path so a helper in between cannot
    /// point back at us.
    public static func parentApp(startPID: Int32, skipBundlePath: String?, lookup: (Int32) -> ProcessNode?) -> (pid: Int32, path: String)? {
        var current = startPID
        let skip = skipBundlePath.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
        for _ in 0..<8 where current > 1 {
            guard let node = lookup(current) else { break }
            if let path = node.path, let bundle = SSHRequesterResolver.hostBundle(in: path) {
                if let skip, URL(fileURLWithPath: bundle).resolvingSymlinksInPath().path == skip {
                    current = node.parent
                    continue
                }
                return (node.pid, bundle)
            }
            current = node.parent
        }
        return nil
    }

    /// Resolve the grant key and prompt display name for a browser request.
    ///
    /// Only our own host binaries (`isOwnBinary == true`) may supply a browser bundle id or walk to a parent browser;
    /// any other peer is keyed and named by its own OS-verified process name so it cannot spoof or reuse a browser grant.
    /// When falling back to `parentBundlePath`, the display name is resolved from the outer `.app` bundle (or its bundle
    /// id) rather than a helper process's localized name.
    public static func resolve(
        processName: String,
        isOwnBinary: Bool,
        reportedBundleID: String?,
        parentBundlePath: () -> String?,
        bundleIDAtPath: (String) -> String?,
        nameForBundleID: (String) -> String?,
        bundleNameAtPath: (String) -> String?
    ) -> (grantKey: String, displayName: String) {
        guard isOwnBinary else {
            return (grantKey: "browser:" + processName, displayName: processName)
        }
        var id = normalizedBundleID(reportedBundleID)
        var localized = id.flatMap(nameForBundleID)
        if (id == nil || localized == nil), let appPath = parentBundlePath() {
            if id == nil {
                id = normalizedBundleID(bundleIDAtPath(appPath))
            }
            if localized == nil {
                localized = id.flatMap(nameForBundleID) ?? bundleNameAtPath(appPath)
            }
        }
        return (
            grantKey: grantKey(bundleID: id, processName: processName),
            displayName: displayName(
                localizedName: localized,
                knownTitle: knownTitle(forBundleID: id),
                fallback: processName
            )
        )
    }
}
