import XCTest
@testable import SwipeMyMedia

final class MediaRulesTests: XCTestCase {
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
}
