import Foundation

/// Lists installed applications: every `.app` bundle found in `roots` down to `maxDepth`
/// directory levels, plus the bundles named in `extraApps`.
///
/// The scan is cheap: one directory listing per visited directory and one `Info.plist` read
/// per application. Bundles are never loaded.
public struct AppScanner: Sendable {
    /// Where applications live: the system's folders and `home`/Applications. Pass the real home
    /// (`RealHome.path`): in a sandboxed app `homeDirectoryForCurrentUser` is the container.
    public static func defaultRoots(home: String) -> [URL] {
        [
            URL(filePath: "/Applications", directoryHint: .isDirectory),
            URL(filePath: "/System/Applications", directoryHint: .isDirectory),
            URL(filePath: home, directoryHint: .isDirectory)
                .appending(path: "Applications", directoryHint: .isDirectory),
            URL(filePath: "/System/Library/CoreServices/Applications", directoryHint: .isDirectory),
        ]
    }

    public static let defaultExtraApps: [URL] = [
        URL(filePath: "/System/Library/CoreServices/Finder.app", directoryHint: .isDirectory)
    ]

    /// The name Finder shows: localized only when the user shows localized names.
    public static let systemDisplayName: @Sendable (URL) -> String = { url in
        FileManager.default.displayName(atPath: url.path)
    }

    private let roots: [URL]
    private let extraApps: [URL]
    private let maxDepth: Int
    private let displayName: @Sendable (URL) -> String
    private let languages: [String]

    /// `roots` are level 0: `maxDepth = 2` reaches `root/Folder/Sub/X.app`.
    public init(
        roots: [URL] = AppScanner.defaultRoots(home: RealHome.path),
        extraApps: [URL] = AppScanner.defaultExtraApps,
        maxDepth: Int = 2,
        displayName: @escaping @Sendable (URL) -> String = AppScanner.systemDisplayName,
        languages: [String] = Locale.preferredLanguages
    ) {
        self.roots = roots
        self.extraApps = extraApps
        self.maxDepth = maxDepth
        self.displayName = displayName
        self.languages = languages
    }

    /// The directories among `roots` that exist now: the ones worth watching for changes.
    public var watchedPaths: [String] {
        roots.map { Self.trimmedPath($0) }.filter { Self.isDirectory($0) }
    }

    /// Synchronous and touches the disk: call it off the main thread.
    ///
    /// A bundle reachable by several routes (symbolic links) is listed once, under the first
    /// path met: `roots` in order, each breadth-first with entries in name order, then
    /// `extraApps`. Sorted by normalized name, then by path.
    public func scan() -> [AppEntry] {
        var scan = Scan(displayName: displayName, languages: languages)
        for root in roots {
            scan.walk(root: Self.trimmedPath(root), maxDepth: maxDepth)
        }
        for app in extraApps {
            scan.addExtraApp(Self.trimmedPath(app))
        }
        return scan.found
            .map { (key: FuzzyMatcher.normalize($0.name), entry: $0) }
            .sorted { ($0.key, $0.entry.path) < ($1.key, $1.entry.path) }
            .map(\.entry)
    }

    // MARK: - Internals

    private static let appSuffix = ".app"
    private static let listingKeys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]

    /// The state of one scan.
    private struct Scan {
        let displayName: @Sendable (URL) -> String
        let languages: [String]
        var found: [AppEntry] = []
        /// Bundles already listed and directories already queued, by resolved path.
        var seenApps: Set<String> = []
        var seenDirectories: Set<String> = []

        /// A directory waiting to be listed. `resolved` is `path` with symbolic links expanded.
        struct Pending {
            let path: String
            let resolved: String
            let depth: Int
        }

        mutating func walk(root: String, maxDepth: Int) {
            let resolvedRoot = AppScanner.resolve(root)
            guard seenDirectories.insert(resolvedRoot).inserted else { return }
            var queue = [Pending(path: root, resolved: resolvedRoot, depth: 0)]
            var next = 0
            while next < queue.count {
                let directory = queue[next]
                next += 1
                list(directory, maxDepth: maxDepth, queue: &queue)
            }
        }

        /// Lists one directory: records its applications and queues its plain subdirectories.
        /// A missing or unreadable directory contributes nothing.
        private mutating func list(_ directory: Pending, maxDepth: Int, queue: inout [Pending]) {
            // Listed by its resolved path: a URL that is itself a symbolic link is not followed.
            let url = URL(filePath: directory.resolved, directoryHint: .isDirectory)
            guard let children = try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: AppScanner.listingKeys)
            else { return }

            // Name order makes "the first path met" deterministic.
            let names = children.map { (name: $0.lastPathComponent, url: $0) }
                .sorted { $0.name < $1.name }
            for (name, child) in names where !name.hasPrefix(".") {
                guard let values = try? child.resourceValues(forKeys: Set(AppScanner.listingKeys))
                else { continue }
                let path = directory.path + "/" + name
                var resolved = directory.resolved + "/" + name
                var isPackage = values.isPackage ?? false

                if values.isSymbolicLink == true {
                    // Links are followed: classify by what the link points at.
                    resolved = AppScanner.resolve(path)
                    guard AppScanner.isDirectory(resolved) else { continue }
                    let target = URL(filePath: resolved, directoryHint: .isDirectory)
                    isPackage = (try? target.resourceValues(forKeys: [.isPackageKey]))?.isPackage ?? false
                } else if values.isDirectory != true {
                    continue
                }

                if AppScanner.hasAppSuffix(name) || AppScanner.hasAppSuffix(resolved) {
                    addApp(path: path, resolved: resolved)
                } else if directory.depth < maxDepth, !isPackage,
                    !AppScanner.isOpaqueDirectory(resolved),
                    // Only symbolic links can lead to a directory twice, so only they reach
                    // this check with a path already seen. The directory keeps the depth of
                    // the route that got to it first, which decides how far below it the
                    // scan goes: a later, shallower route does not extend it.
                    seenDirectories.insert(resolved).inserted
                {
                    queue.append(Pending(path: path, resolved: resolved, depth: directory.depth + 1))
                }
            }
        }

        mutating func addExtraApp(_ path: String) {
            let resolved = AppScanner.resolve(path)
            guard AppScanner.hasAppSuffix(path) || AppScanner.hasAppSuffix(resolved),
                AppScanner.isDirectory(resolved)
            else { return }
            addApp(path: path, resolved: resolved)
        }

        private mutating func addApp(path: String, resolved: String) {
            guard seenApps.insert(resolved).inserted else { return }
            let url = URL(filePath: path, directoryHint: .isDirectory)
            let fileName = AppScanner.strippingAppSuffix(url.lastPathComponent)
            var name = AppScanner.strippingAppSuffix(displayName(url))
            if name.isEmpty { name = fileName }

            let (info, resourcesPath) = AppScanner.readInfo(bundlePath: path)
            var taken: Set<String> = [FuzzyMatcher.normalize(name)]
            var alternates: [String] = []
            let plistNames = [info?["CFBundleName"], info?["CFBundleDisplayName"]]
                .compactMap { $0 as? String }
            let localized = AppScanner.localizedNames(
                resourcesPath: resourcesPath, languages: languages)
            for candidate in [fileName] + plistNames + localized where !candidate.isEmpty {
                if taken.insert(FuzzyMatcher.normalize(candidate)).inserted {
                    alternates.append(candidate)
                }
            }
            found.append(AppEntry(
                path: path, name: name, alternateNames: alternates,
                bundleID: info?["CFBundleIdentifier"] as? String))
        }
    }

    /// The bundle's `Info.plist`, or nil when it is missing, unreadable or malformed.
    ///
    /// Read and parsed from disk on every scan, on purpose: `Bundle(url:)` hands back a
    /// cached instance (and info dictionary) per path for the life of the process, so an
    /// application updated while the launcher runs would keep its old values.
    ///
    /// An iOS or iPadOS application (Apple silicon) has no `Contents/Info.plist`: its real
    /// bundle sits in `Wrapper/` and `WrappedBundle` leads to it, usually as a symbolic link.
    /// That one is read only when the bundle's own file is missing or unreadable.
    ///
    /// Also returns the directory that holds the localization files next to that
    /// `Info.plist`: `Contents/Resources`, or the wrapped bundle itself (flat layout).
    private static func readInfo(bundlePath: String) -> (info: [String: Any]?, resources: String) {
        let locations = [
            (info: "/Contents/Info.plist", resources: "/Contents/Resources"),
            (info: "/WrappedBundle/Info.plist", resources: "/WrappedBundle"),
        ]
        for location in locations {
            guard let data = readSmallFile(bundlePath + location.info) else { continue }
            let info = (try? PropertyListSerialization.propertyList(from: data, format: nil))
                as? [String: Any]
            return (info, bundlePath + location.resources)
        }
        return (nil, bundlePath + locations[0].resources)
    }

    /// The contents of a regular file of a sane size, or nil.
    private static func readSmallFile(_ path: String) -> Data? {
        guard isReadablePlist(path) else { return nil }
        return try? Data(contentsOf: URL(filePath: path, directoryHint: .notDirectory))
    }

    /// The localized `CFBundleDisplayName` and `CFBundleName` for each language, in the
    /// order of `languages`. Per language the loctable wins when it has a table for one of
    /// the language's codes (see `languageCodes`); otherwise the first existing
    /// `<code>.lproj/InfoPlist.strings` is used. A missing, oversized, non-regular or
    /// malformed file counts as absent.
    private static func localizedNames(resourcesPath: String, languages: [String]) -> [String] {
        guard !languages.isEmpty else { return [] }
        // Read lazily and once per bundle.
        var loctable: [String: Any]??
        var names: [String] = []
        // `en-US` and `en-GB` share `en` and `English`: each `.lproj` is looked at once.
        var missingLprojs: Set<String> = []
        for language in languages {
            let codes = languageCodes(language)
            if loctable == nil {
                loctable = .some(readPropertyList(resourcesPath + "/InfoPlist.loctable"))
            }
            var table = codes.lazy.compactMap { (loctable ?? nil)?[$0] as? [String: Any] }.first
            if table == nil {
                table = codes.lazy.compactMap { code in
                    guard !missingLprojs.contains(code) else { return nil }
                    let strings = readPropertyList(
                        resourcesPath + "/" + code + ".lproj/InfoPlist.strings")
                    if strings == nil { missingLprojs.insert(code) }
                    return strings
                }.first
            }
            guard let table else { continue }
            for key in ["CFBundleDisplayName", "CFBundleName"] {
                if let name = table[key] as? String { names.append(name) }
            }
        }
        return names
    }

    private static func readPropertyList(_ path: String) -> [String: Any]? {
        guard let data = readSmallFile(path) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil))
            as? [String: Any]
    }

    /// The file and table names a language identifier can go by, most specific first:
    /// `pl-PL` -> `pl-PL`, `pl_PL`, `pl`; `zh-Hans-CN` -> `zh-Hans-CN`, `zh_Hans_CN`,
    /// `zh-Hans`, `zh_Hans`, `zh-CN`, `zh_CN`, `zh`. `en` also goes by `English`.
    private static func languageCodes(_ language: String) -> [String] {
        let parts = language.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
        guard let base = parts.first else { return [] }
        var forms = [parts]
        if parts.count == 3 { forms.append([parts[0], parts[1]]) }
        if parts.count >= 2 { forms.append([parts[0], parts[parts.count - 1]]) }
        forms.append([base])
        var codes = [language]
        for form in forms {
            codes.append(form.joined(separator: "-"))
            codes.append(form.joined(separator: "_"))
        }
        if base == "en" { codes.append("English") }
        var seen: Set<String> = []
        return codes.filter { seen.insert($0).inserted }
    }

    /// Larger files are not read: a real `Info.plist` is a few kilobytes.
    private static let maxInfoSize = 1_048_576

    /// Whether the path leads (through symbolic links) to a regular file of a sane size.
    /// Anything else counts as unreadable: a named pipe would block the scan until someone
    /// writes to it, a device or a huge file would fill the memory.
    private static func isReadablePlist(_ path: String) -> Bool {
        var info = stat()
        // `stat` follows symbolic links and never opens the file.
        guard stat(path, &info) == 0 else { return false }
        return info.st_mode & S_IFMT == S_IFREG && info.st_size <= maxInfoSize
    }

    private static func hasAppSuffix(_ text: String) -> Bool {
        text.count > appSuffix.count && text.lowercased().hasSuffix(appSuffix)
    }

    /// Some display names keep the ".app" suffix, depending on Finder settings.
    private static func strippingAppSuffix(_ text: String) -> String {
        text.lowercased().hasSuffix(appSuffix) ? String(text.dropLast(appSuffix.count)) : text
    }

    /// Frameworks hold helper applications but are not packages to the system, so the
    /// package flag alone would let the scan walk into them.
    private static func isOpaqueDirectory(_ path: String) -> Bool {
        path.lowercased().hasSuffix(".framework")
    }

    private static func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    /// The path with symbolic links expanded: the identity of a directory or bundle.
    private static func resolve(_ path: String) -> String {
        URL(filePath: path, directoryHint: .isDirectory).resolvingSymlinksInPath().path
    }

    /// The URL's path without a trailing "/".
    private static func trimmedPath(_ url: URL) -> String {
        var path = url.path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }
}
