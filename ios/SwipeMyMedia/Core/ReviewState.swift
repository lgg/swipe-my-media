import Foundation

struct ResolvedAssetSize: Equatable {
    let id:String
    let revision:Int64?
    let bytes:Int64
    var indexGeneration:Int64=0
}
struct CardIdentity: Hashable {
    let id:String
    let revision:Int64?
    let session:UUID
    var indexGeneration:Int64=0
}
// Unlike a string with a nil-revision fallback, this preserves the complete
// indexed identity of the asset driving a thumbnail or preview request.
struct AssetRevisionIdentity:Hashable {
    let id:String
    let revision:Int64?
    let indexGeneration:Int64
}
extension AssetRevisionIdentity {
    init(_ row:AssetRow){
        self.init(id:row.id,revision:row.revised,indexGeneration:row.indexGeneration)
    }
}
enum SwipeRouting {
    static func direction(x:Double,y:Double)->Direction {
        abs(x)>=abs(y) ? (x>0 ? .right:.left) : (y>0 ? .down:.up)
    }
    static func accepted(x:Double,y:Double,width:Double,height:Double,sensitivity:Sensitivity)->Bool {
        let horizontal=abs(x)>=abs(y)
        let threshold=(horizontal ? width:height)*(sensitivity == .easy ? 0.13:sensitivity == .strict ? 0.33:0.22)
        return threshold>0 && max(abs(x),abs(y))>=threshold
    }
}
enum ReviewSelection {
    static func toggle(_ id:String,in selected:Set<String>)->Set<String> {
        var result=selected
        if !result.insert(id).inserted{result.remove(id)}
        return result
    }
    static func valid(_ selected:Set<String>,in rows:[AssetRow])->Set<String>{selected.intersection(rows.map(\.id))}
}

// Keep visible work ahead of the backlog without retaining an unbounded scroll history.
struct SizePriorityQueue {
    private(set) var ids=[String]()
    let limit:Int
    init(limit:Int=48){self.limit=max(1,limit)}
    mutating func prioritize(_ id:String){
        ids.removeAll{$0==id}
        ids.insert(id,at:0)
        if ids.count>limit{ids.removeLast(ids.count-limit)}
    }
    mutating func take(_ count:Int)->[String]{
        let result=Array(ids.prefix(max(0,count)))
        ids.removeFirst(result.count)
        return result
    }
    mutating func clear(){ids.removeAll()}
}

// Synchronous, value-only planning. AppModel owns the mutable state on MainActor;
// the resource reader receives only the chosen rows, never the live model.
enum SizeBatchPlanner {
    static let batchLimit=6

    static func eligible(_ row:AssetRow,attempts:[String:Int64?],checkAvailability:Bool,availability:[String:Bool])->Bool {
        row.present && !row.confirmedTrash && attempts.index(forKey:row.id)==nil &&
            (row.bytes==nil || checkAvailability && availability[row.id] != true)
    }

    static func choose(currentID:String?,rowsByID:[String:AssetRow],attempts:[String:Int64?],
                       checkAvailability:Bool,availability:[String:Bool],backlog:[String],
                       cursor:inout Int,priorities:inout SizePriorityQueue)->[AssetRow] {
        var candidates=[AssetRow]()
        var seen=Set<String>()
        func add(_ id:String,unknownOnly:Bool=false){
            guard let row=rowsByID[id],(!unknownOnly || row.bytes==nil),
                  eligible(row,attempts:attempts,checkAvailability:checkAvailability,availability:availability),
                  seen.insert(id).inserted else{return}
            candidates.append(row)
        }
        if let currentID{add(currentID)}
        // Never pop a valid priority that cannot fit. Always leave room for
        // one unknown background asset so scrolling cannot starve the library.
        while candidates.count<batchLimit-1,let id=priorities.take(1).first{add(id)}
        while candidates.count<batchLimit && cursor<backlog.count {
            let id=backlog[cursor];cursor+=1
            add(id,unknownOnly:true)
        }
        // Once the backlog is exhausted, use all remaining capacity.
        while candidates.count<batchLimit,let id=priorities.take(1).first{add(id)}
        return candidates
    }
}
