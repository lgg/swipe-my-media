import Foundation

enum Theme: String, Codable, CaseIterable { case system, light, amoled }
enum Sensitivity: String, Codable, CaseIterable { case easy, standard, strict }
enum CatalogOrder: String, Codable, CaseIterable { case oldest, newest, fewest, most, largest, smallest, random }
enum AlbumOrder: String, Codable, CaseIterable { case recent, alphabetical }
enum Section: String, Codable, CaseIterable { case home, deletionQueue, statistics, settings, guide, history, achievements }

enum PreferenceReset { case swipes, navigation }
struct Preferences: Codable {
    mutating func reset(_ target:PreferenceReset){
        switch target{
        case .swipes: bindings=MediaRules.defaultBindings
        case .navigation: bottomNavigation=Preferences().bottomNavigation;sections=Preferences().sections
        }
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
    var hideCompleted = false
    var progress = true
    var creationDate = true
    var fileSize = true
    var filename = false
    var availability = true
    var actionButtons = false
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
        let preferences=try JSONDecoder().decode(Preferences.self,from:data)
        guard preferences.valid else { throw CocoaError(.coderInvalidValue) }
        return preferences
    }
    func write(_ p: Preferences) throws {
        guard p.valid else { throw CocoaError(.coderInvalidValue) }
        defaults.set(try JSONEncoder().encode(p),forKey:"preferences")
    }
    func reset() throws -> Preferences {
        var p=Preferences(); p.onboarded=true; try write(p); return p
    }
}
