import XCTest
@testable import SwipeMyMedia
final class LibraryDatabaseTests:XCTestCase {
    private func sample(bytes:Int64=100)->AssetRow {
        AssetRow(id:"asset-1",name:"img.jpg",kind:MediaKind.photo.rawValue,created:1,added:1,bytes:bytes,revised:1)
    }
    func testTrashMarkAndUndo() throws {
        let store=try LibraryDatabase(path:":memory:")
        try store.reconcile([sample()])
        try store.commit("asset-1",action:.trash)
        XCTAssertEqual(try store.pending().count,1)
        XCTAssertFalse(try XCTUnwrap(store.lifetime().first).trashed)
        try store.undoLocal(try XCTUnwrap(store.history().first?.id))
        XCTAssertTrue(try store.pending().isEmpty)
        XCTAssertEqual(try store.assets().first?.decision,Decision.unsorted.rawValue)
    }
    func testConfirmedTrashAndRestorationDoNotDoubleCount() throws {
        let store=try LibraryDatabase(path:":memory:")
        try store.reconcile([sample()])
        try store.commit("asset-1",action:.trash)
        try store.prepare(OperationRow(id:"first",assetId:"asset-1",kind:"trash",expected:"true",prior:"false",created:1))
        try store.recordNativeTrash(operationID:"first",assetID:"asset-1")
        XCTAssertEqual(try store.lifetime().first?.trashBytes,100)
        try store.reconcile([sample(bytes:200)])
        XCTAssertEqual(try store.assets().first?.decision,Decision.unsorted.rawValue)
        try store.commit("asset-1",action:.trash)
        try store.prepare(OperationRow(id:"second",assetId:"asset-1",kind:"trash",expected:"true",prior:"false",created:2))
        try store.recordNativeTrash(operationID:"second",assetID:"asset-1")
        XCTAssertEqual(try store.lifetime().first?.trashBytes,100)
    }
    func testNoAlbumCommitWithoutNativeProof() throws {
        let store=try LibraryDatabase(path:":memory:")
        try store.reconcile([sample()])
        XCTAssertThrowsError(try store.commit("asset-1",action:.album))
        XCTAssertEqual(try store.assets().first?.decision,Decision.unsorted.rawValue)
        XCTAssertTrue(try store.history().isEmpty)
    }
    func testNativeFavoriteRequiresMatchingJournal() throws {
        let store=try LibraryDatabase(path:":memory:")
        try store.reconcile([sample()])
        XCTAssertThrowsError(try store.commit("asset-1",action:.favorite,nativeVerified:true,newNativeFavorite:true,nativeOperationID:"missing"))
        try store.prepare(OperationRow(id:"favorite",assetId:"asset-1",kind:"favorite",expected:"true",prior:"false",created:1))
        try store.commit("asset-1",action:.favorite,nativeVerified:true,newNativeFavorite:true,nativeOperationID:"favorite")
        XCTAssertEqual(try store.history().first?.nativeOperationID,"favorite")
        XCTAssertTrue(try XCTUnwrap(store.assets().first).nativeFavorite)
    }
    func testAnalysisRevisionMismatchRollsBackGroup() throws {
        let store=try LibraryDatabase(path:":memory:")
        let first=sample()
        let second=AssetRow(id:"asset-2",name:"img2.jpg",kind:MediaKind.photo.rawValue,created:1,added:1,bytes:100,revised:1)
        try store.reconcile([first,second])
        XCTAssertThrowsError(try store.commitAnalysis(trash:[first.id],keep:[second.id],revisions:[first.id:first.revised,second.id:999]))
        XCTAssertTrue(try store.history().isEmpty)
        XCTAssertTrue(try store.assets().allSatisfy{$0.decision==Decision.unsorted.rawValue})
        try store.commitAnalysis(trash:[first.id],keep:[second.id],revisions:[first.id:first.revised,second.id:second.revised])
        XCTAssertEqual(try store.pending().map(\.id),[first.id])
        XCTAssertEqual(try store.assets().first{$0.id==second.id}?.decision,Decision.kept.rawValue)
    }
    func testResetInvalidatesHistoryPreservingLifetime() throws {
        let store=try LibraryDatabase(path:":memory:")
        let row=sample()
        try store.reconcile([row])
        try store.commit(row.id,action:.keep)
        try store.resetSorting([row.id])
        XCTAssertTrue(try XCTUnwrap(store.history().first).invalidated)
        XCTAssertTrue(try XCTUnwrap(store.lifetime().first).sorted)
        XCTAssertEqual(try store.assets().first?.decision,Decision.unsorted.rawValue)
    }
    func testShuffleLimitsPersist() throws {
        let name="preferences-test-"+UUID().uuidString
        let defaults=UserDefaults(suiteName:name)!
        defer{defaults.removePersistentDomain(forName:name)}
        let store=PreferenceStore(defaults:defaults)
        var p=try store.read()
        XCTAssertFalse(p.notificationEnabled)
        XCTAssertEqual(p.notificationMinute,780)
        XCTAssertEqual(p.shuffleLimitCount,0)
        XCTAssertEqual(p.shuffleLimitMinutes,0)
        p.shuffleLimitCount=25;p.shuffleLimitMinutes=10
        try store.write(p)
        XCTAssertEqual(try store.read().shuffleLimitCount,25)
        XCTAssertEqual(try store.read().shuffleLimitMinutes,10)
        XCTAssertEqual(try store.reset().shuffleLimitCount,0)
    }
}
