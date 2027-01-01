import Foundation

enum Theme: String, Codable, CaseIterable { case system, light, amoled }
enum Sensitivity: String, Codable, CaseIterable { case easy, standard, strict }
enum CatalogOrder: String, Codable, CaseIterable { case oldest, newest, fewest, most, largest, smallest, random }
enum AlbumOrder: String, Codable, CaseIterable { case recent, alphabetical }
enum Section: String, Codable, CaseIterable { case home, deletionQueue, statistics, settings, guide, history, achievements }

// The same pure insertion rule drives accessibility moves and drag previews.
enum NavigationOrder{
    static func committed(original:[Section],proposed:[Section],current:[Section],completed:Bool)->[Section]?{
        guard completed,current==original,proposed != original,proposed.count==original.count,Set(proposed)==Set(original),Set(proposed).count==proposed.count else{return nil}
        return proposed
    }
    static func targetSlot(offset:Double,stride:Double,count:Int,current:Int)->Int{
        let candidate=slot(offset:offset,stride:stride,count:count)
        guard (0..<max(0,count)).contains(current),stride>0,stride.isFinite,offset.isFinite else{return candidate}
        if candidate>current && offset/stride<Double(current)+0.58 || candidate<current && offset/stride>Double(current)-0.58{return current}
        return candidate
    }
    static func moving(_ sections:[Section],_ section:Section,to index:Int)->[Section]{
        guard let from=sections.firstIndex(of:section),sections.indices.contains(index),from != index else{return sections}
        var next=sections;next.remove(at:from);next.insert(section,at:index);return next
    }
    static func slot(offset:Double,stride:Double,count:Int)->Int{
        guard stride>0,count>0,offset.isFinite,stride.isFinite else{return 0}
        return Int(max(0,min(Double(count-1),(offset/stride).rounded())))
    }
}
enum AppRoute: Hashable { case section(Section), viewer, sorted, setup }
enum ContextNavigation{
    static func pushing(_ route:AppRoute,onto path:[AppRoute],root:Section)->[AppRoute]{
        if route == .section(root){return []}
        if let index=path.firstIndex(of:route){return Array(path.prefix(index+1))}
        return path+[route]
    }
}
enum ReviewMode: String, Codable, CaseIterable { case detailed, list, grid }
enum PreferenceReset { case swipes, navigation }
struct Preferences: Codable {
    mutating func reset(_ target:PreferenceReset){
        switch target{
        case .swipes: bindings=MediaRules.defaultBindings
        case .navigation: bottomNavigation=Preferences().bottomNavigation;sections=Preferences().sections
        }
    }
    mutating func setSection(_ section:Section,enabled:Bool){
        if enabled{if !sections.contains(section){sections.append(section)}}
        else if section != .home{sections.removeAll{$0==section}}
    }
    mutating func moveSection(_ section:Section,to target:Section){
        guard section != target,let from=sections.firstIndex(of:section),let to=sections.firstIndex(of:target) else{return}
        sections=NavigationOrder.moving(sections,section,to:to)
    }
    var theme = Theme.system
    var accent: UInt32 = 0x26B96A
    var eligibility = Eligibility()
    var sensitivity = Sensitivity.standard
    var bindings = MediaRules.defaultBindings
    var mode = CatalogMode.month
    var batchSize = 50
    var shuffleLimitCount=0
    var shuffleLimitMinutes=0
    var catalogOrder = CatalogOrder.oldest
    var assetOrder = AssetOrder.oldest
    var grid = true
    var queueMode = ReviewMode.detailed
    var sortedMode = ReviewMode.detailed
    var hideCompleted = false
    var progress = true
    var creationDate = true
    var fileSize = true
    var filename = false
    var availability = true
    var actionButtons = false
    var swipeActionLabels = true
    var quickAlbums = false
    var albumOrder = AlbumOrder.recent
    var systemFavorites = true
    var favoriteCounts = false
    var autoplay = true
    var audio = false
    var loop = true
    var alwaysScrubber = false
    var autoAdvance = false
    var haptics = true
    var confirmIndividualReturns = true
    var achievements = true
    var achievementAnimation = true
    var congratulations = true
    var stories = true
    var bottomNavigation = true
    var sections: [Section] = [.home, .deletionQueue, .statistics, .settings]
    var dateFormat = "automatic"
    var timeFormat = "automatic"
    var liquidGlass = false
    var notificationEnabled = false
    var notificationThreshold = 100
    var notificationFrequencyDays = 1
    var notificationMinute = 13*60
    var onboarded = false
    var valid: Bool {
        batchSize > 0 && shuffleLimitCount>=0 && (0...1440).contains(shuffleLimitMinutes) && notificationThreshold >= 0 && notificationFrequencyDays > 0 &&
        (0..<1440).contains(notificationMinute) && sections.contains(.home) && Set(sections).count == sections.count &&
        Direction.allCases.allSatisfy{bindings[$0] != nil}
    }
}
struct PreferenceStore {
    let defaults: UserDefaults
    init(defaults:UserDefaults = .standard) { self.defaults=defaults }
    func read() throws -> Preferences {
        guard let data=defaults.data(forKey:"preferences") else { return Preferences() }
        let preferences=try Self.decode(data)
        guard preferences.valid else { throw CocoaError(.coderInvalidValue) }
        return preferences
    }
    static func decode(_ data:Data)throws->Preferences{
        // Add only the new v1.0.2 field to existing preferences; preserve every saved value.
        guard var object=try JSONSerialization.jsonObject(with:data) as? [String:Any] else{throw CocoaError(.coderInvalidValue)}
        if object["confirmIndividualReturns"]==nil{object["confirmIndividualReturns"]=true}
        if object["swipeActionLabels"]==nil{object["swipeActionLabels"]=true}
        if object["queueMode"]==nil{object["queueMode"]="detailed"}
        if object["sortedMode"]==nil{object["sortedMode"]="detailed"}
        return try JSONDecoder().decode(Preferences.self,from:JSONSerialization.data(withJSONObject:object))
    }
    func write(_ p: Preferences) throws {
        guard p.valid else { throw CocoaError(.coderInvalidValue) }
        defaults.set(try JSONEncoder().encode(p),forKey:"preferences")
    }
    func reset() throws -> Preferences {
        var p=Preferences(); p.onboarded=true; try write(p); return p
    }
}
