import Foundation
struct Candidate:Identifiable,Equatable {
    let id:String
    let bytes:Int64?
    let kind:MediaKind
    let created:Int64?
    let added:Int64?
    let favorite:Bool
    let albumMemberships:Int
}
struct DuplicateGroup:Identifiable {
    let digest:String
    var id:String{digest}
    let items:[Candidate]
    var suggested:Candidate{
        items.sorted{a,b in
            if a.favorite != b.favorite{return a.favorite}
            if a.albumMemberships != b.albumMemberships{return a.albumMemberships>b.albumMemberships}
            if a.added != b.added{return (a.added ?? Int64.max)<(b.added ?? Int64.max)}
            return a.id<b.id
        }[0]
    }
    var extraBytes:Int64?{suggested.bytes.map{$0*Int64(items.count-1)}}
}
enum AnalysisRules{
    static func losesAllCopies(_ groups:[DuplicateGroup],selected:Set<String>,surviving:Set<String>)->Bool{
        groups.contains{group in group.items.contains{selected.contains($0.id)} && !group.items.contains{surviving.contains($0.id) && !selected.contains($0.id)}}
    }
    // Hash only dated still images with another eligible image at most 15 seconds away.
    static func eligibleSeriesCandidates(_ all: [Candidate]) -> [Candidate] {
        let datedPhotos: [Candidate] = all.filter { item in
            let isPhoto = item.kind == MediaKind.photo || item.kind == MediaKind.screenshot
            return isPhoto && item.created != nil
        }
        let candidates: [Candidate] = datedPhotos.sorted { a, b in
            let first = a.created ?? Int64(0)
            let second = b.created ?? Int64(0)
            return first == second ? a.id < b.id : first < second
        }
        let window: Int64 = 15_000
        var eligible: [Candidate] = []
        eligible.reserveCapacity(candidates.count)
        for (index, item) in candidates.enumerated() {
            guard let date = item.created else { continue }
            var nearNeighbor = false
            if index > 0, let previous = candidates[index - 1].created {
                let (distance, overflow) = date.subtractingReportingOverflow(previous)
                nearNeighbor = !overflow && distance <= window
            }
            if !nearNeighbor, index + 1 < candidates.count,
               let next = candidates[index + 1].created {
                let (distance, overflow) = next.subtractingReportingOverflow(date)
                nearNeighbor = !overflow && distance <= window
            }
            if nearNeighbor { eligible.append(item) }
        }
        return eligible
    }
    static func series(_ candidates:[Candidate],hashes:[String:UInt64])->[[Candidate]]{
        let sorted=candidates.filter{($0.kind == .photo || $0.kind == .screenshot) && $0.created != nil && hashes[$0.id] != nil}
            .sorted{a,b in a.created==b.created ? a.id<b.id : (a.created ?? 0)<(b.created ?? 0)}
        var result=[[Candidate]]()
        for candidate in sorted {
            var match=false
            if let last=result.last,let date=candidate.created,let hash=hashes[candidate.id]{
                for old in last.reversed(){
                    guard let other=old.created,let previous=hashes[old.id] else{continue}
                    let (distance,overflow)=date.subtractingReportingOverflow(other)
                    if overflow || distance>15_000{break}
                    if (hash^previous).nonzeroBitCount<=8{match=true;break}
                }
            }
            if match{result[result.count-1].append(candidate)}else{result.append([candidate])}
        }
        return result.filter{$0.count>1}
    }
}

enum DuelChoice{case left,right,both,skip}
struct DuelStep:Codable,Equatable{
    var champion:String
    var next:Int
    var retained=Set<String>()
    var untouched=Set<String>()
}
struct DuelState:Codable,Equatable{
    var step:DuelStep
    var undo=[DuelStep]()
    var selected=Set<String>()
    static func start(_ ids:[String])->Self{DuelState(step:DuelStep(champion:ids[0],next:1))}
    func choose(_ ids:[String],_ choice:DuelChoice)->Self{
        guard step.next<ids.count,step.next>0 else{return self}
        let a=step.champion,b=ids[step.next]
        var next=step;next.next+=1
        switch choice{
        case .left:next.untouched.subtract([a,b])
        case .right:next.champion=b;next.untouched.subtract([a,b])
        case .both:next.retained.insert(a);next.champion=b;next.untouched.subtract([a,b])
        case .skip:next.untouched.insert(b);if step.next==1{next.untouched.insert(a)};next.untouched.subtract(next.retained)
        }
        var result=DuelState(step:next,undo:undo+[step]);if next.next==ids.count{result.selected=result.proposed(ids)};return result
    }
    func reverse()->Self{
        guard let last=undo.last else{return self}
        return DuelState(step:last,undo:Array(undo.dropLast()))
    }
    var winners:Set<String>{step.retained.union([step.champion]).subtracting(step.untouched)}
    func proposed(_ ids:[String])->Set<String>{Set(ids).subtracting(winners).subtracting(step.untouched)}
}
struct DuelStore{
    var defaults:UserDefaults = .standard
    func read(_ key:String,ids:[String])->DuelState{
        let validIDs=Set(ids)
        func valid(_ step:DuelStep)->Bool{
            (1...ids.count).contains(step.next) && validIDs.contains(step.champion) && step.retained.union(step.untouched).isSubset(of:validIDs)
        }
        guard let data=defaults.data(forKey:key),let state=try? JSONDecoder().decode(DuelState.self,from:data),
            valid(state.step),state.undo.allSatisfy(valid),state.selected.isSubset(of:validIDs) else{return .start(ids)}
        return state
    }
    func save(_ key:String,_ state:DuelState)throws{defaults.set(try JSONEncoder().encode(state),forKey:key)}
    func clear(_ key:String){defaults.removeObject(forKey:key)}
}
