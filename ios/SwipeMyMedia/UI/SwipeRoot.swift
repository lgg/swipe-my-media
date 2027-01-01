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
    if bytes==0{return "0 B"}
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
    var body:some View{Button(action:action){AppIcon(mark:mark,label:label,color:.primary.opacity(enabled ? 1:0.38)).frame(width:44,height:44).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(label).modifier(NativeGlass())}
}
struct Metric:View{
    let number:String;let label:String
    var body:some View{VStack(spacing:3){Text(number).font(.title2.weight(.medium).monospacedDigit()).multilineTextAlignment(.center);Text(label).font(.caption).multilineTextAlignment(.center)}.frame(maxWidth:.infinity)}
}
private struct MetricValueHeight:PreferenceKey{
    static var defaultValue:CGFloat=0
    static func reduce(value:inout CGFloat,nextValue:()->CGFloat){value=max(value,nextValue())}
}
struct AlignedMetricRow<Value:View>:View{
    let indices:[Int]
    let labels:[String]
    var actionIndex:Int?=nil
    var compact=false
    var action:(()->Void)?=nil
    @ViewBuilder let value:(Int)->Value
    @State private var height:CGFloat=0
    init(indices:[Int],labels:[String],actionIndex:Int?=nil,compact:Bool=false,action:(()->Void)?=nil,@ViewBuilder value:@escaping (Int)->Value){self.indices=indices;self.labels=labels;self.actionIndex=actionIndex;self.compact=compact;self.action=action;self.value=value}
    var body:some View{
        HStack(alignment:.top,spacing:4){
            ForEach(indices,id:\.self){index in
                if index==actionIndex,let action{
                    Button(action:action){cell(index)}.buttonStyle(.plain)
                }else{cell(index)}
            }
        }.onPreferenceChange(MetricValueHeight.self){height=$0}
    }
    private func cell(_ index:Int)->some View{
        VStack(spacing:compact ? 2:3){
            value(index).fixedSize(horizontal:false,vertical:true)
                .background{GeometryReader{proxy in Color.clear.preference(key:MetricValueHeight.self,value:proxy.size.height)}}
                .frame(minHeight:compact ? height:max(44,height))
            Text(labels[index]).font(.caption2).multilineTextAlignment(.center).lineSpacing(0)
        }.frame(minWidth:76,maxWidth:.infinity).accessibilityElement(children:.combine)
    }
}
struct AlignedMetrics:View{
    let values:[String];let labels:[String]
    var compact=false
    var body:some View{
        AlignedMetricRow(indices:Array(values.indices),labels:labels,compact:compact){index in
            Text(values[index]).font(.title3.monospacedDigit()).multilineTextAlignment(.center)
        }
    }
}
struct SwipeRoot:View{
    @ObservedObject var model:AppModel
    @Environment(\.colorScheme) var colors
    @State private var analysisMode:Bool?=nil
    var body:some View{
        ZStack{
            (colors == .dark ? Color.black:Color(rgb:0xFAFAFA)).ignoresSafeArea()
            if !model.preferences.onboarded{SetupView(model:model){model.update{$0.onboarded=true}}}
            else{
                NavigationStack(path:Binding(get:{model.routes},set:{model.setRoutes($0)})){
                    VStack(spacing:0){
                        sectionHeader
                        sectionContent(model.section).frame(maxWidth:.infinity,maxHeight:.infinity)
                            .padding(.bottom,model.preferences.bottomNavigation && model.section != .settings && model.section != .deletionQueue ? 8:0)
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
                    }.toolbar(.hidden,for:.navigationBar)
                    .navigationDestination(for:AppRoute.self){route in
                        switch route{
                        case .section(let section):
                            sectionContent(section).navigationTitle(section.label).navigationBarTitleDisplayMode(.inline).toolbar(.visible,for:.navigationBar)
                        case .setup:
                            SetupView(model:model){model.pop()}.navigationTitle(L("wizard")).navigationBarTitleDisplayMode(.inline).toolbar(.visible,for:.navigationBar)
                        case .viewer:
                            if model.access{Viewer(model:model).toolbar(.hidden,for:.navigationBar).navigationBarBackButtonHidden(true)}
                            else{accessUnavailable.toolbar(.visible,for:.navigationBar)}
                        case .sorted:
                            if model.access,let catalog=model.reviewSorted{
                                SortedReview(model:model,catalog:catalog).navigationTitle(catalogTitle(catalog)).navigationBarTitleDisplayMode(.inline).toolbar(.visible,for:.navigationBar)
                            }else{accessUnavailable.toolbar(.visible,for:.navigationBar)}
                        }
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
    private var accessUnavailable:some View{
        VStack(spacing:16){Text(L("access"));Button(L("grant_access")){model.requestAccess()}}
    }
    @ViewBuilder private func sectionContent(_ section:Section)->some View {
        switch section{
        case .home: HomeView(model:model,analysis:{analysisMode=$0})
        case .deletionQueue: TrashView(model:model)
        case .statistics: Statistics(model:model)
        case .settings: SettingsView(model:model,wizard:{model.push(.setup)})
        case .guide: GuideView(model:model)
        case .history: GutterScrollView{LazyVStack(alignment:.leading,spacing:14){if model.history.isEmpty{Text(L("no_history"))};ForEach(model.history){row in HStack{AppIcon(mark:(SortAction(rawValue:row.action) ?? .none).icon,label:L(row.action));Text(L(row.action));Spacer();VStack(alignment:.trailing){Text(dateTimeText(Date(timeIntervalSince1970:Double(row.eventTime)),preferences:model.preferences)).font(.caption);if row.undone||row.invalidated{Text(L(row.undone ? "action_undone":"undo_unavailable")).font(.caption)}}}}}}
        case .achievements: AchievementsView(model:model)
        }
    }
    private var overflowMenu:some View{
        Menu{
            ForEach(Section.allCases,id:\.self){section in Button(section.label){model.section=section}}
        }label:{AppIcon(mark:.more,label:L("overflow")).frame(width:44,height:44)}.buttonStyle(.plain).accessibilityLabel(L("overflow"))
    }
    private var headerNavigation:some View{
        HStack(spacing:4){ForEach(model.preferences.sections,id:\.self){section in IconButton(mark:section.icon,label:section.label){model.section=section}}}
    }
    private var sectionHeader:some View{
        ViewThatFits(in:.horizontal){
            HStack(spacing:4){
                Text(model.section.label).font(.title2.bold()).fixedSize(horizontal:true,vertical:false)
                Spacer(minLength:4)
                if !model.preferences.bottomNavigation{headerNavigation}
                overflowMenu
            }.padding(.leading,16).padding(.trailing,6)
            VStack(spacing:0){
                HStack{Text(model.section.label).font(.title2.bold());Spacer();overflowMenu}.padding(.leading,16).padding(.trailing,6)
                if !model.preferences.bottomNavigation{
                    ScrollView(.horizontal,showsIndicators:false){headerNavigation.padding(.horizontal,16)}
                }
            }
        }
    }
}
struct SummaryView:View{
    @ObservedObject var model:AppModel
    @Environment(\.colorScheme) var colors
    @Environment(\.dynamicTypeSize) var typeSize
    @ScaledMetric(relativeTo:.subheadline) private var smallMetricSize:CGFloat=12
    var indexLabel:String{
        if model.indexFailed{return L("index_failed")}
        if model.syncing && model.indexFull{return L("index_indexing")}
        if model.syncing && model.indexStatus && !model.indexDone{return L("index_updating")}
        if model.syncing{return L("index_checking")}
        if !model.fullAccess{return L("limited")}
        return L(model.indexChecked ? "index_complete":"index_unchecked")
    }
    var body:some View{
        let p=MediaRules.progress(model.eligible,globalPending:model.pending.count,scanComplete:model.scanComplete,adequateAccess:model.fullAccess)
        let ratio=p.total==0 ? 0:Double(p.processed)/Double(p.total)
        VStack(spacing:16){
            VStack(spacing:4){HStack{Text(String(format:L("percent"),Int(ratio*100)));Spacer();Text(countText(p.processed,p.total))}.font(.caption.monospacedDigit());ProgressView(value:ratio)}
            ViewThatFits(in:.horizontal){
                if !typeSize.isAccessibilitySize{metricRow([0,1,2,3])}
                VStack(spacing:8){metricRow([0,1]);metricRow([2,3])}
                VStack(spacing:8){ForEach(0..<4){metricRow([$0])}}
            }
            if model.indexStatus{
                VStack(spacing:4){
                    if model.indexDone{ProgressView(value:1);HStack(spacing:4){Image(systemName:"checkmark.circle").foregroundStyle(Color.interactiveAccent(model.preferences.accent,scheme:colors)).accessibilityHidden(true);Text(L("index_complete"))}}
                    else if model.indexFull&&model.indexedTotal>0{ProgressView(value:Double(model.indexingCount)/Double(model.indexedTotal));Text(String(format:L("index_full_progress"),model.indexingCount,model.indexedTotal))}
                    else{ProgressView();Text(L(model.indexFull ? "index_indexing":"index_updating_progress"))}
                }.font(.caption).frame(maxWidth:.infinity)
            }
        }
    }
    private func metricRow(_ indices:[Int])->some View{
        AlignedMetricRow(indices:indices,labels:[indexLabel,L("sorted"),L("in_deletion_queue"),L("sent_to_trash")],actionIndex:2,compact:true,action:{model.openContext(.deletionQueue)}){index in
            if index==0{
                if model.syncing && !model.indexDone{ProgressView().frame(height:24)}
                else{Image(systemName:indexLabel==L("index_complete") ? "checkmark.circle":"clock").font(.title2).foregroundStyle(indexLabel==L("index_complete") ? Color.interactiveAccent(model.preferences.accent,scheme:colors):.secondary)}
            }else{
                let trashed=model.lifetime.filter(\.trashed)
                let bytes=byteText(knownVolume(model.lifetime))
                let trashSize=knownVolume(model.lifetime) != nil && trashed.contains{$0.trashBytes==nil} ? String(format:L("partial_size"),bytes):bytes
                let value=index==1 ? model.lifetime.filter(\.sorted).count.formatted():index==2 ? "\(model.pending.count) / "+queueSize(model.pending):"\(trashed.count) / "+trashSize
                ViewThatFits(in:.horizontal){
                    Text(value).font(.subheadline.monospacedDigit()).fixedSize(horizontal:true,vertical:false)
                    Text(value).font(.system(size:smallMetricSize).monospacedDigit()).fixedSize(horizontal:true,vertical:false)
                }.multilineTextAlignment(.center)
            }
        }
    }
}
struct HomeView:View{
    @ObservedObject var model:AppModel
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
                SummaryView(model:model).padding(.bottom,6)
                Button{
                    model.start(Catalog(id:"shuffle/"+model.scope.rawValue,titleKey:"shuffle",assets:model.scoped),shuffle:true)
                }label:{HStack(spacing:8){if model.preparingCatalogID=="shuffle/"+model.scope.rawValue{ProgressView()}else{AppIcon(mark:.shuffle,label:L("shuffle"))};Text(L("shuffle"))}.frame(maxWidth:.infinity).padding(6)}.buttonStyle(.bordered).disabled(model.busy)
                HStack{
                    Button{analysis(false)}label:{HStack(spacing:8){AppIcon(mark:.series,label:L("series"));Text(L("series"))}.frame(maxWidth:.infinity)}.buttonStyle(.bordered)
                    Button{analysis(true)}label:{HStack(spacing:8){AppIcon(mark:.duplicates,label:L("duplicates"));Text(L("duplicates"))}.frame(maxWidth:.infinity)}.buttonStyle(.bordered)
                }
                ViewThatFits(in:.horizontal){
                    HStack(spacing:4){ForEach(Scope.allCases,id:\.self){scope in filter(scope)}}
                    LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:4){ForEach(Scope.allCases,id:\.self){scope in filter(scope)}}
                }.padding(.top,6)
                HStack(spacing:6){
                    IconButton(mark:model.preferences.grid ? .list:.grid,label:L(model.preferences.grid ? "list":"grid")){model.update{$0.grid.toggle()}}
                    Menu{ForEach(CatalogMode.allCases,id:\.self){mode in Button(L(mode == .all ? "ungrouped":mode.rawValue)){model.update{$0.mode=mode}}}}label:{menuLabel(L(model.preferences.mode == .all ? "ungrouped":model.preferences.mode.rawValue))}
                    Menu{ForEach(CatalogOrder.allCases,id:\.self){order in Button(L(order.rawValue)){model.update{$0.catalogOrder=order}}}}label:{menuLabel(L(model.preferences.catalogOrder.rawValue))}
                }
                if model.preferences.mode == .size && model.scoped.contains(where:{$0.bytes==nil}){VStack(alignment:.leading){Text(L("size_incomplete")).font(.caption).foregroundStyle(.secondary);if model.sizeChecking{HStack{ProgressView(value:min(1,Double(model.sizeProgress)/Double(max(1,model.sizeTotal))));Button(L("cancel")){model.cancelSizeCheck()}}}else{Button(L("check_local_sizes")){model.checkNextSizes()}.disabled(!model.scoped.contains{ $0.bytes==nil && model.localAvailability[$0.id] != false })}}}
                    let catalogs=model.catalogs
                    if catalogs.isEmpty && !model.syncing{Text(L("no_media")).padding(.vertical)}
                    let visible=catalogs.filter{!model.preferences.hideCompleted || !$0.complete}
                    let incomplete=visible.filter{!$0.complete}
                    if !incomplete.isEmpty{catalogGrid(incomplete).padding(.top,6)}
                    if visible.contains(where:{ $0.complete }){
                        Text(L("completed")).font(.headline).frame(maxWidth:.infinity,alignment:.leading).padding(.top,incomplete.isEmpty ? 6:8)
                        catalogGrid(visible.filter(\.complete))
                    }
            }
            }
            .alert(L("scope_disabled"),isPresented:Binding(get:{scopePrompt != nil},set:{if !$0{scopePrompt=nil}})){
                Button(L("enable_scope")){
                    if let s=scopePrompt{model.update{p in switch s{case .all:break;case .screenshots:p.eligibility.screenshots=true;case .videos:p.eligibility.videos=true;case .screenRecordings:p.eligibility.videos=true;p.eligibility.recordings=true}};model.selectScope(s)}
                    scopePrompt=nil
                };Button(L("cancel"),role:.cancel){scopePrompt=nil}
            }
        }
    }
    private func menuLabel(_ text:String)->some View{HStack(spacing:5){Text(text);Image(systemName:"chevron.down").font(.caption)}.padding(9).background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:10))}
    private func filter(_ scope:Scope)->some View{
        Button{
            let e=model.preferences.eligibility
            let excluded=scope == .videos && !e.videos || scope == .screenshots && !e.screenshots || scope == .screenRecordings && (!e.videos || !e.recordings)
            if excluded{scopePrompt=scope}else{model.selectScope(scope)}
        }label:{
            VStack(spacing:3){
                Image(systemName:scope == .all ? "photo.on.rectangle":scope == .screenshots ? "viewfinder":scope == .screenRecordings ? "play.rectangle":"video").font(.title3)
                Text(scope == .screenRecordings ? L("screencasts_home"):scope.label).font(.caption2).lineLimit(1).fixedSize(horizontal:true,vertical:false).multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity,minHeight:52).padding(5).background(.primary.opacity(scope==model.scope ? 0.13:0.05),in:RoundedRectangle(cornerRadius:9))
        }.buttonStyle(.plain).foregroundStyle(scope==model.scope ? Color.accentColor:.secondary).accessibilityAddTraits(scope==model.scope ? .isSelected:[])
    }
    private func catalogAction(_ catalog:Catalog){if catalog.complete{model.openSorted(catalog)}else{model.start(catalog)}}
    private func preview(_ catalog:Catalog)->some View{
        Group{if let id=catalog.assets.first?.id{PhotoThumbnail(id:id,library:model.photos,revision:model.indexedRow(id)?.revised,indexGeneration:model.indexedRow(id)?.indexGeneration ?? 0)}else{AppIcon(mark:.empty,label:L("preview")).frame(maxWidth:.infinity,maxHeight:.infinity)}}
    }
    private func counts(_ catalog:Catalog)->some View{
        HStack(spacing:4){Text(catalogTitle(catalog)).font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.tail);Spacer(minLength:0);Text(countText(catalog.assets.count-catalog.unsorted,catalog.assets.count)).font(.caption.monospacedDigit()).fixedSize(horizontal:true,vertical:false)}
    }
    @ViewBuilder private func status(_ catalog:Catalog)->some View{
        if catalog.complete{Image(systemName:"checkmark.circle").foregroundStyle(Color.interactiveAccent(model.preferences.accent,scheme:colors)).frame(width:44,height:44).accessibilityLabel(L("completed"))}
        else if catalog.unsorted<catalog.assets.count{IconButton(mark:.history,label:L("review_sorted")){model.openSorted(catalog)}.accessibilityIdentifier("catalog.history."+catalog.id)}
    }
    private func progress(_ catalog:Catalog)->some View{
        ProgressView(value:catalog.assets.isEmpty ? 0:1-Double(catalog.unsorted)/Double(catalog.assets.count))
    }
    func catalogGrid(_ catalogs:[Catalog])->some View{
        LazyVGrid(columns:model.preferences.grid ? [GridItem(.adaptive(minimum:150))]:[GridItem(.flexible())],spacing:8){
            ForEach(catalogs){catalog in
                Group{
                    if model.preferences.grid{
                        VStack(alignment:.leading,spacing:4){
                            Button{catalogAction(catalog)}label:{preview(catalog).frame(height:100).clipped().clipShape(RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())}.buttonStyle(.plain)
                            HStack(spacing:4){
                                Button{catalogAction(catalog)}label:{VStack(spacing:4){counts(catalog);progress(catalog)}.frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityIdentifier("catalog.open."+catalog.id)
                                status(catalog)
                            }.frame(minHeight:44)
                        }
                    }else{
                        HStack(spacing:8){
                            Button{catalogAction(catalog)}label:{
                                HStack(spacing:8){preview(catalog).frame(width:44,height:44).clipShape(RoundedRectangle(cornerRadius:8));VStack(spacing:4){counts(catalog);progress(catalog)}}.contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("catalog.open."+catalog.id)
                            status(catalog)
                            Button{catalogAction(catalog)}label:{Image(systemName:"chevron.right").frame(width:44,height:44)}.buttonStyle(.plain).accessibilityLabel(L("review"))
                        }
                    }
                }.padding(8).background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:12))
                    .overlay{if model.preparingCatalogID==catalog.id{ProgressView().padding(10).background(.regularMaterial,in:RoundedRectangle(cornerRadius:10)).allowsHitTesting(false)}}
                    .disabled(model.busy)
            }
        }
    }
} 
func catalogTitle(_ c:Catalog)->String{
    switch c.titleKey{
    case "month":return c.date?.formatted(.dateTime.month(.wide).year()) ?? L("unknown_date")
    case "top":return String(format:L("top"),c.number ?? 0)
    case "batch":return String(format:L("batch_number"),c.number ?? 0)
    default:return L(c.titleKey)
    }
}
private func usefulVideoThumbnail(_ image:UIImage)->Bool{
    guard let cg=image.cgImage else{return false}
    var pixels=[UInt8](repeating:0,count:8*8*4)
    let drawn=pixels.withUnsafeMutableBytes{(raw:UnsafeMutableRawBufferPointer)->Bool in
        guard let context=CGContext(data:raw.baseAddress,width:8,height:8,bitsPerComponent:8,bytesPerRow:32,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return false}
        context.draw(cg,in:CGRect(x:0,y:0,width:8,height:8));return true
    }
    guard drawn else{return false}
    var offset:Int=0
    while offset+2<pixels.count{
        let red:Int=Int(pixels[offset])
        let green:Int=Int(pixels[offset+1])
        let blue:Int=Int(pixels[offset+2])
        let brightness:Int=red+green+blue
        if brightness>36{return true}
        offset+=4
    }
    return false
}
struct PhotoThumbnail:View{
    let id:String;let library:PhotoLibrary
    var revision:Int64?=nil
    var indexGeneration:Int64=0
    @State var image:UIImage?
    @State var request:PHImageRequestID?
    @State private var requestToken=UUID()
    @State private var videoRequest:PHImageRequestID?
    @State private var fallbackStarted=false
    @State private var isVideo=false
    private var requestIdentity:AssetRevisionIdentity{
        AssetRevisionIdentity(id:id,revision:revision,indexGeneration:indexGeneration)
    }
    var body:some View{
        GeometryReader{geo in
            ZStack{
                Color.primary.opacity(0.05)
                if let image{Image(uiImage:image).resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).clipped()}
                else if isVideo{Image(systemName:"video").font(.title2).foregroundStyle(.secondary).accessibilityLabel(L("preview"))}
                else{AppIcon(mark:.empty,label:L("preview"))}
            }
        }.clipped().contentShape(Rectangle()).allowsHitTesting(false).task(id:requestIdentity){
            requestToken=UUID();let token=requestToken
            if let request{library.imageManager.cancelImageRequest(request)}
            if let videoRequest{library.imageManager.cancelImageRequest(videoRequest)}
            image=nil;fallbackStarted=false;isVideo=library.asset(id)?.mediaType == .video
            request=library.image(id:id,target:CGSize(width:300,height:300),network:false){candidate,degraded,_ in
                guard requestToken==token else{return}
                if let candidate, !isVideo || usefulVideoThumbnail(candidate){self.image=candidate}
                else if !degraded && isVideo && self.image==nil && !fallbackStarted{
                    fallbackStarted=true
                    videoRequest=library.videoPreview(id:id){fallback in
                        guard requestToken==token,self.image==nil,let fallback,usefulVideoThumbnail(fallback) else{return}
                        self.image=fallback
                    }
                }
            }
        }.onDisappear{requestToken=UUID();if let request{library.imageManager.cancelImageRequest(request)};if let videoRequest{library.imageManager.cancelImageRequest(videoRequest)}}
    }
}
struct Viewer:View{
    @ObservedObject var model:AppModel
    @State private var albumIdentity:CardIdentity?
    @State private var albumPicker=false
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body:some View{
        VStack(spacing:0){
            HStack(alignment:.center){
                IconButton(mark:.back,label:L("back")){model.exit()}.disabled(model.busy)
                Spacer(minLength:0)
                if model.preferences.progress,let catalog=model.active{
                    let progress=model.viewerProgress(catalog)
                    VStack(spacing:2){
                        Text(countText(progress.processed,progress.total)).font(.caption.monospacedDigit())
                        ProgressView(value:progress.total==0 ? 0:Double(progress.processed)/Double(progress.total))
                    }.frame(maxWidth:200).frame(minHeight:44,alignment:.bottom)
                }
                Spacer(minLength:0)
                IconButton(mark:.undo,label:L("undo")){model.undo()}.disabled(!model.canUndo)
            }.frame(maxWidth:.infinity)
            if model.shufflePaused && model.current != nil{Spacer();Text(L("session_limit"));Button(L("continue_label")){model.restartShuffleLimit()}.buttonStyle(.borderedProminent);Button(L("back")){model.exit()}.disabled(model.busy);Spacer()}
            else if let row=model.current,let identity=model.cardIdentity{
                if model.preferences.creationDate || model.preferences.fileSize || model.preferences.availability || model.preferences.filename{
                    VStack(spacing:2){
                        if model.preferences.creationDate || model.preferences.fileSize || model.preferences.availability{
                            ViewThatFits(in:.horizontal){
                                HStack{metadata(row)}
                                VStack(spacing:2){metadata(row)}
                            }.font(.caption)
                        }
                        if model.preferences.filename{Text(row.name.isEmpty ? L("unknown_filename"):row.name).font(.caption).lineLimit(2)}
                    }.padding(.top,model.preferences.progress ? 8:0).padding(.bottom,16)
                }else if model.preferences.progress{Color.clear.frame(height:16)}
                GeometryReader{geo in
                    ZStack{
                        SortingCard(row:row,identity:identity,model:model,extent:geo.size,perform:{action in perform(action,identity:identity)})
                            .id(identity)
                            .transition(.asymmetric(insertion:.opacity,removal:.opacity))
                    }.animation(reduceMotion ? nil:.easeOut(duration:0.18),value:identity.id)
                }.clipped()
                if model.preferences.quickAlbums{ScrollView(.horizontal,showsIndicators:false){HStack{ForEach(model.albums.filter{model.albumPreferences[$0.id] != nil}.sorted{a,b in
                    let x=model.albumPreferences[a.id],y=model.albumPreferences[b.id]
                    if (x?.pinned ?? false) != (y?.pinned ?? false){return x?.pinned ?? false}
                    return model.preferences.albumOrder == .recent ? (x?.used ?? 0)>(y?.used ?? 0):a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
                }.prefix(6)){album in Button(album.title){model.chooseAlbums([album.id],expected:identity)}.buttonStyle(.bordered).disabled(model.busy)}}}.task(id:identity.session){let library=model.photos;model.albums=await Task.detached(priority:.utility){library.albums()}.value}}
                if model.preferences.actionButtons{HStack{ForEach(SortAction.allCases.filter{$0 != .none},id:\.self){action in Button{perform(action,identity:identity)}label:{AppIcon(mark:action.icon,label:action.label,color:action.tint).frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.plain).disabled(model.busy)}}}
            }else{
                Spacer()
                let skipped=model.skipped.filter{id in model.rows.contains{$0.id==id && $0.decision==Decision.unsorted.rawValue}}.count
                if skipped>0{Text(String(format:L("skipped_remaining"),skipped));Button(L("review_skipped")){model.reviewSkipped()}}
                else{Text(L("finished"));if !model.pending.isEmpty{Button(L("review")){model.openContext(.deletionQueue)}}}
                Button(L("back")){model.exit()}.disabled(model.busy)
                Spacer()
            }
        }.padding(12)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .onAppear{model.prefetchNext()}
        .onChange(of:model.current?.id){id in model.prefetchNext();if id==nil{model.completeCatalog()}}
        .onDisappear{model.stopPrefetch()}
        .onChange(of:model.scanComplete){done in if done&&model.current==nil{model.completeCatalog()}}
        .sheet(isPresented:$albumPicker,onDismiss:{albumIdentity=nil}){
            AlbumPicker(model:model){ids in
                let captured=albumIdentity;albumPicker=false
                if let captured{model.chooseAlbums(ids,expected:captured)}
            }
        }
    }
    @ViewBuilder private func metadata(_ row:AssetRow)->some View{
        if model.preferences.creationDate{Text(row.created.map{dateTimeText(Date(timeIntervalSince1970:Double($0)/1000),preferences:model.preferences)} ?? L("unknown_date"))}
        if model.preferences.fileSize{Text(byteText(row.bytes))}
        if model.preferences.availability{Text(L(model.localAvailability[row.id].map{$0 ? "local_available":"cloud_available"} ?? "availability_unknown"))}
    }
    private func perform(_ action:SortAction,identity:CardIdentity){
        guard !model.shufflePaused,!model.busy,model.matches(identity) else{return}
        if action == .album{
            albumIdentity=identity;albumPicker=true
            let library=model.photos
            Task{let albums=await Task.detached(priority:.utility){library.albums()}.value;if albumIdentity==identity && model.matches(identity){model.albums=albums}}
        }
        else{model.action(action,expected:identity)}
    }
}
// Only the media surface gets the sorting recognizer. Playback controls and the zoomed
// image's pan recognizer do not share that recognizer or the transient card state.
struct SortingGesture:ViewModifier{
    let enabled:Bool
    let changed:(CGSize)->Void
    let ended:(CGSize)->Void
    let cancelled:()->Void
    @GestureState private var active=false
    func body(content:Content)->some View{
        content.contentShape(Rectangle()).gesture(
            DragGesture(minimumDistance:5,coordinateSpace:.global).updating($active){_,state,_ in state=true}.onChanged{changed($0.translation)}.onEnded{ended($0.translation)},
            including:enabled ? .all:.subviews
        ).onChange(of:active){value in if !value{cancelled()}}
    }
}
struct OptionalSortGesture:ViewModifier{
    let gesture:SortingGesture?
    @ViewBuilder func body(content:Content)->some View{
        if let gesture{content.modifier(gesture)}else{content}
    }
}
struct SortingCard:View{
    let row:AssetRow
    let identity:CardIdentity
    @ObservedObject var model:AppModel
    let extent:CGSize
    let perform:(SortAction)->Void
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var translation=CGSize.zero
    @State private var accepted=false
    @State private var zoom:CGFloat=1
    private func mapped(_ move:CGSize)->SortAction{
        model.preferences.bindings[SwipeRouting.direction(x:Double(move.width),y:Double(move.height))] ?? .none
    }
    var body:some View{
        ZStack{
            FullPhoto(row:row,model:model,end:{if model.preferences.autoAdvance,model.matches(identity){perform(.skip)}},zoomChanged:{zoom=$0;if $0>1{translation = .zero}},sortGesture:SortingGesture(enabled:zoom<=1 && !accepted && !model.busy,changed:{move in
                guard !accepted,!model.busy,model.matches(identity),zoom<=1 else{return}
                translation=move
            },ended:{move in
                guard !accepted,!model.busy,model.matches(identity),zoom<=1,SwipeRouting.accepted(x:Double(move.width),y:Double(move.height),width:Double(extent.width),height:Double(extent.height),sensitivity:model.preferences.sensitivity) else{reset();return}
                let action=mapped(move)
                guard action != .none else{reset();return}
                if action == .album || action == .favorite && !model.preferences.favoriteCounts{reset();perform(action);return}
                accepted=true
                let horizontal=abs(move.width)>=abs(move.height)
                let travel=horizontal ? CGSize(width:move.width>0 ? extent.width*1.15:-extent.width*1.15,height:move.height):CGSize(width:move.width,height:move.height>0 ? extent.height*1.15:-extent.height*1.15)
                withAnimation(reduceMotion ? nil:.easeOut(duration:0.20)){translation=travel}
                perform(action)
            },cancelled:{if !accepted{reset()}}))
            .offset(reduceMotion && accepted ? .zero:translation)
            .rotationEffect(.degrees(reduceMotion ? 0:Double(translation.width)/45))
            .accessibilityAction(named:Text(L("keep"))){perform(.keep)}
            .accessibilityAction(named:Text(L("trash"))){perform(.trash)}
            .accessibilityAction(named:Text(L("album"))){perform(.album)}
            .accessibilityAction(named:Text(L("favorite"))){perform(.favorite)}
            .accessibilityAction(named:Text(L("skip"))){perform(.skip)}
            if !accepted && abs(translation.width)+abs(translation.height)>18{SwipeFeedback(action:mapped(translation),showLabel:model.preferences.swipeActionLabels).allowsHitTesting(false)}
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .onChange(of:model.busy){busy in if !busy && model.matches(identity){reset()}}
        .task{await model.resolveSize(row,checkAvailability:true)}
    }
    private func reset(){withAnimation(reduceMotion ? nil:.spring(response:0.25,dampingFraction:0.8)){translation = .zero;accepted=false}}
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
    var sortGesture:SortingGesture?=nil
    @State var visible=false
    @State var playing=false
    @State var position=0.0
    @State var duration=0.0
    @State var observer:Any?
    var body:some View{
        ZStack{
            VideoSurface(player:player).modifier(OptionalSortGesture(gesture:sortGesture)).onTapGesture{visible.toggle()}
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
        private let decoder=DispatchQueue(label:"SwipeMyMedia.GIF.decode",qos:.userInitiated)
        private var source:CGImageSource?
        private var timer:Timer?
        private var generation=UUID()
        private var index=0
        weak var view:UIImageView?
        func start(_ data:Data,view:UIImageView){
            stop();self.view=view;let token=generation
            decoder.async{[weak self] in
                let source=CGImageSourceCreateWithData(data as CFData,nil)
                DispatchQueue.main.async{guard let self,self.generation==token else{return};self.source=source;self.index=0;self.advance()}
            }
        }
        func advance(){
            guard let source,let view else{return}
            let token=generation,frameIndex=index
            decoder.async{[weak self,weak view] in
                let count=CGImageSourceGetCount(source);guard count>0 else{return}
                let opts:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:2000,kCGImageSourceCreateThumbnailWithTransform:true]
                let frame=CGImageSourceCreateThumbnailAtIndex(source,frameIndex,opts as CFDictionary)
                let properties=CGImageSourceCopyPropertiesAtIndex(source,frameIndex,nil) as? [CFString:Any]
                let gif=properties?[kCGImagePropertyGIFDictionary] as? [CFString:Any]
                let delay=(gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
                DispatchQueue.main.async{
                    guard let self,let view,self.generation==token else{return}
                    if let frame{view.image=UIImage(cgImage:frame)}
                    guard count>1 else{return}
                    self.index=(frameIndex+1)%count
                    self.timer=Timer.scheduledTimer(withTimeInterval:max(0.02,delay),repeats:false){[weak self] _ in self?.advance()}
                }
            }
        }
        func stop(){generation=UUID();timer?.invalidate();timer=nil;source=nil}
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
    var sortGesture:SortingGesture?=nil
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
    private var isTestMedia:Bool{
        #if DEBUG
        return AppModel.uiFixture
        #else
        return false
        #endif
    }
    private func explicitlyLoaded(){
        if retry>0{Task{await model.resolveSize(row,retry:true)}}
    }
    var body:some View{
        ZStack{
            if isTestMedia{
                RoundedRectangle(cornerRadius:12).fill(Color.gray.opacity(0.35)).overlay{Text(row.name)}
                    .modifier(OptionalSortGesture(gesture:sortGesture)).accessibilityElement(children:.combine).accessibilityIdentifier("sorting.asset."+row.id)
            }else if video,let player{PlayerControls(player:player,model:model,sortGesture:sortGesture)}
            else if let livePhoto{LivePhotoSurface(photo:livePhoto).modifier(OptionalSortGesture(gesture:sortGesture))}
            else if let gif{AnimatedImageSurface(data:gif).modifier(OptionalSortGesture(gesture:sortGesture))}
            else if let image{Image(uiImage:image).resizable().scaledToFit()
                .scaleEffect(zoom).offset(pan)
                .modifier(OptionalSortGesture(gesture:sortGesture))
                .simultaneousGesture(MagnificationGesture().onChanged{zoom=max(1,min(4,zoomBase*$0));zoomChanged(zoom);if zoom==1{pan = .zero}}.onEnded{_ in zoomBase=zoom;if zoom==1{panBase = .zero}})
                .simultaneousGesture(DragGesture().onChanged{if zoom>1{pan=CGSize(width:panBase.width+$0.translation.width,height:panBase.height+$0.translation.height)}}.onEnded{_ in panBase=pan},including:zoom>1 ? .all:.none)
                .onTapGesture(count:2){zoom=zoom>1 ? 1:2;zoomBase=zoom;zoomChanged(zoom);if zoom==1{pan = .zero;panBase = .zero}}}
            else if unavailable{VStack{Text(L("error_access"));Button(L("load_media")){retry+=1}}}
            else{ProgressView(value:loading)}
        }.overlay(alignment:.bottom){
            if unavailable && image != nil{Button(L("load_media")){retry+=1}.buttonStyle(.borderedProminent).padding(8)}
        }.task(id:retry){
            guard !isTestMedia else{return}
            if let request{model.photos.imageManager.cancelImageRequest(request)}
            player?.pause();player=nil;image=nil;gif=nil;livePhoto=nil;unavailable=false;loading=0
            let token=UUID();generation=token
            guard let asset=model.photos.asset(row.id)else{unavailable=true;return}
            if video{
                let options=PHVideoRequestOptions();options.isNetworkAccessAllowed=retry>0
                options.progressHandler={value,_,_,_ in DispatchQueue.main.async{if generation==token{loading=value}}}
                request=model.photos.imageManager.requestPlayerItem(forVideo:asset,options:options){item,_ in
                    DispatchQueue.main.async{
                        guard generation==token else{return}
                        guard let item else{unavailable=true;return}
                        let p=AVPlayer(playerItem:item);p.isMuted = !model.sessionAudio;player=p;explicitlyLoaded()
                        if model.preferences.autoplay{p.play()}
                    }
                }
            }else if asset.mediaSubtypes.contains(.photoLive){
                let options=PHLivePhotoRequestOptions();options.isNetworkAccessAllowed=retry>0;options.deliveryMode = .highQualityFormat
                options.progressHandler={value,_,_,_ in DispatchQueue.main.async{if generation==token{loading=value}}}
                request=model.photos.imageManager.requestLivePhoto(for:asset,targetSize:CGSize(width:2000,height:2000),contentMode:.aspectFit,options:options){photo,info in
                    DispatchQueue.main.async{guard generation==token else{return};if let photo{livePhoto=photo;explicitlyLoaded()}else if info?[PHImageResultIsDegradedKey] as? Bool != true{unavailable=true}}
                }
            }else if row.name.lowercased().hasSuffix(".gif"){
                let options=PHImageRequestOptions();options.isNetworkAccessAllowed=retry>0;options.version = .original;options.deliveryMode = .highQualityFormat
                options.progressHandler={value,_,_,_ in DispatchQueue.main.async{if generation==token{loading=value}}}
                request=model.photos.imageManager.requestImageDataAndOrientation(for:asset,options:options){data,_,_,_ in
                    DispatchQueue.main.async{guard generation==token else{return};if let data{gif=data;explicitlyLoaded()}else{unavailable=true}}
                }
            }else{
                request=model.photos.image(id:row.id,target:CGSize(width:2000,height:2000),network:retry>0,progress:{if generation==token{loading=$0}}){image,degraded,error in
                    guard generation==token else{return}
                    if let image{self.image=image;if !degraded{explicitlyLoaded()}};if (error != nil || image==nil) && !degraded{unavailable=true}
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
            }}.padding(.horizontal,-16)
            HStack{TextField(L("new_album"),text:$name).textFieldStyle(.roundedBorder);IconButton(mark:.add,label:L("new_album")){Task{if let id=await model.createAlbum(name){select([id])}}}.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)}
            if multi{Button(L("confirm")){select(selection)}.disabled(selection.isEmpty)}
        }.padding(.horizontal,16).padding(.vertical,8)
    }
}
struct SortedReview:View{
    @ObservedObject var model:AppModel
    let catalog:Catalog
    var body:some View{MediaReview(model:model,catalog:catalog).id(catalog.id)}
}
struct FullscreenPreview:View{
    let row:AssetRow
    @ObservedObject var model:AppModel
    @Environment(\.dismiss) var dismiss
    private var actual:AssetRow?{
        guard model.access,let current=model.indexedRow(row.id),current.present,!current.confirmedTrash else{return nil}
        return current
    }
    var body:some View{
        VStack{
            header
            if let actual{media(actual)}
            else{Text(L("error_access"));Spacer()}
        }.padding(10)
    }
    private var header:some View{
        let name=actual?.name ?? row.name
        return HStack{
            IconButton(mark:.back,label:L("back")){dismiss()}
            Spacer()
            Text(name.isEmpty ? L("unknown_filename"):name)
                .font(.caption).lineLimit(1).accessibilityIdentifier("preview.asset."+row.id)
            Spacer()
        }
    }
    @ViewBuilder private func media(_ actual:AssetRow)->some View{
        if model.preferences.creationDate{
            let date=actual.created.map{dateTimeText(Date(timeIntervalSince1970:Double($0)/1000),preferences:model.preferences)} ?? L("unknown_date")
            Text(date).font(.caption)
        }
        if model.preferences.fileSize{Text(byteText(actual.bytes)).font(.caption)}
        FullPhoto(row:actual,model:model)
            .id(AssetRevisionIdentity(actual))
            .task(id:AssetRevisionIdentity(actual)){await model.resolveSize(actual)}
    }
}
func queueSize(_ rows:[AssetRow])->String{
    let known=rows.compactMap(\.bytes)
    if !rows.isEmpty&&known.isEmpty{return L("unknown_size")}
    let value=byteText(known.reduce(0,+))
    return known.count != rows.count ? String(format:L("partial_size"),value):value
}
struct ReviewCard:View{
    let row:AssetRow
    @ObservedObject var model:AppModel
    let selected:Bool
    let toggle:()->Void
    let preview:()->Void
    var recommended:Bool?=nil
    var returnAction:(()->Void)?=nil
    var selectable=true
    var mode:ReviewMode = .detailed
    private var name:String{row.name.isEmpty ? L("unknown_filename"):row.name}
    private var date:String{row.created.map{dateTimeText(Date(timeIntervalSince1970:Double($0)/1000),preferences:model.preferences)} ?? L("unknown_date")}
    private var isVideo:Bool{row.kind==MediaKind.video.rawValue || row.kind==MediaKind.screenRecording.rawValue}
    private var durationLabel:String?{
        guard let seconds=row.duration,seconds.isFinite,seconds>0,seconds<Double(Int.max) else{return nil}
        let whole=Int(seconds)
        return String(format:"%d:%02d",whole/60,whole%60)
    }
    @ViewBuilder private var videoOverlay:some View{
        if isVideo{
            HStack(spacing:4){
                Image(systemName:"play.fill")
                if let durationLabel{Text(durationLabel).font(.caption2.monospacedDigit())}
            }.foregroundStyle(Color.white)
                .padding(5).background(Color.black.opacity(0.65),in:Capsule()).padding(4)
        }
    }
    private var previewButton:some View{
        Button(action:preview){
            PhotoThumbnail(id:row.id,library:model.photos,revision:row.revised,indexGeneration:row.indexGeneration)
                .overlay(alignment:.bottomTrailing){videoOverlay}
                .clipped().clipShape(RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!row.present).accessibilityLabel(L("preview")+" "+name).accessibilityIdentifier("review.preview."+row.id)
    }
    private var filename:some View{
        Text(name).font(.caption).lineLimit(mode == .detailed ? nil:1).truncationMode(.middle).accessibilityLabel(name)
    }
    private var compactMetadata:some View{
        let label=byteText(row.bytes)+" · "+date
        return ViewThatFits(in:.horizontal){
            Text(label).font(.caption2).fixedSize(horizontal:true,vertical:false)
            Text(label).font(.caption2).fixedSize(horizontal:false,vertical:true)
        }.foregroundStyle(.secondary)
    }
    @ViewBuilder private var resetButton:some View{
        if let returnAction{IconButton(mark:.undo,label:L("mark_unsorted"),action:returnAction).disabled(model.busy).accessibilityIdentifier("review.return."+row.id)}
    }
    private var checkbox:some View{
        Button(action:toggle){
            Image(systemName:selected ? "checkmark.square.fill":"square").font(.title3).foregroundStyle(selected ? Color.accentColor:Color.secondary).frame(width:44,height:44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(L("mark_selected")+" "+name).accessibilityIdentifier("review.select."+row.id).accessibilityAddTraits(selected ? .isSelected:[]).disabled(model.busy || !selectable)
    }
    @ViewBuilder private var limitedNotice:some View{
        if !row.present{Text(L("limited")).font(.caption2)}
    }
    @ViewBuilder private var recommendationBadge:some View{
        if let recommended{
            HStack(spacing:4){
                if recommended{Image(systemName:"bookmark")}
                Text(L(recommended ? "suggested_keep":"extra_copy"))
            }.font(.caption2).multilineTextAlignment(.center)
                .frame(maxWidth:.infinity,minHeight:36)
                .background(Color.primary.opacity(0.07),in:RoundedRectangle(cornerRadius:8))
        }
    }
    private var detailMetadata:some View{
        let sizeLabel=byteText(row.bytes)
        let dateLabel=date
        let alignment:Alignment=returnAction==nil ? .leading:.center
        return ViewThatFits(in:.horizontal){
            HStack(spacing:4){chip(sizeLabel);chip(dateLabel)}
            VStack(spacing:2){chip(sizeLabel);chip(dateLabel)}
        }.frame(maxWidth:.infinity,alignment:alignment)
    }
    private var detailedControls:some View{
        HStack(spacing:4){
            resetButton
            detailMetadata
            checkbox
        }.padding(.bottom,-8)
    }
    private var gridControls:some View{
        HStack{resetButton;Spacer();checkbox}
    }
    private var listContent:some View{
        HStack(spacing:6){
            previewButton.frame(width:60,height:60).contentShape(Rectangle())
            VStack(alignment:.leading,spacing:2){
                filename
                compactMetadata
                limitedNotice
            }.frame(maxWidth:.infinity,alignment:.leading)
            resetButton
            checkbox
        }
    }
    private var tileContent:some View{
        VStack(spacing:4){
            previewButton.aspectRatio(1.4,contentMode:.fit).contentShape(Rectangle())
            filename.frame(maxWidth:.infinity)
            recommendationBadge
            if mode == .grid{
                compactMetadata
                gridControls
            }else{detailedControls}
            limitedNotice
        }
    }
    @ViewBuilder private var cardContent:some View{
        if mode == .list{listContent}
        else{tileContent}
    }
    // Keep independently type-checked view-builder expressions for the shared
    // review layouts; no type erasure or expanded compiler timeout is needed.
    var body:some View{
        cardContent
            .padding(8)
            .background(Color.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(selected ? Color.accentColor:Color.clear,lineWidth:2).allowsHitTesting(false))
            .task(id:AssetRevisionIdentity(row)){await model.resolveSize(row)}
    }
    private func chip(_ value:String)->some View{Text(value).font(.caption2).multilineTextAlignment(.center).padding(4).background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:6))}
}
struct SelectionFooter:View{
    let rows:[AssetRow]
    let clear:()->Void
    var body:some View{
        HStack{
            Text(String(format:L("selected_summary"),rows.count,queueSize(rows))).font(.caption).accessibilityIdentifier("review.selection.summary")
            Spacer()
            Button(L("clear_selection"),action:clear).disabled(rows.isEmpty).frame(minHeight:44)
        }
    }
}
struct TrashView:View{
    @ObservedObject var model:AppModel
    var body:some View{MediaReview(model:model,catalog:nil)}
}
struct MediaReview:View{
    @ObservedObject var model:AppModel
    let catalog:Catalog?
    @Environment(\.dynamicTypeSize) var typeSize
    @ScaledMetric(relativeTo:.headline) private var monthHeadingSize:CGFloat=18
    @State private var selected=Set<String>()
    @State private var prompt:ReviewPrompt?
    @State private var preview:AssetRow?
    @State private var selectedPeriod:String?
    struct ReviewPrompt{
        enum Kind{case individual,selected,all}
        let kind:Kind
        let rows:[AssetRow]
        let hidden:Int
    }
    private var mode:ReviewMode{catalog==nil ? model.preferences.queueMode:model.preferences.sortedMode}
    private var catalogRows:[AssetRow]{
        guard let catalog else{return model.pending}
        let ids=Set(catalog.assets.map(\.id))
        return model.rows.filter{ids.contains($0.id) && $0.present && !$0.confirmedTrash}
    }
    private var rows:[AssetRow]{catalog==nil ? catalogRows:catalogRows.filter{$0.decision != Decision.unsorted.rawValue}}
    private var grouped:Bool{catalog?.isMonth != true}
    private var groups:[(String,[AssetRow])]{
        if !grouped{return [("",rows)]}
        let grouped=Dictionary(grouping:rows){row in row.created.map{Date(timeIntervalSince1970:Double($0)/1000).formatted(.dateTime.year().month(.wide))} ?? L("unknown_date")}
        return grouped.sorted{a,b in (a.value.compactMap(\.created).max() ?? Int64.min)>(b.value.compactMap(\.created).max() ?? Int64.min)}
    }
    private var visible:[(String,[AssetRow])]{groups.filter{selectedPeriod==nil||$0.0==selectedPeriod}}
    private var visibleIDs:Set<String>{Set(visible.flatMap{$0.1.map(\.id)})}
    private var selection:[AssetRow]{rows.filter{selected.contains($0.id)}}
    private var hidden:Int{selection.filter{!visibleIDs.contains($0.id)}.count}
    private var returnLabel:String{selection.isEmpty ? L("return_selected"):selection.count==rows.count ? L("return_all"):selection.count==1 ? L("return_one_count"):String(format:L("return_count"),selection.count)}
    private var trashLabel:String{selection.isEmpty ? L("trash_selected"):selection.count==1 ? L("trash_one_count"):String(format:L("trash_count"),selection.count)}
    private var modeIcon:String{mode == .detailed ? "rectangle.grid.1x2":mode == .list ? "list.bullet":"square.grid.2x2"}
    private var controls:some View{
        HStack(spacing:8){
            Menu{
                ForEach(ReviewMode.allCases,id:\.self){choice in
                    Button{model.update{if catalog==nil{$0.queueMode=choice}else{$0.sortedMode=choice}}}label:{if mode==choice{Label(L(choice.rawValue),systemImage:"checkmark")}else{Text(L(choice.rawValue))}}
                }
            }label:{Image(systemName:modeIcon).font(.title3).frame(width:44,height:44).contentShape(Rectangle())}.accessibilityLabel(L("review_display_mode")).accessibilityValue(L(mode.rawValue)).accessibilityIdentifier("review.mode")
            if grouped{
                Menu{
                    Button(L("all_dates")){selectedPeriod=nil}
                    ForEach(groups,id:\.0){name,_ in Button(name){selectedPeriod=name}}
                }label:{HStack{Text(selectedPeriod ?? L("all_dates"));Image(systemName:"chevron.down").font(.caption)}.padding(9).background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:10))}
            }
            Button(L("select_all")){selected.formUnion(visibleIDs)}.disabled(model.busy || visibleIDs.isEmpty).frame(minHeight:44)
        }.frame(maxWidth:.infinity)
    }
    private var columns:[GridItem]{
        if mode == .list || typeSize.isAccessibilitySize{return [GridItem(.flexible())]}
        return [GridItem(.adaptive(minimum:mode == .grid ? 146:245),spacing:8)]
    }
    @ViewBuilder private var queueSummary:some View{
        if catalog==nil{
            let photos=rows.filter{$0.kind==MediaKind.photo.rawValue||$0.kind==MediaKind.screenshot.rawValue}.count
            AlignedMetrics(values:[photos.formatted(),(rows.count-photos).formatted(),queueSize(rows)],labels:[L("photos"),L("videos"),L("total_size")],compact:true)
        }
    }
    private func reviewCard(_ row:AssetRow)->some View{
        ReviewCard(row:row,model:model,selected:selected.contains(row.id),
            toggle:{selected=ReviewSelection.toggle(row.id,in:selected)},preview:{preview=row},
            returnAction:{requestIndividual(row)},mode:mode)
    }
    private func reviewGroup(_ name:String,_ items:[AssetRow])->some View{
        VStack(spacing:8){
            if grouped{
                Text(name).font(.system(size:monthHeadingSize,weight:.semibold))
                    .frame(maxWidth:.infinity).accessibilityAddTraits(.isHeader)
            }
            LazyVGrid(columns:columns,spacing:8){
                ForEach(items){row in reviewCard(row)}
            }
        }
    }
    private var reviewScroll:some View{
        ScrollView{
            LazyVStack(spacing:16){
                ForEach(visible,id:\.0){name,items in reviewGroup(name,items)}
            }.padding(.top,8).padding(.bottom,8)
        }
    }
    private var returnSelectionButton:some View{
        Button{prompt=ReviewPrompt(kind:.selected,rows:selection,hidden:hidden)}label:{
            Text(catalog==nil ? returnLabel:L("reset_selected_sorting")).frame(maxWidth:.infinity,minHeight:44)
        }.buttonStyle(.bordered).disabled(model.busy||selection.isEmpty)
    }
    @ViewBuilder private var finalActionButton:some View{
        if catalog==nil{
            Button{model.trash(selection)}label:{
                Text(trashLabel).foregroundStyle(Color.white).frame(maxWidth:.infinity,minHeight:44)
            }.buttonStyle(.borderedProminent).tint(.red).disabled(model.busy||selection.isEmpty||selection.contains{!$0.present})
        }else{
            Button{prompt=ReviewPrompt(kind:.all,rows:catalogRows,hidden:0)}label:{
                Text(L("reset_sorting")).frame(maxWidth:.infinity,minHeight:44)
            }.buttonStyle(.bordered).disabled(model.busy)
        }
    }
    @ViewBuilder private var reviewContent:some View{
        if rows.isEmpty{
            Text(L(catalog==nil ? "no_pending":"no_media")).frame(maxWidth:.infinity).padding(.top,16)
            Spacer()
        }else{
            controls
            reviewScroll
            SelectionFooter(rows:selection){selected.removeAll()}
            if hidden>0{Text(String(format:L("hidden_selection"),hidden)).font(.caption).frame(maxWidth:.infinity,alignment:.leading)}
            returnSelectionButton
            finalActionButton
        }
    }
    var body:some View{
        VStack(spacing:8){
            queueSummary
            reviewContent
        }.padding(.horizontal,16).padding(.bottom,8)
        .onChange(of:rows.map(\.id)){ids in selected.formIntersection(ids)}
        .onChange(of:groups.map(\.0)){periods in if let selectedPeriod,!periods.contains(selectedPeriod){self.selectedPeriod=nil}}
        .alert(L(prompt?.kind == .individual ? "mark_unsorted_question":"sorting_reset_prompt"),isPresented:Binding(get:{prompt != nil},set:{if !$0{prompt=nil}})){
            if let prompt{
                if prompt.kind == .individual{
                    Button(L("mark_unsorted")){apply(prompt)}
                    Button(L("mark_unsorted_opt_out")){apply(prompt,disable:true)}
                }else{Button(L(catalog==nil ? "mark_unsorted":"reset"),role:.destructive){apply(prompt)}}
            }
            Button(L("cancel"),role:.cancel){prompt=nil}
        }message:{
            if let prompt{
                if prompt.kind == .individual{Text(L(catalog==nil ? "return_one_explanation":"reset_item_explanation"))}
                else{Text(String(format:L(catalog==nil ? "bulk_return_prompt":"reset_selected_prompt"),prompt.rows.count)+(prompt.hidden>0 ? "\n"+String(format:L("hidden_selection"),prompt.hidden):""))}
            }
        }
        .fullScreenCover(item:$preview){row in FullscreenPreview(row:row,model:model)}
    }
    private func requestIndividual(_ row:AssetRow){
        let confirmation=ReviewPrompt(kind:.individual,rows:[row],hidden:0)
        if model.preferences.confirmIndividualReturns{prompt=confirmation}else{apply(confirmation)}
    }
    private func apply(_ value:ReviewPrompt,disable:Bool=false){
        defer{prompt=nil}
        let current=Dictionary(uniqueKeysWithValues:(value.kind == .all ? catalogRows:rows).map{($0.id,$0)})
        guard value.rows.allSatisfy({row in current[row.id]?.revised==row.revised && current[row.id]?.indexGeneration==row.indexGeneration && current[row.id] != nil}) else{model.problem=L("error_state");return}
        model.confirmReviewChange(value.rows,queueReturn:catalog==nil,disableIndividualConfirmation:disable,onlySorted:value.kind != .all)
    }
}
struct Statistics:View{
    @ObservedObject var model:AppModel
    var body:some View{
        GutterScrollView{VStack(spacing:22){
            SummaryView(model:model)
            HStack{
                Metric(number:model.lifetime.filter{$0.trashed && ($0.kind==MediaKind.photo.rawValue||$0.kind==MediaKind.screenshot.rawValue)}.count.formatted(),label:L("photos"))
                Metric(number:model.lifetime.filter{$0.trashed && ($0.kind==MediaKind.video.rawValue||$0.kind==MediaKind.screenRecording.rawValue)}.count.formatted(),label:L("videos"))
            }
            Metric(number:model.lifetime.filter(\.albumAssigned).count.formatted(),label:L("album_count"))
            Metric(number:model.catalogCompletions.formatted(),label:L("completed_catalogs"))
            if model.preferences.achievements{Metric(number:model.unlocked.count.formatted(),label:L("achievements"))}
            HStack{Metric(number:model.lifetime.filter{$0.sorted && ($0.kind==MediaKind.photo.rawValue||$0.kind==MediaKind.screenshot.rawValue)}.count.formatted(),label:L("sorted_photos"));Metric(number:model.lifetime.filter{$0.sorted && ($0.kind==MediaKind.video.rawValue||$0.kind==MediaKind.screenRecording.rawValue)}.count.formatted(),label:L("sorted_videos"))}
        }}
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
    @ScaledMetric(relativeTo:.headline) private var headingSize:CGFloat=20
    @Environment(\.colorScheme) var colors
    private var settingsLink:some View{
        Button{model.openSwipeSettings()}label:{Text(L("settings")).underline().foregroundStyle(Color.interactiveAccent(model.preferences.accent,scheme:colors))}
            .buttonStyle(.plain).accessibilityAddTraits(.isLink).accessibilityIdentifier("guide.settings-link")
    }
    var body:some View{
        GutterScrollView{VStack(spacing:16){
            VStack(spacing:6){
                Text(L("current_swipe_mappings")).font(.system(size:headingSize,weight:.semibold))
                ForEach(Direction.allCases,id:\.self){direction in
                    let action=model.preferences.bindings[direction] ?? .none
                    HStack(spacing:8){AppIcon(mark:action.icon,label:action.label);Text(L(direction.rawValue)+" · "+action.label)}
                }
            }.frame(maxWidth:.infinity)
            PracticeCard(model:model)
            VStack(spacing:6){
                Text(L("how_it_works")).font(.system(size:headingSize,weight:.semibold))
                VStack(alignment:.leading,spacing:6){
                    ForEach(["guide_practice","guide_settings_prefix","guide_trash","guide_undo","guide_albums"],id:\.self){id in
                        HStack(alignment:.firstTextBaseline,spacing:8){
                            Text("–").foregroundStyle(.secondary)
                            if id=="guide_settings_prefix"{
                                ViewThatFits(in:.horizontal){
                                    HStack(alignment:.firstTextBaseline,spacing:4){Text(L(id)).fixedSize(horizontal:true,vertical:false);settingsLink}
                                    VStack(alignment:.leading,spacing:0){Text(L(id));settingsLink}
                                }
                            }else{Text(L(id))}
                        }
                    }
                }.frame(maxWidth:420,alignment:.leading)
            }
        }}
    }
}
private struct BalancedAchievementLayout:Layout{
    let minimum:CGFloat
    private func geometry(_ width:CGFloat,_ views:Subviews)->(CGFloat,Int,[CGFloat]){
        let columns=max(1,Int((width+8)/(minimum+8)))
        let cell=(width-CGFloat(columns-1)*8)/CGFloat(columns)
        let heights=stride(from:0,to:views.count,by:columns).map{start in
            (start..<min(start+columns,views.count)).map{views[$0].sizeThatFits(.init(width:cell,height:nil)).height}.max() ?? 0
        }
        return (cell,columns,heights)
    }
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ())->CGSize{
        let width=proposal.width.flatMap{$0.isFinite ? $0:nil} ?? minimum
        let (_,_,heights)=geometry(width,subviews)
        return CGSize(width:width,height:heights.reduce(0,+)+CGFloat(max(0,heights.count-1))*8)
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()){
        let (cell,columns,heights)=geometry(bounds.width,subviews)
        var y=bounds.minY
        for (row,height) in heights.enumerated(){
            let start=row*columns,count=min(columns,subviews.count-start)
            var x=bounds.midX-(CGFloat(count)*cell+CGFloat(count-1)*8)/2
            for index in start..<start+count{
                subviews[index].place(at:CGPoint(x:x,y:y),anchor:.topLeading,proposal:.init(width:cell,height:height))
                x+=cell+8
            }
            y+=height+8
        }
    }
}
struct AchievementsView:View{
    @ObservedObject var model:AppModel
    @Environment(\.dynamicTypeSize) var typeSize
    var body:some View{
        GutterScrollView{
            if !model.preferences.achievements || model.unlocked.isEmpty{Text(L("no_achievements")).padding(.vertical,16)}
            else if model.unlocked.count==1,let key=model.unlocked.first{
                card(key).frame(maxWidth:180).frame(maxWidth:.infinity)
            }else{
                BalancedAchievementLayout(minimum:typeSize.isAccessibilitySize ? 175:140){
                    ForEach(model.unlocked.sorted(),id:\.self){key in card(key)}
                }
            }
        }
    }
    private func card(_ key:String)->some View{
        let parts=key.split(separator:":")
        let number=Int64(parts.last ?? "0") ?? 0
        let label=parts.first=="sorted" ? "sorted":parts.first=="volume" ? "volume":parts.first=="catalog" ? "completed_catalogs":"library_complete"
        return VStack(spacing:6){
            AppIcon(mark:.award,label:L(label),color:.accentColor)
            Metric(number:label=="volume" ? byteText(number):number.formatted(),label:L(label))
        }.frame(maxWidth:.infinity,minHeight:112,maxHeight:.infinity).padding(10).background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:12))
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
        ScrollView{content().padding(.horizontal,16)}
    }
}
