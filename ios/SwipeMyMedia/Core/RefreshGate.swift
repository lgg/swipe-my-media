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

// Persistent history is consumed in order; an insertion/update after a deletion
// means the final state must be fetched rather than treated as definitively deleted.
struct PersistentIndexDelta{
    private(set) var affected=Set<String>()
    private(set) var deleted=Set<String>()
    mutating func record(inserted:Set<String>,updated:Set<String>,deleted:Set<String>){
        affected.formUnion(inserted);affected.formUnion(updated);affected.formUnion(deleted)
        self.deleted.subtract(inserted);self.deleted.subtract(updated);self.deleted.formUnion(deleted)
    }
}
