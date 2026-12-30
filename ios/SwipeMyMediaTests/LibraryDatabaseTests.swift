import XCTest
@testable import SwipeMyMedia
final class LibraryDatabaseTests:XCTestCase {
    private func sample(bytes:Int64=100)->AssetRow {
        AssetRow(id:"asset-1",name:"img.jpg",kind:MediaKind.photo.rawValue,created:1,added:1,bytes:bytes,revised:1)
    }
    func testDuplicateConfirmationCannotLoseNewlyQueuedSurvivor()throws{
        let store=try LibraryDatabase(path:":memory:")
        let first=sample(),second=AssetRow(id:"asset-2",name:"img2.jpg",kind:MediaKind.photo.rawValue,created:1,added:1,bytes:100,revised:1)
        try store.reconcile([first,second]);try store.commit(second.id,action:.trash)
        let revisions=[first.id:first.revised,second.id:second.revised]
        XCTAssertThrowsError(try store.commitAnalysis(trash:[first.id],keep:[],revisions:revisions,protectedGroups:[[first.id,second.id]]))
        XCTAssertEqual(try store.assets().first{$0.id==first.id}?.decision,Decision.unsorted.rawValue)
        try store.commitAnalysis(trash:[first.id],keep:[],revisions:revisions)
        XCTAssertEqual(try store.assets().first{$0.id==first.id}?.decision,Decision.pending.rawValue)
    }
    func testQueueReturnIsNotUndoAndPreservesLifetimeAndOtherDecisions() throws {
        let store=try LibraryDatabase(path:":memory:")
        let first=sample()
        let other=AssetRow(id:"asset-2",name:"img2.jpg",kind:MediaKind.photo.rawValue,created:1,added:1,bytes:100,revised:1)
        try store.reconcile([first,other])
        try store.commit(first.id,action:.keep);try store.commit(first.id,action:.trash);try store.commit(other.id,action:.trash)
        try store.returnQueued([first.id,"stale"])
        XCTAssertEqual(try store.assets().first{$0.id==first.id}?.decision,Decision.unsorted.rawValue)
        XCTAssertEqual(try store.pending().map(\.id),[other.id])
        let old=try XCTUnwrap(store.lifetime().first{$0.assetId==first.id})
        XCTAssertTrue(old.sorted);XCTAssertFalse(old.trashed)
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

    func testScopedResetsPersistWithoutChangingOtherPreferences() throws{
        let name="reset-test-"+UUID().uuidString
        let defaults=UserDefaults(suiteName:name)!
        defer{defaults.removePersistentDomain(forName:name)}
        let preferences=PreferenceStore(defaults:defaults)
        let library=try LibraryDatabase(path:":memory:")
        try library.reconcile([sample()])
        try library.commit("asset-1",action:.trash)
        var customized=Preferences()
        customized.theme = .amoled;customized.filename=true;customized.progress=false
        customized.bindings[.up] = .skip;customized.sections=[.home,.guide];customized.bottomNavigation=false
        try preferences.write(customized)
        let original=try preferences.read()
        XCTAssertEqual(original.bindings[.up],.skip)
        var swipes=original;swipes.reset(.swipes);try preferences.write(swipes)
        var restored=try preferences.read()
        XCTAssertEqual(restored.bindings,MediaRules.defaultBindings)
        XCTAssertEqual(restored.sections,customized.sections)
        XCTAssertFalse(restored.bottomNavigation)
        XCTAssertTrue(restored.filename)
        var navigation=original;navigation.reset(.navigation);try preferences.write(navigation)
        restored=try preferences.read()
        XCTAssertEqual(restored.sections,Preferences().sections)
        XCTAssertTrue(restored.bottomNavigation)
        XCTAssertEqual(restored.bindings,customized.bindings)
        XCTAssertFalse(restored.progress)
        XCTAssertEqual(try library.pending().count,1)
        XCTAssertEqual(try library.history().count,1)
    }
    func testRepeatedScreenshotChangesAndLimitedAccessPreserveState() throws{
        let store=try LibraryDatabase(path:":memory:")
        let first=sample()
        let second=AssetRow(id:"asset-2",name:"img2.jpg",kind:MediaKind.photo.rawValue,created:1,added:1,bytes:100,revised:1)
        let shot=AssetRow(id:"screenshot",name:"Screenshot.png",kind:MediaKind.screenshot.rawValue,created:2,added:2,bytes:200,revised:2)
        try store.reconcile([first,second])
        try store.commit(first.id,action:.trash,catalog:"session")
        try store.commit(second.id,action:.skip,catalog:"session")
        for _ in 0..<5{try store.reconcile([first,second,shot])}
        XCTAssertEqual(Set(try store.assets().map(\.id)),Set([first.id,second.id,shot.id]))
        XCTAssertEqual(try store.pending().map(\.id),[first.id])
        try store.reconcileMissing([first.id],hidden:[],fullAccess:false)
        XCTAssertEqual(try store.pending().map(\.id),[first.id])
        try store.reconcile([first,second,shot])
        XCTAssertEqual(try store.pending().map(\.id),[first.id])
        XCTAssertEqual(try store.assets().first{$0.id==shot.id}?.decision,Decision.unsorted.rawValue)
        XCTAssertEqual(try store.history().count,2)
    }
    func testSingleScreenshotDeltaForLargeLibraryPreservesDecisions()throws{
        let store=try LibraryDatabase(path:":memory:")
        let rows=(0..<7000).map{AssetRow(id:"asset-\($0)",name:"photo.jpg",kind:MediaKind.photo.rawValue,created:Int64($0),added:1,bytes:100,revised:1)}
        XCTAssertEqual(try store.reconcile(rows),7000)
        try store.commit("asset-0",action:.trash)
        try store.commit("asset-1",action:.keep)
        let screenshot=AssetRow(id:"new",name:"Screenshot.png",kind:MediaKind.screenshot.rawValue,created:7_000,added:1,bytes:200,revised:2)
        XCTAssertEqual(try store.reconcile([screenshot]),1)
        XCTAssertEqual(try store.affectedAssets(["new"]).map(\.id),["new"])
        XCTAssertEqual(try store.reconcile([screenshot]),0)
        let changed=AssetRow(id:"asset-0",name:"changed.jpg",kind:MediaKind.photo.rawValue,created:0,added:1,bytes:100,revised:2)
        XCTAssertEqual(try store.reconcile([changed]),1)
        XCTAssertEqual(try store.affectedAssets(["asset-0"]).first?.decision,Decision.pending.rawValue)
        try store.reconcileMissing(["asset-0"],hidden:[],fullAccess:false)
        XCTAssertEqual(try store.pending().map(\.id),["asset-0"])
        XCTAssertEqual(try store.history().count,2)
        XCTAssertEqual(try store.assets().count,7000)
    }
    func testRepeatedMissingReconciliationIsNotMeaningfulWork()throws{
        let store=try LibraryDatabase(path:":memory:"),item=sample()
        try store.reconcile([item]);try store.commit(item.id,action:.trash)
        XCTAssertEqual(try store.reconcileMissing([item.id],hidden:[item.id],fullAccess:true),1)
        XCTAssertEqual(try store.reconcileMissing([item.id],hidden:[item.id],fullAccess:true),0)
        XCTAssertEqual(try store.pending().first?.decision,Decision.pending.rawValue)
        XCTAssertEqual(try store.reconcile([item]),1)
        XCTAssertEqual(try store.pending().first?.decision,Decision.pending.rawValue)
    }
}
