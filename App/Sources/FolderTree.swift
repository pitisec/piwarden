import Foundation

/// A folder in the sidebar tree. "Work/Servers" nests under "Work"; parents without a real folder are virtual.
struct FolderNode: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let name: String
    var folderIds: [String] = []
    var children: [FolderNode] = []

    static func tree(_ folders: [Grouping]) -> [FolderNode] {
        var roots: [FolderNode] = []
        for folder in folders {
            let parts = folder.name.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !parts.isEmpty else { continue }
            insert(parts[...], prefix: "", folderId: folder.id, into: &roots)
        }
        return sorted(roots)
    }

    private static func insert(_ parts: ArraySlice<String>, prefix: String, folderId: String, into nodes: inout [FolderNode]) {
        guard let head = parts.first else { return }
        let path = prefix.isEmpty ? head : prefix + "/" + head
        var index = nodes.firstIndex { $0.path == path }
        if index == nil { nodes.append(FolderNode(path: path, name: head)); index = nodes.count - 1 }
        if parts.count == 1 { nodes[index!].folderIds.append(folderId) } else {
            insert(parts.dropFirst(), prefix: path, folderId: folderId, into: &nodes[index!].children)
        }
    }

    private static func sorted(_ nodes: [FolderNode]) -> [FolderNode] {
        nodes.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { var n = $0; n.children = sorted(n.children); return n }
    }
}

/// Pure helpers for scoping folders to the focused account, deduplicating names, and checking open paths.
enum FolderScope {
    static func visible(in allFolders: [Grouping], focusedAccountID: String?) -> [Grouping] {
        guard let id = focusedAccountID else { return allFolders }
        return allFolders.filter { $0.accountId == id }
    }

    static func uniqueSortedNames(_ folders: [Grouping]) -> [String] {
        Array(Set(folders.map(\.name))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func containsPath(_ path: String, in folders: [Grouping]) -> Bool {
        folders.contains { $0.name == path || $0.name.hasPrefix(path + "/") }
    }
}
