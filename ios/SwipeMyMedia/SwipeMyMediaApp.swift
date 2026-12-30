import SwiftUI

@main struct SwipeMyMediaApp: App {
    @StateObject private var model=AppModel()
    init(){ReminderSchedule.register()}
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            SwipeRoot(model:model)
                .preferredColorScheme(model.preferences.theme == .system ? nil : (model.preferences.theme == .amoled ? .dark : .light))
                .onAppear{model.observe();model.refresh()}
                .onChange(of:phase){newPhase in if newPhase == .active{model.observe();model.refresh(reconcileLimited:true)}}
        }
    }
}
extension Color {
    init(rgb:UInt32) { self.init(red:Double((rgb>>16)&255)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255) }
}

extension Color {
    static func interactiveAccent(_ rgb:UInt32,scheme:ColorScheme)->Color{
        if scheme == .dark{return Color(rgb:rgb)}
        var r=Double((rgb>>16)&255)/255, g=Double((rgb>>8)&255)/255, b=Double(rgb&255)/255
        func linear(_ x:Double)->Double{x<=0.04045 ? x/12.92:pow((x+0.055)/1.055,2.4)}
        while 1.05/(0.2126*linear(r)+0.7152*linear(g)+0.0722*linear(b)+0.05)<4.8{r*=0.9;g*=0.9;b*=0.9}
        return Color(red:r,green:g,blue:b)
    }
}
