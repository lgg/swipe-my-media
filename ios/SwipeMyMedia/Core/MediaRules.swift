import Foundation

enum MediaKind: String, Codable, CaseIterable {
    case photo = "PHOTO", video = "VIDEO", screenshot = "SCREENSHOT", screenRecording = "SCREEN_RECORDING"
}
enum Decision: String, Codable { case unsorted, kept, album, pending }
enum SortAction: String, Codable, CaseIterable { case keep, album, skip, trash, favorite, none }
enum Direction: String, Codable, CaseIterable { case up, down, left, right }
enum Scope: String, Codable, CaseIterable { case all, screenshots, screenRecordings, videos }
enum AssetOrder: String, Codable, CaseIterable { case oldest, newest, largest, smallest, random }
enum CatalogMode: String, Codable, CaseIterable { case month, size, batch, all }

struct Media: Codable, Equatable, Identifiable {
    let id: String
    let created: Int64?
    let bytes: Int64?
    let kind: MediaKind
    var decision: Decision = .unsorted
    var favorite: Bool = false
    var video: Bool { kind == .video || kind == .screenRecording }
    enum CodingKeys: String, CodingKey { case id, created, bytes, kind, decision, favorite }
    init(id: String, created: Int64?, bytes: Int64?, kind: MediaKind, decision: Decision = .unsorted, favorite: Bool = false) {
        self.id = id; self.created = created; self.bytes = bytes; self.kind = kind
        self.decision = decision; self.favorite = favorite
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        created = try c.decodeIfPresent(Int64.self, forKey: .created)
        bytes = try c.decodeIfPresent(Int64.self, forKey: .bytes)
        kind = try c.decode(MediaKind.self, forKey: .kind)
        decision = try c.decodeIfPresent(Decision.self, forKey: .decision) ?? .unsorted
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
    }
}

struct Eligibility: Codable, Equatable {
    var videos = true
    var screenshots = true
    var recordings = true
    func permits(_ media: Media) -> Bool {
        (!media.video || videos) &&
        (media.kind != .screenshot || screenshots) &&
        (media.kind != .screenRecording || recordings)
    }
}

enum MediaRules {
    static let defaultBindings: [Direction: SortAction] = [.up: .album, .down: .trash, .left: .skip, .right: .keep]

    static func eligible(_ media: [Media], _ eligibility: Eligibility, _ scope: Scope = .all) -> [Media] {
        media.filter {
            guard eligibility.permits($0) else { return false }
            switch scope {
            case .all: return true
            case .screenshots: return $0.kind == .screenshot
            case .screenRecordings: return $0.kind == .screenRecording
            case .videos: return $0.video
            }
        }
    }

    private struct Generator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }
    static func ordered(_ media: [Media], _ order: AssetOrder, seed: UInt64 = 0) -> [Media] {
        if order == .random {
            var generator = Generator(state: seed)
            return media.sorted { $0.id < $1.id }.shuffled(using: &generator)
        }
        let date = order == .oldest || order == .newest
        let ascending = order == .oldest || order == .smallest
        return media.sorted { a, b in
            switch (date ? a.created : a.bytes, date ? b.created : b.bytes) {
            case (nil, nil): return a.id < b.id
            case (nil, _): return false
            case (_, nil): return true
            case let (x?, y?): return x == y ? a.id < b.id : (ascending ? x < y : x > y)
            }
        }
    }

    static func sizeBand(_ bytes: Int64?) -> String {
        guard let bytes, bytes >= 0 else { return "unknown" }
        switch bytes {
        case 1_000_000_000...: return "gb"
        case 100_000_000...: return "100mb"
        case 10_000_000...: return "10mb"
        default: return "small"
        }
    }

    static func largestRemaining(_ media: [Media], _ limit: Int) -> [Media] {
        guard limit > 0 else { return [] }
        return Array(ordered(media.filter { $0.decision == .unsorted && $0.bytes != nil }, .largest).prefix(limit))
    }

    // Existing batch slots are immutable, even when an asset is no longer accessible.
    static func extendBatches(_ existing: [[String]], _ newIDs: [String], size: Int) -> [[String]] {
        precondition(size > 0 && existing.allSatisfy { $0.count <= size })
        var result = existing
        var known = Set(existing.flatMap { $0 })
        for id in newIDs where known.insert(id).inserted {
            if result.last == nil || result.last!.count == size { result.append([]) }
            result[result.count - 1].append(id)
        }
        return result
    }

    private static func unique(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }
    static func queue(_ snapshot: [String], skipped: [String], current: [String: Media]) -> [String] {
        let eligible = unique(snapshot).filter { current[$0]?.decision == .unsorted }
        let candidates = Set(eligible)
        let tail = unique(skipped).filter { candidates.contains($0) }
        let tailSet = Set(tail)
        return eligible.filter { !tailSet.contains($0) } + tail
    }

    static func skip(_ previous: [String], _ id: String) -> [String] {
        previous.filter { $0 != id } + [id]
    }

    struct Progress: Equatable { let processed: Int; let total: Int; let complete: Bool }
    static func progress(_ eligible: [Media], globalPending: Int, scanComplete: Bool, adequateAccess: Bool) -> Progress {
        let processed = eligible.filter { $0.decision != .unsorted }.count
        return Progress(processed: processed, total: eligible.count, complete: scanComplete && adequateAccess &&
            !eligible.isEmpty && processed == eligible.count && globalPending == 0)
    }

    // New arrivals belong to Home. An open session retains its ID snapshot,
    // but no longer accessible/deleted members are not phantom unfinished cards.
    static func sessionProgress(_ ids:[String],decisions:[String:Decision])->Progress{
        let members=Set(ids).intersection(decisions.keys)
        let processed=members.filter{ id in
            guard let decision=decisions[id] else{return false}
            return decision != .unsorted
        }.count
        return Progress(processed:processed,total:members.count,complete:!members.isEmpty && processed==members.count)
    }

    static func thresholdAlert(unsorted: Int, threshold: Int, adequateAccess: Bool, scanComplete: Bool,
                               enabled: Bool, period: String, previousPeriod: String?) -> Bool {
        enabled && adequateAccess && scanComplete && unsorted > threshold && period != previousPeriod
    }
}
