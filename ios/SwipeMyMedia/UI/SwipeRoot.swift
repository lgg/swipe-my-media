import SwiftUI
import Photos
import AVKit
import PhotosUI
import ImageIO
import AVFoundation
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
    @Environment(\.isEnabled) var enabled
    var body:some View{Button(action:action){AppIcon(mark:mark,label:label,color:.primary.opacity(enabled ? 1:0.38)).frame(width:44,height:44)}.buttonStyle(.plain).accessibilityLabel(label).modifier(NativeGlass())}
}
struct Metric:View{
    let number:String;let label:String
    var body:some View{VStack(spacing:3){Text(number).font(.title2.monospacedDigit());Text(label).font(.caption).multilineTextAlignment(.center)}.frame(maxWidth:.infinity)}
}
struct SwipeRoot:View{
    @ObservedObject var model:AppModel
    @Environment(\.colorScheme) var colors
    @State private var wizard=false
    @State private var analysisMode:Bool?=nil
    var body:some View{
        ZStack{
            (colors == .dark ? Color.black:Color(rgb:0xFAFAFA)).ignoresSafeArea()
            if !model.preferences.onboarded || wizard{SetupView(model:model){model.update{$0.onboarded=true};wizard=false}}
            else if !model.access && (model.active != nil || model.reviewSorted != nil){
                VStack(spacing:16){Text(L("access"));Button(L("grant_access")){model.requestAccess()};Button(L("back")){model.exit();model.reviewSorted=nil}}
            }
            else if let catalog=model.reviewSorted{SortedReview(model:model,catalog:catalog)}
            else if model.active != nil{Viewer(model:model)}
            else{
                VStack(spacing:0){
                    if model.section != .home || !model.access{sectionHeader}
                    Group{
                        switch model.section{
                        case .home: HomeView(model:model,header:AnyView(sectionHeader),analysis:{analysisMode=$0})
                        case .deletionQueue: TrashView(model:model)
                        case .statistics: Statistics(model:model)
                        case .settings: SettingsView(model:model,wizard:{wizard=true})
                        case .guide: GuideView(model:model)
                        case .history: GutterScrollView{LazyVStack(alignment:.leading,spacing:14){if model.history.isEmpty{Text(L("no_history"))};ForEach(model.history){row in HStack{AppIcon(mark:(SortAction(rawValue:row.action) ?? .none).icon,label:L(row.action));Text(L(row.action));Spacer();VStack(alignment:.trailing){Text(dateTimeText(Date(timeIntervalSince1970:Double(row.eventTime)),preferences:model.preferences)).font(.caption);if row.undone||row.invalidated{Text(L(row.undone ? "action_undone":"undo_unavailable")).font(.caption)}}}}}.padding()}
                        case .achievements: AchievementsView(model:model)
                        }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                    if model.preferences.bottomNavigation{
                        HStack{
                            ForEach(model.preferences.sections,id:\.self){section in
                                Button{model.section=section}label:{
                                    VStack(spacing:3){
                                        AppIcon(mark:section.icon,label:section.label,color:model.section == section ? Color.interactiveAccent(model.preferences.accent,scheme:colors):.secondary)
                                        if model.section==section{Text(section.label).font(.caption2).lineLimit(1).minimumScaleFactor(0.65)}
                                    }.frame(maxWidth:.infinity,minHeight:50)
                                }.buttonStyle(.plain).accessibilityLabel(section.label).accessibilityAddTraits(model.section==section ? .isSelected:[])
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
        .tint(Color.interactiveAccent(model.preferences.accent,scheme:colors))
        .alert(L("app_name"),isPresented:Binding(get:{model.problem != nil},set:{if !$0{model.problem=nil}})){
            Button(L("dismiss"),role:.cancel){model.problem=nil}
        }message:{Text(model.problem ?? "")}
    }
    private var sectionHeader:some View{
        HStack{
                        Text(model.section.label).font(.title2.bold());Spacer()
                        if !model.preferences.bottomNavigation{ForEach(model.preferences.sections,id:\.self){section in IconButton(mark:section.icon,label:section.label){model.section=section}}}
                        Menu{
                            ForEach(Section.allCases,id:\.self){section in Button(section.label){model.section=section}}
                        }label:{AppIcon(mark:.more,label:L("overflow")).frame(width:44,height:44)}.buttonStyle(.plain).accessibilityLabel(L("overflow"))
                    }.padding(.horizontal,12)
    }
}
struct HomeView:View{
    @ObservedObject var model:AppModel
    let header:AnyView
    let analysis:(Bool)->Void
    @Environment(\.colorScheme) var colors
    @State private var scopePrompt:Scope?
    var overall:MediaRules.Progress{MediaRules.progress(model.eligible,globalPending:model.pending.count,scanComplete:model.scanComplete,adequateAccess:model.fullAccess)}
    var body:some View{
        if !model.access{
            VStack{Text(L("access"));Button(L("grant_access")){model.requestAccess()}}.frame(maxWidth:.infinity,maxHeight:.infinity)
        }else{
            GutterScrollView{
            VStack(spacing:10){
                header
                let progress=overall
                let ratio=progress.total == 0 ? 0 : Double(progress.processed)/Double(progress.total)
                ProgressView(value:ratio)
                HStack{Text(String(format:L("percent"),Int(ratio*100)));Spacer();Text(countText(progress.processed,progress.total))}.font(.caption.monospacedDigit())
                HStack{
                    Metric(number:model.lifetime.filter(\.sorted).count.formatted(),label:L("sorted"))
                    Metric(number:model.lifetime.filter(\.trashed).count.formatted()+" / "+byteText(knownVolume(model.lifetime)),label:L("sent_to_trash"))
                }
                if model.indexStatus{
                    VStack(alignment:.leading,spacing:4){
                        if model.syncing&&model.indexedTotal>0{ProgressView(value:Double(model.indexingCount)/Double(model.indexedTotal));Text(String(format:L("index_progress"),model.indexingCount,model.indexedTotal))}
                        else if model.indexDone{ProgressView(value:1);Text(L("index_complete"))}
                        else{ProgressView();Text(String(format:L("indexed_count"),model.indexingCount))}
                    }.font(.caption)
                }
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
                        }.buttonStyle(.bordered).tint(scope == model.scope ? Color.interactiveAccent(model.preferences.accent,scheme:colors):.secondary)
                    }}
                }
                HStack{
                    Menu{ForEach(CatalogMode.allCases,id:\.self){mode in Button(L(mode == .all ? "ungrouped":mode.rawValue)){model.update{$0.mode=mode}}}}label:{Text(L(model.preferences.mode == .all ? "ungrouped":model.preferences.mode.rawValue))}
                    Spacer()
                    Menu{ForEach(CatalogOrder.allCases,id:\.self){order in Button(L(order.rawValue)){model.update{$0.catalogOrder=order}}}}label:{Text(L(model.preferences.catalogOrder.rawValue))}
                    IconButton(mark:model.preferences.grid ? .list:.grid,label:L(model.preferences.grid ? "list":"grid")){model.update{$0.grid.toggle()}}
                }
                if model.preferences.mode == .size && model.scoped.contains(where:{$0.bytes==nil}){VStack(alignment:.leading){Text(L("size_incomplete")).font(.caption).foregroundStyle(.secondary);if model.sizeChecking{HStack{ProgressView(value:Double(model.sizeProgress)/Double(max(1,model.sizeTotal)));Button(L("cancel")){model.cancelSizeCheck()}}}else{Button(L("check_local_sizes")){model.checkNextSizes()}.disabled(!model.scoped.contains{ $0.bytes==nil && model.localAvailability[$0.id] != false })}}}
                    let catalogs=model.catalogs
                    if catalogs.isEmpty && !model.syncing{Text(L("no_media")).padding()}
                    let visible=catalogs.filter{!model.preferences.hideCompleted || !$0.complete}
                    catalogGrid(visible.filter{!$0.complete})
                    if visible.contains(where:{ $0.complete }){
                        Text(L("completed")).font(.headline).frame(maxWidth:.infinity,alignment:.leading).padding(.top,8)
                        catalogGrid(visible.filter(\.complete))
                    }
            }.padding(.horizontal,12)
            }
            .alert(L("scope_disabled"),isPresented:Binding(get:{scopePrompt != nil},set:{if !$0{scopePrompt=nil}})){
                Button(L("enable_scope")){
                    if let s=scopePrompt{model.update{p in switch s{case .all:break;case .screenshots:p.eligibility.screenshots=true;case .videos:p.eligibility.videos=true;case .screenRecordings:p.eligibility.videos=true;p.eligibility.recordings=true}};model.scope=s}
                    scopePrompt=nil
                };Button(L("cancel"),role:.cancel){scopePrompt=nil}
            }
        }
    }
    func catalogGrid(_ catalogs:[Catalog])->some View{
        LazyVGrid(columns:model.preferences.grid ? [GridItem(.adaptive(minimum:150))]:[GridItem(.flexible())],spacing:8){
            ForEach(catalogs){catalog in
                VStack(alignment:.leading,spacing:6){
                    Button{if catalog.complete{model.reviewSorted=catalog}else{model.start(catalog)}}label:{
                        VStack(alignment:.leading,spacing:6){
                            if model.preferences.grid,let id=catalog.assets.first?.id{PhotoThumbnail(id:id,library:model.photos).frame(height:100).clipped()}
                            Text(title(catalog)).font(.headline)
                            HStack{
                                Text(countText(catalog.unsorted,catalog.assets.count)).font(.caption)
                                Spacer(minLength:0)
                            }.padding(.trailing,44).frame(minHeight:44)
                            ProgressView(value:catalog.assets.isEmpty ? 0:1-Double(catalog.unsorted)/Double(catalog.assets.count))
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.buttonStyle(.plain)
                    if catalog.complete{Text(L("completed")).font(.caption)}
                }.padding(10).background(.primary.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius:12))
                .overlay(alignment:.bottomTrailing){
                    if !catalog.complete && catalog.unsorted<catalog.assets.count{
                        IconButton(mark:.history,label:L("review_sorted")){model.reviewSorted=catalog}.padding(.trailing,8).padding(.bottom,19)
                    }
                }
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
    @State private var requestToken=UUID()
    var body:some View{
        GeometryReader{geo in
            ZStack{
                Color.primary.opacity(0.05)
                if let image{Image(uiImage:image).resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).clipped()}
                else{AppIcon(mark:.empty,label:L("preview"))}
            }
        }.task(id:id){
            requestToken=UUID();let token=requestToken
            if let request{library.imageManager.cancelImageRequest(request)}
            image=nil
            request=library.image(id:id,target:CGSize(width:300,height:300),network:false){image,_,_ in if requestToken==token,let image{self.image=image}}
        }.onDisappear{requestToken=UUID();if let request{library.imageManager.cancelImageRequest(request)}}
    }
}
struct Viewer:View{
    @ObservedObject var model:AppModel
    @GestureState var translation:CGSize = .zero
    @State var albumPicker=false
    @State var mediaZoom:CGFloat=1
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body:some View{
        VStack(spacing:6){
            HStack{
                IconButton(mark:.back,label:L("back")){model.exit()}
                Spacer()
                if model.preferences.progress,let catalog=model.active{
                    let progress=model.viewerProgress(catalog)
                    let total=progress.total
                    let processed=progress.processed
                    VStack(spacing:3){ProgressView(value:total==0 ? 0:Double(processed)/Double(total));Text(countText(processed,total)).font(.caption.monospacedDigit())}.frame(maxWidth:200)
                }
                Spacer()
                IconButton(mark:.undo,label:L("undo")){model.undo()}.disabled(!model.canUndo)
            }
            if model.shufflePaused && model.current != nil{Spacer();Text(L("session_limit"));Button(L("continue_label")){model.restartShuffleLimit()}.buttonStyle(.borderedProminent);Button(L("back")){model.exit()};Spacer()}
            else if let row=model.current{
                if model.preferences.creationDate || model.preferences.fileSize || model.preferences.availability{ViewThatFits(in:.horizontal){
                    HStack{metadata(row)}
                    VStack(spacing:2){metadata(row)}
                }.font(.caption)}
                if model.preferences.filename{Text(row.name.isEmpty ? L("unknown_filename"):row.name).font(.caption).lineLimit(2)}
                GeometryReader{geo in
                    ZStack(alignment:.top){
                        FullPhoto(row:row,model:model,end:{if model.preferences.autoAdvance{model.action(.skip)}},zoomChanged:{mediaZoom=$0})
                            .id(row.id)
                            .task(id:row.id){await model.resolveSize(row)}
                            .offset(translation)
                            .rotationEffect(.degrees(reduceMotion ? 0:translation.width/45))
                             .gesture(DragGesture(minimumDistance:16).updating($translation){value,state,_ in if mediaZoom<=1{state=value.translation}}.onEnded{value in
                                let horizontal=abs(value.translation.width)>=abs(value.translation.height)
                                let threshold=(horizontal ? geo.size.width:geo.size.height)*(model.preferences.sensitivity == .easy ? 0.13:model.preferences.sensitivity == .strict ? 0.33:0.22)
                                if mediaZoom<=1 && max(abs(value.translation.width),abs(value.translation.height))>=threshold{perform(mapped(value.translation))}
                            })
                            .accessibilityAction(named:Text(L("keep"))){perform(.keep)}
                            .accessibilityAction(named:Text(L("trash"))){perform(.trash)}
                            .accessibilityAction(named:Text(L("album"))){perform(.album)}
                            .accessibilityAction(named:Text(L("favorite"))){perform(.favorite)}
                            .accessibilityAction(named:Text(L("skip"))){perform(.skip)}
                        if abs(translation.width)+abs(translation.height)>18{SwipeFeedback(action:mapped(translation),showLabel:model.preferences.swipeActionLabels).padding(12).allowsHitTesting(false)}
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
                if model.preferences.quickAlbums{ScrollView(.horizontal,showsIndicators:false){HStack{ForEach(model.albums.filter{model.albumPreferences[$0.id] != nil}.sorted{a,b in
                    let x=model.albumPreferences[a.id],y=model.albumPreferences[b.id]
                    if (x?.pinned ?? false) != (y?.pinned ?? false){return x?.pinned ?? false}
                    return model.preferences.albumOrder == .recent ? (x?.used ?? 0)>(y?.used ?? 0):a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
                }.prefix(6)){album in Button(album.title){model.chooseAlbums([album.id])}.buttonStyle(.bordered)}}}.task(id:row.id){model.albums=model.photos.albums()}}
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
        .onChange(of:model.current?.id){id in mediaZoom=1;if id==nil{model.completeCatalog()}}
        .onChange(of:model.scanComplete){done in if done&&model.current==nil{model.completeCatalog()}}
        .sheet(isPresented:$albumPicker){AlbumPicker(model:model){ids in albumPicker=false;model.chooseAlbums(ids)}}
    }
    @ViewBuilder private func metadata(_ row:AssetRow)->some View{
        if model.preferences.creationDate{Text(row.created.map{dateTimeText(Date(timeIntervalSince1970:Double($0)/1000),preferences:model.preferences)} ?? L("unknown_date"))}
        if model.preferences.fileSize{Text(byteText(row.bytes))}
        if model.preferences.availability{Text(L(model.localAvailability[row.id].map{$0 ? "local_available":"cloud_available"} ?? "availability_unknown"))}
    }
    func mapped(_ move:CGSize)->SortAction{
        let d:Direction=abs(move.width)>=abs(move.height) ? (move.width>0 ? .right:.left):(move.height>0 ? .down:.up)
        return model.preferences.bindings[d] ?? .none
    }
    func perform(_ action:SortAction){
        if model.shufflePaused||model.busy{return}
        if action == .album{model.albums=model.photos.albums();albumPicker=true}else{model.action(action)}
    }
}
final class PlayerLayerView:UIView{
    override class var layerClass:AnyClass{AVPlayerLayer.self}
    var playerLayer:AVPlayerLayer{layer as! AVPlayerLayer}
}
struct VideoSurface:UIViewRepresentable{
    let player:AVPlayer
    func makeUIView(context:Context)->PlayerLayerView{let view=PlayerLayerView();view.playerLayer.videoGravity = .resizeAspect;view.playerLayer.player=player;return view}
    func updateUIView(_ uiView:PlayerLayerView,context:Context){uiView.playerLayer.player=player}
}
struct PlayerControls:View{
    let player:AVPlayer
    @ObservedObject var model:AppModel
    @State var visible=false
    @State var playing=false
    @State var position=0.0
    @State var duration=0.0
    @State var observer:Any?
    var body:some View{
        ZStack{
            VideoSurface(player:player).onTapGesture{visible.toggle()}
            VStack{Spacer()
                HStack{Spacer()
                    if visible||model.preferences.alwaysScrubber{IconButton(mark:playing ? .pause:.play,label:L(playing ? "pause":"play")){if player.timeControlStatus == .playing{player.pause()}else{player.play()}}}
                    IconButton(mark:model.sessionAudio ? .sound:.mute,label:L(model.sessionAudio ? "mute":"unmute")){model.sessionAudio.toggle()}
                }
                if (visible||model.preferences.alwaysScrubber)&&duration>0{Slider(value:Binding(get:{min(position,duration)},set:{value in position=value;player.seek(to:CMTime(seconds:value,preferredTimescale:600))}),in:0...duration)}
            }
        }.onAppear{
            playing=player.timeControlStatus == .playing
            observer=player.addPeriodicTimeObserver(forInterval:CMTime(seconds:0.25,preferredTimescale:600),queue:.main){time in
                position=time.seconds.isFinite ? time.seconds:0
                let seconds=player.currentItem?.duration.seconds ?? 0
                duration=seconds.isFinite ? max(0,seconds):0;playing=player.timeControlStatus == .playing
            }
        }.onDisappear{if let observer{player.removeTimeObserver(observer);self.observer=nil}}
        .onChange(of:model.sessionAudio){player.isMuted = !$0}
    }
}
struct AnimatedImageSurface:UIViewRepresentable{
    let data:Data
    final class Coordinator{
        var source:CGImageSource?
        var timer:Timer?
        var index=0
        weak var view:UIImageView?
        func start(_ data:Data,view:UIImageView){
            stop();self.view=view;source=CGImageSourceCreateWithData(data as CFData,nil);index=0;advance()
        }
        func advance(){
            guard let source,let view else{return}
            let count=CGImageSourceGetCount(source);guard count>0 else{return}
            let opts:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:2000,kCGImageSourceCreateThumbnailWithTransform:true]
            if let frame=CGImageSourceCreateThumbnailAtIndex(source,index,opts as CFDictionary){view.image=UIImage(cgImage:frame)}
            guard count>1 else{return}
            let properties=CGImageSourceCopyPropertiesAtIndex(source,index,nil) as? [CFString:Any]
            let gif=properties?[kCGImagePropertyGIFDictionary] as? [CFString:Any]
            let delay=(gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
            index=(index+1)%count
            timer=Timer.scheduledTimer(withTimeInterval:max(0.02,delay),repeats:false){[weak self] _ in self?.advance()}
        }
        func stop(){timer?.invalidate();timer=nil;source=nil}
    }
    func makeCoordinator()->Coordinator{Coordinator()}
    func makeUIView(context:Context)->UIImageView{let view=UIImageView();view.contentMode = .scaleAspectFit;context.coordinator.start(data,view:view);return view}
    func updateUIView(_ uiView:UIImageView,context:Context){}
    static func dismantleUIView(_ uiView:UIImageView,coordinator:Coordinator){coordinator.stop()}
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
    @State var zoomBase:CGFloat=1
    @State var pan:CGSize = .zero
    @State var panBase:CGSize = .zero
    @State var unavailable=false
    @State var livePhoto:PHLivePhoto?
    @State var gif:Data?
    @State var retry=0
    @State var generation=UUID()
    var video:Bool{row.kind == MediaKind.video.rawValue || row.kind == MediaKind.screenRecording.rawValue}
    var body:some View{
        ZStack{
            if video,let player{PlayerControls(player:player,model:model)}
            else if let livePhoto{LivePhotoSurface(photo:livePhoto)}
            else if let gif{AnimatedImageSurface(data:gif)}
            else if let image{Image(uiImage:image).resizable().scaledToFit()
                .scaleEffect(zoom).offset(pan)
                .gesture(MagnificationGesture().onChanged{zoom=max(1,min(4,zoomBase*$0));zoomChanged(zoom);if zoom==1{pan = .zero}}.onEnded{_ in zoomBase=zoom;if zoom==1{panBase = .zero}})
                .simultaneousGesture(DragGesture().onChanged{if zoom>1{pan=CGSize(width:panBase.width+$0.translation.width,height:panBase.height+$0.translation.height)}}.onEnded{_ in panBase=pan})
                .onTapGesture(count:2){zoom=zoom>1 ? 1:2;zoomBase=zoom;zoomChanged(zoom);if zoom==1{pan = .zero;panBase = .zero}}}
            else if unavailable{VStack{Text(L("error_access"));Button(L("retry")){retry+=1}}}
            else{ProgressView(value:loading)}
        }.task(id:retry){
            if let request{model.photos.imageManager.cancelImageRequest(request)}
            player?.pause();player=nil;image=nil;gif=nil;livePhoto=nil;unavailable=false;loading=0
            let token=UUID();generation=token
            guard let asset=model.photos.asset(row.id)else{unavailable=true;return}
            if video{
                let options=PHVideoRequestOptions();options.isNetworkAccessAllowed=true
                options.progressHandler={value,_,_,_ in DispatchQueue.main.async{if generation==token{loading=value}}}
                request=model.photos.imageManager.requestPlayerItem(forVideo:asset,options:options){item,_ in
                    DispatchQueue.main.async{
                        guard generation==token else{return}
                        guard let item else{unavailable=true;return}
                        let p=AVPlayer(playerItem:item);p.isMuted = !model.sessionAudio;player=p
                        if model.preferences.autoplay{p.play()}
                    }
                }
            }else if asset.mediaSubtypes.contains(.photoLive){
                let options=PHLivePhotoRequestOptions();options.isNetworkAccessAllowed=true;options.deliveryMode = .highQualityFormat
                options.progressHandler={value,_,_,_ in DispatchQueue.main.async{if generation==token{loading=value}}}
                request=model.photos.imageManager.requestLivePhoto(for:asset,targetSize:CGSize(width:2000,height:2000),contentMode:.aspectFit,options:options){photo,info in
                    DispatchQueue.main.async{guard generation==token else{return};if let photo{livePhoto=photo}else if info?[PHImageResultIsDegradedKey] as? Bool != true{unavailable=true}}
                }
            }else if row.name.lowercased().hasSuffix(".gif"){
                let options=PHImageRequestOptions();options.isNetworkAccessAllowed=true;options.version = .original;options.deliveryMode = .highQualityFormat
                options.progressHandler={value,_,_,_ in DispatchQueue.main.async{if generation==token{loading=value}}}
                request=model.photos.imageManager.requestImageDataAndOrientation(for:asset,options:options){data,_,_,_ in
                    DispatchQueue.main.async{guard generation==token else{return};if let data{gif=data}else{unavailable=true}}
                }
            }else{
                request=model.photos.image(id:row.id,target:CGSize(width:2000,height:2000),network:true,progress:{if generation==token{loading=$0}}){image,degraded,error in
                    guard generation==token else{return}
                    if let image{self.image=image};if (error != nil || image==nil) && !degraded{unavailable=true}
                }
            }
        }.onReceive(NotificationCenter.default.publisher(for:.AVPlayerItemDidPlayToEndTime)){note in
            guard let item=player?.currentItem,let ended=note.object as? AVPlayerItem,ended === item else{return}
            if model.preferences.autoAdvance{end()}else if model.preferences.loop{player?.seek(to:.zero);player?.play()}
        }.onDisappear{generation=UUID();zoomChanged(1);player?.pause();if let request{model.photos.imageManager.cancelImageRequest(request)}}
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
            GutterScrollView{LazyVGrid(columns:[GridItem(.adaptive(minimum:100))]){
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
            GutterScrollView{LazyVGrid(columns:[GridItem(.adaptive(minimum:130))]){
                ForEach(model.rows.filter{row in catalog.assets.contains{$0.id==row.id}&&row.decision != Decision.unsorted.rawValue}){row in
                    VStack{PhotoThumbnail(id:row.id,library:model.photos).frame(height:100).onTapGesture{preview=row};Button(L("reset_item")){reset=[row.id]}}
                }
            }}
        }.padding()
        .alert(L("sorting_reset_prompt"),isPresented:Binding(get:{reset != nil},set:{if !$0{reset=nil}})){
            Button(L("reset"),role:.destructive){if let reset{model.resetSorting(reset)};reset=nil}
            Button(L("cancel"),role:.cancel){reset=nil}
        }
        .fullScreenCover(item:$preview){row in FullscreenPreview(row:row,model:model)}
    }
}
struct FullscreenPreview:View{
    let row:AssetRow
    @ObservedObject var model:AppModel
    @Environment(\.dismiss) var dismiss
    var body:some View{VStack{HStack{IconButton(mark:.back,label:L("back")){dismiss()};Spacer()};FullPhoto(row:row,model:model)}.padding(10)}
}
struct TrashView:View{
    @ObservedObject var model:AppModel
    @State var confirm=false
    @State var clear=false
    @State var preview:AssetRow?
    @State var selectedPeriod:String?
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
                    Spacer();let total=byteText(model.pending.compactMap(\.bytes).reduce(0,+));Text(model.pending.contains(where:{$0.bytes==nil}) ? String(format:L("partial_size"),total):total) 
                }
                Button(L("clear_queue")){clear=true}.buttonStyle(.bordered).disabled(model.busy).frame(maxWidth:.infinity,alignment:.trailing)
                ScrollView(.horizontal,showsIndicators:false){HStack{Button(L("all")){selectedPeriod=nil}.buttonStyle(.bordered);ForEach(groups,id:\.0){name,_ in Button(name){selectedPeriod=name}.buttonStyle(.bordered).tint(selectedPeriod==name ? Color(rgb:model.preferences.accent):.secondary)}}}
                GutterScrollView{LazyVStack(alignment:.leading){
                    ForEach(groups.filter{selectedPeriod==nil||$0.0==selectedPeriod},id:\.0){name,items in
                        Text(name).font(.headline)
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:100))],spacing:6){
                            ForEach(items){row in
                                ZStack(alignment:.topTrailing){
                                    PhotoThumbnail(id:row.id,library:model.photos).frame(height:110).onTapGesture{if row.present{preview=row}};if !row.present{Text(L("limited")).font(.caption).frame(maxHeight:.infinity,alignment:.bottom)}
                                    IconButton(mark:.close,label:L("cancel_mark")){model.cancelMark(row)}.disabled(model.busy).background(.thinMaterial).clipShape(Circle())
                                }
                            }
                        }
                    }
                }}
                Button{confirm=true}label:{Text(L("confirm_trash")).foregroundStyle(.white).multilineTextAlignment(.center).frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.borderedProminent).tint(Color(rgb:0xB3261E)).disabled(model.busy || !model.pending.contains{$0.present})
            }
        }.padding(12)
        .alert(L("confirm_trash"),isPresented:$confirm){Button(L("confirm"),role:.destructive){model.trash(model.pending.filter(\.present))};Button(L("cancel"),role:.cancel){}}message:{Text(L("trash_explanation"))}
        .alert(L("clear_queue"),isPresented:$clear){Button(L("confirm")){model.clearMarks()};Button(L("cancel"),role:.cancel){}}
        .fullScreenCover(item:$preview){row in FullscreenPreview(row:row,model:model)}
    }
}
struct Statistics:View{
    @ObservedObject var model:AppModel
    var body:some View{
        GutterScrollView{VStack(spacing:22){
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
struct PracticeCard:View{
    @ObservedObject var model:AppModel
    @State var direction:Direction?
    @GestureState private var offset:CGSize = .zero
    private func mappedDirection(_ move:CGSize)->Direction{
        abs(move.width)>=abs(move.height) ? (move.width>0 ? .right:.left):(move.height>0 ? .down:.up)
    }
    var body:some View{
        let preview=max(abs(offset.width),abs(offset.height))>18 ? mappedDirection(offset):direction
        let action=preview.flatMap{model.preferences.bindings[$0]}
        RoundedRectangle(cornerRadius:12).fill(.primary.opacity(0.08)).frame(height:160)
             .overlay{if let action{SwipeFeedback(action:action,showLabel:model.preferences.swipeActionLabels)}else{Text(L("practice_card"))}}
            .gesture(DragGesture().updating($offset){value,state,_ in state=value.translation}.onEnded{value in
                let move=value.translation
                if max(abs(move.width),abs(move.height))>40{direction=mappedDirection(move)}
            })
    }
}
struct GuideView:View{
    @ObservedObject var model:AppModel
    var body:some View{
        GutterScrollView{VStack(spacing:16){
            PracticeCard(model:model)
            Text(L("guide_copy"))
            ForEach(Direction.allCases,id:\.self){direction in
                let action=model.preferences.bindings[direction] ?? .none
                HStack{AppIcon(mark:action.icon,label:action.label);Text(L(direction.rawValue)+" · "+action.label);Spacer()}
            }
        }.padding()}
    }
}
struct AchievementsView:View{
    @ObservedObject var model:AppModel
    var body:some View{
        GutterScrollView{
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

private struct SwipeFeedback:View{
    let action:SortAction
    let showLabel:Bool
    var body:some View{
        VStack(spacing:6){
            AppIcon(mark:action.icon,label:action.label,color:action.tint).frame(width:40,height:40)
            if showLabel{Text(action.label).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).foregroundStyle(Color(rgb:0xE7E7E7))}
        }.padding(.horizontal,16).padding(.vertical,10)
            .background(Color(rgb:0x18181B),in:RoundedRectangle(cornerRadius:14))
            .accessibilityElement(children:.ignore).accessibilityLabel(action.label)
    }
}

// Reserve a symmetric gutter inside every vertical scroll viewport so the
// native scroll indicator never crosses a content control or image.
struct GutterScrollView<Content:View>:View{
    @ViewBuilder let content:()->Content
    var body:some View{
        ScrollView{content().padding(.horizontal,10)}
    }
}
