import Foundation

enum IndexTiming {
    static func holdNanoseconds(full:Bool)->UInt64{full ? 30_000_000_000:10_000_000_000}
    static func expiresAt(_ now:Double,full:Bool)->Double{now+Double(holdNanoseconds(full:full))/1_000_000_000}
    static func visible(_ now:Double,deadline:Double?)->Bool{deadline.map{now<$0} ?? false}
}
