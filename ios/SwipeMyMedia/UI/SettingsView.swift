import SwiftUI
import UserNotifications
import UIKit

private struct SettingItem:Identifiable{
    let id:String
    let group:String
    let view:AnyView
}
struct SettingsView:View {
    @ObservedObject var model:AppModel
    let wizard:()->Void
    @State var category="general"
    @State var query=""
    @State var target:String?
    @State var reset=false
    @State var resetSorting=false
    @Environment(\.openURL) var openURL
    let categories=["general","appearance","sorting","playback","album_favorites","achievements","notifications","help_data"]
    private func binding<T>(_ path:WritableKeyPath<Preferences,T>)->Binding<T> {
        Binding(get:{model.preferences[keyPath:path]},set:{value in model.update{$0[keyPath:path]=value}})
    }
    private func item<V:View>(_ id:String,_ group:String,@ViewBuilder _ content:()->V)->SettingItem{SettingItem(id:id,group:group,view:AnyView(content()))}
    private func toggle(_ id:String,_ group:String,_ key:WritableKeyPath<Preferences,Bool>)->SettingItem {
        item(id,group){Toggle(L(id),isOn:binding(key)).tint(Color(rgb:model.preferences.accent))}
    }
    private func choice<T:Hashable>(_ id:String,_ group:String,_ key:WritableKeyPath<Preferences,T>,_ values:[T],_ label:@escaping(T)->String)->SettingItem{
        item(id,group){Picker(L(id),selection:binding(key)){ForEach(values,id:\.self){value in Text(label(value)).tag(value)}}.pickerStyle(.menu)}
    }
    private func formatChoice(_ id:String,_ key:WritableKeyPath<Preferences,String>,_ values:[String])->SettingItem{
        item(id,"general"){VStack(alignment:.leading,spacing:4){
            Picker(L(id),selection:binding(key)){ForEach(values,id:\.self){value in Text(value=="automatic" ? L(value):value).tag(value)}}.pickerStyle(.menu)
            Text(dateTimeText(Date(),preferences:model.preferences)).font(.caption).foregroundStyle(.secondary)
        }}
    }
    private var all:[SettingItem]{
        var rows=[SettingItem]()
        rows.append(item("language","general"){Text(L("language_english"))})
        rows.append(item("access","general"){VStack(alignment:.leading){Button(L("grant_access")){model.requestAccess()};Button(L("app_permissions")){if let url=URL(string:UIApplication.openSettingsURLString){openURL(url)}}}})
        rows.append(formatChoice("date_format",\.dateFormat,["automatic","yyyy-MM-dd","dd.MM.yyyy","MM/dd/yyyy","dd/MM/yyyy","yyyy/MM/dd"]))
        rows.append(formatChoice("time_format",\.timeFormat,["automatic","12","24"]))
        rows.append(choice("theme","appearance",\.theme,Theme.allCases){L($0.rawValue)})
        rows.append(item("accent","appearance"){AccentChoices(model:model)})
        rows.append(toggle("bottom_nav","appearance",\.bottomNavigation))
        rows.append(item("navigation","appearance"){VStack{
            ForEach(Section.allCases,id:\.self){section in
                HStack{
                    Toggle(section.label,isOn:Binding(get:{model.preferences.sections.contains(section)},set:{enabled in model.update{p in if enabled{if !p.sections.contains(section){p.sections.append(section)}}else{p.sections.removeAll{$0==section}}}})).tint(Color(rgb:model.preferences.accent)).disabled(section == .home)
                    if let index=model.preferences.sections.firstIndex(of:section),index>0{Button(L("up")){model.update{$0.sections.swapAt(index,index-1)}}}
                }
            }
        }})
        if #available(iOS 26.0,*){rows.append(toggle("liquid_glass","appearance",\.liquidGlass))}
        for direction in Direction.allCases{
            rows.append(item(direction.rawValue,"sorting"){Picker(L(direction.rawValue),selection:Binding(get:{model.preferences.bindings[direction] ?? .none},set:{action in model.update{$0.bindings[direction]=action}})){ForEach(SortAction.allCases,id:\.self){Text($0.label).tag($0)}}})
        }
        rows.append(choice("sensitivity","sorting",\.sensitivity,Sensitivity.allCases){L($0.rawValue)})
        rows.append(choice("mode","sorting",\.mode,CatalogMode.allCases){L($0 == .all ? "ungrouped":$0.rawValue)})
        rows.append(item("batch_size","sorting"){PositiveInteger(label:L("batch_size"),value:binding(\.batchSize))})
        rows.append(item("shuffle_count","sorting"){PositiveInteger(label:L("shuffle_count"),value:binding(\.shuffleLimitCount),minimum:0)})
        rows.append(item("shuffle_minutes","sorting"){PositiveInteger(label:L("shuffle_minutes"),value:binding(\.shuffleLimitMinutes),minimum:0,maximum:1440)})
        rows.append(choice("asset_order","sorting",\.assetOrder,AssetOrder.allCases){L($0.rawValue)})
        rows.append(choice("catalog_order","sorting",\.catalogOrder,CatalogOrder.allCases){L($0.rawValue)})
        rows += [
            toggle("include_videos","sorting",\.eligibility.videos),toggle("include_screenshots","sorting",\.eligibility.screenshots),toggle("include_recordings","sorting",\.eligibility.recordings),
            toggle("hide_completed","sorting",\.hideCompleted),toggle("action_buttons","sorting",\.actionButtons),toggle("haptics","sorting",\.haptics),
            toggle("show_progress","playback",\.progress),toggle("show_date","playback",\.creationDate),toggle("show_size","playback",\.fileSize),toggle("show_filename","playback",\.filename),toggle("availability","playback",\.availability),
            toggle("autoplay","playback",\.autoplay),toggle("audio","playback",\.audio),toggle("loop","playback",\.loop),toggle("always_scrubber","playback",\.alwaysScrubber),toggle("auto_advance","playback",\.autoAdvance),
            toggle("quick_albums","album_favorites",\.quickAlbums),toggle("system_favorites","album_favorites",\.systemFavorites),toggle("favorite_counts","album_favorites",\.favoriteCounts),
            choice("album_order","album_favorites",\.albumOrder,AlbumOrder.allCases){L($0.rawValue)},
            toggle("achievement_display","achievements",\.achievements),toggle("achievement_animations","achievements",\.achievementAnimation),toggle("congratulations","achievements",\.congratulations)
        ]
        if model.storyOffers>0{rows.append(toggle("story_offer","achievements",\.stories))}
        rows.append(item("notification_enabled","notifications"){ReminderToggle(model:model)})
        rows.append(item("notification_threshold","notifications"){PositiveInteger(label:L("notification_threshold"),value:binding(\.notificationThreshold),minimum:0)})
        rows.append(item("frequency","notifications"){PositiveInteger(label:L("frequency"),value:binding(\.notificationFrequencyDays),maximum:365)})
        rows.append(item("preferred_time","notifications"){ReminderTime(model:model)})
        rows.append(item("approximate","notifications"){Text(L("approximate")).font(.caption)})
        rows.append(item("wizard","help_data"){Button(L("wizard"),action:wizard)})
        rows.append(item("reset_gestures","help_data"){Button(L("reset_gestures")){model.update{$0.bindings=MediaRules.defaultBindings}}})
        rows.append(item("reset_navigation","help_data"){Button(L("reset_navigation")){model.update{$0.sections=Preferences().sections;$0.bottomNavigation=true}}})
        rows.append(item("reset_sorting","help_data"){Button(L("reset_sorting")){resetSorting=true}})
        rows.append(item("reset_settings","help_data"){Button(L("reset_settings")){reset=true}})
        rows.append(item("about","help_data"){VStack(spacing:8){
            Image("Brand").resizable().frame(width:70,height:70)
            Text(L("app_name")+" "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")).font(.headline)
            Text(L("created_by"))
            Button(L("star")){if let url=URL(string:"https://github.com/lgg/swipe-my-media"){openURL(url)}}
        }.frame(maxWidth:.infinity)})
        return rows
    }
    private func matches(_ row:SettingItem)->Bool{
        func normalize(_ value:String)->String{value.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:.current)}
        let haystack=normalize(L(row.id)+" "+L(row.group)+" "+L("keywords_"+row.id))
        return normalize(query).split(whereSeparator:{ $0.isWhitespace }).allSatisfy{haystack.contains($0)}
    }
    var body:some View {
        VStack(spacing:8){
            TextField(L("search_settings"),text:$query).textFieldStyle(.roundedBorder)
            ScrollView(.horizontal,showsIndicators:false){HStack{ForEach(categories,id:\.self){group in Button(L(group)){category=group;query="";target=nil}.buttonStyle(.bordered).tint(category==group ? Color(rgb:model.preferences.accent):.secondary)}}}
            ScrollViewReader{proxy in
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:16){
                        if !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{
                            ForEach(all.filter(matches)){row in
                                Button{category=row.group;query="";target=row.id}label:{VStack(alignment:.leading){Text(L(row.id));Text(L(row.group)).font(.caption).foregroundStyle(.secondary)}.frame(maxWidth:.infinity,alignment:.leading)}.buttonStyle(.plain)
                            }
                        }else{
                            ForEach(all.filter{$0.group==category}){row in
                                row.view.padding(6).frame(maxWidth:.infinity,alignment:.leading).background(target==row.id ? Color(rgb:model.preferences.accent).opacity(0.16):Color.clear).clipShape(RoundedRectangle(cornerRadius:8)).id(row.id)
                            }
                        }
                    }.padding(.vertical,8)
                }.task(id:target){if let id=target{await Task.yield();withAnimation{proxy.scrollTo(id,anchor:.center)};try? await Task.sleep(nanoseconds:1_800_000_000);if !Task.isCancelled&&target==id{target=nil}}}
            }
        }.padding(12)
        .alert(L("sorting_reset_prompt"),isPresented:$resetSorting){Button(L("reset"),role:.destructive){model.resetSorting(Set(model.eligible.map(\.id)))};Button(L("cancel"),role:.cancel){}}
        .alert(L("settings_reset_prompt"),isPresented:$reset){Button(L("reset"),role:.destructive){model.update{$0=Preferences();$0.onboarded=true}};Button(L("cancel"),role:.cancel){}}
    }
}
struct AccentChoices:View{
    @ObservedObject var model:AppModel
    var body:some View{
        HStack{
            Text(L("accent"));Spacer()
            ForEach([UInt32(0x26B96A),0x409CFF,0xFF9F0A,0xF472B6,0xA78BFA],id:\.self){value in
                Button{model.update{$0.accent=value}}label:{Circle().fill(Color(rgb:value)).frame(width:30,height:30).overlay(Circle().strokeBorder(.primary,lineWidth:model.preferences.accent==value ? 3:0))}.buttonStyle(.plain).accessibilityLabel(String(format:"#%06X",value))
            }
        }
    }
}
struct PositiveInteger:View{
    let label:String
    @Binding var value:Int
    var minimum=1
    var maximum=Int.max
    @State private var input=""
    init(label:String,value:Binding<Int>,minimum:Int=1,maximum:Int=Int.max){self.label=label;self._value=value;self.minimum=minimum;self.maximum=maximum}
    var body:some View{
        HStack{Text(label);Spacer();TextField(label,text:$input).keyboardType(.numberPad).multilineTextAlignment(.trailing).textFieldStyle(.roundedBorder).frame(maxWidth:120)}
            .onAppear{input=String(value)}.onChange(of:input){raw in if let next=Int(raw),(minimum...maximum).contains(next),next != value{value=next}}.onChange(of:value){next in if Int(input) != next{input=String(next)}}
    }
}
struct ReminderToggle:View{
    @ObservedObject var model:AppModel
    var body:some View{
        Toggle(L("notification_enabled"),isOn:Binding(get:{model.preferences.notificationEnabled},set:{enabled in
            model.update{$0.notificationEnabled=enabled}
            if enabled{Task{_ = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])}}
        })).tint(Color(rgb:model.preferences.accent))
    }
}
struct ReminderTime:View{
    @ObservedObject var model:AppModel
    var body:some View{
        DatePicker(L("preferred_time"),selection:Binding(get:{Calendar.current.date(bySettingHour:model.preferences.notificationMinute/60,minute:model.preferences.notificationMinute%60,second:0,of:Date()) ?? Date()},set:{date in model.update{$0.notificationMinute=Calendar.current.component(.hour,from:date)*60+Calendar.current.component(.minute,from:date)}}),displayedComponents:.hourAndMinute)
    }
}
struct SetupView:View{
    @ObservedObject var model:AppModel
    let finish:()->Void
    @State var customize=false
    @State var step=0
    private func binding<T>(_ key:WritableKeyPath<Preferences,T>)->Binding<T>{Binding(get:{model.preferences[keyPath:key]},set:{value in model.update{$0[keyPath:key]=value}})}
    private func toggle(_ title:String,_ key:WritableKeyPath<Preferences,Bool>)->some View{Toggle(L(title),isOn:binding(key)).tint(Color(rgb:model.preferences.accent))}
    var body:some View{
        VStack(spacing:16){
            if !customize{
                Spacer()
                Image("Brand").resizable().frame(width:100,height:100)
                Text(L("app_name")).font(.largeTitle.bold())
                if model.preferences.onboarded{Button(L("keep_settings"),action:finish).buttonStyle(.borderedProminent)}
                else{Button(L("defaults")){model.requestAccess();finish()}.buttonStyle(.borderedProminent)}
                Button(L("customize")){customize=true}.buttonStyle(.bordered)
                Spacer()
            }else{
                let labels=["appearance","access","sorting","mode","album_favorites","playback","achievements","notifications"]
                Text(L(labels[step])).font(.title2.bold())
                ProgressView(value:Double(step+1)/Double(labels.count))
                ScrollView{VStack(alignment:.leading,spacing:14){
                    switch step{
                    case 0:
                        Text(L("language_english"))
                        Picker(L("theme"),selection:binding(\.theme)){ForEach(Theme.allCases,id:\.self){Text(L($0.rawValue)).tag($0)}}
                        AccentChoices(model:model)
                    case 1:Button(L("grant_access")){model.requestAccess()}
                    case 2:
                        ForEach(Direction.allCases,id:\.self){direction in Picker(L(direction.rawValue),selection:Binding(get:{model.preferences.bindings[direction] ?? .none},set:{value in model.update{$0.bindings[direction]=value}})){ForEach(SortAction.allCases,id:\.self){Text($0.label).tag($0)}}}
                        PracticeCard(model:model)
                    case 3:
                        Picker(L("mode"),selection:binding(\.mode)){ForEach(CatalogMode.allCases,id:\.self){Text(L($0 == .all ? "ungrouped":$0.rawValue)).tag($0)}}
                        if model.preferences.mode == .batch{PositiveInteger(label:L("batch_size"),value:binding(\.batchSize))}
                        Picker(L("asset_order"),selection:binding(\.assetOrder)){ForEach(AssetOrder.allCases,id:\.self){Text(L($0.rawValue)).tag($0)}}
                        Picker(L("catalog_order"),selection:binding(\.catalogOrder)){ForEach(CatalogOrder.allCases,id:\.self){Text(L($0.rawValue)).tag($0)}}
                        toggle("include_videos",\.eligibility.videos);toggle("include_screenshots",\.eligibility.screenshots);toggle("include_recordings",\.eligibility.recordings)
                    case 4:
                        toggle("system_favorites",\.systemFavorites);toggle("quick_albums",\.quickAlbums);toggle("favorite_counts",\.favoriteCounts)
                    case 5:
                        toggle("show_date",\.creationDate);toggle("show_size",\.fileSize);toggle("show_filename",\.filename);toggle("availability",\.availability)
                        toggle("autoplay",\.autoplay);toggle("audio",\.audio);toggle("loop",\.loop);toggle("always_scrubber",\.alwaysScrubber);toggle("auto_advance",\.autoAdvance);toggle("haptics",\.haptics)
                    case 6:
                        toggle("achievement_display",\.achievements);toggle("achievement_animations",\.achievementAnimation);toggle("congratulations",\.congratulations)
                    default:
                        ReminderToggle(model:model);PositiveInteger(label:L("notification_threshold"),value:binding(\.notificationThreshold),minimum:0);PositiveInteger(label:L("frequency"),value:binding(\.notificationFrequencyDays),maximum:365);ReminderTime(model:model);Text(L("approximate")).font(.caption)
                    }
                }}
                HStack{Button(L("back")){if step>0{step-=1}else{customize=false}};Spacer();Button(L("skip")){if step==7{finish()}else{step+=1}};Button(L("continue_label")){if step==7{finish()}else{step+=1}}.buttonStyle(.borderedProminent)}
            }
        }.padding(24)
    }
}
