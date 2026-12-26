import Foundation

/// Main-actor caller owns the pending plan. Coalesce identifiers across rapid changes, including while a worker is busy.
enum MediaRefreshWork:Equatable{
    case full
    case changes(Set<String>)
}
struct MediaRefreshPlan{
    private(set) var fullRequired=true
    private(set) var ids=Set<String>()
    var pending:Bool{fullRequired || !ids.isEmpty}
    mutating func record(_ affected:Set<String>){if !fullRequired{ids.formUnion(affected)}}
    mutating func requireFull(){fullRequired=true;ids.removeAll()}
    mutating func take()->MediaRefreshWork?{
        if fullRequired{fullRequired=false;ids.removeAll();return .full}
        guard !ids.isEmpty else{return nil}
        let work=MediaRefreshWork.changes(ids);ids.removeAll();return work
    }
    mutating func retry(_ work:MediaRefreshWork){
        switch work{case .full:requireFull();case .changes(let ids):record(ids)}
    }
}
