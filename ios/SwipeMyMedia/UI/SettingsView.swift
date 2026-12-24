import SwiftUI
import UserNotifications
struct SettingsView:View {
    @ObservedObject var model:AppModel
    let wizard:()->Void
    @State var category="general"
    @State var query=""
    @State var reset=false
    @State var resetSorting=false
    @Environment(\.openURL) var openURL
    let categories=["general","appearance","sorting","playback","album_favorites","achievements","notifications","help_data"]
    private func binding<T>(_ path:WritableKeyPath<Preferences,T>)->Binding<T> {
        Binding(get:{model.preferences[keyPath:path]},set:{value in model.update{$0[keyPath:path]=value}})
    }
    private func include(_ id:String,_ group:String)->Bool{
        query.isEmpty ? category==group : query.split(separator:" ").allSatisfy{word in (L(id)+" "+L(group)+" "+L("keywords_"+id)).localizedCaseInsensitiveContains(String(word))}
    }
    @ViewBuilder private func toggle(_ id:String,_ group:String,_ key:WritableKeyPath<Preferences,Bool>)->some View {
        if include(id,group){Toggle(L(id),isOn:binding(key)).tint(Color(rgb:model.preferences.accent))}
    }
    @ViewBuilder private func choice<T:Hashable>(_ id:String,_ group:String,_ key:WritableKeyPath<Preferences,T>,_ values:[T],_ label:(T)->String)->some View{
        if include(id,group){Picker(L(id),selection:binding(key)){ForEach(values,id:\.self){value in Text(label(value)).tag(value)}}.pickerStyle(.menu)}
    }
    var body:some View {
        VStack(spacing:8){
            TextField(L("search_settings"),text:$query).textFieldStyle(.roundedBorder)
            ScrollView(.horizontal,showsIndicators:false){
                HStack{ForEach(categories,id:\.self){group in Button(L(group)){category=group;query=""}.buttonStyle(.bordered).tint(category==group ? Color(rgb:model.preferences.accent):.secondary)}}
            }
            ScrollView{
                LazyVStack(alignment:.leading,spacing:18){
                    if include("access","general"){Button(L("grant_access")){model.requestAccess()}}
                    choice("date_format","general",\.dateFormat,["automatic","yyyy-MM-dd","dd.MM.yyyy","MM/dd/yyyy"]){$0=="automatic" ? L($0):$0}
                    choice("time_format","general",\.timeFormat,["automatic","12","24"]){$0=="automatic" ? L($0):$0}
                    choice("theme","appearance",\.theme,Theme.allCases){L($0.rawValue)}
                    if include("accent","appearance"){
                        HStack{
                            Text(L("accent"));Spacer()
                            ForEach([UInt32(0x26B96A),0x409CFF,0xFF9F0A,0xF472B6,0xA78BFA],id:\.self){value in Button{model.update{$0.accent=value}}label:{Circle().fill(Color(rgb:value)).frame(width:30,height:30).overlay(Circle().strokeBorder(.primary,lineWidth:model.preferences.accent==value ? 3:0))}.buttonStyle(.plain).accessibilityLabel(String(format:"#%06X",value))}
                        }
                    }
                    toggle("bottom_nav","appearance",\.bottomNavigation)
                    if include("navigation","appearance"){
                        ForEach(Section.allCases,id:\.self){section in
                            HStack{
                                Toggle(section.label,isOn:Binding(get:{model.preferences.sections.contains(section)},set:{enabled in model.update{p in if enabled{if !p.sections.contains(section){p.sections.append(section)}}else{p.sections.removeAll{$0==section}}}})).disabled(section == .home)
                                if let index=model.preferences.sections.firstIndex(of:section),index>0{Button(L("up")){model.update{$0.sections.swapAt(index,index-1)}}}
                            }
                        }
                    }
                    if #available(iOS 26.0,*),include("liquid_glass","appearance"){Toggle(L("liquid_glass"),isOn:binding(\.liquidGlass))}
                    ForEach(Direction.allCases,id:\.self){d in
                        if include(d.rawValue,"sorting"){Picker(L(d.rawValue),selection:Binding(get:{model.preferences.bindings[d] ?? .none},set:{action in model.update{$0.bindings[d]=action}})){ForEach(SortAction.allCases,id:\.self){Text($0.label).tag($0)}}}
                    }
                    choice("sensitivity","sorting",\.sensitivity,Sensitivity.allCases){L($0.rawValue)}
                    choice("mode","sorting",\.mode,CatalogMode.allCases){L($0 == .all ? "ungrouped":$0.rawValue)}
                    if include("batch_size","sorting"){Stepper(L("batch_size")+": "+model.preferences.batchSize.formatted(),value:binding(\.batchSize),in:1...Int.max)}
                    choice("asset_order","sorting",\.assetOrder,AssetOrder.allCases){L($0.rawValue)}
                    choice("catalog_order","sorting",\.catalogOrder,CatalogOrder.allCases){L($0.rawValue)}
                    toggle("include_videos","sorting",\.eligibility.videos)
                    toggle("include_screenshots","sorting",\.eligibility.screenshots)
                    toggle("include_recordings","sorting",\.eligibility.recordings)
                    toggle("hide_completed","sorting",\.hideCompleted)
                    toggle("action_buttons","sorting",\.actionButtons)
                    toggle("haptics","sorting",\.haptics)
                    toggle("show_progress","playback",\.progress)
                    toggle("show_date","playback",\.creationDate)
                    toggle("show_size","playback",\.fileSize)
                    toggle("show_filename","playback",\.filename)
                    toggle("availability","playback",\.availability)
                    toggle("autoplay","playback",\.autoplay)
                    toggle("audio","playback",\.audio)
                    toggle("loop","playback",\.loop)
                    toggle("always_scrubber","playback",\.alwaysScrubber)
                    toggle("auto_advance","playback",\.autoAdvance)
                    toggle("quick_albums","album_favorites",\.quickAlbums)
                    toggle("system_favorites","album_favorites",\.systemFavorites)
                    toggle("favorite_counts","album_favorites",\.favoriteCounts)
                    choice("album_order","album_favorites",\.albumOrder,AlbumOrder.allCases){L($0.rawValue)}
                    toggle("achievement_display","achievements",\.achievements)
                    toggle("achievement_animations","achievements",\.achievementAnimation)
                    toggle("congratulations","achievements",\.congratulations)
                    if model.storyOffers>0{toggle("story_offer","achievements",\.stories)}
                    if include("notification_enabled","notifications"){Toggle(L("notification_enabled"),isOn:Binding(get:{model.preferences.notificationEnabled},set:{enabled in model.update{$0.notificationEnabled=enabled};if enabled{Task{_ = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])}}}))}
                    if include("notification_threshold","notifications"){Stepper(L("notification_threshold")+": "+model.preferences.notificationThreshold.formatted(),value:binding(\.notificationThreshold),in:0...Int.max)}
                    if include("frequency","notifications"){Stepper(L("frequency")+": "+model.preferences.notificationFrequencyDays.formatted(),value:binding(\.notificationFrequencyDays),in:1...365)}
                    if include("preferred_time","notifications"){
                        DatePicker(L("preferred_time"),selection:Binding(get:{Calendar.current.date(bySettingHour:model.preferences.notificationMinute/60,minute:model.preferences.notificationMinute%60,second:0,of:Date()) ?? Date()},set:{date in model.update{$0.notificationMinute=Calendar.current.component(.hour,from:date)*60+Calendar.current.component(.minute,from:date)}}),displayedComponents:.hourAndMinute)
                    }
                    if include("approximate","notifications"){Text(L("approximate")).font(.caption)}
                    if include("wizard","help_data"){Button(L("wizard"),action:wizard)}
                    if include("reset_gestures","help_data"){Button(L("reset_gestures")){model.update{$0.bindings=MediaRules.defaultBindings}}}
                    if include("reset_navigation","help_data"){Button(L("reset_navigation")){model.update{$0.sections=Preferences().sections;$0.bottomNavigation=true}}}
                    if include("reset_sorting","help_data"){Button(L("reset_sorting")){resetSorting=true}}
                    if include("reset_settings","help_data"){Button(L("reset_settings")){reset=true}}
                    if include("about","help_data"){
                        VStack(spacing:8){
                            Image("Brand").resizable().frame(width:70,height:70)
                            Text(L("app_name")+" 1.0.0").font(.headline)
                            Text(L("created_by"))
                            Button(L("star")){if let url=URL(string:"https://github.com/lgg/swipe-my-media"){openURL(url)}}
                        }.frame(maxWidth:.infinity)
                    }
                }.padding(.vertical,8)
            }
        }.padding(12)
        .alert(L("sorting_reset_prompt"),isPresented:$resetSorting){Button(L("reset"),role:.destructive){model.resetSorting(Set(model.eligible.map(\.id)))};Button(L("cancel"),role:.cancel){}}
        .alert(L("settings_reset_prompt"),isPresented:$reset){Button(L("reset"),role:.destructive){model.update{$0=Preferences();$0.onboarded=true}};Button(L("cancel"),role:.cancel){}}
    }
}
struct SetupView:View{
    @ObservedObject var model:AppModel
    let finish:()->Void
    @State var customize=false
    @State var step=0
    var body:some View{
        VStack(spacing:16){
            Spacer()
            Image("Brand").resizable().frame(width:100,height:100)
            Text(L("app_name")).font(.largeTitle.bold())
            if !customize{
                Button(L("defaults")){model.requestAccess();finish()}.buttonStyle(.borderedProminent)
                Button(L("customize")){customize=true}.buttonStyle(.bordered)
            }else{
                switch step{
                case 0:
                    Picker(L("theme"),selection:Binding(get:{model.preferences.theme},set:{v in model.update{$0.theme=v}})){ForEach(Theme.allCases,id:\.self){Text(L($0.rawValue)).tag($0)}}
                case 1:Button(L("grant_access")){model.requestAccess()}
                case 2:
                    ForEach(Direction.allCases,id:\.self){direction in Picker(L(direction.rawValue),selection:Binding(get:{model.preferences.bindings[direction] ?? .none},set:{value in model.update{$0.bindings[direction]=value}})){ForEach(SortAction.allCases,id:\.self){Text($0.label).tag($0)}}}
                case 3:
                    Toggle(L("include_videos"),isOn:Binding(get:{model.preferences.eligibility.videos},set:{v in model.update{$0.eligibility.videos=v}}))
                    Toggle(L("include_screenshots"),isOn:Binding(get:{model.preferences.eligibility.screenshots},set:{v in model.update{$0.eligibility.screenshots=v}}))
                    Toggle(L("include_recordings"),isOn:Binding(get:{model.preferences.eligibility.recordings},set:{v in model.update{$0.eligibility.recordings=v}}))
                case 4:
                    Toggle(L("system_favorites"),isOn:Binding(get:{model.preferences.systemFavorites},set:{v in model.update{$0.systemFavorites=v}}))
                    Toggle(L("quick_albums"),isOn:Binding(get:{model.preferences.quickAlbums},set:{v in model.update{$0.quickAlbums=v}}))
                case 5:
                    Toggle(L("autoplay"),isOn:Binding(get:{model.preferences.autoplay},set:{v in model.update{$0.autoplay=v}}))
                    Toggle(L("audio"),isOn:Binding(get:{model.preferences.audio},set:{v in model.update{$0.audio=v}}))
                    Toggle(L("haptics"),isOn:Binding(get:{model.preferences.haptics},set:{v in model.update{$0.haptics=v}}))
                default:
                    Toggle(L("achievement_display"),isOn:Binding(get:{model.preferences.achievements},set:{v in model.update{$0.achievements=v}}))
                    Toggle(L("congratulations"),isOn:Binding(get:{model.preferences.congratulations},set:{v in model.update{$0.congratulations=v}}))
                }
                HStack{if step>0{Button(L("back")){step-=1}};Button(L("continue_label")){if step==6{finish()}else{step+=1}}.buttonStyle(.borderedProminent)}
            }
            Spacer()
        }.padding(24)
    }
}
