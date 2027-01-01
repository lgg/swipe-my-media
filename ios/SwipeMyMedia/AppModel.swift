import Foundation
import SwiftUI
import UIKit
import Photos
import GRDB

func L(_ key:String)->String { NSLocalizedString(key,comment:"") }

@MainActor final class AppModel: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    let photos=PhotoLibrary()
    let store:LibraryDatabase?
    let preferenceStore:PreferenceStore
    let completion=CompletionTracker()
    private let achievementStore=AchievementStore()
    @Published var unlocked=AchievementStore().unlocked
    @Published var achievementNotice=false
    private var achievementTimeout:Task<Void,Never>?
    private func updateAchievements(){
        #if DEBUG
        if Self.uiFixture{return}
        #endif
        let earned=AchievementRules.earned(sorted:lifetime.filter(\.sorted).count,trashBytes:lifetime.filter(\.trashed).compactMap(\.trashBytes).reduce(0,+),catalogs:catalogCompletions,cycles:completion.cycles)
        let added=achievementStore.update(earned);unlocked=achievementStore.unlocked
        if !added.isEmpty && preferences.achievements && preferences.achievementAnimation{
            achievementNotice=true;achievementTimeout?.cancel();achievementTimeout=Task{try? await Task.sleep(nanoseconds:2_200_000_000);if !Task.isCancelled{achievementNotice=false}}
        }
    }
    private var derivedTask:Task<Void,Never>?
    private func scheduleDerivedMetrics(){
        derivedTask?.cancel()
        let mediaRows=rows, lifetimeRows=lifetime, prefs=preferences, pendingCount=pending.count
        let complete=scanComplete, adequate=fullAccess, completions=catalogCompletions, cycles=completion.cycles
        derivedTask=Task{
            let worker=Task.detached(priority:.utility){
                let eligible=MediaRules.eligible(mediaRows.map{$0.media(sync:prefs.systemFavorites)},prefs.eligibility)
                let progress=MediaRules.progress(eligible,globalPending:pendingCount,scanComplete:complete,adequateAccess:adequate)
                let earned=AchievementRules.earned(sorted:lifetimeRows.filter(\.sorted).count,trashBytes:lifetimeRows.filter(\.trashed).compactMap(\.trashBytes).reduce(0,+),catalogs:completions,cycles:cycles)
                return (progress,earned)
            }
            let result=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
            guard !Task.isCancelled else{return}
            if completion.check(result.0,credible:complete && adequate) && preferences.congratulations{
                celebrate=true
                if preferences.stories{storyOffers=completion.recordOffer();if storyOffers==2{stopStoryPrompt=true}}
            }
            // Completion may have advanced the cycle count; preserve existing achievement semantics.
            let added=achievementStore.update(result.1);unlocked=achievementStore.unlocked
            if completion.cycles != cycles{updateAchievements()}
            if !added.isEmpty && preferences.achievements && preferences.achievementAnimation{
                achievementNotice=true;achievementTimeout?.cancel();achievementTimeout=Task{try? await Task.sleep(nanoseconds:2_200_000_000);if !Task.isCancelled{achievementNotice=false}}
            }
        }
    }
    private var cachedEligible:[Media]?
    private var cachedScoped:[Media]?
    private var cachedCatalogs:[Catalog]?
    private var topSnapshots=[String:[String]](){didSet{cachedCatalogs=nil}}
    private func invalidateMedia(){cachedEligible=nil;cachedScoped=nil;cachedCatalogs=nil;currentCache=nil}
    @Published var preferences:Preferences{
        didSet{
            if oldValue.eligibility != preferences.eligibility || oldValue.systemFavorites != preferences.systemFavorites{invalidateMedia();invalidateSession()}
            if oldValue.mode != preferences.mode || oldValue.batchSize != preferences.batchSize || oldValue.catalogOrder != preferences.catalogOrder{cachedCatalogs=nil}
        }
    }
    @Published var rows:[AssetRow]=[]{didSet{invalidateMedia()}}
    @Published var pending:[AssetRow]=[]
    @Published var lifetime:[LifetimeRow]=[]
    @Published var history:[HistoryRow]=[]
    @Published var section:Section = .home
    @Published var scope:Scope = .all{didSet{if oldValue != scope{cachedScoped=nil;cachedCatalogs=nil;invalidateSession()}}}
    @Published var syncing=false
    @Published var scanComplete=false
    @Published var indexingCount=0
    @Published var localAvailability:[String:Bool]=[:]
    @Published var indexedTotal=0
    @Published var sizeChecking=false
    @Published var sizeProgress=0
    @Published var sizeTotal=0
    private var sizeTask:Task<Void,Never>?
    @Published var indexStatus=false
    @Published var indexDone=false
    @Published var indexFull=false
    @Published var indexFailed=false
    @Published var indexChecked=false
    private var indexHide:Task<Void,Never>?
    private var scanGeneration=UUID()
    private var indexNeedsCompletionPresentation=false
    private var indexHadFull=false
    private var refreshRequested=true
    private var reconcileLimitedRequested=false
    private var reloadAfterOperation=false
    private var sizeAttempts=[String:Int64?]()
    private var sizePriority=SizePriorityQueue()
    private var sizeInFlight=Set<String>()
    private var sizeGeneration=UUID()
    private var lastSizeRetry=Date.distantPast
    private var sessionID=UUID()
    private var currentCache:AssetRow?
    private var currentCursor=0
    private var cachedProgress:MediaRules.Progress?
    private var sessionMembers=Set<String>()
    var cardIdentity:CardIdentity?{current.map{CardIdentity(id:$0.id,revision:$0.revised,session:sessionID,indexGeneration:$0.indexGeneration)}}
    func matches(_ identity:CardIdentity)->Bool{cardIdentity==identity}
    private func invalidateSession(){currentCache=nil;cachedProgress=nil;currentCursor=0}
    private func resetSession(){sessionID=UUID();sessionMembers=[];invalidateSession()}
    private var lastAuthorization:PHAuthorizationStatus?
    @Published private(set) var mediaAuthorization=PhotoLibrary.authorization
    private var rowByID:[String:AssetRow]=[:]
    @Published var problem:String?
    @Published var active:Catalog?
    @Published var shufflePaused=false
    private var shuffleCount=0
    private var shuffleTimer:Task<Void,Never>?
    func restartShuffleLimit(){shufflePaused=false;shuffleCount=0;shuffleTimer?.cancel();if active?.titleKey=="shuffle",preferences.shuffleLimitMinutes>0{let minutes=preferences.shuffleLimitMinutes;shuffleTimer=Task{try? await Task.sleep(nanoseconds:UInt64(minutes)*60_000_000_000);if !Task.isCancelled{shufflePaused=true}}}}
    private func recordAdvance(){if active?.titleKey=="shuffle"{shuffleCount+=1;if preferences.shuffleLimitCount>0&&shuffleCount>=preferences.shuffleLimitCount{shufflePaused=true}}}
    @Published var queueIDs:[String]=[]{didSet{invalidateSession()}}
    @Published var skipped:[String]=[]{didSet{invalidateSession()}}
    @Published var reviewPass=false{didSet{invalidateSession()}}
    @Published var reviewedSkipped=Set<String>(){didSet{invalidateSession()}}
    @Published var busy=false
    @Published var celebrate=false
    @Published var showStory=false
    @Published var stopStoryPrompt=false
    @Published var storyOffers=CompletionTracker().offers
    @Published var sessionAudio=false
    @Published var batches:[[String]]=[]{didSet{cachedCatalogs=nil}}
    @Published var albums:[NativeAlbum]=[]
    @Published var reviewSorted:Catalog?
    @Published var catalogCompletions=0
    @Published var albumPreferences:[String:AlbumPreference]=[:]
    private var observing=false
    private var scanTask:Task<Void,Never>?
    private var changeTask:Task<Void,Never>?
    #if DEBUG
    static var uiFixture:Bool{ProcessInfo.processInfo.environment["SWIPE_UI_FIXTURE"]=="1"}
    #endif
    override init() {
        #if DEBUG
        if Self.uiFixture{
            let defaults=UserDefaults(suiteName:"SwipeMyMedia.UIFixture")!
            defaults.removePersistentDomain(forName:"SwipeMyMedia.UIFixture")
            preferenceStore=PreferenceStore(defaults:defaults)
            store=try? LibraryDatabase(path:":memory:")
            var fixture=Preferences();fixture.onboarded=true;fixture.systemFavorites=false
            fixture.achievements=false;fixture.congratulations=false
            fixture.sections=[.home,.deletionQueue,.statistics,.settings,.guide]
            preferences=fixture
            super.init()
            do{
                let assets=(0..<12).map{index in
                    AssetRow(id:"fixture-\(index)",name:"Fixture \(index).jpg",kind:MediaKind.photo.rawValue,created:1_735_689_600_000+Int64(index)*1000,added:nil,bytes:Int64(index+1)*1024,revised:1)
                }
                try store?.reconcile(assets)
                for index in 0..<10{try store?.commit(assets[index].id,action:.trash)}
                section = .deletionQueue
                reload()
                scanComplete=true;indexChecked=true
            }catch{problem=L("error_state")}
            return
        }
        #endif
        preferenceStore=PreferenceStore()
        var initializationError:String?
        do { store=try LibraryDatabase.persistent() }
        catch { store=nil; initializationError=L("error_state") }
        do { preferences=try preferenceStore.read() }
        catch { preferences=Preferences(); initializationError=L("error_settings") }
        super.init()
        sessionAudio=preferences.audio;problem=initializationError
        if let store{do{if try store.interruptUnconfirmed()>0{problem=L("error_interrupted")}}catch{problem=L("error_state")}}
        reload()
    }
    deinit { PHPhotoLibrary.shared().unregisterChangeObserver(self);scanTask?.cancel();changeTask?.cancel() }
    func indexedRow(_ id:String)->AssetRow?{rowByID[id]}
    var access:Bool {
        #if DEBUG
        if Self.uiFixture{return true}
        #endif
        return PhotoLibrary.authorization == .authorized || PhotoLibrary.authorization == .limited
    }
    var fullAccess:Bool {
        #if DEBUG
        if Self.uiFixture{return true}
        #endif
        return PhotoLibrary.authorization == .authorized
    }
    var canUndo:Bool{!busy && history.contains{!$0.undone && !$0.invalidated}}
    func viewerProgress(_ catalog:Catalog)->MediaRules.Progress{
        if let cachedProgress{return cachedProgress}
        let ids=catalog.assets.map(\.id)+queueIDs
        sessionMembers=Set(ids)
        let decisions=Set(ids).reduce(into:[String:Decision]()){result,id in
            if let row=rowByID[id]{result[id]=Decision(rawValue:row.decision)}
        }
        let result=MediaRules.sessionProgress(ids,decisions:decisions);cachedProgress=result;return result
    }
    var eligible:[Media]{
        if let cachedEligible{return cachedEligible}
        let result=MediaRules.eligible(rows.map{$0.media(sync:preferences.systemFavorites)},preferences.eligibility)
        cachedEligible=result;return result
    }
    var scoped:[Media]{
        if let cachedScoped{return cachedScoped}
        let result=scope == .all ? eligible:MediaRules.eligible(eligible,preferences.eligibility,scope)
        cachedScoped=result;return result
    }
    private var namespace:String { scope.rawValue + (preferences.mode == .batch ? ":batch:\(preferences.batchSize)" : "") }
    var catalogs:[Catalog]{
        if let cachedCatalogs{return cachedCatalogs}
        let result=Catalogs.ordered(Catalogs.withTopSnapshots(Catalogs.build(namespace:namespace,assets:scoped,mode:preferences.mode,batches:batches),assets:scoped,snapshots:topSnapshots),order:preferences.catalogOrder)
        cachedCatalogs=result;return result
    }
    var current:AssetRow? {
        guard access else{return nil}
        if let currentCache{return currentCache}
        let excluded=Set(skipped)
        while currentCursor<queueIDs.count {
            let id=queueIDs[currentCursor]
            if !(reviewPass ? !reviewedSkipped.contains(id):!excluded.contains(id)){currentCursor+=1;continue}
            if let row=rowByID[id],row.present,row.decision==Decision.unsorted.rawValue,!MediaRules.eligible([row.media(sync:preferences.systemFavorites)],preferences.eligibility,scope).isEmpty{currentCache=row;return row}
            currentCursor+=1
        }
        return nil
    }
    // A single bounded worker covers the visible library even if the viewer and Size mode are never opened.
    // Attempts are tied to the indexed revision and refreshed on actual library changes/foreground checks.
    func prefetchNext(){
        guard let current else{stopPrefetch();return}
        let skippedSet=Set(skipped)
        let next=queueIDs.dropFirst(min(currentCursor+1,queueIDs.count)).lazy.filter{ id in
            guard let row=self.rowByID[id],row.present,row.decision==Decision.unsorted.rawValue else{return false}
            return self.reviewPass ? !self.reviewedSkipped.contains(id):!skippedSet.contains(id)
        }.prefix(2)
        photos.prefetch(Array(next))
        if current.bytes==nil{startSizeResolution(priority:current.id)}
    }
    func stopPrefetch(){photos.prefetch([])}
    func resolveSize(_ row:AssetRow,retry:Bool=false,checkAvailability:Bool=false) async {
        guard let actual=rowByID[row.id],actual.present,actual.revised==row.revised,actual.indexGeneration==row.indexGeneration else{return}
        if retry{sizeAttempts.removeValue(forKey:row.id)}
        if actual.bytes==nil || ((retry || checkAvailability) && preferences.availability && localAvailability[row.id] != true){startSizeResolution(priority:row.id)}
    }
    func checkNextSizes(){sizeAttempts.removeAll();startSizeResolution(priority:current?.id)}
    func cancelSizeCheck(){
        sizeGeneration=UUID();sizeTask?.cancel();sizeTask=nil
        for id in sizeInFlight{sizeAttempts.removeValue(forKey:id)}
        sizeInFlight.removeAll();sizePriority.clear();sizeChecking=false
    }
    private func startSizeResolution(priority:String?=nil){
        #if DEBUG
        if Self.uiFixture{return}
        #endif
        guard access,let store else{return}
        if let priority,let row=rowByID[priority],sizeAttempts.index(forKey:priority)==nil,
           row.bytes==nil || preferences.availability && localAvailability[priority] != true{
            sizePriority.prioritize(priority)
        }
        guard sizeTask==nil else{return}
        guard !sizePriority.ids.isEmpty || rows.contains(where:{$0.bytes==nil && sizeAttempts.index(forKey:$0.id)==nil}) else{return}
        let generation=UUID();sizeGeneration=generation
        let authorization=PhotoLibrary.authorization
        sizeChecking=true;sizeProgress=0
        sizeTotal=max(1,rows.filter{$0.bytes==nil && sizeAttempts.index(forKey:$0.id)==nil}.count)
        let library=photos
        let queue=rows.filter{$0.bytes==nil}
        sizeTask=Task{
            var cursor=0,failed=false
            defer{
                if sizeGeneration==generation{
                    sizeTask=nil;sizeChecking=false;sizeInFlight.removeAll()
                    if !failed && !Task.isCancelled{startSizeResolution(priority:current?.id)}
                }
            }
            while !Task.isCancelled && sizeGeneration==generation && PhotoLibrary.authorization==authorization {
                var candidates=[AssetRow]()
                var seen=Set<String>()
                func add(_ row:AssetRow){
                    guard row.present,self.sizeAttempts.index(forKey:row.id)==nil,seen.insert(row.id).inserted else{return}
                    if row.bytes==nil || self.preferences.availability && self.localAvailability[row.id] != true{candidates.append(row)}
                }
                if let current{add(current)}
                for id in sizePriority.take(5){if let row=rowByID[id]{add(row)}}
                // Reserve at least one slot for background coverage even during rapid scrolling.
                let backlogStart=candidates.count
                while (candidates.count<6 || candidates.count==backlogStart) && cursor<queue.count{
                    let id=queue[cursor].id;cursor+=1
                    if let row=rowByID[id],row.bytes==nil{add(row)}
                }
                guard !candidates.isEmpty else{break}
                for row in candidates{sizeAttempts.updateValue(row.revised,forKey:row.id)}
                sizeInFlight=Set(candidates.map(\.id))
                let worker=Task.detached(priority:.utility){() -> ([ResolvedAssetSize],[String:Bool]) in
                    var successes=[ResolvedAssetSize](),availability=[String:Bool]()
                    for row in candidates{
                        guard !Task.isCancelled,PhotoLibrary.authorization==authorization else{break}
                        do{
                            let bytes=try await library.localSize(row.id,revision:row.revised)
                            successes.append(ResolvedAssetSize(id:row.id,revision:row.revised,bytes:bytes,indexGeneration:row.indexGeneration));availability[row.id]=true
                        }catch let error as PHPhotosError where error.code == .networkAccessRequired{availability[row.id]=false}
                        catch{}
                    }
                    return (successes,availability)
                }
                let (sizes,available)=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
                guard !Task.isCancelled,sizeGeneration==generation,PhotoLibrary.authorization==authorization else{break}
                do{
                    let committed=try await store.persistSizes(sizes)
                    guard !Task.isCancelled,sizeGeneration==generation,PhotoLibrary.authorization==authorization else{break}
                    var changes=[String:AssetRow]()
                    for size in committed{
                        guard var row=rowByID[size.id],row.present,row.revised==size.revision,row.indexGeneration==size.indexGeneration else{continue}
                        row.bytes=size.bytes;rowByID[row.id]=row;changes[row.id]=row
                    }
                    if !changes.isEmpty{
                        var updated=rows
                        for index in updated.indices{if let row=changes[updated[index].id]{updated[index]=row}}
                        rows=updated;pending=pending.map{changes[$0.id] ?? $0}
                    }
                    var nextAvailability=localAvailability
                    for row in candidates where rowByID[row.id]?.revised==row.revised && rowByID[row.id]?.indexGeneration==row.indexGeneration && rowByID[row.id]?.present==true{
                        if let available=available[row.id]{nextAvailability[row.id]=available}
                    }
                    if nextAvailability != localAvailability{localAvailability=nextAvailability}
                    sizeInFlight.removeAll()
                    sizeProgress+=candidates.count;sizeTotal=max(sizeTotal,sizeProgress)
                }catch{failed=true;problem=L("error_state");break}
                await Task.yield()
            }
        }
    }
    func update(_ change:(inout Preferences)->Void) {
        do{
            var next=preferences;change(&next)
            try preferenceStore.write(next)
            let reminderChanged = preferences.notificationEnabled != next.notificationEnabled || preferences.notificationThreshold != next.notificationThreshold || preferences.notificationFrequencyDays != next.notificationFrequencyDays || preferences.notificationMinute != next.notificationMinute
            if preferences.audio != next.audio { sessionAudio=next.audio }
            let regroup=preferences.mode != next.mode || preferences.batchSize != next.batchSize || preferences.eligibility != next.eligibility || preferences.systemFavorites != next.systemFavorites
            derivedTask?.cancel();preferences=next;if regroup{try updateBatches()}
            if reminderChanged{ReminderSchedule.configure(next)}
        }catch{problem=L("error_settings")}
    }
    private var requestingAccess=false
    func openAppSettings(){
        if let url=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(url)}
    }
    func requestAccess() {
        #if DEBUG
        if Self.uiFixture{return}
        #endif
        switch PhotoLibrary.authorization{
        case .authorized:refresh()
        case .limited,.denied:openAppSettings()
        case .restricted:problem=L("access_restricted")
        case .notDetermined:
            guard !requestingAccess else{return}
            requestingAccess=true
            Task{
                defer{requestingAccess=false}
                let result=await PhotoLibrary.requestAccess()
                refresh(reconcileLimited:true)
                if result != .authorized && result != .limited{problem=L("error_access")}
            }
        @unknown default:openAppSettings()
        }
    }
    func observe(){
        #if DEBUG
        if Self.uiFixture{return}
        #endif
        if !access{
            if observing{PHPhotoLibrary.shared().unregisterChangeObserver(self);observing=false}
            changeTask?.cancel()
            return
        }
        guard !observing else{return}
        observing=true;PHPhotoLibrary.shared().register(self)
    }
    nonisolated func photoLibraryDidChange(_ changeInstance:PHChange) {
        DispatchQueue.main.async{[weak self] in self?.receiveChange(changeInstance)}
    }
    private func receiveChange(_ change:PHChange){
        // Persistent history is authoritative; observer notifications only wake the catch-up worker.
        refreshRequested=true;scanComplete=false;indexChecked=false;indexHide?.cancel();indexDone=false;derivedTask?.cancel();stopPrefetch()
        if PhotoLibrary.authorization == .limited{reconcileLimitedRequested=true}
        scheduleChanges()
    }
    private func scheduleChanges(){
        changeTask?.cancel()
        changeTask=Task{
            try? await Task.sleep(nanoseconds:500_000_000)
            if !Task.isCancelled{refresh()}
        }
    }
    func checkCompletion(){
        #if DEBUG
        if Self.uiFixture{return}
        #endif
        let progress=MediaRules.progress(eligible,globalPending:pending.count,scanComplete:scanComplete,adequateAccess:fullAccess)
        if completion.check(progress,credible:scanComplete && fullAccess) && preferences.congratulations{celebrate=true;if preferences.stories{storyOffers=completion.recordOffer();if storyOffers==2{stopStoryPrompt=true}}}
    }
    func reload(){
        derivedTask?.cancel();invalidateSession()
        guard let store else{return}
        do{
            let next=try store.assets()
            let map=Dictionary(uniqueKeysWithValues:next.map{($0.id,$0)})
            let stale=localAvailability.keys.filter{map[$0]==nil || map[$0]?.revised != rowByID[$0]?.revised || map[$0]?.indexGeneration != rowByID[$0]?.indexGeneration}
            for id in stale{localAvailability.removeValue(forKey:id);sizeAttempts.removeValue(forKey:id)}
            rowByID=map;if rows != next{rows=next}
            pending=try store.pending();lifetime=try store.lifetime();history=try store.history()
            catalogCompletions=try store.queue.read{try Int.fetchOne($0,sql:"SELECT COUNT(*) FROM catalog_completions") ?? 0}
            albumPreferences=try store.queue.read{db in Dictionary(uniqueKeysWithValues:try AlbumPreference.fetchAll(db,sql:"SELECT * FROM albums").map{($0.id,$0)})}
            topSnapshots=try store.queue.read{db in Dictionary(grouping:try QueueRow.fetchAll(db,sql:"SELECT * FROM queue WHERE catalog LIKE '%/top/%' ORDER BY catalog,position"),by:{$0.catalog}).mapValues{$0.map(\.assetId)}}
            try updateBatches();checkCompletion();updateAchievements()}
        catch{problem=L("error_state")}
    }
    func refresh(reconcileLimited:Bool=false){
        #if DEBUG
        if Self.uiFixture{return}
        #endif
        let authorization=PhotoLibrary.authorization
        let oldAuthorization=lastAuthorization
        if mediaAuthorization != authorization{mediaAuthorization=authorization}
        if oldAuthorization != authorization{
            lastAuthorization=authorization;scanComplete=false;indexChecked=false;indexFailed=false
            indexHide?.cancel();indexStatus=false;indexDone=false;indexNeedsCompletionPresentation=false;indexHadFull=false;localAvailability.removeAll()
            cancelSizeCheck();sizeAttempts.removeAll()
            if oldAuthorization != nil{try? store?.invalidateIndexCheckpoint();scanTask?.cancel()}
            observe()
        }
        refreshRequested=true
        if reconcileLimited && Date().timeIntervalSince(lastSizeRetry)>60{
            lastSizeRetry=Date()
            for id in Array(sizeAttempts.keys) where rowByID[id]?.bytes==nil || localAvailability[id] != true{sizeAttempts.removeValue(forKey:id)}
        }
        reconcileLimitedRequested=reconcileLimitedRequested || reconcileLimited
        guard access,let store,!busy,!syncing else{return}
        refreshRequested=false
        let verifyLimited=reconcileLimitedRequested || oldAuthorization==nil
        reconcileLimitedRequested=false
        derivedTask?.cancel();indexHide?.cancel();indexDone=false;if !indexNeedsCompletionPresentation{indexStatus=false};syncing=true;scanComplete=false;indexFailed=false;indexingCount=0;indexedTotal=0;indexFull=false
        let generation=UUID();scanGeneration=generation
        let library=photos
        scanTask=Task{
            let worker=Task.detached(priority:.utility){[weak self] () throws -> (full:Bool,changed:Int,ids:Set<String>) in
                func checkAccess()throws{
                    try Task.checkCancellation()
                    guard PhotoLibrary.authorization==authorization else{throw CancellationError()}
                }
                func progress(full:Bool,count:Int,total:Int,initialRows:[AssetRow]=[]){
                    Task{@MainActor in
                        guard let self,self.scanGeneration==generation,self.syncing,PhotoLibrary.authorization==authorization else{return}
                        self.indexFull=full;self.indexStatus=true;self.indexDone=false;self.indexNeedsCompletionPresentation=true;self.indexHadFull=self.indexHadFull || full;self.indexingCount=count;self.indexedTotal=total
                        // A fresh library can begin sorting once the first committed batch is available.
                        // Never overwrite live decisions with a worker snapshot.
                        if !initialRows.isEmpty,self.rows.isEmpty,!self.busy{
                            self.rowByID=Dictionary(uniqueKeysWithValues:initialRows.map{($0.id,$0)})
                            self.rows=initialRows
                            do{try self.updateBatches()}catch{self.problem=L("error_state")}
                            self.startSizeResolution()
                        }
                    }
                }
                try checkAccess()
                let photoLibrary=PHPhotoLibrary.shared()
                var token:PHPersistentChangeToken?
                if let data=try store.indexCheckpoint(scope:authorization.rawValue){
                    token=try? NSKeyedUnarchiver.unarchivedObject(ofClass:PHPersistentChangeToken.self,from:data)
                }
                var delta=PersistentIndexDelta(),ids=Set<String>(),changed=0,full=false
                var checkpoint=token
                if let token{
                    do{
                        for event in try photoLibrary.fetchPersistentChanges(since:token){
                            try checkAccess()
                            let detail=try event.changeDetails(for:.asset)
                            delta.record(inserted:detail.insertedLocalIdentifiers,updated:detail.updatedLocalIdentifiers,deleted:detail.deletedLocalIdentifiers)
                            checkpoint=event.changeToken
                        }
                    }catch is CancellationError{throw CancellationError()}
                    catch{checkpoint=nil} // Invalid/expired history: recover from a genuine snapshot.
                }
                if checkpoint==nil{
                    full=true
                    // Capture BEFORE enumerating: events during the scan remain in history for replay.
                    checkpoint=photoLibrary.currentChangeToken
                    let snapshot=library.visibleAssets()
                    progress(full:true,count:0,total:snapshot.count)
                    let previous=try store.trackedIDs()
                    var seen=Set<String>(),lastUpdate=Date.distantPast
                    try library.enumerate(snapshot){batch,count,total in
                        try checkAccess()
                        changed+=try store.reconcile(batch,invalidateUnversioned:Set(batch.map(\.id)));seen.formUnion(batch.map(\.id))
                        if Date().timeIntervalSince(lastUpdate)>0.5 || count==total{
                            let first=lastUpdate == .distantPast && previous.isEmpty
                            lastUpdate=Date()
                            let initial:[AssetRow]
                            if first{initial=try store.affectedAssets(Set(batch.map(\.id))).filter(\.present)}else{initial=[]}
                            progress(full:true,count:count,total:total,initialRows:initial)
                        }
                    }
                    try checkAccess()
                    let missing=previous.subtracting(seen)
                    var hidden=Set<String>()
                    if authorization == .authorized{
                        let options=PHFetchOptions();options.includeHiddenAssets=true
                        let list=Array(missing)
                        for start in stride(from:0,to:list.count,by:500){
                            try checkAccess()
                            let result=PHAsset.fetchAssets(withLocalIdentifiers:Array(list[start..<min(start+500,list.count)]),options:options)
                            result.enumerateObjects{asset,_,_ in hidden.insert(asset.localIdentifier)}
                        }
                    }
                    try checkAccess()
                    changed+=try store.reconcileMissing(missing,hidden:hidden,fullAccess:authorization == .authorized)
                }else{
                    ids=delta.affected
                    if authorization == .limited && verifyLimited{
                        let snapshot=library.visibleAssets()
                        var visibleIDs=Set<String>()
                        for i in 0..<snapshot.count{try checkAccess();visibleIDs.insert(snapshot.object(at:i).localIdentifier)}
                        ids.formUnion(visibleIDs.symmetricDifference(try store.presentIDs()))
                    }
                    if !ids.isEmpty{
                        try checkAccess()
                        let result=try library.changedRows(ids)
                        try checkAccess()
                        changed+=try store.reconcile(result.visible,invalidateUnversioned:ids)
                        let missing=ids.subtracting(result.visible.map(\.id))
                        changed+=try store.reconcileMissing(missing,hidden:result.hidden.union(missing.subtracting(delta.deleted)),fullAccess:authorization == .authorized)
                        if changed>0{progress(full:false,count:ids.count,total:ids.count)}
                    }
                }
                try checkAccess()
                guard let checkpoint else{throw PhotoLibraryError.operationFailed}
                // Prior checkpoint remains valid until every batch and missing-ID reconciliation has committed.
                let data=try NSKeyedArchiver.archivedData(withRootObject:checkpoint,requiringSecureCoding:true)
                try store.saveIndexCheckpoint(data,scope:authorization.rawValue)
                return (full,changed,ids)
            }
            var successful=false
            do{
                let result=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
                try Task.checkCancellation()
                guard PhotoLibrary.authorization==authorization else{throw CancellationError()}
                scanGeneration=UUID()
                if result.full || !sizeInFlight.isDisjoint(with:result.ids){cancelSizeCheck()}
                for id in result.ids{sizeAttempts.removeValue(forKey:id);localAvailability.removeValue(forKey:id)}
                if result.full || result.changed>0{
                    if busy{reloadAfterOperation=true}else if result.full{reload()}else{try applyAffected(result.ids,store:store)}
                    if result.full{sizeAttempts.removeAll();refreshRequested=true;indexHadFull=true}
                    indexNeedsCompletionPresentation=true
                }
                scanComplete = !refreshRequested
                indexChecked=scanComplete && fullAccess
                if indexChecked && indexNeedsCompletionPresentation{
                    indexDone=true;indexStatus=true;indexHide?.cancel()
                    let hold=IndexTiming.holdNanoseconds(full:indexHadFull);indexNeedsCompletionPresentation=false;indexHadFull=false
                    indexHide=Task{try? await Task.sleep(nanoseconds:hold);if !Task.isCancelled{indexStatus=false}}
                }else if !indexChecked && !result.full{indexStatus=false;indexDone=false}
                if !busy{checkCompletion()};successful=true
            }catch is CancellationError{refreshRequested=true;scanComplete=false;indexChecked=false;indexStatus=false;indexDone=false}
            catch{refreshRequested=true;scanComplete=false;indexChecked=false;indexStatus=false;indexDone=false;indexFailed=true;problem=L("error_scan");if busy{reloadAfterOperation=true}else{reload()}}
            syncing=false;scanTask=nil
            if successful{startSizeResolution(priority:current?.id);if active != nil{prefetchNext()}}
            if (successful && refreshRequested || PhotoLibrary.authorization != authorization) && !busy{refresh()}
        }
    }
    private func applyAffected(_ ids:Set<String>,store:LibraryDatabase)throws{
        invalidateSession()
        let changed=try store.affectedAssets(ids)
        let visible=Dictionary(uniqueKeysWithValues:changed.filter(\.present).map{($0.id,$0)})
        let changedIDs=ids.filter{rowByID[$0] != visible[$0]}
        for id in changedIDs{
            if rowByID[id]?.revised != visible[id]?.revised || rowByID[id]?.indexGeneration != visible[id]?.indexGeneration || visible[id]==nil{localAvailability.removeValue(forKey:id);sizeAttempts.removeValue(forKey:id)}
            rowByID[id]=visible[id]
        }
        // Only changed rows are fetched from SQLite. Do not invalidate the catalog cache for redundant notifications.
        if !changedIDs.isEmpty{
            rows=rows.filter{!changedIDs.contains($0.id)}+changedIDs.sorted().compactMap{visible[$0]}
            try updateBatches()
        }
        let currentPending=(pending.filter{!ids.contains($0.id)}+changed.filter{$0.decision==Decision.pending.rawValue && !$0.confirmedTrash})
            .sorted{($0.created ?? Int64.min)>($1.created ?? Int64.min)}
        if currentPending != pending{pending=currentPending}
        if !ids.subtracting(visible.keys).isEmpty{history=try store.history()}
        checkCompletion()
    }
    private func pauseScan()async{
        if let scanTask{scanTask.cancel();await scanTask.value}
    }
    private func finishOperation(){busy=false;reload();reloadAfterOperation=false;if refreshRequested{refresh()}}
    func updateBatches() throws {
        guard preferences.mode == .batch,let store else{return}
        let ns=namespace
        let existing=try store.queue.read{db in try BatchRow.fetchAll(db,sql:"SELECT * FROM batches WHERE namespace=? ORDER BY batch,slot",arguments:[ns])}
        let grouped=Dictionary(grouping:existing,by:{$0.batch})
        let old=grouped.keys.sorted().compactMap{grouped[$0]?.sorted{$0.slot<$1.slot}.map(\.assetId)}
        let next=MediaRules.extendBatches(old,MediaRules.ordered(scoped,.oldest).map(\.id),size:preferences.batchSize)
        let known=Set(old.flatMap{$0})
        try store.queue.write{db in
            for (batch,ids) in next.enumerated(){for (slot,id) in ids.enumerated() where !known.contains(id){try BatchRow(namespace:ns,assetId:id,batch:batch,slot:slot).save(db)}}
        }
        if batches != next{batches=next}
    }
    func start(_ catalog:Catalog,shuffle:Bool=false) {
        guard let store else{return}
        do{
            let stored=try store.queue.read{db in try QueueRow.fetchAll(db,sql:"SELECT * FROM queue WHERE catalog=? ORDER BY position",arguments:[catalog.id])}
            let map=Dictionary(uniqueKeysWithValues:scoped.map{($0.id,$0)})
            let hasRemaining=stored.contains{map[$0.assetId]?.decision == .unsorted}
            let eligible=MediaRules.ordered(catalog.assets.filter{$0.decision == .unsorted},shuffle ? .random : preferences.assetOrder,seed:UInt64.random(in:0...UInt64.max)).map(\.id)
            let frozen=catalog.titleKey=="top" || shuffle
            let members=Set(catalog.assets.map(\.id))
            var snapshot:[String]
            if frozen&&hasRemaining{snapshot=stored.map(\.assetId)}
            else if frozen{snapshot=eligible}
            else {
                var seen=Set<String>()
                snapshot=(stored.filter{!$0.skipped}.map(\.assetId)+eligible).filter{seen.insert($0).inserted}
            }
            snapshot=snapshot.filter{map[$0] != nil && (frozen || members.contains($0))}
            skipped=frozen && !hasRemaining ? [] : stored.filter{$0.skipped&&map[$0.assetId] != nil && (frozen || members.contains($0.assetId))}.map(\.assetId)
            try store.queue.write{db in
                if frozen && !hasRemaining{try db.execute(sql:"DELETE FROM queue WHERE catalog=?",arguments:[catalog.id])}
                let skipSet=Set(skipped)
                for (index,id) in snapshot.enumerated() where !skipSet.contains(id){
                    try QueueRow(catalog:catalog.id,assetId:id,position:Int64(index),skipped:false).save(db)
                }
            }
            if catalog.titleKey=="top"{topSnapshots[catalog.id]=snapshot}
            queueIDs=MediaRules.queue(snapshot,skipped:skipped,current:map)
            reviewedSkipped=Set(stored.filter(\.reviewed).map(\.assetId))
            if hasRemaining{reviewPass=try store.queue.read{db in try Bool.fetchOne(db,sql:"SELECT reviewing FROM queue_sessions WHERE catalog=?",arguments:[catalog.id]) ?? false}}else{reviewPass=false}
            if !hasRemaining{try store.queue.write{db in try db.execute(sql:"INSERT OR REPLACE INTO queue_sessions(catalog,reviewing) VALUES (?,0)",arguments:[catalog.id])}}
            resetSession()
            active=frozen ? Catalog(id:catalog.id,titleKey:catalog.titleKey,assets:snapshot.compactMap{map[$0]},date:catalog.date,number:catalog.number):catalog
            restartShuffleLimit();push(.viewer)
        }catch{problem=L("error_state")}
    }
    func exit(){guard !busy else{return};if let i=routes.firstIndex(of:.viewer){routes.removeSubrange(i...)};clearSession()}
    private func clearSession(){resetSession();shuffleTimer?.cancel();shufflePaused=false;active=nil;queueIDs=[];skipped=[];reviewPass=false;reviewedSkipped=[]}
    func reviewSkipped(){guard let catalog=active,let store else{return};do{try store.queue.write{db in try db.execute(sql:"UPDATE queue SET reviewed=0 WHERE catalog=?",arguments:[catalog.id]);try db.execute(sql:"INSERT OR REPLACE INTO queue_sessions(catalog,reviewing) VALUES (?,1)",arguments:[catalog.id])};reviewedSkipped=[];reviewPass=true}catch{problem=L("error_state")}}
    func completeCatalog(){
        guard let catalog=active,!catalog.assets.isEmpty,scanComplete,fullAccess,let store,queueIDs.allSatisfy({id in rowByID[id]?.decision != Decision.unsorted.rawValue})else{return}
        do{try store.queue.write{db in try db.execute(sql:"INSERT OR IGNORE INTO catalog_completions(id,completed) VALUES (?,?)",arguments:[catalog.id,Int64(Date().timeIntervalSince1970)])};reload()}catch{problem=L("error_state")}
    }
    func clearMarks(){guard let store,!busy else{return};do{for row in pending{try store.cancelMark(row.id)};reload()}catch{problem=L("error_state")}}
    private func reconcileViewerResets(_ ids:Set<String>){
        guard let catalog=active,let store else{return}
        let targets=catalog.assets.map(\.id).filter{ids.contains($0) && rowByID[$0]?.decision==Decision.unsorted.rawValue}
        guard !targets.isEmpty else{return}
        let reset=Set(targets)
        skipped.removeAll{reset.contains($0)};reviewedSkipped.subtract(reset)
        var known=Set(queueIDs)
        queueIDs+=targets.filter{known.insert($0).inserted}
        do{
            try store.queue.write{db in
                for (i,id) in queueIDs.enumerated() where reset.contains(id){
                    try QueueRow(catalog:catalog.id,assetId:id,position:Int64(i),skipped:false).save(db)
                }
            }
            if catalog.titleKey=="top"{topSnapshots[catalog.id]=catalog.assets.map(\.id)}
        }catch{problem=L("error_state")}
    }
    func selectScope(_ value:Scope){
        scope=value
        do{try updateBatches()}catch{problem=L("error_state")}
    }
    /// Confirmation targets are immutable. Verify that PhotoKit still presents
    /// the same native revision, then let SQLite revalidate and commit atomically.
    func confirmReviewChange(_ targets:[AssetRow],queueReturn:Bool,disableIndividualConfirmation:Bool=false,onlySorted:Bool=false){
        guard let store,!busy,!targets.isEmpty else{return}
        let ids=Set(targets.map(\.id))
        guard ids.count==targets.count else{problem=L("error_state");return}
        let revisions=Dictionary(uniqueKeysWithValues:targets.map{($0.id,$0.revised)})
        let presence=Dictionary(uniqueKeysWithValues:targets.map{($0.id,$0.present)})
        let generations=Dictionary(uniqueKeysWithValues:targets.map{($0.id,$0.indexGeneration)})
        busy=true
        Task{
            var succeeded=false
            defer{
                busy=false;reload();if succeeded{reconcileViewerResets(ids)};reloadAfterOperation=false
                if refreshRequested{refresh()}
            }
            do{
                #if DEBUG
                let synthetic=Self.uiFixture
                #else
                let synthetic=false
                #endif
                let library=photos,authorization=PhotoLibrary.authorization
                if !synthetic{
                    let valid=await Task.detached(priority:.userInitiated){
                        library.matchesVisibleRevisions(targets.filter(\.present),authorization:authorization)
                    }.value
                    guard valid,PhotoLibrary.authorization==authorization else{throw StateError.staleHistory}
                }
                let count=try await Task.detached(priority:.userInitiated){
                    if queueReturn{return try store.returnQueued(ids,revisions:revisions,presence:presence,generations:generations)}
                    return try store.resetSorting(ids,onlySorted:onlySorted,revisions:revisions,generations:generations)
                }.value
                succeeded=true
                if disableIndividualConfirmation && ids.count==1 && count==1{update{$0.confirmIndividualReturns=false}}
            }catch{problem=L("error_state")}
        }
    }
    struct AlbumPreference:Codable,FetchableRecord{let id:String;let pinned:Bool;let used:Int64}
    func togglePin(_ id:String){guard let store else{return};do{let old=albumPreferences[id];try store.queue.write{db in try db.execute(sql:"INSERT INTO albums(id,pinned,used) VALUES (?,?,?) ON CONFLICT(id) DO UPDATE SET pinned=excluded.pinned",arguments:[id,!(old?.pinned ?? false),old?.used ?? 0])};reload()}catch{problem=L("error_state")}}
    func action(_ action:SortAction,expected:CardIdentity?=nil) {
        guard let row=current,let catalog=active?.id,let store,!busy,!shufflePaused,action != .album,action != .none,
              expected==nil || expected==cardIdentity else{return}
        let favoriteCounts=preferences.favoriteCounts, native=action == .favorite && preferences.systemFavorites
        let reviewing=reviewPass,session=sessionID
        busy=true
        Task{
            defer {
                if reloadAfterOperation{finishOperation()}
                else{busy=false;if refreshRequested{refresh()}}
            }
            var prepared=[String]()
            do{
                if native{
                    await pauseScan()
                    guard sessionID==session,let asset=photos.asset(row.id),asset.modificationDate.map({Int64($0.timeIntervalSince1970*1000)})==row.revised else{throw StateError.unavailable}
                    let native=asset.isFavorite
                    let value = !native
                    let op=OperationRow(id:UUID().uuidString,assetId:row.id,kind:"favorite",expected:String(value),prior:String(native),created:Int64(Date().timeIntervalSince1970))
                    try store.prepare(op);prepared=[op.id]
                    try await photos.setFavorite(row.id,value:value)
                    let result=try await store.commitAccepted(row,action:action,catalog:catalog,favoriteCounts:favoriteCounts,skippedInReview:reviewing,nativeVerified:true,newNativeFavorite:value,nativeOperationID:op.id)
                    applyDecision(result)
                }else{
                    let library=photos
                    #if DEBUG
                    let synthetic=Self.uiFixture
                    #else
                    let synthetic=false
                    #endif
                    let valid:Bool
                    if synthetic{valid=true}
                    else{valid=await Task.detached(priority:.userInitiated){
                        library.matchesVisibleRevisions([row],authorization:PhotoLibrary.authorization)
                    }.value}
                    guard valid,sessionID==session,access else{throw StateError.staleHistory}
                    let result=try await store.commitAccepted(row,action:action,catalog:catalog,favoriteCounts:favoriteCounts,skippedInReview:reviewing)
                    applyDecision(result)
                }
                if action == .keep || action == .trash || action == .skip || (action == .favorite && preferences.favoriteCounts){recordAdvance()}
                if action == .skip{
                    skipped=MediaRules.skip(skipped,row.id);queueIDs=queueIDs.filter{$0 != row.id}+[row.id];if reviewPass{reviewedSkipped.insert(row.id)}
                }
                if preferences.haptics{let style:UIImpactFeedbackGenerator.FeedbackStyle=action == .trash ? .rigid:action == .album ? .medium:action == .favorite ? .soft:.light;UIImpactFeedbackGenerator(style:style).impactOccurred()}
            }catch{try? store.failPrepared(prepared);problem=L("error_native")}
        }
    }
    private func applyDecision(_ update:LibraryDatabase.DecisionUpdate){
        var row=update.row
        let old=rowByID[row.id]
        if let old,old.revised==row.revised,old.indexGeneration==row.indexGeneration,let bytes=old.bytes,row.bytes==nil{row.bytes=bytes}
        if let progress=cachedProgress,sessionMembers.contains(row.id),old?.decision != row.decision{
            let change=(row.decision == Decision.unsorted.rawValue ? 0:1)-(old?.decision == Decision.unsorted.rawValue ? 0:1)
            let processed=max(0,min(progress.total,progress.processed+change))
            cachedProgress=MediaRules.Progress(processed:processed,total:progress.total,complete:processed==progress.total && progress.total>0)
        }
        rowByID[row.id]=row
        if let i=rows.firstIndex(where:{$0.id==row.id}){rows[i]=row}
        if row.decision==Decision.pending.rawValue{pending=(pending.filter{$0.id != row.id}+[row]).sorted{($0.created ?? Int64.min)>($1.created ?? Int64.min)}}
        else{pending.removeAll{$0.id==row.id}}
        if let value=update.lifetime{if let i=lifetime.firstIndex(where:{$0.assetId==value.assetId}){lifetime[i]=value}else{lifetime.append(value)}}
        if let item=update.history{if let i=history.firstIndex(where:{$0.id==item.id}){history[i]=item}else{history.insert(item,at:0)}}
        scheduleDerivedMetrics()
    }
    func chooseAlbums(_ ids:Set<String>,expected:CardIdentity?=nil){
        #if DEBUG
        if Self.uiFixture{return}
        #endif
        guard let row=current,let catalog=active?.id,let store,!busy,!shufflePaused,!ids.isEmpty,expected==nil || expected==cardIdentity else{return}
        busy=true
        Task{
            defer{if reloadAfterOperation{finishOperation()}else{busy=false;if refreshRequested{refresh()}}}
            var prepared=[String]()
            do{
                await pauseScan()
                guard let asset=photos.asset(row.id),asset.modificationDate.map({Int64($0.timeIntervalSince1970*1000)})==row.revised else{throw StateError.staleHistory}
                let op=OperationRow(id:UUID().uuidString,assetId:row.id,kind:"album",expected:ids.sorted().joined(separator:"\n"),prior:"",created:Int64(Date().timeIntervalSince1970))
                try store.prepare(op);prepared=[op.id]
                let added=try await photos.add(row.id,to:ids)
                let result=try await store.commitAccepted(row,action:.album,catalog:catalog,favoriteCounts:false,skippedInReview:false,nativeVerified:true,nativeOperationID:op.id,undoData:added.sorted().joined(separator:"\n"));applyDecision(result);recordAdvance()
                try await store.queue.write{db in
                    for id in ids {try db.execute(sql:"INSERT INTO albums(id,pinned,used) VALUES (?,0,?) ON CONFLICT(id) DO UPDATE SET used=excluded.used",arguments:[id,Int64(Date().timeIntervalSince1970)])}
                }
                albumPreferences=try await store.queue.read{db in Dictionary(uniqueKeysWithValues:try AlbumPreference.fetchAll(db,sql:"SELECT * FROM albums").map{($0.id,$0)})}
            }catch{try? store.failPrepared(prepared);problem=L("error_native")}
        }
    }
    func createAlbum(_ title:String) async -> String?{
        #if DEBUG
        if Self.uiFixture{return nil}
        #endif
        do{let result=try await photos.createAlbum(title);albums=photos.albums();return result}
        catch{problem=L("error_native");return nil}
    }
    func commitAnalysis(trash:Set<String>,keep:Set<String>,revisions:[String:Int64?],protectedGroups:[Set<String>]=[])->Bool{
        guard let store,!busy else{return false}
        do{try store.commitAnalysis(trash:trash,keep:keep,revisions:revisions,protectedGroups:protectedGroups);reload();return true}
        catch{problem=L("error_state");return false}
    }
    @Published private(set) var routes:[AppRoute]=[]
    @Published var settingsSwipeTarget=false
    func push(_ route:AppRoute){setRoutes(ContextNavigation.pushing(route,onto:routes,root:section))}
    func openContext(_ destination:Section){
        guard routes.last != .section(destination),!routes.isEmpty || section != destination else{return}
        push(.section(destination))
    }
    func openSwipeSettings(){settingsSwipeTarget=true;openContext(.settings)}
    func openSorted(_ catalog:Catalog){reviewSorted=catalog;push(.sorted)}
    func setRoutes(_ path:[AppRoute]){
        guard !busy || path.contains(.viewer) || !routes.contains(.viewer) else{return}
        let old=routes;routes=path
        if old.contains(.viewer) && !path.contains(.viewer){clearSession()}
        if old.contains(.sorted) && !path.contains(.sorted){reviewSorted=nil}
    }
    func pop(){guard !routes.isEmpty else{return};setRoutes(Array(routes.dropLast()))}
    func cancelMark(_ row:AssetRow){guard !busy else{return};do{try store?.cancelMark(row.id);reload()}catch{problem=L("error_state")}}
    func trash(_ items:[AssetRow]){
        #if DEBUG
        if Self.uiFixture{return}
        #endif
        guard let store,!busy,!items.isEmpty else{return}
        busy=true
        Task{
            defer{finishOperation()}
            var ops=[String:String]()
            do{
                await pauseScan()
                let current=Dictionary(uniqueKeysWithValues:pending.map{($0.id,$0)})
                guard Set(items.map(\.id)).count==items.count,items.allSatisfy({row in current[row.id]?.present==true && current[row.id]?.revised==row.revised && current[row.id]?.indexGeneration==row.indexGeneration}) else{throw StateError.unavailable}
                let library=photos
                let valid=await Task.detached(priority:.userInitiated){items.allSatisfy{row in
                    guard let asset=library.asset(row.id) else{return false}
                    return asset.modificationDate.map{Int64($0.timeIntervalSince1970*1000)}==row.revised
                }}.value
                guard valid else{throw StateError.staleHistory}
                let journal=items.map{row in OperationRow(id:UUID().uuidString,assetId:row.id,kind:"trash",expected:"true",prior:"false",created:Int64(Date().timeIntervalSince1970))}
                for op in journal{ops[op.assetId]=op.id}
                try store.prepareTrashGroup(journal,targets:items)
                try await photos.sendToRecentlyDeleted(ids:Set(items.map(\.id)),targets:items)
                try store.recordNativeTrashGroup(ops)
            }catch{try? store.failPrepared(Array(ops.values));problem=L("error_native")}
        }
    }
    func undo(){
        guard let store,!busy else{return}
        busy=true
        Task{
            var nativeUndo=false
            defer{if nativeUndo || reloadAfterOperation{finishOperation()}else{busy=false;if refreshRequested{refresh()}}}
            var prepared=[String]()
            do{
                guard let h=history.first(where:{!$0.undone && !$0.invalidated}),let id=h.id else{return}
                if h.native {
                    nativeUndo=true;await pauseScan()
                    if h.action==SortAction.favorite.rawValue{
                        guard photos.asset(h.assetId)?.isFavorite == !h.oldNativeFavorite else{throw StateError.staleHistory}
                        let op=OperationRow(id:UUID().uuidString,assetId:h.assetId,kind:"undoFavorite",expected:String(h.oldNativeFavorite),prior:String(!h.oldNativeFavorite),created:Int64(Date().timeIntervalSince1970))
                        try store.prepare(op);prepared=[op.id]
                        try await photos.setFavorite(h.assetId,value:h.oldNativeFavorite)
                        try store.finishNativeUndo(id,verifiedFavorite:h.oldNativeFavorite,undoOperationID:op.id)
                    }else if h.action==SortAction.album.rawValue{
                        guard let operationID=h.nativeOperationID,let operation=try await store.queue.read({db in try OperationRow.fetchOne(db,key:operationID)}),operation.state=="confirmed" else{throw StateError.invalidOperation}
                        let additions=Set(operation.prior.split(separator:"\n").map(String.init))
                        let op=OperationRow(id:UUID().uuidString,assetId:h.assetId,kind:"undoAlbum",expected:"removed",prior:operation.prior,created:Int64(Date().timeIntervalSince1970))
                        try store.prepare(op);prepared=[op.id]
                        try await photos.remove(h.assetId,from:additions)
                        try store.finishNativeUndo(id,verifiedAlbum:true,undoOperationID:op.id)
                    }else{throw StateError.nativeConfirmationRequired}
                }else{let update=try await store.undoAccepted(id);applyDecision(update)}
                if h.catalog==active?.id{
                    queueIDs=[h.assetId]+queueIDs.filter{$0 != h.assetId}
                    if let catalog=h.catalog{let queue=try await store.queue.read{db in try QueueRow.fetchAll(db,sql:"SELECT * FROM queue WHERE catalog=? AND skipped=1 ORDER BY position",arguments:[catalog])};skipped=queue.map(\.assetId);reviewedSkipped=Set(queue.filter(\.reviewed).map(\.assetId))}
                }
            }catch{try? store.failPrepared(prepared);problem=L("error_native_undo")}
        }
    }
}
