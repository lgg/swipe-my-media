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
