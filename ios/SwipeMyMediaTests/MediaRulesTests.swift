import XCTest
@testable import SwipeMyMedia

final class MediaRulesTests: XCTestCase {
    func testIndividualReturnPreferenceMigration() throws {
        var saved=Preferences()
        saved.filename=true
        var json=try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(saved)) as? [String:Any])
        json.removeValue(forKey:"confirmIndividualReturns")
        let restored=try PreferenceStore.decode(JSONSerialization.data(withJSONObject:json))
        XCTAssertTrue(restored.confirmIndividualReturns)
        XCTAssertTrue(restored.filename)
        saved.confirmIndividualReturns=false
        XCTAssertFalse(try PreferenceStore.decode(JSONEncoder().encode(saved)).confirmIndividualReturns)
    }
    func testAchievementThresholds(){
        XCTAssertTrue(AchievementRules.earned(sorted:99,trashBytes:99_999_999,catalogs:0,cycles:0).isEmpty)
        XCTAssertEqual(AchievementRules.earned(sorted:100,trashBytes:100_000_000,catalogs:1,cycles:1),Set(["sorted:100","volume:100000000","catalog:1","completion:1"]))
        XCTAssertTrue(AchievementRules.earned(sorted:100,trashBytes:100_000_000,catalogs:1,cycles:2).contains("completion:2"))
    }
    func testAchievementsPersistOnLowerCounters(){
        let name="achievements-test-"+UUID().uuidString
        let defaults=UserDefaults(suiteName:name)!
        defer{defaults.removePersistentDomain(forName:name)}
        let store=AchievementStore(defaults:defaults)
        XCTAssertEqual(store.update(["sorted:100"]),Set(["sorted:100"]))
        XCTAssertTrue(store.update([]).isEmpty)
        XCTAssertEqual(store.unlocked,Set(["sorted:100"]))
    }
    struct Fixture: Decodable { let assets: [Media]; let orders: [String:[String]] }
    func fixture() throws -> Fixture {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "catalog-contract", withExtension: "json"))
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }
    func testOrderingAndSizeBands() throws {
        let f = try fixture()
        for order in [AssetOrder.oldest, .newest, .largest, .smallest] {
            XCTAssertEqual(MediaRules.ordered(f.assets, order).map(\.id), f.orders[order.rawValue])
        }
        XCTAssertEqual(MediaRules.sizeBand(1_000_000_000), "gb")
        XCTAssertEqual(MediaRules.sizeBand(999_999_999), "100mb")
        XCTAssertEqual(MediaRules.sizeBand(10_000_000), "10mb")
        XCTAssertEqual(MediaRules.sizeBand(9_999_999), "small")
        XCTAssertEqual(MediaRules.sizeBand(nil), "unknown")
    }
    func testIndependentEligibility() throws {
        let assets = try fixture().assets
        XCTAssertEqual(MediaRules.eligible(assets, Eligibility(videos: false)).map(\.id), ["a","b","e"])
        XCTAssertEqual(MediaRules.eligible(assets, Eligibility(screenshots: false)).map(\.id), ["a","b","c","d"])
        XCTAssertEqual(MediaRules.eligible(assets, Eligibility(recordings: false)).map(\.id), ["a","b","c","e"])
        XCTAssertEqual(MediaRules.eligible(assets, Eligibility(), .videos).map(\.id), ["c","d"])
    }
    func testBatchAndSkipStability() throws {
        let existing = MediaRules.extendBatches([], ["a","b","c"], size: 2)
        XCTAssertEqual(MediaRules.extendBatches(existing, ["d","e","a"], size: 2), [["a","b"],["c","d"],["e"]])
        var current = Dictionary(uniqueKeysWithValues: try fixture().assets.map { ($0.id, $0) })
        XCTAssertEqual(MediaRules.queue(["a","b","c"], skipped: ["a","b"], current: current), ["c","a","b"])
        current["a"]?.decision = .kept
        XCTAssertEqual(MediaRules.queue(["a","b","c"], skipped: ["a","b"], current: current), ["c","b"])
        XCTAssertEqual(MediaRules.skip(["a","b"], "a"), ["b","a"])
    }
    func testLargestAndCompletion() throws {
        var assets = try fixture().assets
        XCTAssertEqual(MediaRules.largestRemaining(assets, 2).map(\.id), ["d","e"])
        assets = assets.map { m in var item = m; item.decision = .kept; return item }
        XCTAssertTrue(MediaRules.progress(assets, globalPending: 0, scanComplete: true, adequateAccess: true).complete)
        XCTAssertFalse(MediaRules.progress(assets, globalPending: 1, scanComplete: true, adequateAccess: true).complete)
        XCTAssertFalse(MediaRules.progress(assets, globalPending: 0, scanComplete: false, adequateAccess: true).complete)
        XCTAssertFalse(MediaRules.progress(assets, globalPending: 0, scanComplete: true, adequateAccess: false).complete)
        XCTAssertFalse(MediaRules.progress([], globalPending: 0, scanComplete: true, adequateAccess: true).complete)
    }
    func testNotificationBoundary() {
        XCTAssertTrue(MediaRules.thresholdAlert(unsorted: 101, threshold: 100, adequateAccess: true, scanComplete: true, enabled: true, period: "today", previousPeriod: nil))
        XCTAssertFalse(MediaRules.thresholdAlert(unsorted: 100, threshold: 100, adequateAccess: true, scanComplete: true, enabled: true, period: "today", previousPeriod: nil))
        XCTAssertFalse(MediaRules.thresholdAlert(unsorted: 101, threshold: 100, adequateAccess: true, scanComplete: true, enabled: true, period: "today", previousPeriod: "today"))
    }
    func testLargeLibraryOrderingPreservesIdentity() {
        let count = 100_000
        var records: [Media] = []
        records.reserveCapacity(count)
        for index in 0..<count {
            let id = String(index)
            let created = Int64(count - index)
            let bytes: Int64? = index.isMultiple(of: 100) ? nil : Int64(index)
            let item = Media(id: id, created: created, bytes: bytes, kind: MediaKind.photo)
            records.append(item)
        }
        let sorted: [Media] = MediaRules.ordered(records, AssetOrder.smallest)
        let ids: [String] = sorted.map { item in item.id }
        let uniqueIDs: Set<String> = Set(ids)
        XCTAssertEqual(uniqueIDs.count, count)
        XCTAssertTrue(sorted.suffix(1000).allSatisfy { item in item.bytes == nil })
    }
    func testSeriesEligibilityTimeWindowAndMediaKinds() {
        func item(_ id: String, _ date: Int64?, _ kind: MediaKind = .photo) -> Candidate {
            Candidate(id: id, bytes: nil, kind: kind, created: date,
                      added: nil, favorite: false, albumMemberships: 0)
        }
        let records = [
            item("b", 15_000, .screenshot), item("a", 0), item("c", 30_001),
            item("d", 30_002, .video), item("e", nil), item("f", 60_000),
            item("g", 60_000), item("h", Int64.min), item("i", Int64.max)
        ]
        XCTAssertEqual(AnalysisRules.eligibleSeriesCandidates(records).map { $0.id },
                       ["a", "b", "f", "g"])
        XCTAssertTrue(AnalysisRules.eligibleSeriesCandidates([]).isEmpty)
        XCTAssertTrue(AnalysisRules.eligibleSeriesCandidates([item("only", 0)]).isEmpty)
    }
    func testDuelSkipPreservesPriorWinnerAndReviewSelection(){
        let ids=["a","b","c","d"]
        let first=DuelState.start(ids).choose(ids,.left)
        let skip=first.choose(ids,.skip)
        XCTAssertEqual(skip.step.champion,"a")
        XCTAssertEqual(skip.step.untouched,Set(["c"]))
        let review=skip.choose(ids,.right)
        XCTAssertEqual(review.winners,Set(["d"]))
        XCTAssertEqual(review.selected,Set(["a","b"]))
        XCTAssertEqual(review.reverse(),skip)
        let pair=["a","b"]
        let skipped=DuelState.start(pair).choose(pair,.skip)
        XCTAssertTrue(skipped.winners.isEmpty)
        XCTAssertTrue(skipped.selected.isEmpty)
    }

    func testSessionProgressAfterSortSkipUndoAndArrival(){
        let ids=["a","b","c","a"]
        var decisions:[String:Decision]=["a":.kept,"b":.unsorted,"c":.unsorted]
        XCTAssertEqual(MediaRules.sessionProgress(ids,decisions:decisions).processed,1)
        decisions["new"] = .kept
        XCTAssertEqual(MediaRules.sessionProgress(MediaRules.skip(ids,"b"),decisions:decisions).total,3)
        decisions["b"] = .pending
        XCTAssertEqual(MediaRules.sessionProgress(ids,decisions:decisions).processed,2)
        decisions["b"] = .unsorted
        XCTAssertEqual(MediaRules.sessionProgress(ids,decisions:decisions).processed,1)
        decisions.removeValue(forKey:"a")
        XCTAssertEqual(MediaRules.sessionProgress(ids,decisions:decisions).processed,0)
        let defaults=Preferences()
        XCTAssertTrue(defaults.progress && defaults.creationDate && defaults.fileSize && defaults.availability)
        XCTAssertFalse(defaults.filename || defaults.actionButtons || defaults.quickAlbums)
    }
    func testIncrementalRefreshCoalescesOnlyAffectedIdentifiersAndRetries(){
        var plan=MediaRefreshPlan()
        XCTAssertEqual(plan.take(),.full)
        XCTAssertNil(plan.take())
        plan.record(["screenshot"])
        for _ in 0..<100{plan.record(["screenshot"])}
        XCTAssertEqual(plan.take(),.changes(["screenshot"]))
        plan.record(["changed","removed"])
        plan.retry(.changes(["screenshot"]))
        XCTAssertEqual(plan.take(),.changes(["screenshot","changed","removed"]))
        XCTAssertFalse(plan.pending)
        plan.record(["later"])
        plan.requireFull()
        XCTAssertEqual(plan.take(),.full)
        plan.record(["duringFull"])
        XCTAssertEqual(plan.take(),.changes(["duringFull"]))
        plan.retry(.full)
        XCTAssertEqual(plan.take(),.full)
    }
    func testChainedSeriesAndExtremeDates(){
        let records=(0..<7000).map{Candidate(id:String($0),bytes:10,kind:.photo,created:Int64($0)*10_000,added:nil,favorite:false,albumMemberships:0)}
        let hashes=Dictionary(uniqueKeysWithValues:records.map{($0.id,UInt64(0))})
        XCTAssertEqual(AnalysisRules.series(records,hashes:hashes).first?.count,7000)
        let extremes=[Candidate(id:"min",bytes:1,kind:.photo,created:Int64.min,added:nil,favorite:false,albumMemberships:0),Candidate(id:"max",bytes:1,kind:.photo,created:Int64.max,added:nil,favorite:false,albumMemberships:0)]
        XCTAssertTrue(AnalysisRules.series(extremes,hashes:["min":0,"max":0]).isEmpty)
    }
    func testNavigationAndActionLabelMigration()throws{
        var original=Preferences()
        original.theme = .amoled;original.notificationMinute=555;original.sections=[.home,.guide,.settings]
        let bytes=try JSONEncoder().encode(original)
        var object=try XCTUnwrap(try JSONSerialization.jsonObject(with:bytes) as? [String:Any])
        object.removeValue(forKey:"swipeActionLabels")
        var decoded=try PreferenceStore.decode(JSONSerialization.data(withJSONObject:object))
        XCTAssertTrue(decoded.swipeActionLabels)
        XCTAssertEqual(decoded.theme,.amoled);XCTAssertEqual(decoded.notificationMinute,555)
        decoded.moveSection(.settings,to:.home)
        XCTAssertEqual(decoded.sections,[.settings,.home,.guide])
        decoded.setSection(.home,enabled:false);XCTAssertTrue(decoded.sections.contains(.home))
        decoded.setSection(.guide,enabled:false);decoded.setSection(.guide,enabled:true)
        XCTAssertEqual(decoded.sections,[.settings,.home,.guide])
        decoded.swipeActionLabels=false
        XCTAssertFalse(try PreferenceStore.decode(JSONEncoder().encode(decoded)).swipeActionLabels)
    }

    func testDefaultNavigationAndDragInsertion() throws{
        let defaults:[Section]=[.home,.deletionQueue,.statistics,.settings]
        XCTAssertEqual(Preferences().sections,defaults)
        XCTAssertEqual(NavigationOrder.slot(offset:29,stride:60,count:4),0)
        XCTAssertEqual(NavigationOrder.slot(offset:31,stride:60,count:4),1)
        XCTAssertEqual(NavigationOrder.slot(offset:400,stride:60,count:4),3)
        XCTAssertEqual(NavigationOrder.slot(offset:-100,stride:60,count:4),0)
        let moved=NavigationOrder.moving(defaults,.home,to:3)
        XCTAssertEqual(moved,[.deletionQueue,.statistics,.settings,.home])
        XCTAssertEqual(NavigationOrder.moving(moved,.home,to:0),defaults)
        XCTAssertEqual(NavigationOrder.moving(moved,.history,to:0),moved)
        XCTAssertEqual(Set(moved),Set(defaults))
        var p=Preferences();p.sections=moved
        XCTAssertEqual(try PreferenceStore.decode(JSONEncoder().encode(p)).sections,moved)
        p.reset(.navigation);XCTAssertEqual(p.sections,defaults)
    }

    func testCompletedReorderRejectsCancelledStaleAndInvalidDrops(){
        let original=Preferences().sections
        let moved=NavigationOrder.moving(original,.home,to:3)
        XCTAssertEqual(NavigationOrder.committed(original:original,proposed:moved,current:original,completed:true),moved)
        XCTAssertNil(NavigationOrder.committed(original:original,proposed:moved,current:original,completed:false))
        XCTAssertNil(NavigationOrder.committed(original:original,proposed:moved,current:Array(original.reversed()),completed:true))
        XCTAssertNil(NavigationOrder.committed(original:original,proposed:original,current:original,completed:true))
        XCTAssertNil(NavigationOrder.committed(original:original,proposed:moved+[.home],current:original,completed:true))
        XCTAssertEqual(NavigationOrder.targetSlot(offset:31,stride:60,count:4,current:0),0)
        XCTAssertEqual(NavigationOrder.targetSlot(offset:35,stride:60,count:4,current:0),1)
        XCTAssertEqual(NavigationOrder.targetSlot(offset:29,stride:60,count:4,current:1),1)
        XCTAssertEqual(NavigationOrder.targetSlot(offset:25,stride:60,count:4,current:1),0)
        XCTAssertEqual(NavigationOrder.targetSlot(offset:300,stride:60,count:4,current:0),3)
        XCTAssertEqual(NavigationOrder.targetSlot(offset:-40,stride:60,count:4,current:3),0)
    }
    func testScreenshotArrivalMaintainsUniqueCatalogKeys() throws{
        let initial=try fixture().assets
        let shot=Media(id:"new-shot",created:1735164000000,bytes:1024,kind:.screenshot)
        let next=initial+[shot]
        for mode in CatalogMode.allCases{
            let before=Catalogs.build(namespace:"test",assets:initial,mode:mode,batches:MediaRules.extendBatches([],initial.map(\.id),size:2))
            let after=Catalogs.build(namespace:"test",assets:next,mode:mode,batches:MediaRules.extendBatches([],next.map(\.id),size:2))
            XCTAssertEqual(Set(after.map(\.id)).count,after.count)
            XCTAssertTrue(after.contains{catalog in catalog.assets.contains{$0.id==shot.id}})
            XCTAssertTrue(Set(before.map(\.id)).isSubset(of:Set(after.map(\.id))))
            XCTAssertEqual(Catalogs.ordered(after,order:.random).map(\.id),Catalogs.ordered(after,order:.random).map(\.id))
        }
    }
    func testDuplicateWarningConsidersQueuedCopiesAndOnlyAffectedGroups(){
        func candidate(_ id:String)->Candidate{Candidate(id:id,bytes:100,kind:.photo,created:nil,added:nil,favorite:false,albumMemberships:0)}
        let a=DuplicateGroup(digest:"a",items:[candidate("a1"),candidate("a2")])
        let b=DuplicateGroup(digest:"b",items:[candidate("b1"),candidate("b2")])
        XCTAssertTrue(AnalysisRules.losesAllCopies([a,b],selected:["a1"],surviving:["a1"]))
        XCTAssertFalse(AnalysisRules.losesAllCopies([a,b],selected:["a1"],surviving:["a1","a2"]))
        XCTAssertFalse(AnalysisRules.losesAllCopies([a,b],selected:[],surviving:[]))
    }
}
