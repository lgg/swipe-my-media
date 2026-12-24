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
}
