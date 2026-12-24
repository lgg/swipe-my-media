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
    static func series(_ candidates:[Candidate],hashes:[String:UInt64])->[[Candidate]]{
        let sorted=candidates.filter{($0.kind == .photo || $0.kind == .screenshot) && $0.created != nil && hashes[$0.id] != nil}
            .sorted{a,b in a.created==b.created ? a.id<b.id : (a.created ?? 0)<(b.created ?? 0)}
        var result=[[Candidate]]()
        for candidate in sorted {
            if let last=result.last,last.contains(where:{old in
                guard let date=candidate.created,let other=old.created,let x=hashes[candidate.id],let y=hashes[old.id] else{return false}
                return (0...15_000).contains(date-other) && (x^y).nonzeroBitCount<=8
            }){result[result.count-1].append(candidate)}else{result.append([candidate])}
        }
        return result.filter{$0.count>1}
    }
}
