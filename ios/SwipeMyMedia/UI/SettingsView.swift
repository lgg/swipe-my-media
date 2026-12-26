import SwiftUI
import UserNotifications
import UIKit
import UniformTypeIdentifiers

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
    @State var resetSwipes=false
    @State var resetNavigation=false
    @Environment(\.openURL) var openURL
    @Environment(\.colorScheme) var colors
    let categories=["general","appearance","sorting","playback","album_favorites","achievements","notifications","help_data"]
    private func binding<T>(_ path:WritableKeyPath<Preferences,T>)->Binding<T> {
        Binding(get:{model.preferences[keyPath:path]},set:{value in model.update{$0[keyPath:path]=value}})
    }
    private func item<V:View>(_ id:String,_ group:String,@ViewBuilder _ content:()->V)->SettingItem{SettingItem(id:id,group:group,view:AnyView(content()))}
    private func toggle(_ id:String,_ group:String,_ key:WritableKeyPath<Preferences,Bool>)->SettingItem {
        item(id,group){Toggle(L(id),isOn:binding(key))}
    }
    private func choice<T:Hashable>(_ id:String,_ group:String,_ key:WritableKeyPath<Preferences,T>,_ values:[T],_ label:@escaping(T)->String)->SettingItem{
        item(id,group){LabeledChoice(title:L(id),selection:binding(key),values:values,label:label)}
    }
    private func formatChoice(_ id:String,_ key:WritableKeyPath<Preferences,String>,_ values:[String])->SettingItem{
        item(id,"general"){FormatChoice(model:model,id:id,key:key,values:values)}
    }
    private var all:[SettingItem]{
        var rows=[SettingItem]()
        rows.append(item("language","general"){LockedLanguage()})
        rows.append(item("access","general"){VStack(alignment:.leading,spacing:10){
            Text(L("app_permissions")).font(.headline)
            MediaAccessButton(model:model)
            Button(L("open_app_permissions")){if let url=URL(string:UIApplication.openSettingsURLString){openURL(url)}}.buttonStyle(.bordered)
        }})
        rows.append(formatChoice("date_format",\.dateFormat,["automatic","yyyy-MM-dd","dd.MM.yyyy","MM/dd/yyyy","dd/MM/yyyy","yyyy/MM/dd"]))
        rows.append(formatChoice("time_format",\.timeFormat,["automatic","12","24"]))
        rows.append(choice("theme","appearance",\.theme,Theme.allCases){L($0.rawValue)})
        rows.append(item("accent","appearance"){AccentChoices(model:model)})
        rows.append(toggle("bottom_nav","appearance",\.bottomNavigation))
        rows.append(item("navigation","appearance"){NavigationChoices(model:model)})
        if #available(iOS 26.0,*){rows.append(toggle("liquid_glass","appearance",\.liquidGlass))}
        for direction in Direction.allCases{
            rows.append(item(direction.rawValue,"sorting"){SwipeChoice(model:model,direction:direction)})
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
            toggle("hide_completed","sorting",\.hideCompleted),toggle("action_buttons","sorting",\.actionButtons),toggle("swipe_action_labels","sorting",\.swipeActionLabels),toggle("haptics","sorting",\.haptics),
            toggle("show_progress","playback",\.progress),toggle("show_date","playback",\.creationDate),toggle("show_size","playback",\.fileSize),toggle("show_filename","playback",\.filename),item("availability","playback"){VStack(alignment:.leading){Toggle(L("availability"),isOn:binding(\.availability));Text(L("availability_explanation")).font(.caption).foregroundStyle(.secondary)}},
            toggle("autoplay","playback",\.autoplay),toggle("audio","playback",\.audio),toggle("loop","playback",\.loop),item("always_scrubber","playback"){VStack(alignment:.leading){Toggle(L("always_scrubber"),isOn:binding(\.alwaysScrubber));Text(L("scrubber_explanation")).font(.caption).foregroundStyle(.secondary)}},item("auto_advance","playback"){VStack(alignment:.leading){Toggle(L("auto_advance"),isOn:binding(\.autoAdvance));Text(L("auto_advance_explanation")).font(.caption).foregroundStyle(.secondary)}},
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
        rows.append(item("wizard","help_data"){Button(L("wizard"),action:wizard).buttonStyle(.bordered).controlSize(.large)})
        rows.append(item("reset_gestures","help_data"){Button(L("reset_gestures")){resetSwipes=true}.buttonStyle(.bordered).controlSize(.large)})
        rows.append(item("reset_navigation","help_data"){Button(L("reset_navigation")){resetNavigation=true}.buttonStyle(.bordered).controlSize(.large)})
        rows.append(item("reset_sorting","help_data"){Button(L("reset_sorting")){resetSorting=true}.buttonStyle(.bordered).controlSize(.large)})
        rows.append(item("reset_settings","help_data"){Button(L("reset_settings")){reset=true}.buttonStyle(.bordered).controlSize(.large)})
        rows.append(item("about","help_data"){VStack(spacing:16){
            Image("Brand").resizable().frame(width:70,height:70)
            Text(L("app_name")+" "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")).font(.headline)
            Button(L("send_feedback")){if let url=URL(string:"https://t.me/f_contact_bot"){openURL(url)}}.buttonStyle(.borderedProminent).controlSize(.large)
            HStack(spacing:4){Text(L("created_by_prefix"));Button{if let url=URL(string:"https://github.com/lgg"){openURL(url)}}label:{Text("lgg").underline()}.buttonStyle(.plain).accessibilityAddTraits(.isLink)}
            Button(L("star")){if let url=URL(string:"https://github.com/lgg/swipe-my-media"){openURL(url)}}.buttonStyle(.bordered).controlSize(.large)
        }.frame(maxWidth:.infinity).padding(.vertical,12)})
        return rows
    }
    private func matches(_ row:SettingItem)->Bool{
        func normalize(_ value:String)->String{value.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:.current)}
        let haystack=normalize(L(row.id)+" "+L(row.group)+" "+L("keywords_"+row.id)+(Direction.allCases.contains(where:{$0.rawValue==row.id}) ? " "+L("swipe_"+row.id):""))
        return normalize(query).split(whereSeparator:{ $0.isWhitespace }).allSatisfy{haystack.contains($0)}
    }
    var body:some View {
        VStack(spacing:8){
            TextField(L("search_settings"),text:$query).textFieldStyle(.roundedBorder)
            ScrollView(.horizontal,showsIndicators:false){HStack{ForEach(categories,id:\.self){group in Button(L(group)){category=group;query="";target=nil}.buttonStyle(.bordered).tint(category==group ? Color.interactiveAccent(model.preferences.accent,scheme:colors):.secondary)}}}
            ScrollViewReader{proxy in
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:16){
                        if !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{
                            ForEach(all.filter(matches)){row in
                                Button{category=row.group;query="";target=row.id}label:{VStack(alignment:.leading){Text(Direction.allCases.contains(where:{$0.rawValue==row.id}) ? L("swipe_"+row.id):L(row.id));Text(L(row.group)).font(.caption).foregroundStyle(.secondary)}.frame(maxWidth:.infinity,alignment:.leading)}.buttonStyle(.plain)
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
        .alert(L("reset_gestures"),isPresented:$resetSwipes){Button(L("reset"),role:.destructive){model.update{$0.reset(.swipes)}};Button(L("cancel"),role:.cancel){}}message:{Text(L("reset_gestures_prompt"))}
        .alert(L("reset_navigation"),isPresented:$resetNavigation){Button(L("reset"),role:.destructive){model.update{$0.reset(.navigation)}};Button(L("cancel"),role:.cancel){}}message:{Text(L("reset_navigation_prompt"))}
        .alert(L("sorting_reset_prompt"),isPresented:$resetSorting){Button(L("reset"),role:.destructive){model.resetSorting(Set(model.eligible.map(\.id)))};Button(L("cancel"),role:.cancel){}}
        .alert(L("settings_reset_prompt"),isPresented:$reset){Button(L("reset"),role:.destructive){model.update{$0=Preferences();$0.onboarded=true}};Button(L("cancel"),role:.cancel){}}
    }
}
struct AccentChoices:View{
    @ObservedObject var model:AppModel
    var body:some View{
        VStack(alignment:.leading,spacing:4){
            Text(L("accent"))
            ScrollView(.horizontal,showsIndicators:false){
                HStack(spacing:4){
                    ForEach(0..<5,id:\.self){index in
                        let palette:[UInt32]=[0x26B96A,0x409CFF,0xFF9F0A,0xF472B6,0xA78BFA]
                        let color=palette[index]
                        Button{model.update{$0.accent=color}}label:{Circle().fill(Color(rgb:color)).frame(width:32,height:32).overlay(Circle().strokeBorder(.primary,lineWidth:model.preferences.accent==color ? 3:0)).frame(width:44,height:44)}.buttonStyle(.plain)
                            .accessibilityLabel(L(["accent_emerald","accent_blue","accent_orange","accent_pink","accent_purple"][index]))
                            .accessibilityAddTraits(model.preferences.accent==color ? .isSelected:[])
                    }
                }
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
        }))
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
    private func toggle(_ title:String,_ key:WritableKeyPath<Preferences,Bool>)->some View{Toggle(L(title),isOn:binding(key))}
    var body:some View{
        VStack(spacing:16){
            if !customize{
                GeometryReader{geo in
                    ScrollView{
                        VStack(spacing:12){
                            Image("Brand").resizable().frame(width:100,height:100)
                            Text(L("app_name")).font(.largeTitle.bold()).multilineTextAlignment(.center)
                            Text(L("welcome_description")).multilineTextAlignment(.center).padding(.bottom,16)
                            if model.preferences.onboarded{Button(action:finish){Text(L("keep_settings")).frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.borderedProminent)}
                            else{Button{model.requestAccess();finish()}label:{Text(L("defaults")).frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.borderedProminent)}
                            Text(L(model.preferences.onboarded ? "welcome_keep":"welcome_defaults")).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.bottom,8)
                            Button{customize=true}label:{Text(L("customize")).frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.bordered)
                            Text(L("welcome_customize")).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }.frame(maxWidth:480).frame(minHeight:geo.size.height)
                            .frame(maxWidth:.infinity)
                    }
                }
            }else{
                let labels=["appearance","access","wizard_swipes","wizard_catalogs","album_favorites","playback","achievements","notifications"]
                let descriptions=["wizard_appearance_description","wizard_access_description","wizard_swipes_description","wizard_catalogs_description","wizard_albums_description","wizard_playback_description","wizard_achievements_description","wizard_notifications_description"]
                ProgressView(value:Double(step+1)/Double(labels.count))
                ScrollView{VStack(alignment:.leading,spacing:14){
                    Text(L(labels[step])).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(L(descriptions[step])).font(.subheadline)
                    switch step{
                    case 0:
                        LockedLanguage()
                        LabeledChoice(title:L("theme"),selection:binding(\.theme),values:Theme.allCases,label:{L($0.rawValue)})
                        AccentChoices(model:model)
                        FormatChoice(model:model,id:"date_format",key:\.dateFormat,values:["automatic","yyyy-MM-dd","dd.MM.yyyy","MM/dd/yyyy","dd/MM/yyyy","yyyy/MM/dd"])
                        FormatChoice(model:model,id:"time_format",key:\.timeFormat,values:["automatic","12","24"])
                        toggle("bottom_nav",\.bottomNavigation)
                        NavigationChoices(model:model)
                        if #available(iOS 26.0,*){toggle("liquid_glass",\.liquidGlass)}
                    case 1:MediaAccessButton(model:model)
                    case 2:
                        ForEach(Direction.allCases,id:\.self){direction in SwipeChoice(model:model,direction:direction)}
                        LabeledChoice(title:L("sensitivity"),selection:binding(\.sensitivity),values:Sensitivity.allCases,label:{L($0.rawValue)})
                        toggle("swipe_action_labels",\.swipeActionLabels)
                        toggle("action_buttons",\.actionButtons)
                        Text(L("wizard_demo")).font(.subheadline)
                        PracticeCard(model:model)
                    case 3:
                        LabeledChoice(title:L("mode"),selection:binding(\.mode),values:CatalogMode.allCases,label:{L($0 == .all ? "ungrouped":$0.rawValue)})
                        if model.preferences.mode == .batch{PositiveInteger(label:L("batch_size"),value:binding(\.batchSize))}
                        LabeledChoice(title:L("asset_order"),selection:binding(\.assetOrder),values:AssetOrder.allCases,label:{L($0.rawValue)})
                        LabeledChoice(title:L("catalog_order"),selection:binding(\.catalogOrder),values:CatalogOrder.allCases,label:{L($0.rawValue)})
                        LabeledChoice(title:L("catalog_layout"),selection:binding(\.grid),values:[true,false],label:{L($0 ? "grid":"list")})
                        toggle("hide_completed",\.hideCompleted)
                        PositiveInteger(label:L("shuffle_count"),value:binding(\.shuffleLimitCount),minimum:0)
                        PositiveInteger(label:L("shuffle_minutes"),value:binding(\.shuffleLimitMinutes),minimum:0,maximum:1440)
                        toggle("include_videos",\.eligibility.videos);toggle("include_screenshots",\.eligibility.screenshots);toggle("include_recordings",\.eligibility.recordings)
                    case 4:
                        toggle("system_favorites",\.systemFavorites);toggle("quick_albums",\.quickAlbums);toggle("favorite_counts",\.favoriteCounts)
                        LabeledChoice(title:L("album_order"),selection:binding(\.albumOrder),values:AlbumOrder.allCases,label:{L($0.rawValue)})
                    case 5:
                        toggle("show_progress",\.progress);toggle("show_date",\.creationDate);toggle("show_size",\.fileSize);toggle("show_filename",\.filename);toggle("availability",\.availability)
                        Text(L("availability_explanation")).font(.caption).foregroundStyle(.secondary)
                        toggle("autoplay",\.autoplay);toggle("audio",\.audio);toggle("loop",\.loop);toggle("always_scrubber",\.alwaysScrubber)
                        Text(L("scrubber_explanation")).font(.caption).foregroundStyle(.secondary)
                        toggle("auto_advance",\.autoAdvance)
                        Text(L("auto_advance_explanation")).font(.caption).foregroundStyle(.secondary)
                        toggle("haptics",\.haptics)
                    case 6:
                        toggle("achievement_display",\.achievements);toggle("achievement_animations",\.achievementAnimation);toggle("congratulations",\.congratulations)
                        if model.storyOffers>0{toggle("story_offer",\.stories)}
                    default:
                        ReminderToggle(model:model);PositiveInteger(label:L("notification_threshold"),value:binding(\.notificationThreshold),minimum:0);PositiveInteger(label:L("frequency"),value:binding(\.notificationFrequencyDays),maximum:365);ReminderTime(model:model);Text(L("approximate")).font(.caption)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)}.id(step)
                HStack{Button(L("back")){if step>0{step-=1}else{customize=false}};Spacer();Button(L("skip")){if step==7{finish()}else{step+=1}};Button(L(step==7 ? "finish_setup":"continue_label")){if step==7{finish()}else{step+=1}}.buttonStyle(.borderedProminent)}
            }
        }.padding(24)
    }
}

private struct LabeledChoice<Value:Hashable>:View{
    let title:String
    @Binding var selection:Value
    let values:[Value]
    let label:(Value)->String
    var body:some View{
        VStack(alignment:.leading,spacing:5){
            Text(title).font(.subheadline)
            Picker(title,selection:$selection){ForEach(values,id:\.self){value in Text(label(value)).tag(value)}}
                .pickerStyle(.menu).labelsHidden().accessibilityLabel(title)
                .frame(maxWidth:.infinity,alignment:.leading)
                .padding(.vertical,4).background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
        }
    }
}
private struct LockedLanguage:View{
    var body:some View{
        VStack(alignment:.leading,spacing:5){
            Text(L("language")).font(.subheadline)
            Text(L("language_english"))
                .foregroundStyle(.secondary)
                .frame(maxWidth:.infinity,minHeight:44,alignment:.leading).padding(.horizontal,12)
                .background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(.secondary.opacity(0.45),lineWidth:1))
                .accessibilityLabel(L("language")).accessibilityValue(L("language_english")).accessibilityHint(L("language_locked"))
        }
    }
}
private struct FormatChoice:View{
    @ObservedObject var model:AppModel
    let id:String
    let key:WritableKeyPath<Preferences,String>
    let values:[String]
    private var selection:Binding<String>{
        Binding<String>(
            get:{model.preferences[keyPath:key]},
            set:{value in model.update{preferences in preferences[keyPath:key]=value}}
        )
    }
    private func optionLabel(_ value:String)->String{
        switch value{
        case "automatic":return L("automatic")
        case "12":return L("time_12")
        case "24":return L("time_24")
        default:return value
        }
    }
    private var preview:String{dateTimeText(Date(),preferences:model.preferences)}
    var body:some View{
        VStack(alignment:.leading,spacing:4){
            LabeledChoice<String>(title:L(id),selection:selection,values:values,label:optionLabel)
            Text(preview).font(.caption).foregroundStyle(.secondary)
        }
    }
}
private struct SwipeChoice:View{
    @ObservedObject var model:AppModel
    let direction:Direction
    var body:some View{
        let selection=Binding<SortAction>(get:{model.preferences.bindings[direction] ?? .none},set:{value in model.update{$0.bindings[direction]=value}})
        LabeledChoice<SortAction>(title:L("swipe_"+direction.rawValue),selection:selection,values:SortAction.allCases,label:{$0.label})
    }
}
private struct MediaAccessButton:View{
    @ObservedObject var model:AppModel
    var body:some View{
        VStack(alignment:.leading,spacing:6){
            Button(L("grant_access")){model.requestAccess()}.buttonStyle(.borderedProminent).controlSize(.large)
            if model.fullAccess{Text(L("access_full")).font(.caption).foregroundStyle(.secondary)}
            else if model.access{Text(L("limited")).font(.caption).foregroundStyle(.secondary)}
        }
    }
}
private struct NavigationChoices:View{
    @ObservedObject var model:AppModel
    @State private var dragged:Section?
    private let type=UTType(exportedAs:"io.github.lgg.swipemymedia.navigation-section")
    private func move(_ source:Section,_ target:Section){
        model.update{$0.moveSection(source,to:target)}
    }
    private func row(_ section:Section,enabled:Bool)->some View{
        Toggle(section.label,isOn:Binding(get:{model.preferences.sections.contains(section)},set:{value in model.update{$0.setSection(section,enabled:value)}})).disabled(section == .home)
    }
    private func activeRow(_ section:Section)->some View{
        HStack(spacing:8){
            AppIcon(mark:.reorder,label:L("reorder")).frame(width:44,height:44)
                .contentShape(Rectangle()).onDrag{
                    dragged=section
                    let provider=NSItemProvider()
                    provider.registerDataRepresentation(forTypeIdentifier:type.identifier,visibility:.ownProcess){completion in
                        completion(Data(section.rawValue.utf8),nil);return nil
                    }
                    return provider
                }
                .accessibilityHidden(true)
            row(section,enabled:true)
        }.contentShape(Rectangle())
        .onDrop(of:[type],delegate:NavigationDrop(target:section,dragged:$dragged,move:move))
        .accessibilityAction(named:Text(L("move_up"))){
            if let index=model.preferences.sections.firstIndex(of:section),index>0{move(section,model.preferences.sections[index-1])}
        }
        .accessibilityAction(named:Text(L("move_down"))){
            if let index=model.preferences.sections.firstIndex(of:section),index+1<model.preferences.sections.count{move(section,model.preferences.sections[index+1])}
        }
    }
    var body:some View{
        VStack(alignment:.leading,spacing:8){
            Text(L("navigation_enabled")).font(.headline)
            ForEach(model.preferences.sections,id:\.self){section in activeRow(section)}
            let disabled=Section.allCases.filter{!model.preferences.sections.contains($0)}
            if !disabled.isEmpty{
                Text(L("navigation_disabled")).font(.headline).padding(.top,8)
                ForEach(disabled,id:\.self){section in row(section,enabled:false)}
            }
        }
    }
}
private struct NavigationDrop:DropDelegate{
    let target:Section
    @Binding var dragged:Section?
    let move:(Section,Section)->Void
    func dropEntered(info:DropInfo){if let dragged,dragged != target{move(dragged,target)}}
    func dropUpdated(info:DropInfo)->DropProposal?{DropProposal(operation:.move)}
    func performDrop(info:DropInfo)->Bool{let valid=dragged != nil;dragged=nil;return valid}
}
