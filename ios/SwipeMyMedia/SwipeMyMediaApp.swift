import SwiftUI

@main struct SwipeMyMediaApp: App {
    @StateObject private var model=AppModel()
    init(){ReminderSchedule.register()}
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            SwipeRoot(model:model)
                .preferredColorScheme(model.preferences.theme == .system ? nil : (model.preferences.theme == .amoled ? .dark : .light))
                .tint(Color(rgb:model.preferences.accent))
                .onAppear{model.observe();model.refresh()}
                .onChange(of:phase){newPhase in if newPhase == .active{model.observe();model.refresh()}}
        }
    }
}
extension Color {
    init(rgb:UInt32) { self.init(red:Double((rgb>>16)&255)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255) }
}
