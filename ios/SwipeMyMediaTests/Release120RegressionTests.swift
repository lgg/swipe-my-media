import XCTest
import Photos
@testable import SwipeMyMedia

final class Release120RegressionTests:XCTestCase {
    private func row(_ n:Int,revision:Int64=1,bytes:Int64?=nil)->AssetRow{
        AssetRow(id:"asset-\(n)",name:"photo-\(n).jpg",kind:MediaKind.photo.rawValue,created:Int64(n),added:nil,bytes:bytes,revised:revision)
    }

    func testFourDirectionsThresholdAndImmutableCardIdentity(){
        XCTAssertEqual(SwipeRouting.direction(x:-90,y:12),.left)
        XCTAssertEqual(SwipeRouting.direction(x:90,y:12),.right)
        XCTAssertEqual(SwipeRouting.direction(x:12,y:-90),.up)
        XCTAssertEqual(SwipeRouting.direction(x:12,y:90),.down)
        XCTAssertFalse(SwipeRouting.accepted(x:60,y:0,width:320,height:600,sensitivity:.standard))
        XCTAssertTrue(SwipeRouting.accepted(x:80,y:0,width:320,height:600,sensitivity:.standard))
        XCTAssertTrue(SwipeRouting.accepted(x:0,y:-140,width:320,height:600,sensitivity:.standard))
        XCTAssertFalse(SwipeRouting.accepted(x:0,y:-140,width:320,height:600,sensitivity:.strict))
        let session=UUID()
        let card=CardIdentity(id:"a",revision:1,session:session)
        XCTAssertEqual(card,CardIdentity(id:"a",revision:1,session:session))
        XCTAssertNotEqual(card,CardIdentity(id:"b",revision:1,session:session))
        XCTAssertNotEqual(card,CardIdentity(id:"a",revision:2,session:session))
        XCTAssertNotEqual(card,CardIdentity(id:"a",revision:1,session:UUID()))
    }

    func testMediaRequestIdentityDistinguishesAssetsAndActualIndexChanges(){
        var original=row(1)
        original.revised=nil
        let identity=AssetRevisionIdentity(original)
        var metadata=original
        metadata.bytes=1024
        metadata.decision=Decision.kept.rawValue
        XCTAssertEqual(identity,AssetRevisionIdentity(metadata))
        var changed=original;changed.revised=0
        XCTAssertNotEqual(identity,AssetRevisionIdentity(changed))
        changed=original;changed.indexGeneration+=1
        XCTAssertNotEqual(identity,AssetRevisionIdentity(changed))
        changed=original;changed.id="asset-2"
        XCTAssertNotEqual(identity,AssetRevisionIdentity(changed))
    }

    func testAcceptedDecisionsRejectStaleRevisionAndDuplicateKeep()async throws{
        let db=try LibraryDatabase(path:":memory:")
        let a=row(1),b=row(2),c=row(3)
        try db.reconcile([a,b,c])
        let first=try await db.commitAccepted(a,action:.keep,catalog:"session",favoriteCounts:false,skippedInReview:false)
        XCTAssertEqual(first.row.id,a.id)
        XCTAssertEqual(first.row.decision,Decision.kept.rawValue)
        do{_ = try await db.commitAccepted(a,action:.trash,catalog:"session",favoriteCounts:false,skippedInReview:false);XCTFail("Already sorted card accepted")}catch{}
        try db.reconcile([row(2,revision:2)])
        do{_ = try await db.commitAccepted(b,action:.trash,catalog:"session",favoriteCounts:false,skippedInReview:false);XCTFail("Stale revision accepted")}catch{}
        let second=try await db.commitAccepted(c,action:.trash,catalog:"session",favoriteCounts:false,skippedInReview:false)
        XCTAssertEqual(second.row.id,c.id)
        XCTAssertEqual(try db.history().count,2)
        let history=try XCTUnwrap(second.history?.id)
        let undo=try await db.undoAccepted(history)
        XCTAssertEqual(undo.row.id,c.id)
        XCTAssertEqual(undo.row.decision,Decision.unsorted.rawValue)
        XCTAssertTrue(try XCTUnwrap(undo.history).undone)
        XCTAssertEqual(try db.assets().first{$0.id==a.id}?.decision,Decision.kept.rawValue)
    }

    func testSizeRevisionCachePersistsAndRemovedRowsCannotBeResurrected()async throws{
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
        defer{try? FileManager.default.removeItem(at:url)}
        let a=row(1),b=row(2),c=row(3)
        do{
            let db=try LibraryDatabase(path:url.path)
            try db.reconcile([a,b,c]);try db.commit(a.id,action:.trash)
            let sizes=[ResolvedAssetSize(id:a.id,revision:1,bytes:0),ResolvedAssetSize(id:b.id,revision:1,bytes:512)]
            let accepted=try await db.persistSizes(sizes)
            XCTAssertEqual(Set(accepted.map(\.id)),Set([a.id,b.id]))
            try db.saveIndexCheckpoint(Data([1,2,3]),scope:3)
        }
        let db=try LibraryDatabase(path:url.path)
        XCTAssertEqual(try db.indexCheckpoint(scope:3),Data([1,2,3]))
        XCTAssertNil(try db.indexCheckpoint(scope:4))
        try db.reconcile([a,b,c])
        XCTAssertEqual(try db.pending().first?.bytes,0)
        XCTAssertEqual(try db.assets().first{$0.id==b.id}?.bytes,512)
        XCTAssertNil(try db.assets().first{$0.id==c.id}?.bytes)
        try db.reconcile([row(2,revision:2)])
        try db.reconcileMissing([c.id],hidden:[],fullAccess:false)
        let stale=try await db.persistSizes([ResolvedAssetSize(id:b.id,revision:1,bytes:1),ResolvedAssetSize(id:c.id,revision:1,bytes:1)])
        XCTAssertTrue(stale.isEmpty)
        XCTAssertNil(try db.assets().first{$0.id==b.id}?.bytes)
        XCTAssertFalse(try db.assets().contains{$0.id==c.id})
        XCTAssertEqual(try db.pending().first?.id,a.id)
        try db.invalidateIndexCheckpoint()
        XCTAssertNil(try db.indexCheckpoint(scope:3))
    }

    func testOrderedPersistentHistoryIncludesSameCountChangesAndRestoration(){
        var delta=PersistentIndexDelta()
        delta.record(inserted:["new"],updated:["edited"],deleted:["removed","restored"])
        delta.record(inserted:["restored"],updated:["edited"],deleted:[])
        XCTAssertEqual(delta.affected,Set(["new","edited","removed","restored"]))
        XCTAssertEqual(delta.deleted,Set(["removed"]))
        delta.record(inserted:[],updated:[],deleted:["restored"])
        XCTAssertEqual(delta.deleted,Set(["removed","restored"]))
    }

    func testSelectedFourOfTenResetAndStaleConfirmationIsAtomic()throws{
        let db=try LibraryDatabase(path:":memory:")
        let rows=(0..<10).map{row($0)}
        try db.reconcile(rows)
        for item in rows{try db.commit(item.id,action:.keep)}
        let chosen=Array(rows.prefix(4)),ids=Set(chosen.map(\.id))
        let revisions=Dictionary(uniqueKeysWithValues:chosen.map{($0.id,$0.revised)})
        try db.reconcile([row(2,revision:2)])
        XCTAssertThrowsError(try db.resetSorting(ids,onlySorted:true,revisions:revisions))
        XCTAssertTrue(try db.assets().allSatisfy{$0.decision==Decision.kept.rawValue})
        let fresh=Dictionary(uniqueKeysWithValues:try db.affectedAssets(ids).map{($0.id,$0.revised)})
        XCTAssertEqual(try db.resetSorting(ids,onlySorted:true,revisions:fresh),4)
        XCTAssertEqual(Set(try db.assets().filter{$0.decision==Decision.unsorted.rawValue}.map(\.id)),ids)
        XCTAssertEqual(try db.assets().filter{$0.decision==Decision.kept.rawValue}.count,6)
    }

    func testQueueOptOutOnlyCountsSuccessfulReturnsAndHiddenSelection()throws{
        let a=row(1),b=row(2)
        var selected=ReviewSelection.toggle(a.id,in:[])
        selected=ReviewSelection.toggle(b.id,in:selected)
        XCTAssertEqual(selected,[a.id,b.id])
        XCTAssertEqual(ReviewSelection.valid(selected,in:[b]),[b.id])
        XCTAssertEqual(ReviewSelection.toggle(a.id,in:selected),[b.id])
        let db=try LibraryDatabase(path:":memory:")
        try db.reconcile([a,b])
        try db.commit(a.id,action:.trash);try db.commit(b.id,action:.trash)
        let revisions=Dictionary(uniqueKeysWithValues:[a,b].map{($0.id,$0.revised)})
        let presence=[a.id:true,b.id:true]
        try db.reconcileMissing([b.id],hidden:[b.id],fullAccess:true)
        XCTAssertThrowsError(try db.returnQueued(selected,revisions:revisions,presence:presence))
        XCTAssertEqual(Set(try db.pending().map(\.id)),selected)
        XCTAssertEqual(try db.returnQueued([a.id],revisions:revisions,presence:presence),1)
        XCTAssertEqual(Set(try db.pending().map(\.id)),[b.id])
        XCTAssertThrowsError(try db.returnQueued([a.id],revisions:revisions,presence:presence))
    }

    func testVisibleSizePrioritiesStayBoundedAndDoNotDuplicate(){
        var priorities=SizePriorityQueue(limit:3)
        for id in ["one","two","three","two","four"]{priorities.prioritize(id)}
        XCTAssertEqual(priorities.ids,["four","two","three"])
        XCTAssertEqual(priorities.take(2),["four","two"])
        XCTAssertEqual(priorities.take(8),["three"])
        XCTAssertTrue(priorities.ids.isEmpty)
    }

    func testSizeBatchUsesLatestRowsAndReservesBacklogWithoutDroppingPriority(){
        var assets=(0..<14).map{row($0)}
        assets[1].revised=nil // An attempted nil revision still occupies a dictionary key.
        assets[2].present=false
        assets[3].confirmedTrash=true
        assets[4].bytes=42
        assets[5].bytes=42
        let rows=Dictionary(uniqueKeysWithValues:assets.map{($0.id,$0)})
        let ids=assets.map(\.id)
        var attempts=[String:Int64?]()
        attempts.updateValue(nil,forKey:ids[1])
        var priorities=SizePriorityQueue()
        for id in [ids[8],ids[7],ids[6],ids[5],ids[4],ids[3],ids[2],ids[1],ids[0],"deleted"]{priorities.prioritize(id)}
        var cursor=0
        let availability=[ids[4]:true]
        let first=SizeBatchPlanner.choose(currentID:ids[0],rowsByID:rows,attempts:attempts,
            checkAvailability:true,availability:availability,backlog:ids,cursor:&cursor,priorities:&priorities)
        XCTAssertEqual(first.map(\.id),[ids[0],ids[5],ids[6],ids[7],ids[8],ids[9]])
        XCTAssertEqual(first.count,SizeBatchPlanner.batchLimit)
        for asset in first{attempts.updateValue(asset.revised,forKey:asset.id)}
        // A newly visible asset goes first, but the backlog continues advancing.
        priorities.prioritize(ids[13])
        let second=SizeBatchPlanner.choose(currentID:ids[0],rowsByID:rows,attempts:attempts,
            checkAvailability:false,availability:availability,backlog:ids,cursor:&cursor,priorities:&priorities)
        XCTAssertEqual(second.map(\.id),[ids[13],ids[10],ids[11],ids[12]])
        XCTAssertTrue(priorities.ids.isEmpty)
        XCTAssertEqual(cursor,ids.count)
        XCTAssertTrue(SizeBatchPlanner.choose(currentID:nil,rowsByID:rows,attempts:attempts,
            checkAvailability:false,availability:availability,backlog:ids,cursor:&cursor,priorities:&priorities).isEmpty)
        // Explicit retry can revisit an attempted asset even after the backlog cursor passed it.
        attempts.removeValue(forKey:ids[1]);priorities.prioritize(ids[1])
        XCTAssertEqual(SizeBatchPlanner.choose(currentID:nil,rowsByID:rows,attempts:attempts,
            checkAvailability:false,availability:availability,backlog:ids,cursor:&cursor,priorities:&priorities).map(\.id),[ids[1]])
    }

    func testSizeBatchRetainsOverflowingPriorityAndFillsCapacityAfterBacklog(){
        let assets=(0..<9).map{row($0,bytes:$0==8 ? nil:42)}
        let rows=Dictionary(uniqueKeysWithValues:assets.map{($0.id,$0)}),ids=assets.map(\.id)
        var priorities=SizePriorityQueue(),cursor=0
        var attempts=[String:Int64?]()
        for id in ids[1...7].reversed(){priorities.prioritize(id)}
        let first=SizeBatchPlanner.choose(currentID:ids[0],rowsByID:rows,attempts:attempts,
            checkAvailability:true,availability:[:],backlog:[ids[8]],cursor:&cursor,priorities:&priorities)
        XCTAssertEqual(first.map(\.id),[ids[0],ids[1],ids[2],ids[3],ids[4],ids[8]])
        XCTAssertEqual(priorities.ids,[ids[5],ids[6],ids[7]])
        for asset in first{attempts.updateValue(asset.revised,forKey:asset.id)}
        let second=SizeBatchPlanner.choose(currentID:ids[0],rowsByID:rows,attempts:attempts,
            checkAvailability:true,availability:[:],backlog:[ids[8]],cursor:&cursor,priorities:&priorities)
        XCTAssertEqual(second.map(\.id),[ids[5],ids[6],ids[7]])
        XCTAssertTrue(priorities.ids.isEmpty)
    }

    func testPersistentChangeInvalidatesSizeWithoutARevision()async throws{
        let db=try LibraryDatabase(path:":memory:")
        var unversioned=row(1);unversioned.revised=nil
        try db.reconcile([unversioned])
        _=try await db.persistSizes([ResolvedAssetSize(id:unversioned.id,revision:nil,bytes:500)])
        try db.commit(unversioned.id,action:.keep)
        try db.reconcile([unversioned],invalidateUnversioned:[unversioned.id])
        let result=try XCTUnwrap(db.assets().first)
        XCTAssertNil(result.bytes)
        XCTAssertEqual(result.decision,Decision.kept.rawValue)
        XCTAssertNotEqual(result.indexGeneration,unversioned.indexGeneration)
        let stale=try await db.persistSizes([ResolvedAssetSize(id:result.id,revision:nil,bytes:123,indexGeneration:unversioned.indexGeneration)])
        XCTAssertTrue(stale.isEmpty)
        let valid=try await db.persistSizes([ResolvedAssetSize(id:result.id,revision:nil,bytes:456,indexGeneration:result.indexGeneration)])
        XCTAssertEqual(valid.count,1)
        XCTAssertEqual(try db.assets().first?.bytes,456)
    }

    func testSessionPreparationUsesLiveDecisionsAndCapturedMembership()async throws{
        let db=try LibraryDatabase(path:":memory:")
        let items=(0..<8).map{row($0)}
        try db.reconcile(items)
        let visible=items.map{$0.media(sync:false)}
        let catalog=Catalog(id:"all/top/10",titleKey:"top",assets:Array(visible.prefix(4)),number:10)
        let initial=try await db.prepareSession(catalog,visible:visible,eligibility:Eligibility(),scope:.all,syncFavorites:false,order:.oldest,shuffle:false,seed:1)
        XCTAssertEqual(initial.queueIDs,items.prefix(4).map(\.id))
        try db.commit(items[0].id,action:.keep,catalog:catalog.id)
        try db.commit(items[1].id,action:.skip,catalog:catalog.id)
        try db.reconcileMissing([items[2].id],hidden:[],fullAccess:true)
        let changingCatalog=Catalog(id:catalog.id,titleKey:"top",assets:Array(visible.suffix(4)),number:10)
        let resumed=try await db.prepareSession(changingCatalog,visible:visible,eligibility:Eligibility(),scope:.all,syncFavorites:false,order:.oldest,shuffle:false,seed:99)
        XCTAssertEqual(resumed.queueIDs,[items[3].id,items[1].id])
        XCTAssertEqual(resumed.skipped,[items[1].id])
        XCTAssertEqual(Set(resumed.catalog.assets.map(\.id)),[items[0].id,items[1].id,items[3].id])
        let incomplete=try await db.recordCatalogCompletion(catalog.id,members:Set(resumed.catalog.assets.map(\.id)))
        XCTAssertNil(incomplete)
        try db.commit(items[1].id,action:.keep,catalog:catalog.id)
        try db.commit(items[3].id,action:.keep,catalog:catalog.id)
        let complete=try await db.recordCatalogCompletion(catalog.id,members:Set(resumed.catalog.assets.map(\.id)))
        XCTAssertEqual(complete,1)
        let repeated=try await db.recordCatalogCompletion(catalog.id,members:Set(resumed.catalog.assets.map(\.id)))
        XCTAssertEqual(repeated,1)
    }

    func testPersistedBatchSizeSwitchPreservesSlotsAndDecisions()throws{
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
        defer{try? FileManager.default.removeItem(at:url)}
        let items=(0..<73).map{row($0)}
        let original:[[String]]
        do{
            let db=try LibraryDatabase(path:url.path)
            try db.reconcile(items)
            original=try db.ensureBatches(namespace:"all:batch:50",visible:items.map{$0.media(sync:false)},size:50)
            XCTAssertEqual(original.map(\.count),[50,23])
            try db.commit(items[5].id,action:.keep);try db.commit(items[25].id,action:.trash)
            let current=try db.assets().map{$0.media(sync:false)}
            let smaller=try db.ensureBatches(namespace:"all:batch:20",visible:current,size:20)
            XCTAssertEqual(smaller.map(\.count),[20,20,20,13])
        }
        let db=try LibraryDatabase(path:url.path)
        let current=try db.assets().map{$0.media(sync:false)}
        XCTAssertEqual(try db.ensureBatches(namespace:"all:batch:50",visible:current,size:50),original)
        XCTAssertEqual(try db.assets().first{$0.id==items[5].id}?.decision,Decision.kept.rawValue)
        XCTAssertEqual(try db.pending().map(\.id),[items[25].id])
    }

    func testSessionProgressIgnoresMissingButNotUnsortedMembers()async throws{
        let ids=["present","removed","unsorted"]
        let first=MediaRules.sessionProgress(ids,decisions:["present":.kept,"unsorted":.unsorted])
        XCTAssertEqual(first.total,2);XCTAssertEqual(first.processed,1);XCTAssertFalse(first.complete)
        let final=MediaRules.sessionProgress(ids,decisions:["present":.kept])
        XCTAssertEqual(final.total,1);XCTAssertTrue(final.complete)
        XCTAssertFalse(MediaRules.sessionProgress(ids,decisions:[:]).complete)
        let db=try LibraryDatabase(path:":memory:")
        let empty=try await db.recordCatalogCompletion("empty",members:["removed"])
        XCTAssertNil(empty)
    }

    func testNativeTrashPreparationRejectsStaleGroupBeforeJournaling()throws{
        let db=try LibraryDatabase(path:":memory:")
        let a=row(1),b=row(2)
        try db.reconcile([a,b])
        try db.commit(a.id,action:.trash);try db.commit(b.id,action:.trash)
        let targets=try db.pending()
        let journal=targets.map{OperationRow(id:UUID().uuidString,assetId:$0.id,kind:"trash",expected:"true",prior:"false",created:1)}
        try db.reconcile([row(2,revision:2)])
        XCTAssertThrowsError(try db.prepareTrashGroup(journal,targets:targets))
        // No partially prepared native operation may survive a stale member.
        XCTAssertEqual(try db.interruptUnconfirmed(),0)
        XCTAssertEqual(try db.pending().count,2)
        try db.prepareTrashGroup(journal,targets:db.pending())
        XCTAssertEqual(try db.interruptUnconfirmed(),2)
    }

    func testIndependentReviewPreferencesAndLegacyMigration()throws{
        var preferences=Preferences();preferences.grid=false
        preferences.queueMode = .list;preferences.sortedMode = .grid
        let restored=try PreferenceStore.decode(JSONEncoder().encode(preferences))
        XCTAssertFalse(restored.grid)
        XCTAssertEqual(restored.queueMode,.list);XCTAssertEqual(restored.sortedMode,.grid)
        var legacy=try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(preferences)) as? [String:Any])
        legacy.removeValue(forKey:"queueMode");legacy.removeValue(forKey:"sortedMode")
        let migrated=try PreferenceStore.decode(JSONSerialization.data(withJSONObject:legacy))
        XCTAssertEqual(migrated.queueMode,.detailed);XCTAssertEqual(migrated.sortedMode,.detailed)
        XCTAssertFalse(migrated.grid)
    }

    func testContextStackPreservesRootAndAvoidsDuplicateOrCircularPush(){
        var path=[AppRoute]()
        for route in [AppRoute.section(.settings),.setup,.section(.statistics),.section(.deletionQueue)]{
            path=ContextNavigation.pushing(route,onto:path,root:.guide)
        }
        XCTAssertEqual(path.count,4)
        XCTAssertEqual(ContextNavigation.pushing(.section(.deletionQueue),onto:path,root:.guide),path)
        XCTAssertEqual(ContextNavigation.pushing(.section(.settings),onto:path,root:.guide),[.section(.settings)])
        XCTAssertEqual(ContextNavigation.pushing(.section(.guide),onto:path,root:.guide),[])
        path.removeLast()
        XCTAssertEqual(path.last,.section(.statistics))
    }
    func testResourceSelectionUsesCurrentPhotoVideoAndLivePhotoWithoutDoubleCount(){
        XCTAssertEqual(ResourceSizePolicy.selectedIndices([.photo,.fullSizePhoto,.alternatePhoto,.adjustmentData],video:false,live:false),[1])
        XCTAssertEqual(ResourceSizePolicy.selectedIndices([.video,.fullSizeVideo,.adjustmentData],video:true,live:false),[1])
        XCTAssertEqual(ResourceSizePolicy.selectedIndices([.photo,.pairedVideo,.fullSizePhoto,.fullSizePairedVideo],video:false,live:true),[2,3])
        XCTAssertEqual(ResourceSizePolicy.selectedIndices([.photo],video:false,live:true),[])
        XCTAssertEqual(ResourceSizePolicy.selectedIndices([.photo,.alternatePhoto],video:false,live:false),[0])
    }

    func testStreamedByteCountAndCancellationCompletesOnlyOnce()async throws{
        let read=PhotoLibrary.ResourceRead()
        let result=try await withCheckedThrowingContinuation{ (continuation:CheckedContinuation<PhotoLibrary.ResourceRead.ResultValue,Error>) in
            XCTAssertTrue(read.start(continuation))
            read.receive(Data([1,2]),hash:false);read.receive(Data([3,4,5]),hash:false)
            read.complete(nil,hash:false);read.complete(nil,hash:false)
        }
        XCTAssertEqual(result.bytes,5)
        let canceled=PhotoLibrary.ResourceRead();canceled.cancel()
        do{
            _ = try await withCheckedThrowingContinuation{ (continuation:CheckedContinuation<PhotoLibrary.ResourceRead.ResultValue,Error>) in
                XCTAssertFalse(canceled.start(continuation))
            }
            XCTFail("Canceled read returned bytes")
        }catch is CancellationError{}
    }

    func testTopSnapshotHistoryDoesNotBlockNextLargestSession(){
        let media=(0..<12).map{index in Media(id:"a\(index)",created:Int64(index),bytes:Int64(index+100),kind:.photo,decision:index<3 ? .kept:.unsorted,favorite:false)}
        let catalog=Catalog(id:"all/top/10",titleKey:"top",assets:Array(media.suffix(9)),number:10)
        let partial=Catalogs.withTopSnapshots([catalog],assets:media,snapshots:[catalog.id:["a0","a1","a4"]])
        XCTAssertEqual(partial.map(\.id),[catalog.id]);XCTAssertEqual(partial.first?.assets.map(\.id),["a0","a1","a4"])
        let complete=Catalogs.withTopSnapshots([catalog],assets:media,snapshots:[catalog.id:["a0","a1","a2"]])
        XCTAssertEqual(complete.map(\.id),[catalog.id,catalog.id+"/previous"])
        XCTAssertEqual(complete.last?.complete,true)
    }
}
