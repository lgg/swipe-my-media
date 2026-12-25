import Foundation
struct CompletionTracker{
    let defaults=UserDefaults.standard
    func check(_ progress:MediaRules.Progress,credible:Bool)->Bool{
        guard credible else{return false}
        let key="completion.closed"
        if !progress.complete{
            if progress.total>0 && progress.processed<progress.total{defaults.set(false,forKey:key)}
            return false
        }
        guard !defaults.bool(forKey:key) else{return false}
        defaults.set(true,forKey:key)
        defaults.set(cycles+1,forKey:"completion.cycles")
        return true
    }
    var cycles:Int{defaults.integer(forKey:"completion.cycles")}
    var offers:Int{defaults.integer(forKey:"completion.offers")}
    func recordOffer()->Int{let next=offers+1;defaults.set(next,forKey:"completion.offers");return next}
}

// Only persisted earned achievements are presented.
enum AchievementRules{
    static func earned(sorted:Int,trashBytes:Int64,catalogs:Int,cycles:Int)->Set<String>{
        var result=Set<String>()
        for n in [100,500,1000,5000,10000,25000,50000,100000] where sorted>=n {result.insert("sorted:\(n)")}
        let volumes:[Int64]=[100_000_000,1_000_000_000,5_000_000_000,10_000_000_000,25_000_000_000,50_000_000_000,100_000_000_000]
        for n in volumes where trashBytes>=n {result.insert("volume:\(n)")}
        for n in [1,5,10,25,50,100] where catalogs>=n {result.insert("catalog:\(n)")}
        if cycles>=1{result.insert("completion:1")}
        if cycles>=2{result.insert("completion:2")}
        return result
    }
}
struct AchievementStore{
    var defaults:UserDefaults = .standard
    var unlocked:Set<String>{Set(defaults.stringArray(forKey:"achievements.unlocked") ?? [])}
    func update(_ earned:Set<String>)->Set<String>{
        let old=unlocked
        let added=earned.subtracting(old)
        if !added.isEmpty{defaults.set(old.union(added).sorted(),forKey:"achievements.unlocked")}
        return added
    }
}
