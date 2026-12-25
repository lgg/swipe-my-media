import Foundation

/// Main-actor caller owns this value. Multiple notifications become one pending follow-up.
struct RefreshGate {
    private(set) var pending=false
    mutating func request(authorized:Bool,occupied:Bool)->Bool{
        guard authorized else{clear();return false}
        guard !occupied else{markPending();return false}
        clear();return true
    }
    mutating func markPending(){pending=true}
    mutating func clear(){pending=false}
}
