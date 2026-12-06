import XCTest

final class FolderTreeTests: XCTestCase {
    private let allFolders: [Grouping] = [
        Grouping(id: "a-k1", name: "K1", accountId: "acct-a", canWrite: true),
        Grouping(id: "a-k3", name: "K3", accountId: "acct-a", canWrite: true),
        Grouping(id: "b-k2", name: "K2", accountId: "acct-b", canWrite: true),
        Grouping(id: "b-k3", name: "K3", accountId: "acct-b", canWrite: true),
        Grouping(id: "b-k3-sub", name: "K3/SubB", accountId: "acct-b", canWrite: true),
    ]

    func testAllAccountsMergesSharedFolderNamesIntoOneRow() {
        let visible = FolderScope.visible(in: allFolders, focusedAccountID: nil)
        let tree = FolderNode.tree(visible)
        XCTAssertEqual(tree.map(\.path), ["K1", "K2", "K3"])
        let k3 = try? XCTUnwrap(tree.first { $0.path == "K3" })
        XCTAssertEqual(k3?.folderIds, ["a-k3", "b-k3"])
        XCTAssertEqual(k3?.children.map(\.path), ["K3/SubB"])
    }

    func testFocusedAccountShowsOnlyItsOwnFoldersAndSubfolders() {
        let treeA = FolderNode.tree(FolderScope.visible(in: allFolders, focusedAccountID: "acct-a"))
        XCTAssertEqual(treeA.map(\.path), ["K1", "K3"])
        XCTAssertEqual(treeA.first { $0.path == "K3" }?.folderIds, ["a-k3"])
        XCTAssertEqual(treeA.first { $0.path == "K3" }?.children ?? [], [])

        let treeB = FolderNode.tree(FolderScope.visible(in: allFolders, focusedAccountID: "acct-b"))
        XCTAssertEqual(treeB.map(\.path), ["K2", "K3"])
        XCTAssertEqual(treeB.first { $0.path == "K3" }?.folderIds, ["b-k3"])
        XCTAssertEqual(treeB.first { $0.path == "K3" }?.children.map(\.path), ["K3/SubB"])
    }

    func testUniqueSortedNamesDeduplicatesSharedNamesAndFollowsFocus() {
        let allNames = FolderScope.uniqueSortedNames(FolderScope.visible(in: allFolders, focusedAccountID: nil))
        XCTAssertEqual(allNames, ["K1", "K2", "K3", "K3/SubB"])

        let namesA = FolderScope.uniqueSortedNames(FolderScope.visible(in: allFolders, focusedAccountID: "acct-a"))
        XCTAssertEqual(namesA, ["K1", "K3"])

        let namesB = FolderScope.uniqueSortedNames(FolderScope.visible(in: allFolders, focusedAccountID: "acct-b"))
        XCTAssertEqual(namesB, ["K2", "K3", "K3/SubB"])
    }

    func testContainsPathMatchesExactAndVirtualParentFolders() {
        let foldersA = FolderScope.visible(in: allFolders, focusedAccountID: "acct-a")
        XCTAssertTrue(FolderScope.containsPath("K1", in: foldersA))
        XCTAssertTrue(FolderScope.containsPath("K3", in: foldersA))
        XCTAssertFalse(FolderScope.containsPath("K2", in: foldersA))
        XCTAssertFalse(FolderScope.containsPath("K3/SubB", in: foldersA))

        let virtualOnly = [Grouping(id: "b-sub", name: "Work/SubB", accountId: "acct-b", canWrite: true)]
        XCTAssertTrue(FolderScope.containsPath("Work", in: virtualOnly))
        XCTAssertTrue(FolderScope.containsPath("Work/SubB", in: virtualOnly))
        XCTAssertFalse(FolderScope.containsPath("Work2", in: virtualOnly))
    }
}
