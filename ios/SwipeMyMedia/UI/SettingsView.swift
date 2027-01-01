import SwiftUI
import UserNotifications
import UIKit
import Photos

private struct SearchFrameKey:PreferenceKey{
    static var defaultValue:CGRect = .zero
    static func reduce(value:inout CGRect,nextValue:()->CGRect){value=nextValue()}
}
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
    @FocusState private var searchFocused:Bool
    @State var target:String?
    @State private var searchFrame:CGRect = .zero
    @State private var scrollRequest=UUID()
    @State var reset=false
    @State var resetSorting=false
    @State private var resetTargets=[AssetRow]()
    @State var resetSwipes=false
    @State var resetNavigation=false
    @Environment(\.openURL) var openURL
    @Environment(\.colorScheme) var colors
    @ScaledMetric(relativeTo:.headline) private var aboutNameSize:CGFloat=22
    let categories=["general","appearance","sorting","playback","album_favorites","achievements","notifications","about"]
    private func binding<T>(_ path:WritableKeyPath<Preferences,T>)->Binding<T> {
        Binding(get:{model.preferences[keyPath:path]},set:{value in model.update{$0[keyPath:path]=value}})
    }
    private func item<V:View>(_ id:String,_ group:String,@ViewBuilder _ content:()->V)->SettingItem{SettingItem(id:id,group:group,view:AnyView(content()))}
    private func toggle(_ id:String,_ group:String,_ key:WritableKeyPath<Preferences,Bool>)->SettingItem {
        item(id,group){SettingsToggleRow(title:L(id),isOn:binding(key))}
    }
    private func explanatoryToggle(_ id:String,_ group:String,_ key:WritableKeyPath<Preferences,Bool>,_ helper:String)->SettingItem{
        item(id,group){SettingsToggleRow(title:L(id),helper:L(helper),isOn:binding(key))}
    }
    private func choice<T:Hashable>(_ id:String,_ group:String,_ key:WritableKeyPath<Preferences,T>,_ values:[T],_ label:@escaping(T)->String)->SettingItem{
        item(id,group){LabeledChoice(title:L(id),selection:binding(key),values:values,label:label)}
    }
    private func formatChoice(_ id:String,_ key:WritableKeyPath<Preferences,String>,_ values:[String])->SettingItem{
        item(id,"general"){FormatChoice(model:model,id:id,key:key,values:values)}
    }
    private var all:[SettingItem]{
        var rows=[SettingItem]()
        rows.append(item("language","general"){LockedLanguage(showHeading:false)})
        rows.append(item("access","general"){MediaAccessButton(model:model)})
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
        rows.append(item("batch_size","sorting"){VStack(alignment:.leading,spacing:4){PositiveInteger(label:L("batch_size"),value:binding(\.batchSize));Text(L("batch_size_helper")).font(.caption).foregroundStyle(.secondary)}})
        rows.append(item("shuffle_count","sorting"){PositiveInteger(label:L("shuffle_count"),value:binding(\.shuffleLimitCount),minimum:0)})
        rows.append(item("shuffle_minutes","sorting"){VStack(alignment:.leading,spacing:4){PositiveInteger(label:L("shuffle_minutes"),value:binding(\.shuffleLimitMinutes),minimum:0,maximum:1440);Text(L("shuffle_helper")).font(.caption).foregroundStyle(.secondary)}})
        rows.append(choice("asset_order","sorting",\.assetOrder,AssetOrder.allCases){L($0.rawValue)})
        rows.append(choice("catalog_order","sorting",\.catalogOrder,CatalogOrder.allCases){L($0.rawValue)})
        rows += [
            toggle("include_videos","sorting",\.eligibility.videos),toggle("include_screenshots","sorting",\.eligibility.screenshots),toggle("include_recordings","sorting",\.eligibility.recordings),
            toggle("hide_completed","sorting",\.hideCompleted),toggle("action_buttons","sorting",\.actionButtons),toggle("swipe_action_labels","sorting",\.swipeActionLabels),explanatoryToggle("haptics","sorting",\.haptics,"haptics_helper"),toggle("confirm_individual_returns","sorting",\.confirmIndividualReturns),
            toggle("show_progress","playback",\.progress),toggle("show_date","playback",\.creationDate),toggle("show_size","playback",\.fileSize),toggle("show_filename","playback",\.filename),explanatoryToggle("availability","playback",\.availability,"availability_explanation"),
            toggle("autoplay","playback",\.autoplay),toggle("audio","playback",\.audio),toggle("loop","playback",\.loop),explanatoryToggle("always_scrubber","playback",\.alwaysScrubber,"scrubber_explanation"),explanatoryToggle("auto_advance","playback",\.autoAdvance,"auto_advance_explanation"),
            explanatoryToggle("quick_albums","album_favorites",\.quickAlbums,"quick_albums_helper"),toggle("system_favorites","album_favorites",\.systemFavorites),explanatoryToggle("favorite_counts","album_favorites",\.favoriteCounts,"favorite_counts_helper"),
            choice("album_order","album_favorites",\.albumOrder,AlbumOrder.allCases){L($0.rawValue)},
            toggle("achievement_display","achievements",\.achievements),toggle("achievement_animations","achievements",\.achievementAnimation),toggle("congratulations","achievements",\.congratulations)
        ]
        if model.storyOffers>0{rows.append(toggle("story_offer","achievements",\.stories))}
        rows.append(item("notification_intro","notifications"){Text(L("notification_intro")).font(.caption)})
        rows.append(item("notification_enabled","notifications"){ReminderToggle(model:model)})
        rows.append(item("notification_threshold","notifications"){PositiveInteger(label:L("notification_threshold"),value:binding(\.notificationThreshold),minimum:0)})
        rows.append(item("frequency","notifications"){PositiveInteger(label:L("frequency"),value:binding(\.notificationFrequencyDays),maximum:365)})
        rows.append(item("preferred_time","notifications"){ReminderTime(model:model)})
        rows.append(item("approximate","notifications"){Text(L("approximate")).font(.caption)})
        rows.append(item("wizard","general"){Button(L("wizard"),action:wizard).buttonStyle(.bordered).controlSize(.large)})
        rows.append(item("reset_gestures","general"){Button(L("reset_gestures")){resetSwipes=true}.buttonStyle(.bordered).controlSize(.large)})
        rows.append(item("reset_navigation","general"){Button(L("reset_navigation")){resetNavigation=true}.buttonStyle(.bordered).controlSize(.large)})
        rows.append(item("reset_sorting","general"){Button(L("reset_sorting")){let ids=Set(model.eligible.map(\.id));resetTargets=model.rows.filter{ids.contains($0.id)};resetSorting=true}.buttonStyle(.bordered).controlSize(.large)})
        rows.append(item("reset_settings","general"){Button(L("reset_settings")){reset=true}.buttonStyle(.bordered).controlSize(.large)})
        rows.append(item("about","about"){VStack(spacing:16){
            VStack(spacing:2){Image("Brand").resizable().interpolation(.high).scaledToFit().frame(width:96,height:96);Text(L("app_name")).font(.system(size:aboutNameSize,weight:.semibold));Text(String(format:L("version_label"),Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")).font(.caption)}
            Button{if let url=URL(string:"https://t.me/f_contact_bot"){openURL(url)}}label:{AboutButtonLabel(title:L("send_feedback"),icon:"bubble.left")}.buttonStyle(.borderedProminent)
            Button{if let url=URL(string:"https://github.com/lgg/swipe-my-media"){openURL(url)}}label:{AboutButtonLabel(title:L("star"),icon:"star")}.buttonStyle(.bordered)
            HStack(spacing:4){Text(L("created_by_prefix"));Button{if let url=URL(string:"https://github.com/lgg"){openURL(url)}}label:{Text("lgg").underline()}.buttonStyle(.plain).accessibilityAddTraits(.isLink)}
        }.frame(maxWidth:.infinity)})
        let order=["language","access","source","recursive","date_format","time_format","wizard","reset_gestures","reset_navigation","reset_sorting","reset_settings","theme","accent","liquid_glass","bottom_nav","navigation","up","down","left","right","sensitivity","include_videos","include_screenshots","include_recordings","hide_completed","mode","batch_size","asset_order","catalog_order","shuffle_count","shuffle_minutes","action_buttons","swipe_action_labels","haptics","confirm_individual_returns","show_progress","show_date","show_size","show_filename","availability","autoplay","audio","loop","always_scrubber","auto_advance","album_order","quick_albums","system_favorites","favorite_counts","achievement_display","achievement_animations","congratulations","story_offer","notification_intro","notification_enabled","notification_threshold","frequency","preferred_time","approximate","about"]
        return rows.sorted{(order.firstIndex(of:$0.id) ?? Int.max)<(order.firstIndex(of:$1.id) ?? Int.max)}
    }
    private let headings=["language":"language","access":"app_permissions","notification_intro":"heading_background_checks","source":"heading_media_library","date_format":"heading_date_time","wizard":"heading_setup","reset_gestures":"heading_reset","theme":"heading_theme_accent","bottom_nav":"heading_navigation","up":"heading_swipe_gestures","include_videos":"heading_included_media","hide_completed":"heading_catalog_org","asset_order":"heading_sort_order","shuffle_count":"heading_shuffle","action_buttons":"heading_feedback","show_progress":"heading_media_info","autoplay":"heading_video","auto_advance":"heading_after_playback","album_order":"heading_albums","system_favorites":"heading_favorites","achievement_display":"heading_display","congratulations":"heading_celebrations","notification_enabled":"heading_reminders","notification_threshold":"heading_conditions","frequency":"heading_schedule"]
    private let sectionBySetting=["language":"language","access":"app_permissions","source":"heading_media_library","recursive":"heading_media_library","date_format":"heading_date_time","time_format":"heading_date_time","wizard":"heading_setup","reset_gestures":"heading_reset","reset_navigation":"heading_reset","reset_sorting":"heading_reset","reset_settings":"heading_reset","theme":"heading_theme_accent","accent":"heading_theme_accent","liquid_glass":"heading_theme_accent","bottom_nav":"heading_navigation","navigation":"heading_navigation","up":"heading_swipe_gestures","down":"heading_swipe_gestures","left":"heading_swipe_gestures","right":"heading_swipe_gestures","sensitivity":"heading_swipe_gestures","include_videos":"heading_included_media","include_screenshots":"heading_included_media","include_recordings":"heading_included_media","mode":"heading_catalog_org","batch_size":"heading_catalog_org","hide_completed":"heading_catalog_org","asset_order":"heading_sort_order","catalog_order":"heading_sort_order","shuffle_count":"heading_shuffle","shuffle_minutes":"heading_shuffle","action_buttons":"heading_feedback","swipe_action_labels":"heading_feedback","haptics":"heading_feedback","confirm_individual_returns":"heading_feedback","show_progress":"heading_media_info","show_date":"heading_media_info","show_size":"heading_media_info","show_filename":"heading_media_info","availability":"heading_media_info","autoplay":"heading_video","audio":"heading_video","loop":"heading_video","always_scrubber":"heading_video","auto_advance":"heading_after_playback","album_order":"heading_albums","quick_albums":"heading_albums","system_favorites":"heading_favorites","favorite_counts":"heading_favorites","achievement_display":"heading_display","achievement_animations":"heading_display","congratulations":"heading_celebrations","story_offer":"heading_celebrations","notification_intro":"heading_background_checks","notification_enabled":"heading_reminders","notification_threshold":"heading_conditions","frequency":"heading_schedule","preferred_time":"heading_schedule","approximate":"heading_schedule"]
    private func title(_ row:SettingItem)->String{
        if row.id=="access"{return L("app_permissions")}
        return Direction.allCases.contains(where:{$0.rawValue==row.id}) ? L("swipe_"+row.id):L(row.id)
    }
    private func changeQuery(_ value:String){query=value;target=nil;scrollRequest=UUID()}
    private func matches(_ row:SettingItem)->Bool{
        func normalize(_ value:String)->String{value.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:.current)}
        let haystack=normalize(title(row)+" "+L(row.id)+" "+L(row.group)+" "+(sectionBySetting[row.id].map{L($0)} ?? "")+" "+L("keywords_"+row.id))
        return normalize(query).split(whereSeparator:{ $0.isWhitespace }).allSatisfy{haystack.contains($0)}
    }
    var body:some View {
        VStack(spacing:12){
            HStack(spacing:8){
                AppIcon(mark:.search,label:L("search_settings"),color:.secondary).accessibilityHidden(true).onTapGesture{searchFocused=true}
                TextField(L("search_settings"),text:Binding(get:{query},set:changeQuery))
                    .frame(minHeight:44)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .onSubmit{searchFocused=false}
                if !query.isEmpty {
                    Button{changeQuery("")}label:{
                        AppIcon(mark:.close,label:L("clear_search"),color:.secondary).frame(width:44,height:44)
                    }.buttonStyle(.plain).accessibilityLabel(L("clear_search"))
                }
            }
            .padding(.leading,12).padding(.trailing,query.isEmpty ? 12:2)
            .frame(minHeight:48)
            .background(colors == .dark ? Color(rgb:0x171717):Color(rgb:0xF0F0F0),in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(searchFocused ? Color.interactiveAccent(model.preferences.accent,scheme:colors):Color.secondary.opacity(0.35),lineWidth:1))
            .background(GeometryReader{geo in Color.clear.preference(key:SearchFrameKey.self,value:geo.frame(in:.global))})
            .padding(.horizontal,16)
            ScrollView(.horizontal,showsIndicators:false){HStack{ForEach(categories,id:\.self){group in Button(L(group)){searchFocused=false;category=group;changeQuery("")}.buttonStyle(.bordered).tint(category==group ? Color.interactiveAccent(model.preferences.accent,scheme:colors):.secondary)}}.padding(.horizontal,16)}
            ScrollViewReader{proxy in
                GutterScrollView{
                    LazyVStack(alignment:.leading,spacing:16){
                        Color.clear.frame(height:0).id("settings-top").padding(.bottom,-16)
                        if !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{
                            let results=all.filter(matches)
                            if results.isEmpty{Text(L("no_settings_results")).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading).padding(6)}
                            ForEach(results){row in
                                Button{searchFocused=false;category=row.group;query="";target=row.id;scrollRequest=UUID()}label:{VStack(alignment:.leading){Text(title(row));Text(L(row.group)).font(.caption).foregroundStyle(.secondary)}.frame(maxWidth:.infinity,alignment:.leading)}.buttonStyle(.plain)
                            }
                        }else{
                            ForEach(all.filter{$0.group==category}){row in
                                VStack(alignment:.leading,spacing:4){if let heading=headings[row.id]{Text(L(heading)).font(.headline).frame(maxWidth:.infinity).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)};row.view}.frame(maxWidth:.infinity,alignment:.leading).background(target==row.id ? Color(rgb:model.preferences.accent).opacity(0.16):Color.clear).clipShape(RoundedRectangle(cornerRadius:8)).id(row.id)
                            }
                        }
                    }.padding(.top,12).padding(.bottom,8)
                }.scrollDismissesKeyboard(.interactively)
                .task(id:scrollRequest){
                    await Task.yield()
                    guard !Task.isCancelled else{return}
                    if let id=target{
                        withAnimation{proxy.scrollTo(id,anchor:.center)}
                        try? await Task.sleep(nanoseconds:1_800_000_000)
                        if !Task.isCancelled&&target==id{target=nil}
                    }else{proxy.scrollTo("settings-top",anchor:.top)}
                }
            }
        }
        .task{if model.settingsSwipeTarget{category="sorting";query="";target="up";scrollRequest=UUID();model.settingsSwipeTarget=false}}
        .contentShape(Rectangle())
        .onPreferenceChange(SearchFrameKey.self){searchFrame=$0}
        .simultaneousGesture(SpatialTapGesture(coordinateSpace:.global).onEnded{value in
            if searchFocused && !searchFrame.contains(value.location){searchFocused=false}
        })
        .alert(L("reset_gestures"),isPresented:$resetSwipes){Button(L("reset"),role:.destructive){model.update{$0.reset(.swipes)}};Button(L("cancel"),role:.cancel){}}message:{Text(L("reset_gestures_prompt"))}
        .alert(L("reset_navigation"),isPresented:$resetNavigation){Button(L("reset"),role:.destructive){model.update{$0.reset(.navigation)}};Button(L("cancel"),role:.cancel){}}message:{Text(L("reset_navigation_prompt"))}
        .alert(L("sorting_reset_prompt"),isPresented:$resetSorting){Button(L("reset"),role:.destructive){model.confirmReviewChange(resetTargets,queueReturn:false)};Button(L("cancel"),role:.cancel){}}
        .alert(L("settings_reset_prompt"),isPresented:$reset){Button(L("reset"),role:.destructive){model.update{$0=Preferences();$0.onboarded=true}};Button(L("cancel"),role:.cancel){}}
    }
}
struct SettingsToggleRow:View{
    let title:String
    var helper:String?=nil
    @Binding var isOn:Bool
    var body:some View{
        HStack(spacing:8){
            VStack(alignment:.leading,spacing:2){
                Text(title)
                if let helper{Text(helper).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)}
            }.frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true).accessibilityHidden(true)
            Toggle(title,isOn:$isOn).labelsHidden().fixedSize().frame(minWidth:44,minHeight:44).contentShape(Rectangle()).accessibilityLabel(title).accessibilityHint(helper ?? "")
        }.frame(minHeight:44)
    }
}
private struct AboutButtonLabel:View{
    let title:String
    let icon:String
    @ScaledMetric(relativeTo:.body) private var width:CGFloat=164
    @ScaledMetric(relativeTo:.body) private var size:CGFloat=16
    @ScaledMetric(relativeTo:.body) private var iconSize:CGFloat=20
    var body:some View{
        HStack(spacing:8){Image(systemName:icon).font(.system(size:iconSize));Text(title).font(.system(size:size)).multilineTextAlignment(.center)}
            .frame(idealWidth:width,maxWidth:width,minHeight:44)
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
        SettingsToggleRow(title:L("notification_enabled"),isOn:Binding(get:{model.preferences.notificationEnabled},set:{enabled in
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
    private func toggle(_ title:String,_ key:WritableKeyPath<Preferences,Bool>)->some View{SettingsToggleRow(title:L(title),isOn:binding(key))}
    var body:some View{
        VStack(spacing:16){
            if !customize{
                GeometryReader{geo in
                    GutterScrollView{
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
                ProgressView(value:Double(step+1)/Double(labels.count)).padding(.horizontal,16)
                GutterScrollView{VStack(alignment:.leading,spacing:14){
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
                ViewThatFits(in:.horizontal){
                    HStack{Button(L("back")){if step>0{step-=1}else{customize=false}};Spacer();Button(L("skip")){if step==7{finish()}else{step+=1}};Button(L(step==7 ? "finish_setup":"continue_label")){if step==7{finish()}else{step+=1}}.buttonStyle(.borderedProminent)}
                    VStack(spacing:8){
                        Button(L(step==7 ? "finish_setup":"continue_label")){if step==7{finish()}else{step+=1}}.buttonStyle(.borderedProminent)
                        HStack{Button(L("back")){if step>0{step-=1}else{customize=false}};Spacer();Button(L("skip")){if step==7{finish()}else{step+=1}}}
                    }
                }.padding(.horizontal,16)
            }
        }.padding(.vertical,16)
    }
}

private struct LabeledChoice<Value:Hashable>:View{
    let title:String
    @Binding var selection:Value
    let values:[Value]
    let label:(Value)->String
    var body:some View{
        HStack(spacing:12){
            Text(title).font(.subheadline);Spacer(minLength:4)
            Menu{ForEach(values,id:\.self){value in Button{selection=value}label:{if selection==value{Label(label(value),systemImage:"checkmark")}else{Text(label(value))}}}}label:{HStack(spacing:6){Text(label(selection));Image(systemName:"chevron.down").font(.caption)}.padding(9).frame(minHeight:44).background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:9))}
                .accessibilityLabel(title).accessibilityValue(label(selection))
        }
    }
}
private struct LockedLanguage:View{
    var showHeading=true
    var body:some View{
        VStack(alignment:.leading,spacing:5){
            if showHeading{Text(L("language")).font(.subheadline)}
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
    @Environment(\.colorScheme) private var colors
    var body:some View{
        VStack(alignment:.leading,spacing:10){
            switch model.mediaAuthorization{
            case .authorized:
                HStack(spacing:8){
                    Image(systemName:"checkmark.circle.fill")
                        .foregroundStyle(Color.interactiveAccent(0x26B96A,scheme:colors))
                        .font(.title3).accessibilityHidden(true)
                    Text(L("access_full")).font(.body.weight(.medium))
                }.frame(minHeight:44)
            default:
                if model.mediaAuthorization == .limited{
                    Text(L("access_limited")).foregroundStyle(.secondary)
                }else if model.mediaAuthorization == .denied || model.mediaAuthorization == .restricted{
                    Text(L(model.mediaAuthorization == .restricted ? "access_restricted":"access_denied")).foregroundStyle(.secondary)
                }
                Button{
                    model.requestAccess()
                }label:{
                    Text(L("grant_access")).frame(maxWidth:.infinity,minHeight:44)
                }.buttonStyle(.borderedProminent).controlSize(.regular)
                .disabled(model.mediaAuthorization == .restricted)
            }
            Button(action:model.openAppSettings){
                Text(L("open_app_permissions")).frame(maxWidth:.infinity,minHeight:44)
            }.buttonStyle(.bordered).controlSize(.regular)
        }
    }
}

// Read the enclosing native scroll viewport without replacing SwiftUI's scroll
// or its accessibility/indicator behavior. Only used for edge scrolling on drag.
private final class ScrollReference:ObservableObject{
    weak var view:UIScrollView?
    weak var anchor:UIView?
}
private final class ScrollProbeView:UIView{
    weak var reference:ScrollReference?
    func resolve(){
        guard let reference else{return}
        var node=superview
        while let current=node{
            if let scroll=current as? UIScrollView,window != nil{
                reference.view=scroll;reference.anchor=self;return
            }
            node=current.superview
        }
        if reference.anchor===self{reference.view=nil;reference.anchor=nil}
    }
    override func didMoveToSuperview(){super.didMoveToSuperview();resolve()}
    override func didMoveToWindow(){super.didMoveToWindow();resolve()}
    override func layoutSubviews(){super.layoutSubviews();resolve()}
}
private struct ScrollProbe:UIViewRepresentable{
    let reference:ScrollReference
    func makeUIView(context:Context)->ScrollProbeView{
        let v=ScrollProbeView();v.isUserInteractionEnabled=false;v.reference=reference;return v
    }
    func updateUIView(_ uiView:ScrollProbeView,context:Context){uiView.reference=reference;uiView.resolve()}
}
private struct NavigationFrameKey:PreferenceKey{
    static var defaultValue:CGRect = .zero
    static func reduce(value:inout CGRect,nextValue:()->CGRect){value=nextValue()}
}
private struct NavigationChoices:View{
    @ObservedObject var model:AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colors
    @ScaledMetric(relativeTo:.body) private var rowHeight:CGFloat=52
    @StateObject private var scroll=ScrollReference()
    @State private var listFrame:CGRect = .zero
    @State private var original:[Section]=[]
    @State private var draft:[Section]=[]
    @State private var dragged:Section?
    @State private var settlingSection:Section?
    private var settling:Bool{settlingSection != nil}
    @State private var fingerY:CGFloat=0
    @State private var grabY:CGFloat=0
    @State private var feedback=UISelectionFeedbackGenerator()
    @GestureState private var gestureActive=false
    private let spacing:CGFloat=6
    private var stride:CGFloat{rowHeight+spacing}
    private var source:[Section]{original.isEmpty ? model.preferences.sections:original}
    private var destination:[Section]{draft.isEmpty ? source:draft}
    private var motion:Animation?{reduceMotion ? nil:.interactiveSpring(response:0.23,dampingFraction:0.86)}
    private func tick(){
        guard model.preferences.haptics else{return}
        feedback.selectionChanged();feedback.prepare()
    }
    private func move(_ section:Section,_ offset:Int){
        guard dragged==nil,!settling else{return}
        let current=model.preferences.sections
        guard let index=current.firstIndex(of:section),current.indices.contains(index+offset)else{return}
        model.update{$0.moveSection(section,to:current[index+offset])}
    }
    private func row(_ section:Section)->some View{
        SettingsToggleRow(title:section.label,isOn:Binding(get:{model.preferences.sections.contains(section)},set:{enabled in model.update{$0.setSection(section,enabled:enabled)}}))
            .disabled(section == .home || dragged != nil || settling)
    }
    private func targetOffset(_ section:Section)->CGFloat{
        guard let from=source.firstIndex(of:section),let to=destination.firstIndex(of:section)else{return 0}
        return CGFloat(to-from)*stride
    }
    private func draggedOffset(_ section:Section)->CGFloat{
        guard let from=source.firstIndex(of:section)else{return 0}
        return max(0,min(CGFloat(max(0,source.count-1))*stride,fingerY-listFrame.minY-grabY))-CGFloat(from)*stride
    }
    private func updateTarget(){
        guard let section=dragged,let from=draft.firstIndex(of:section),!draft.isEmpty else{return}
        let target=NavigationOrder.targetSlot(offset:Double(fingerY-listFrame.minY-grabY),stride:Double(stride),count:draft.count,current:from)
        guard from != target else{return}
        withAnimation(motion){draft=NavigationOrder.moving(draft,section,to:target)}
        tick()
    }
    private func clearDrag(){
        var transaction=Transaction(animation:nil);transaction.disablesAnimations=true
        withTransaction(transaction){original=[];draft=[];dragged=nil;settlingSection=nil}
    }
    private func finish(commit:Bool){
        guard let section=dragged,!settling else{return}
        let expected=original
        if let order=NavigationOrder.committed(original:expected,proposed:draft,current:model.preferences.sections,completed:commit){
            model.update{if $0.sections==expected{$0.sections=order}}
        }
        let actual=model.preferences.sections
        guard Set(actual)==Set(expected) else{clearDrag();return}
        withAnimation(motion){draft=actual;settlingSection=section;dragged=nil}
    }
    private func dragGesture(_ section:Section)->some Gesture{
        DragGesture(minimumDistance:0,coordinateSpace:.global)
            .updating($gestureActive){_,state,_ in state=true}
            .onChanged{value in
                guard !settling else{return}
                if dragged==nil{
                    original=model.preferences.sections;draft=original
                    guard let index=original.firstIndex(of:section)else{return}
                    grabY=max(0,min(rowHeight,value.startLocation.y-listFrame.minY-CGFloat(index)*stride))
                    fingerY=value.location.y;dragged=section
                    if model.preferences.haptics{feedback.prepare();tick()}
                }
                guard dragged==section else{return}
                fingerY=value.location.y;updateTarget()
            }.onEnded{value in if dragged==section{fingerY=value.location.y;updateTarget();finish(commit:true)}}
    }
    private func activeRow(_ section:Section)->some View{
        let active=dragged==section || settlingSection==section
        return HStack(spacing:8){
            AppIcon(mark:.reorder,label:L("reorder")).frame(width:44,height:rowHeight)
                .contentShape(Rectangle()).highPriorityGesture(dragGesture(section))
                .accessibilityHidden(true)
            row(section)
        }
        .padding(.horizontal,8).frame(height:rowHeight)
        .background(active ? (colors == .dark ? Color(rgb:0x252525):Color.white):Color.clear,in:RoundedRectangle(cornerRadius:10))
        .shadow(color:active ? .black.opacity(0.22):.clear,radius:5,y:2)
        .offset(y:dragged==section ? draggedOffset(section):targetOffset(section))
        .zIndex(active ? 2:0)
        .accessibilityAction(named:Text(L("move_up"))){move(section,-1)}
        .accessibilityAction(named:Text(L("move_down"))){move(section,1)}
    }
    var body:some View{
        VStack(alignment:.leading,spacing:8){
            Text(L("navigation_enabled")).font(.headline)
            VStack(spacing:spacing){
                ForEach(source,id:\.self){section in activeRow(section)}
            }
            .background(GeometryReader{geo in Color.clear.preference(key:NavigationFrameKey.self,value:geo.frame(in:.global))})
            .background(ScrollProbe(reference:scroll))
            .onPreferenceChange(NavigationFrameKey.self){frame in listFrame=frame;if dragged != nil{updateTarget()}}
            .onChange(of:gestureActive){active in
                if !active{DispatchQueue.main.async{if !gestureActive && dragged != nil{finish(commit:false)}}}
            }
            .onDisappear{clearDrag()}
            .task(id:settlingSection){
                guard settlingSection != nil else{return}
                try? await Task.sleep(nanoseconds:reduceMotion ? 0:270_000_000)
                if !Task.isCancelled{clearDrag()}
            }
            .task(id:dragged){
                guard dragged != nil else{return}
                while !Task.isCancelled,dragged != nil{
                    if let view=scroll.view,let anchor=scroll.anchor{
                        let frame=view.convert(view.bounds,to:nil)
                        let windowY=anchor.convert(anchor.bounds,to:nil).minY+fingerY-listFrame.minY
                        let edge=min(CGFloat(48),frame.height/3)
                        let speed:CGFloat=windowY<frame.minY+edge ? -min(12,(frame.minY+edge-windowY)/4):windowY>frame.maxY-edge ? min(12,(windowY-frame.maxY+edge)/4):0
                        if speed != 0{
                            let minY = -view.adjustedContentInset.top
                            let maxY=max(minY,view.contentSize.height-view.bounds.height+view.adjustedContentInset.bottom)
                            let next=max(minY,min(maxY,view.contentOffset.y+speed))
                            if next != view.contentOffset.y{view.setContentOffset(CGPoint(x:view.contentOffset.x,y:next),animated:false)}
                        }
                    }
                    try? await Task.sleep(nanoseconds:16_000_000)
                }
            }
            let disabled=Section.allCases.filter{!model.preferences.sections.contains($0)}
            if !disabled.isEmpty{
                Text(L("navigation_disabled")).font(.headline).padding(.top,8)
                ForEach(disabled,id:\.self){section in row(section)}
            }
        }
    }
}
