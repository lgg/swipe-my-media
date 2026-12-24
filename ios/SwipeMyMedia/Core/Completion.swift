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
