import SwiftUI
import Photos
import AVKit
import PhotosUI
struct LivePhotoSurface:UIViewRepresentable{
    let photo:PHLivePhoto
    func makeUIView(context:Context)->PHLivePhotoView{let view=PHLivePhotoView();view.contentMode = .scaleAspectFit;return view}
    func updateUIView(_ uiView:PHLivePhotoView,context:Context){if uiView.livePhoto !== photo{uiView.livePhoto=photo;uiView.startPlayback(with:.hint)}}
}

func knownVolume(_ rows:[LifetimeRow])->Int64?{
    let trashed=rows.filter(\.trashed)
    return !trashed.isEmpty && trashed.allSatisfy{$0.trashBytes==nil} ? nil:trashed.compactMap(\.trashBytes).reduce(0,+)
}
func dateTimeText(_ value:Date,preferences:Preferences)->String{
    let date=DateFormatter(),time=DateFormatter()
    date.locale = .autoupdatingCurrent;time.locale = .autoupdatingCurrent
    if preferences.dateFormat=="automatic"{date.dateStyle = .medium}else{date.dateFormat=preferences.dateFormat}
    if preferences.timeFormat=="automatic"{time.timeStyle = .short}else{time.dateFormat=preferences.timeFormat=="24" ? "HH:mm":"h:mm a"}
    return date.string(from:value)+" "+time.string(from:value)
}
func byteText(_ bytes:Int64?)->String{
    guard let bytes else{return L("unknown_size")}
    let formatter=ByteCountFormatter();formatter.countStyle = .file
    return formatter.string(fromByteCount:bytes)
}
func countText(_ a:Int,_ b:Int)->String{String(format:L("count_total"),a,b)}
private struct GlassKey:EnvironmentKey{static let defaultValue=false}
extension EnvironmentValues{var appGlass:Bool{get{self[GlassKey.self]}set{self[GlassKey.self]=newValue}}}
struct NativeGlass:ViewModifier{
    @Environment(\.appGlass) var enabled
    @ViewBuilder func body(content:Content)->some View {
        if #available(iOS 26.0,*),enabled{content.glassEffect(.regular,in:Capsule())}else{content}
    }
}
struct IconButton:View{
    let mark:Mark;let label:String;let action:()->Void
    var body:some View{Button(action:action){AppIcon(mark:mark,label:label).frame(width:44,height:44)}.buttonStyle(.plain).accessibilityLabel(label).modifier(NativeGlass())}
}
struct Metric:View{
    let number:String;let label:String
    var body:some View{VStack(spacing:3){Text(number).font(.title2.monospacedDigit());Text(label).font(.caption).multilineTextAlignment(.center)}.frame(maxWidth:.infinity)}
}
struct SwipeRoot:View{
    @ObservedObject var model:AppModel
    @Environment(\.colorScheme) var colors
    @State private var wizard=false
    @State private var overflow=false
    @State private var analysisMode:Bool?=nil
    var body:some View{
        ZStack{
            (colors == .dark ? Color.black:Color(rgb:0xFAFAFA)).ignoresSafeArea()
            if !model.preferences.onboarded || wizard{SetupView(model:model){model.update{$0.onboarded=true};wizard=false}}
            else if let catalog=model.reviewSorted{SortedReview(model:model,catalog:catalog)}
            else if model.active != nil{Viewer(model:model)}
            else{
                VStack(spacing:0){
                    HStack{
                        Text(model.section.label).font(.title2.bold());Spacer()
                        if !model.preferences.bottomNavigation{ForEach(model.preferences.sections,id:\.self){section in IconButton(mark:section.icon,label:section.label){model.section=section}}}
                        IconButton(mark:.more,label:L("overflow")){overflow=true}
                            .popover(isPresented:$overflow){VStack{ForEach(Section.allCases,id:\.self){section in Button(section.label){model.section=section;overflow=false}.padding(8)}}.padding()}
                    }.padding(.horizontal,12)
                    Group{
                        switch model.section{
                        case .home: HomeView(model:model,analysis:{analysisMode=$0})
                        case .deletionQueue: TrashView(model:model)
                        case .statistics: Statistics(model:model)
                        case .settings: SettingsView(model:model,wizard:{wizard=true})
                        case .guide: GuideView(model:model)
                        case .history: ScrollView{LazyVStack(alignment:.leading,spacing:14){if model.history.isEmpty{Text(L("no_history"))};ForEach(model.history){row in HStack{AppIcon(mark:(SortAction(rawValue:row.action) ?? .none).icon,label:L(row.action));Text(L(row.action));Spacer();Text(dateTimeText(Date(timeIntervalSince1970:Double(row.eventTime)),preferences:model.preferences)).font(.caption)}}}.padding()}
                        case .achievements: AchievementsView(model:model)
                        }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                    if model.preferences.bottomNavigation{
                        HStack{
                            ForEach(model.preferences.sections,id:\.self){section in
                                Button{model.section=section}label:{
                                    AppIcon(mark:section.icon,label:section.label,color:model.section == section ? Color(rgb:model.preferences.accent):.secondary).frame(maxWidth:.infinity,minHeight:44)
                                }.buttonStyle(.plain).accessibilityLabel(section.label)
                            }
                        }.padding(.horizontal,8).background(colors == .dark ? Color(rgb:0x18181B):.white)
                    }
                }
            }
        }
        .sheet(isPresented:Binding(get:{analysisMode != nil},set:{if !$0{analysisMode=nil}})){if let analysisMode{AnalysisView(model:model,duplicates:analysisMode)}}
        .alert(L("library_complete"),isPresented:$model.celebrate){
            if model.preferences.stories{Button(L("share")){model.showStory=true}}
            Button(L("dismiss"),role:.cancel){}
        }
        .sheet(isPresented:$model.showStory){StoryView(model:model)}
        .alert(L("stop_story"),isPresented:Binding(get:{model.stopStoryPrompt && !model.celebrate && !model.showStory},set:{if !$0{model.stopStoryPrompt=false}})){
            Button(L("confirm")){model.update{$0.stories=false};model.stopStoryPrompt=false}
            Button(L("cancel"),role:.cancel){model.stopStoryPrompt=false}
        }
        .overlay(alignment:.top){if model.achievementNotice && model.preferences.achievements && model.preferences.achievementAnimation{HStack{AppIcon(mark:.award,label:L("achievement_unlocked"));Text(L("achievement_unlocked"))}.padding(12).background(.regularMaterial,in:Capsule()).transition(.opacity).allowsHitTesting(false)}}
        .animation(.easeInOut(duration:0.25),value:model.achievementNotice)
        .environment(\.appGlass,model.preferences.liquidGlass)
        .foregroundStyle(colors == .dark ? Color(rgb:0xE7E7E7):Color(rgb:0x18181B))
        .alert(L("app_name"),isPresented:Binding(get:{model.problem != nil},set:{if !$0{model.problem=nil}})){
            Button(L("dismiss"),role:.cancel){model.problem=nil}
        }message:{Text(model.problem ?? "")}
    }
}
struct HomeView:View{
    @ObservedObject var model:AppModel
    let analysis:(Bool)->Void
    @State private var scopePrompt:Scope?
    var overall:MediaRules.Progress{MediaRules.progress(model.eligible,globalPending:model.pending.count,scanComplete:model.scanComplete,adequateAccess:model.fullAccess)}
    var body:some View{
        if !model.access{
            VStack{Text(L("access"));Button(L("grant_access")){model.requestAccess()}}.frame(maxWidth:.infinity,maxHeight:.infinity)
        }else{
            VStack(spacing:10){
                let ratio=overall.total == 0 ? 0 : Double(overall.processed)/Double(overall.total)
                ProgressView(value:ratio)
                HStack{Text(String(format:L("percent"),Int(ratio*100)));Spacer();Text(countText(overall.processed,overall.total))}.font(.caption.monospacedDigit())
                HStack{
                    Metric(number:model.lifetime.filter(\.sorted).count.formatted(),label:L("sorted"))
                    Metric(number:model.lifetime.filter(\.trashed).count.formatted()+" / "+byteText(knownVolume(model.lifetime)),label:L("sent_to_trash"))
                }
                if model.syncing{HStack{ProgressView();Text(String(format:L("indexed_count"),model.indexingCount))}.font(.caption)}
                if !model.fullAccess{Text(L("limited")).font(.caption).foregroundStyle(.secondary)}
                Button{
                    model.start(Catalog(id:"shuffle/"+model.scope.rawValue,titleKey:"shuffle",assets:model.scoped),shuffle:true)
                }label:{HStack{AppIcon(mark:.shuffle,label:L("shuffle"));Text(L("shuffle"))}.frame(maxWidth:.infinity).padding(6)}.buttonStyle(.bordered)
                HStack{
                    Button{analysis(false)}label:{HStack{AppIcon(mark:.series,label:L("series"));Text(L("series"))}}.buttonStyle(.bordered)
                    Button{analysis(true)}label:{HStack{AppIcon(mark:.duplicates,label:L("duplicates"));Text(L("duplicates"))}}.buttonStyle(.bordered)
                }
                ScrollView(.horizontal,showsIndicators:false){
                    HStack{ForEach(Scope.allCases,id:\.self){scope in
                        Button(scope.label){
                            let e=model.preferences.eligibility
                            let excluded=scope == .videos && !e.videos || scope == .screenshots && !e.screenshots || scope == .screenRecordings && (!e.videos || !e.recordings)
                            if excluded{scopePrompt=scope}else{model.scope=scope;try? model.updateBatches()}
                        }.buttonStyle(.bordered).tint(scope == model.scope ? Color(rgb:model.preferences.accent):.secondary)
                    }}
                }
                HStack{
                    Menu{ForEach(CatalogMode.allCases,id:\.self){mode in Button(L(mode == .all ? "ungrouped":mode.rawValue)){model.update{$0.mode=mode}}}}label:{Text(L(model.preferences.mode == .all ? "ungrouped":model.preferences.mode.rawValue))}
                    Spacer()
                    Menu{ForEach(CatalogOrder.allCases,id:\.self){order in Button(L(order.rawValue)){model.update{$0.catalogOrder=order}}}}label:{Text(L(model.preferences.catalogOrder.rawValue))}
                    IconButton(mark:model.preferences.grid ? .list:.grid,label:L(model.preferences.grid ? "list":"grid")){model.update{$0.grid.toggle()}}
                }
                if model.preferences.mode == .size && model.scoped.contains(where:{$0.bytes==nil}){Text(L("size_incomplete")).font(.caption).foregroundStyle(.secondary)}
                ScrollView{
                    if model.catalogs.isEmpty && !model.syncing{Text(L("no_media")).padding()}
                    LazyVGrid(columns:model.preferences.grid ? [GridItem(.adaptive(minimum:150))]:[GridItem(.flexible())],spacing:8){
                        ForEach(model.catalogs.filter{!model.preferences.hideCompleted || !$0.complete}){catalog in
                            Button{if catalog.complete{model.reviewSorted=catalog}else{model.start(catalog)}}label:{
                                VStack(alignment:.leading,spacing:6){
                                    if model.preferences.grid,let id=catalog.assets.first?.id{PhotoThumbnail(id:id,library:model.photos).frame(height:100).clipped()}
                                    Text(title(catalog)).font(.headline)
                                    Text(countText(catalog.unsorted,catalog.assets.count)).font(.caption)
                                    ProgressView(value:catalog.assets.isEmpty ? 0:1-Double(catalog.unsorted)/Double(catalog.assets.count))
                                    if catalog.complete{Text(L("completed")).font(.caption)}
                                }.padding(10).background(.primary.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius:12))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.padding(.horizontal,12)
            .alert(L("scope_disabled"),isPresented:Binding(get:{scopePrompt != nil},set:{if !$0{scopePrompt=nil}})){
                Button(L("enable_scope")){
                    if let s=scopePrompt{model.update{p in switch s{case .all:break;case .screenshots:p.eligibility.screenshots=true;case .videos:p.eligibility.videos=true;case .screenRecordings:p.eligibility.videos=true;p.eligibility.recordings=true}};model.scope=s}
                    scopePrompt=nil
                };Button(L("cancel"),role:.cancel){scopePrompt=nil}
            }
        }
    }
    func title(_ c:Catalog)->String{
        switch c.titleKey{
        case "month":return c.date?.formatted(.dateTime.month(.wide).year()) ?? L("unknown_date")
        case "top":return String(format:L("top"),c.number ?? 0)
        case "batch":return String(format:L("batch_number"),c.number ?? 0)
        default:return L(c.titleKey)
        }
    }
}
struct PhotoThumbnail:View{
    let id:String;let library:PhotoLibrary
    @State var image:UIImage?
    @State var request:PHImageRequestID?
    var body:some View{
        GeometryReader{geo in
            ZStack{
                Color.primary.opacity(0.05)
                if let image{Image(uiImage:image).resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).clipped()}
                else{AppIcon(mark:.empty,label:L("preview"))}
            }
        }.task(id:id){
            request=library.image(id:id,target:CGSize(width:300,height:300),network:false){image,_,_ in if let image{self.image=image}}
        }.onDisappear{if let request{library.imageManager.cancelImageRequest(request)}}
    }
}
struct Viewer:View{
    @ObservedObject var model:AppModel
    @State var translation:CGSize = .zero
    @State var albumPicker=false
    @State var mediaZoom:CGFloat=1
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body:some View{
        VStack(spacing:6){
            HStack{
                IconButton(mark:.back,label:L("back")){model.exit()}
                Spacer()
                if model.preferences.progress,let catalog=model.active{
                    Text(countText(catalog.assets.count-model.queueIDs.filter{id in model.rows.contains{$0.id==id && $0.decision==Decision.unsorted.rawValue}}.count,catalog.assets.count)).font(.caption.monospacedDigit())
                }
                Spacer()
                IconButton(mark:.undo,label:L("undo")){model.undo()}.disabled(model.busy)
            }
            if let row=model.current{
                HStack{
                    if model.preferences.creationDate{Text(row.created.map{dateTimeText(Date(timeIntervalSince1970:Double($0)/1000),preferences:model.preferences)} ?? L("unknown_date"))}
                    if model.preferences.fileSize{Text(byteText(row.bytes))}
                    if model.preferences.availability{Text(L(model.localAvailability[row.id]==true ? "local_available":"availability_unknown"))}
                }.font(.caption)
                if model.preferences.filename{Text(row.name).font(.caption)}
                GeometryReader{geo in
                    ZStack(alignment:.top){
                        FullPhoto(row:row,model:model,end:{if model.preferences.autoAdvance{model.action(.skip)}},zoomChanged:{mediaZoom=$0})
                            .id(row.id)
                            .task(id:row.id){await model.resolveSize(row)}
                            .offset(translation)
                            .rotationEffect(.degrees(reduceMotion ? 0:translation.width/45))
                            .gesture(DragGesture(minimumDistance:16).onChanged{value in if mediaZoom<=1{translation=value.translation}}.onEnded{value in
                                let threshold=geo.size.width*(model.preferences.sensitivity == .easy ? 0.13:model.preferences.sensitivity == .strict ? 0.33:0.22)
                                if mediaZoom<=1 && max(abs(value.translation.width),abs(value.translation.height))>=threshold{perform(mapped(value.translation))}
                                withAnimation(reduceMotion ? nil:.spring(response:0.28,dampingFraction:0.8)){translation = .zero}
                            })
                            .accessibilityAction(named:Text(L("keep"))){perform(.keep)}
                            .accessibilityAction(named:Text(L("trash"))){perform(.trash)}
                            .accessibilityAction(named:Text(L("album"))){perform(.album)}
                            .accessibilityAction(named:Text(L("favorite"))){perform(.favorite)}
                            .accessibilityAction(named:Text(L("skip"))){perform(.skip)}
                        if abs(translation.width)+abs(translation.height)>18{let action=mapped(translation);AppIcon(mark:action.icon,label:action.label,color:action.tint).padding(12).background(.ultraThinMaterial).clipShape(RoundedRectangle(cornerRadius:12))}
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
                if model.preferences.quickAlbums{ScrollView(.horizontal,showsIndicators:false){HStack{ForEach(model.photos.albums().sorted{(model.albumPreferences[$0.id]?.used ?? 0)>(model.albumPreferences[$1.id]?.used ?? 0)}.prefix(6)){album in Button(album.title){model.chooseAlbums([album.id])}.buttonStyle(.bordered)}}}}
                if model.preferences.actionButtons{HStack{ForEach(SortAction.allCases.filter{$0 != .none},id:\.self){action in Button{perform(action)}label:{AppIcon(mark:action.icon,label:action.label,color:action.tint).frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.plain)}}}
            }else{
                Spacer()
                let skipped=model.skipped.filter{id in model.rows.contains{$0.id==id && $0.decision==Decision.unsorted.rawValue}}.count
                if skipped>0{Text(String(format:L("skipped_remaining"),skipped));Button(L("review_skipped")){model.reviewSkipped()}}
                else{Text(L("finished"));if !model.pending.isEmpty{Button(L("review")){model.exit();model.section = .deletionQueue}}}
                Button(L("back")){model.exit()}
                Spacer()
            }
        }.padding(12)
        .onChange(of:model.current?.id){id in if id==nil{model.completeCatalog()}}
        .sheet(isPresented:$albumPicker){AlbumPicker(model:model){ids in albumPicker=false;model.chooseAlbums(ids)}}
    }
    func mapped(_ move:CGSize)->SortAction{
        let d:Direction=abs(move.width)>abs(move.height) ? (move.width>0 ? .right:.left):(move.height>0 ? .down:.up)
        return model.preferences.bindings[d] ?? .none
    }
    func perform(_ action:SortAction){
        if action == .album{model.albums=model.photos.albums();albumPicker=true}else{model.action(action)}
    }
}
struct FullPhoto:View{
    let row:AssetRow
    @ObservedObject var model:AppModel
    var end:()->Void={}
    var zoomChanged:(CGFloat)->Void={_ in}
    @State var image:UIImage?
    @State var request:PHImageRequestID?
    @State var loading:Double=0
    @State var player:AVPlayer?
    @State var zoom:CGFloat=1
    @State var pan:CGSize = .zero
    @State var unavailable=false
    @State var livePhoto:PHLivePhoto?
    var body:some View{
        ZStack{
            if row.kind == MediaKind.video.rawValue || row.kind == MediaKind.screenRecording.rawValue{
                if let player{VideoPlayer(player:player).onChange(of:model.sessionAudio){player.isMuted = !$0}}
                else if unavailable{Text(L("error_access"))}else{ProgressView()}
                VStack{Spacer();HStack{Spacer();IconButton(mark:model.sessionAudio ? .sound:.mute,label:L(model.sessionAudio ? "mute":"unmute")){model.sessionAudio.toggle()}}}
            }else if let livePhoto{LivePhotoSurface(photo:livePhoto)}
            else if let image{
                Image(uiImage:image).resizable().scaledToFit().scaleEffect(zoom).offset(pan).gesture(MagnificationGesture().onChanged{zoom=max(1,min(4,$0));zoomChanged(zoom);if zoom==1{pan = .zero}}).simultaneousGesture(DragGesture().onChanged{if zoom>1{pan=$0.translation}}).onTapGesture(count:2){zoom=zoom>1 ? 1:2;zoomChanged(zoom);if zoom==1{pan = .zero}}
            }else if unavailable{Text(L("error_access"))}
            else{ProgressView(value:loading)}
        }.task(id:row.id){
            if row.kind == MediaKind.video.rawValue || row.kind == MediaKind.screenRecording.rawValue{
                guard let asset=model.photos.asset(row.id)else{unavailable=true;return}
                let options=PHVideoRequestOptions();options.isNetworkAccessAllowed=true
                model.photos.imageManager.requestPlayerItem(forVideo:asset,options:options){item,_ in
                    DispatchQueue.main.async{
                        guard let item else{unavailable=true;return}
                        let p=AVPlayer(playerItem:item);p.isMuted = !model.sessionAudio;player=p
                        if model.preferences.autoplay{p.play()}
                    }
                }
            }else if let asset=model.photos.asset(row.id),asset.mediaSubtypes.contains(.photoLive){
                let options=PHLivePhotoRequestOptions();options.isNetworkAccessAllowed=true;options.deliveryMode = .highQualityFormat
                request=model.photos.imageManager.requestLivePhoto(for:asset,targetSize:CGSize(width:2000,height:2000),contentMode:.aspectFit,options:options){photo,info in
                    DispatchQueue.main.async{if let photo{livePhoto=photo}else if info?[PHImageErrorKey] != nil{unavailable=true}}
                }
            }else{
                request=model.photos.image(id:row.id,target:CGSize(width:2000,height:2000),network:true,progress:{loading=$0}){image,degraded,error in
                    if let image{self.image=image};if error != nil && !degraded{unavailable=true}
                }
            }
        }.onReceive(NotificationCenter.default.publisher(for:.AVPlayerItemDidPlayToEndTime)){note in
            guard let item=player?.currentItem,let ended=note.object as? AVPlayerItem,ended === item else{return}
            if model.preferences.autoAdvance{end()}else if model.preferences.loop{player?.seek(to:.zero);player?.play()}
        }.onDisappear{zoomChanged(1);player?.pause();if let request{model.photos.imageManager.cancelImageRequest(request)}}
    }
}
struct AlbumPicker:View{
    @ObservedObject var model:AppModel
    let select:(Set<String>)->Void
    @Environment(\.dismiss) var dismiss
    @State var query=""
    @State var name=""
    @State var multi=false
    @State var selection=Set<String>()
    var body:some View{
        VStack{
            HStack{Text(L("album_picker")).font(.headline);Spacer();IconButton(mark:.close,label:L("cancel")){dismiss()}}
            TextField(L("album_search"),text:$query).textFieldStyle(.roundedBorder)
            ScrollView{LazyVGrid(columns:[GridItem(.adaptive(minimum:100))]){
                ForEach(model.albums.filter{query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)}.sorted{a,b in
                    let x=model.albumPreferences[a.id],y=model.albumPreferences[b.id]
                    if (x?.pinned ?? false) != (y?.pinned ?? false){return x?.pinned ?? false}
                    if model.preferences.albumOrder == .recent && x?.used != y?.used{return (x?.used ?? 0)>(y?.used ?? 0)}
                    return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
                }){album in
                    VStack{
                        if let cover=album.coverID{PhotoThumbnail(id:cover,library:model.photos).frame(height:80)}else{AppIcon(mark:.album,label:album.title).frame(height:80)}
                        HStack{Text(album.title).lineLimit(1);if selection.contains(album.id){AppIcon(mark:.keep,label:album.title)};IconButton(mark:.award,label:L(model.albumPreferences[album.id]?.pinned == true ? "unpin_album":"pin_album")){model.togglePin(album.id)}}
                    }.contentShape(Rectangle()).onLongPressGesture{multi=true;selection.insert(album.id)}.onTapGesture{
                        if multi{if !selection.insert(album.id).inserted{selection.remove(album.id)}}else{select([album.id])}
                    }
                }
            }}
            HStack{TextField(L("new_album"),text:$name).textFieldStyle(.roundedBorder);IconButton(mark:.add,label:L("new_album")){Task{if let id=await model.createAlbum(name){select([id])}}}.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)}
            if multi{Button(L("confirm")){select(selection)}.disabled(selection.isEmpty)}
        }.padding()
    }
}
struct SortedReview:View{
    @ObservedObject var model:AppModel
    let catalog:Catalog
    @State var reset:Set<String>?
    @State var preview:AssetRow?
    var body:some View {
        VStack {
            HStack{IconButton(mark:.back,label:L("back")){model.reviewSorted=nil};Text(L("sorted"));Spacer();Button(L("reset_sorting")){reset=Set(catalog.assets.map(\.id))}}
            ScrollView{LazyVGrid(columns:[GridItem(.adaptive(minimum:130))]){
                ForEach(model.rows.filter{row in catalog.assets.contains{$0.id==row.id}&&row.decision != Decision.unsorted.rawValue}){row in
                    VStack{PhotoThumbnail(id:row.id,library:model.photos).frame(height:100).onTapGesture{preview=row};Button(L("reset_item")){reset=[row.id]}}
                }
            }}
        }.padding()
        .alert(L("sorting_reset_prompt"),isPresented:Binding(get:{reset != nil},set:{if !$0{reset=nil}})){
            Button(L("reset"),role:.destructive){if let reset{model.resetSorting(reset)};reset=nil}
            Button(L("cancel"),role:.cancel){reset=nil}
        }
        .sheet(item:$preview){FullPhoto(row:$0,model:model)}
    }
}
struct TrashView:View{
    @ObservedObject var model:AppModel
    @State var confirm=false
    @State var clear=false
    @State var preview:AssetRow?
    var groups:[(String,[AssetRow])]{
        let grouped=Dictionary(grouping:model.pending){row in row.created.map{Date(timeIntervalSince1970:Double($0)/1000).formatted(.dateTime.year().month(.wide))} ?? L("unknown_date")}
        return grouped.sorted{a,b in (a.value.compactMap(\.created).max() ?? Int64.min)>(b.value.compactMap(\.created).max() ?? Int64.min)}
    }
    var body:some View{
        VStack{
            if model.pending.isEmpty{Spacer();Text(L("no_pending"));Spacer()}
            else{
                HStack{let photos=model.pending.filter{$0.kind==MediaKind.photo.rawValue||$0.kind==MediaKind.screenshot.rawValue}.count
                    VStack(alignment:.leading){Text(String(format:L("story_photos"),photos));Text(String(format:L("story_videos"),model.pending.count-photos))}
                    Spacer();Text(byteText(model.pending.compactMap(\.bytes).reduce(0,+)));Button(L("clear_queue")){clear=true}
                }
                ScrollView{LazyVStack(alignment:.leading){
                    ForEach(groups,id:\.0){name,items in
                        Text(name).font(.headline)
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:100))],spacing:6){
                            ForEach(items){row in
                                ZStack(alignment:.topTrailing){
                                    PhotoThumbnail(id:row.id,library:model.photos).frame(height:110).onTapGesture{preview=row}
                                    IconButton(mark:.close,label:L("cancel_mark")){model.cancelMark(row)}.background(.thinMaterial).clipShape(Circle())
                                }
                            }
                        }
                    }
                }}
                Button(L("confirm_trash")){confirm=true}.buttonStyle(.borderedProminent).disabled(model.busy || !model.pending.contains{$0.present})
            }
        }.padding(12)
        .alert(L("confirm_trash"),isPresented:$confirm){Button(L("confirm"),role:.destructive){model.trash(model.pending.filter(\.present))};Button(L("cancel"),role:.cancel){}}message:{Text(L("trash_explanation"))}
        .alert(L("clear_queue"),isPresented:$clear){Button(L("confirm")){model.clearMarks()};Button(L("cancel"),role:.cancel){}}
        .sheet(item:$preview){row in FullPhoto(row:row,model:model)}
    }
}
struct Statistics:View{
    @ObservedObject var model:AppModel
    var body:some View{
        ScrollView{VStack(spacing:22){
            Metric(number:model.lifetime.filter(\.sorted).count.formatted(),label:L("sorted"))
            Metric(number:model.lifetime.filter(\.trashed).count.formatted(),label:L("sent_to_trash"))
            HStack{
                Metric(number:model.lifetime.filter{$0.trashed && ($0.kind==MediaKind.photo.rawValue||$0.kind==MediaKind.screenshot.rawValue)}.count.formatted(),label:L("photos"))
                Metric(number:model.lifetime.filter{$0.trashed && ($0.kind==MediaKind.video.rawValue||$0.kind==MediaKind.screenRecording.rawValue)}.count.formatted(),label:L("videos"))
            }
            Metric(number:byteText(knownVolume(model.lifetime)),label:L("volume"))
            Metric(number:model.lifetime.filter(\.albumAssigned).count.formatted(),label:L("album_count"))
            Metric(number:model.catalogCompletions.formatted(),label:L("completed_catalogs"))
            if model.preferences.achievements{Metric(number:model.unlocked.count.formatted(),label:L("achievements"))}
            HStack{Metric(number:model.lifetime.filter{$0.sorted && ($0.kind==MediaKind.photo.rawValue||$0.kind==MediaKind.screenshot.rawValue)}.count.formatted(),label:L("sorted_photos"));Metric(number:model.lifetime.filter{$0.sorted && ($0.kind==MediaKind.video.rawValue||$0.kind==MediaKind.screenRecording.rawValue)}.count.formatted(),label:L("sorted_videos"))}
        }.padding()}
    }
}
struct GuideView:View{
    @ObservedObject var model:AppModel
    @State var action:SortAction?
    var body:some View{
        ScrollView{VStack(spacing:16){
            Text(L("guide_copy"))
            RoundedRectangle(cornerRadius:12).fill(.primary.opacity(0.08)).frame(height:160)
                .overlay(Text(action?.label ?? L("practice_card")))
                .gesture(DragGesture().onEnded{v in let x=v.translation.width,y=v.translation.height;if max(abs(x),abs(y))>45{action=model.preferences.bindings[abs(x)>abs(y) ? (x>0 ? .right:.left):(y>0 ? .down:.up)]}})
        }.padding()}
    }
}
struct AchievementsView:View{
    @ObservedObject var model:AppModel
    var body:some View{
        ScrollView{
            if !model.preferences.achievements || model.unlocked.isEmpty{Text(L("no_achievements")).padding()}
            else{LazyVGrid(columns:[GridItem(.adaptive(minimum:130))]){
                ForEach(model.unlocked.sorted(),id:\.self){key in
                    let parts=key.split(separator:":")
                    let number=Int64(parts.last ?? "0") ?? 0
                    let label=parts.first=="sorted" ? "sorted":parts.first=="volume" ? "volume":parts.first=="catalog" ? "completed_catalogs":"library_complete"
                    VStack{AppIcon(mark:.award,label:L(label));Metric(number:label=="volume" ? byteText(number):number.formatted(),label:L(label))}.padding()
                }
            }}
        }
    }
}
