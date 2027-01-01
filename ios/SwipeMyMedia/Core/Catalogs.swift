import Foundation
struct Catalog: Identifiable {
    let id: String
    let titleKey: String
    let assets: [Media]
    var date: Date? = nil
    var number: Int? = nil
    var isMonth:Bool { titleKey == "month" || titleKey == "unknown_date" }
    var unsorted: Int { assets.filter { $0.decision == .unsorted }.count }
    var complete: Bool { unsorted == 0 && !assets.isEmpty }
    var oldest: Int64? { assets.compactMap(\.created).min() }
    var knownUnsortedBytes: Int64? {
        var total:Int64=0
        for row in assets where row.decision == .unsorted {
            guard let bytes=row.bytes else { return nil }
            let (value,overflow)=total.addingReportingOverflow(bytes)
            total=overflow ? Int64.max : value
        }
        return total
    }
}
enum Catalogs {
    static func build(namespace: String, assets: [Media], mode: CatalogMode, batches: [[String]] = [], calendar: Calendar = .current) -> [Catalog] {
        switch mode {
        case .all: return [Catalog(id:namespace+"/all",titleKey:"all",assets:assets)]
        case .month:
            let groups=Dictionary(grouping:assets) { item -> String in
                guard let created=item.created else { return "unknown" }
                let date=Date(timeIntervalSince1970:Double(created)/1000)
                let dateParts=calendar.dateComponents([.year,.month],from:date)
                guard let year=dateParts.year, let month=dateParts.month else { return "unknown" }
                return "\(year)-\(month)"
            }
            return groups.map { key,rows in
                let date=rows.compactMap(\.created).min().map{Date(timeIntervalSince1970:Double($0)/1000)}
                return Catalog(id:namespace+"/month/"+key,titleKey:key=="unknown" ? "unknown_date" : "month",assets:rows,date:date)
            }
        case .size:
            let top=[10,50,100].map { Catalog(id:namespace+"/top/\($0)",titleKey:"top",assets:MediaRules.largestRemaining(assets,$0),number:$0) }
            let groups=Dictionary(grouping:assets){MediaRules.sizeBand($0.bytes)}
            return top+groups.map{ Catalog(id:namespace+"/size/"+$0.key,titleKey:"size_"+$0.key,assets:$0.value) }
        case .batch:
            let known=Dictionary(uniqueKeysWithValues:assets.map{($0.id,$0)})
            return batches.enumerated().map { index,ids in Catalog(id:namespace+"/batch/\(index+1)",titleKey:"batch",assets:ids.compactMap{known[$0]},number:index+1) }
        }
    }
    /// Expose the stored Top-N membership while sorting. The completed snapshot
    /// stays reviewable beside the next largest-remaining catalog.
    static func withTopSnapshots(_ catalogs:[Catalog],assets:[Media],snapshots:[String:[String]])->[Catalog]{
        let known=Dictionary(uniqueKeysWithValues:assets.map{($0.id,$0)})
        return catalogs.flatMap{catalog -> [Catalog] in
            guard catalog.titleKey=="top" else{return [catalog]}
            var seen=Set<String>()
            let snapshot=(snapshots[catalog.id] ?? []).filter{seen.insert($0).inserted}.compactMap{known[$0]}
            guard !snapshot.isEmpty else{return [catalog]}
            let prior=Catalog(id:catalog.id,titleKey:catalog.titleKey,assets:snapshot,date:catalog.date,number:catalog.number)
            if snapshot.contains(where:{$0.decision == .unsorted}) || catalog.assets.isEmpty{return [prior]}
            return [catalog,Catalog(id:catalog.id+"/previous",titleKey:catalog.titleKey,assets:snapshot,date:catalog.date,number:catalog.number)]
        }
    }
    static func ordered(_ catalogs:[Catalog],order:CatalogOrder) -> [Catalog] {
        let sorted:[Catalog]
        if order == .random {
            // Stable pseudorandom order avoids reshuffling the visible catalog on every PhotoKit update.
            func key(_ id:String)->UInt64{id.utf8.reduce(UInt64(14695981039346656037)){($0 ^ UInt64($1)) &* 1099511628211}}
            sorted=catalogs.sorted{a,b in let x=key(a.id),y=key(b.id);return x==y ? a.id<b.id:x<y}
        }
        else {
            let ascending=order == .oldest || order == .fewest || order == .smallest
            func value(_ catalog:Catalog)->Int64? {
                switch order {
                case .oldest,.newest: return catalog.oldest
                case .fewest,.most: return Int64(catalog.unsorted)
                case .largest,.smallest: return catalog.knownUnsortedBytes
                case .random: return nil
                }
            }
            let keys=Dictionary(uniqueKeysWithValues:catalogs.map{($0.id,value($0))})
            sorted=catalogs.sorted { a,b in
                switch(keys[a.id] ?? nil,keys[b.id] ?? nil) {
                case(nil,nil): return a.id<b.id
                case(nil,_): return false
                case(_,nil): return true
                case let(x?,y?): return x==y ? a.id<b.id : (ascending ? x<y : x>y)
                }
            }
        }
        return sorted.filter{!$0.complete}+sorted.filter{$0.complete}
    }
}
