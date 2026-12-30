import Foundation
import SwiftUI
import UIKit
import Photos
import GRDB

func L(_ key:String)->String { NSLocalizedString(key,comment:"") }

@MainActor final class AppModel: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    let photos=PhotoLibrary()
    let store:LibraryDatabase?
    let preferenceStore=PreferenceStore()
    let completion=CompletionTracker()
    private let achievementStore=AchievementStore()
    @Published var unlocked=AchievementStore().unlocked
    @Published var achievementNotice=false
    private var achievementTimeout:Task<Void,Never>?
    private func updateAchievements(){
        let earned=AchievementRules.earned(sorted:lifetime.filter(\.sorted).count,trashBytes:lifetime.filter(\.trashed).compactMap(\.trashBytes).reduce(0,+),catalogs:catalogCompletions,cycles:completion.cycles)
        let added=achievementStore.update(earned);unlocked=achievementStore.unlocked
        if !added.isEmpty && preferences.achievements && preferences.achievementAnimation{
            achievementNotice=true;achievementTimeout?.cancel();achievementTimeout=Task{try? await Task.sleep(nanoseconds:2_200_000_000);if !Task.isCancelled{achievementNotice=false}}
        }
    }
    private var cachedEligible:[Media]?
    private var cachedScoped:[Media]?
    private var cachedCatalogs:[Catalog]?
    private func invalidateMedia(){cachedEligible=nil;cachedScoped=nil;cachedCatalogs=nil}
    @Published var preferences:Preferences{
        didSet{
            if oldValue.eligibility != preferences.eligibility || oldValue.systemFavorites != preferences.systemFavorites{invalidateMedia()}
            if oldValue.mode != preferences.mode || oldValue.batchSize != preferences.batchSize || oldValue.catalogOrder != preferences.catalogOrder{cachedCatalogs=nil}
        }
    }
    @Published var rows:[AssetRow]=[]{didSet{invalidateMedia()}}
    @Published var pending:[AssetRow]=[]
    @Published var lifetime:[LifetimeRow]=[]
    @Published var history:[HistoryRow]=[]
    @Published var section:Section = .home
    @Published var scope:Scope = .all{didSet{if oldValue != scope{cachedScoped=nil;cachedCatalogs=nil}}}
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
    private var meaningfulPending=false
    private var fullPending=false
    private var scanGeneration=UUID()
    private var refreshPlan=MediaRefreshPlan()
    private var photoBaseline:PHFetchResult<PHAsset>?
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
    @Published var queueIDs:[String]=[]
    @Published var skipped:[String]=[]
    @Published var reviewPass=false
    @Published var reviewedSkipped=Set<String>()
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
    override init() {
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
    var access:Bool { PhotoLibrary.authorization == .authorized || PhotoLibrary.authorization == .limited }
    var fullAccess:Bool { PhotoLibrary.authorization == .authorized }
    var canUndo:Bool{!busy && history.contains{!$0.undone && !$0.invalidated}}
    func viewerProgress(_ catalog:Catalog)->MediaRules.Progress{
        let ids=catalog.assets.map(\.id)+queueIDs
        let decisions=Set(ids).reduce(into:[String:Decision]()){result,id in
            if let row=rowByID[id]{result[id]=Decision(rawValue:row.decision)}
        }
        return MediaRules.sessionProgress(ids,decisions:decisions)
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
        let result=Catalogs.ordered(Catalogs.build(namespace:namespace,assets:scoped,mode:preferences.mode,batches:batches),order:preferences.catalogOrder)
        cachedCatalogs=result;return result
    }
    var current:AssetRow? {
        guard access else{return nil}
        let excluded=Set(skipped)
        for id in queueIDs where (reviewPass ? !reviewedSkipped.contains(id):!excluded.contains(id)) {
            if let row=rowByID[id],row.present,row.decision==Decision.unsorted.rawValue,!MediaRules.eligible([row.media(sync:preferences.systemFavorites)],preferences.eligibility,scope).isEmpty{return row}
        }
        return nil
    }
    func resolveSize(_ row:AssetRow) async {
        guard let store,preferences.fileSize||preferences.availability else{return}
        if row.bytes != nil && localAvailability[row.id] != nil{return}
        let revision=row.revised
        do{
            let size=try await photos.localSize(row.id)
            try await store.queue.write{db in try db.execute(sql:"UPDATE assets SET bytes=? WHERE id=? AND revised IS ?",arguments:[size,row.id,row.revised])}
            guard !Task.isCancelled, rowByID[row.id]?.revised==revision else{return}
            localAvailability[row.id]=true
            try updateResolvedSize(row.id,revision:revision,bytes:size)
        }catch let error as PHPhotosError where error.code == .networkAccessRequired{if !Task.isCancelled && rowByID[row.id]?.revised==revision{localAvailability[row.id]=false}}
        catch{if !Task.isCancelled{localAvailability.removeValue(forKey:row.id)}}
    }
    private func updateResolvedSize(_ id:String,revision:Int64?,bytes:Int64)throws{
        guard var current=rowByID[id],current.revised==revision,current.bytes != bytes else{return}
        current.bytes=bytes;rowByID[id]=current
        if let index=rows.firstIndex(where:{$0.id==id}){rows[index]=current}
        if let index=pending.firstIndex(where:{$0.id==id}){pending[index]=current}
    }
    func checkNextSizes(){
        guard !sizeChecking,let store,access else{return}
        let candidates=Array(scoped.filter{$0.bytes==nil&&localAvailability[$0.id] != false}.prefix(25)).compactMap{rowByID[$0.id]}
        guard !candidates.isEmpty else{return}
        sizeChecking=true;sizeProgress=0;sizeTotal=candidates.count
        sizeTask=Task{
            for row in candidates{
                if Task.isCancelled{break}
                do{
                    let bytes=try await photos.localSize(row.id)
                    try await store.queue.write{db in try db.execute(sql:"UPDATE assets SET bytes=? WHERE id=? AND revised IS ?",arguments:[bytes,row.id,row.revised])}
                    if !Task.isCancelled && rowByID[row.id]?.revised==row.revised{localAvailability[row.id]=true;try updateResolvedSize(row.id,revision:row.revised,bytes:bytes)}
                }catch let error as PHPhotosError where error.code == .networkAccessRequired{if !Task.isCancelled && rowByID[row.id]?.revised==row.revised{localAvailability[row.id]=false}}
                catch{}
                sizeProgress+=1
            }
            sizeChecking=false
        }
    }
    func cancelSizeCheck(){sizeTask?.cancel()}
    func update(_ change:(inout Preferences)->Void) {
        do{
            var next=preferences;change(&next)
            try preferenceStore.write(next)
            let reminderChanged = preferences.notificationEnabled != next.notificationEnabled || preferences.notificationThreshold != next.notificationThreshold || preferences.notificationFrequencyDays != next.notificationFrequencyDays || preferences.notificationMinute != next.notificationMinute
            if preferences.audio != next.audio { sessionAudio=next.audio }
            preferences=next;try updateBatches()
            if reminderChanged{ReminderSchedule.configure(next)}
        }catch{problem=L("error_settings")}
    }
    private var requestingAccess=false
    func openAppSettings(){
        if let url=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(url)}
    }
    func requestAccess() {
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
        guard access,PhotoLibrary.authorization==lastAuthorization else{refresh();return}
        guard let baseline=photoBaseline else{refreshPlan.requireFull();scheduleChanges();return}
        guard let details=change.changeDetails(for:baseline)else{return} // Album-only or unrelated changes do not re-index media.
        photoBaseline=details.fetchResultAfterChanges
        if details.hasIncrementalChanges{
            let ids=Set(details.insertedObjects.map(\.localIdentifier))
                .union(details.changedObjects.map(\.localIdentifier)).union(details.removedObjects.map(\.localIdentifier))
            refreshPlan.record(ids)
            if !ids.isEmpty{scanComplete=false}
        }else{refreshPlan.requireFull();scanComplete=false}
        if refreshPlan.pending{if !syncing{indexChecked=false;indexHide?.cancel();indexStatus=false;indexDone=false};scheduleChanges()}
    }
    private func scheduleChanges(){
        changeTask?.cancel()
        changeTask=Task{
            try? await Task.sleep(nanoseconds:500_000_000)
            if !Task.isCancelled{refresh()}
        }
    }
    func checkCompletion(){
        let progress=MediaRules.progress(eligible,globalPending:pending.count,scanComplete:scanComplete,adequateAccess:fullAccess)
        if completion.check(progress,credible:scanComplete && fullAccess) && preferences.congratulations{celebrate=true;if preferences.stories{storyOffers=completion.recordOffer();if storyOffers==2{stopStoryPrompt=true}}}
    }
    func reload(){
        guard let store else{return}
        do{
            let next=try store.assets()
            let map=Dictionary(uniqueKeysWithValues:next.map{($0.id,$0)})
            let stale=localAvailability.keys.filter{map[$0]==nil || map[$0]?.revised != rowByID[$0]?.revised}
            for id in stale{localAvailability.removeValue(forKey:id)}
            rowByID=map;if rows != next{rows=next}
            pending=try store.pending();lifetime=try store.lifetime();history=try store.history()
            catalogCompletions=try store.queue.read{try Int.fetchOne($0,sql:"SELECT COUNT(*) FROM catalog_completions") ?? 0}
            albumPreferences=try store.queue.read{db in Dictionary(uniqueKeysWithValues:try AlbumPreference.fetchAll(db,sql:"SELECT * FROM albums").map{($0.id,$0)})}
            try updateBatches();checkCompletion();updateAchievements()}
        catch{problem=L("error_state")}
    }
    func refresh(reconcileLimited:Bool=false){
        let authorization=PhotoLibrary.authorization
        if mediaAuthorization != authorization{mediaAuthorization=authorization}
        if authorization != lastAuthorization{
            lastAuthorization=authorization
            scanComplete=false;indexChecked=false;indexFailed=false;indexHide?.cancel();indexStatus=false;indexDone=false;meaningfulPending=false;fullPending=false;localAvailability.removeAll()
            photoBaseline=nil;refreshPlan.requireFull()
            if syncing{scanTask?.cancel()}
            observe()
        }
        // A selected-library change may leave the authorization enum unchanged.
        if reconcileLimited && authorization == .limited{scanComplete=false;photoBaseline=nil;refreshPlan.requireFull()}
        guard access,let store else{scanComplete=false;return}
        guard !busy,!syncing else{return}
        if photoBaseline==nil{refreshPlan.requireFull()}
        guard let work=refreshPlan.take() else{return}
        let snapshot:PHFetchResult<PHAsset>?
        switch work{
        case .full:
            let baseline=photos.visibleAssets()
            photoBaseline=baseline;snapshot=baseline
        case .changes:snapshot=nil
        }
        let fullScan:Bool
        if case .full=work{fullScan=true}else{fullScan=false}
        indexFull=fullScan;fullPending=fullPending||fullScan;indexFailed=false
        syncing=true;scanComplete=false;indexingCount=0;indexedTotal=0
        if fullScan{indexHide?.cancel();indexStatus=true;indexDone=false}
        let photoLibrary=photos
        let generation=UUID();scanGeneration=generation
        scanTask=Task{
            let worker=Task.detached(priority:.utility){ [weak self] () throws -> (Int,Int,Set<String>,Set<String>) in
                func checkAccess()throws{
                    try Task.checkCancellation()
                    guard PhotoLibrary.authorization==authorization else{throw CancellationError()}
                }
                func progress(_ count:Int,_ total:Int,_ show:Bool){
                    Task{@MainActor in
                        guard let self,self.scanGeneration==generation,self.syncing,PhotoLibrary.authorization==authorization else{return}
                        self.indexingCount=count;self.indexedTotal=total;if show{self.meaningfulPending=true;self.indexChecked=false;self.indexHide?.cancel();self.indexStatus=true;self.indexDone=false}
                    }
                }
                switch work{
                case .full:
                    guard let snapshot else{throw PhotoLibraryError.operationFailed}
                    let previous=try store.trackedIDs()
                    var seen=Set<String>(),changed=0
                    var lastUpdate=Date.distantPast
                    try photoLibrary.enumerate(snapshot){batch,count,total in
                        try checkAccess()
                        changed+=try store.reconcile(batch)
                        seen.formUnion(batch.map(\.id))
                        if Date().timeIntervalSince(lastUpdate)>0.5 || count==total{
                            lastUpdate=Date();progress(count,total,changed>0||previous.isEmpty)
                        }
                    }
                    try checkAccess()
                    let missing=previous.subtracting(seen)
                    var hidden=Set<String>()
                    if authorization == .authorized && !missing.isEmpty{
                        let options=PHFetchOptions();options.includeHiddenAssets=true
                        let ids=Array(missing)
                        for start in stride(from:0,to:ids.count,by:500){
                            try checkAccess()
                            let end=min(start+500,ids.count)
                            let accessible=PHAsset.fetchAssets(withLocalIdentifiers:Array(ids[start..<end]),options:options)
                            accessible.enumerateObjects{asset,_,_ in hidden.insert(asset.localIdentifier)}
                        }
                    }
                    try checkAccess()
                    changed+=try store.reconcileMissing(missing,hidden:hidden,fullAccess:authorization == .authorized)
                    return (snapshot.count,changed,[],missing)
                case .changes(let ids):
                    try checkAccess()
                    let result=try photoLibrary.changedRows(ids)
                    try checkAccess()
                    var changed=try store.reconcile(result.visible)
                    if changed>0{progress(result.visible.count,ids.count,true)}
                    let missing=ids.subtracting(result.visible.map(\.id))
                    try checkAccess()
                    changed+=try store.reconcileMissing(missing,hidden:result.hidden,fullAccess:authorization == .authorized)
                    if changed>0{progress(ids.count,ids.count,true)}
                    return (ids.count,changed,ids,missing)
                }
            }
            var successful=false
            do{
                let result=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
                try Task.checkCancellation()
                guard PhotoLibrary.authorization==authorization else{throw CancellationError()}
                scanGeneration=UUID() // Reject delayed progress from the completed worker.
                scanComplete=access && !refreshPlan.pending
                indexingCount=result.0;indexedTotal=result.0
                meaningfulPending=meaningfulPending||result.1>0
                indexChecked=scanComplete&&fullAccess
                if indexChecked && (fullPending||meaningfulPending){
                    indexDone=true;indexStatus=true;indexHide?.cancel()
                    let hold=IndexTiming.holdNanoseconds(full:fullPending)
                    meaningfulPending=false;fullPending=false
                    indexHide=Task{try? await Task.sleep(nanoseconds:hold);if !Task.isCancelled{indexStatus=false}}
                }else if !indexChecked{indexHide?.cancel();indexStatus=false;indexDone=false}
                switch work{
                case .full:reload()
                case .changes:
                    // A cancelled prior batch may already have written these rows; always reconcile the in-memory view.
                    try applyAffected(result.2,missing:result.3,store:store)
                }
                successful=true
            }catch is CancellationError{scanComplete=false;indexChecked=false;indexDone=false;indexStatus=false;indexHide?.cancel();refreshPlan.retry(work)}
            catch{scanComplete=false;refreshPlan.retry(work);problem=L("error_scan");indexHide?.cancel();indexStatus=false;indexDone=false;indexChecked=false;indexFailed=true;meaningfulPending=false;fullPending=false}
            syncing=false;scanTask=nil
            // Retry immediately after authorization change or successful work with a queued delta.
            // On a genuine I/O failure retain the incomplete plan for the next event/foreground entry.
            if (successful && refreshPlan.pending || PhotoLibrary.authorization != authorization) && !busy{refresh()}
        }
    }
    private func applyAffected(_ ids:Set<String>,missing:Set<String>,store:LibraryDatabase)throws{
        let changed=try store.affectedAssets(ids)
        let visible=Dictionary(uniqueKeysWithValues:changed.filter(\.present).map{($0.id,$0)})
        let changedIDs=ids.filter{rowByID[$0] != visible[$0]}
        for id in changedIDs{
            if rowByID[id]?.revised != visible[id]?.revised || visible[id]==nil{localAvailability.removeValue(forKey:id)}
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
        if !missing.isEmpty{history=try store.history()}
        checkCompletion()
    }
    private func pauseScan()async{
        if let scanTask{scanTask.cancel();await scanTask.value}
    }
    private func finishOperation(){busy=false;reload();if refreshPlan.pending{refresh()}}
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
            var snapshot:[String]
            if frozen&&hasRemaining{snapshot=stored.map(\.assetId)}
            else if frozen{snapshot=eligible}
            else {
                var seen=Set<String>()
                snapshot=(stored.filter{!$0.skipped}.map(\.assetId)+eligible).filter{seen.insert($0).inserted}
            }
            snapshot=snapshot.filter{map[$0] != nil}
            skipped=frozen && !hasRemaining ? [] : stored.filter{$0.skipped&&map[$0.assetId] != nil}.map(\.assetId)
            try store.queue.write{db in
                if frozen && !hasRemaining{try db.execute(sql:"DELETE FROM queue WHERE catalog=?",arguments:[catalog.id])}
                let skipSet=Set(skipped)
                for (index,id) in snapshot.enumerated() where !skipSet.contains(id){
                    try QueueRow(catalog:catalog.id,assetId:id,position:Int64(index),skipped:false).save(db)
                }
            }
            queueIDs=MediaRules.queue(snapshot,skipped:skipped,current:map)
            reviewedSkipped=Set(stored.filter(\.reviewed).map(\.assetId))
            if hasRemaining{reviewPass=try store.queue.read{db in try Bool.fetchOne(db,sql:"SELECT reviewing FROM queue_sessions WHERE catalog=?",arguments:[catalog.id]) ?? false}}else{reviewPass=false}
            if !hasRemaining{try store.queue.write{db in try db.execute(sql:"INSERT OR REPLACE INTO queue_sessions(catalog,reviewing) VALUES (?,0)",arguments:[catalog.id])}}
            active=frozen ? Catalog(id:catalog.id,titleKey:catalog.titleKey,assets:snapshot.compactMap{map[$0]},date:catalog.date,number:catalog.number):catalog
            restartShuffleLimit()
        }catch{problem=L("error_state")}
    }
    func exit(){shuffleTimer?.cancel();shufflePaused=false;active=nil;queueIDs=[];skipped=[];reviewPass=false;reviewedSkipped=[]}
    func reviewSkipped(){guard let catalog=active,let store else{return};do{try store.queue.write{db in try db.execute(sql:"UPDATE queue SET reviewed=0 WHERE catalog=?",arguments:[catalog.id]);try db.execute(sql:"INSERT OR REPLACE INTO queue_sessions(catalog,reviewing) VALUES (?,1)",arguments:[catalog.id])};reviewedSkipped=[];reviewPass=true}catch{problem=L("error_state")}}
    func completeCatalog(){
        guard let catalog=active,!catalog.assets.isEmpty,scanComplete,fullAccess,let store,queueIDs.allSatisfy({id in rowByID[id]?.decision != Decision.unsorted.rawValue})else{return}
        do{try store.queue.write{db in try db.execute(sql:"INSERT OR IGNORE INTO catalog_completions(id,completed) VALUES (?,?)",arguments:[catalog.id,Int64(Date().timeIntervalSince1970)])};reload()}catch{problem=L("error_state")}
    }
    func clearMarks(){guard let store,!busy else{return};do{for row in pending{try store.cancelMark(row.id)};reload()}catch{problem=L("error_state")}}
    func resetSorting(_ ids:Set<String>){guard !busy else{return};do{try store?.resetSorting(ids);reload()}catch{problem=L("error_state")}}
    struct AlbumPreference:Codable,FetchableRecord{let id:String;let pinned:Bool;let used:Int64}
    func togglePin(_ id:String){guard let store else{return};do{let old=albumPreferences[id];try store.queue.write{db in try db.execute(sql:"INSERT INTO albums(id,pinned,used) VALUES (?,?,?) ON CONFLICT(id) DO UPDATE SET pinned=excluded.pinned",arguments:[id,!(old?.pinned ?? false),old?.used ?? 0])};reload()}catch{problem=L("error_state")}}
    func action(_ action:SortAction) {
        guard let row=current,let store,!busy,!shufflePaused,action != .album,action != .none else{return}
        busy=true
        Task{
            defer {finishOperation()}
            var prepared=[String]()
            do{
                if action == .favorite && preferences.systemFavorites{
                    await pauseScan()
                    guard let native=photos.asset(row.id)?.isFavorite else{throw StateError.unavailable}
                    let value = !native
                    let op=OperationRow(id:UUID().uuidString,assetId:row.id,kind:"favorite",expected:String(value),prior:String(native),created:Int64(Date().timeIntervalSince1970))
                    try store.prepare(op);prepared=[op.id]
                    try await photos.setFavorite(row.id,value:value)
                    try store.commit(row.id,action:action,catalog:active?.id,favoriteCounts:preferences.favoriteCounts,nativeVerified:true,newNativeFavorite:value,nativeOperationID:op.id)
                }else{try store.commit(row.id,action:action,catalog:active?.id,favoriteCounts:preferences.favoriteCounts,skippedInReview:reviewPass)}
                if action == .keep || action == .trash || action == .skip || (action == .favorite && preferences.favoriteCounts){recordAdvance()}
                if action == .skip{
                    skipped=MediaRules.skip(skipped,row.id);queueIDs=queueIDs.filter{$0 != row.id}+[row.id];if reviewPass{reviewedSkipped.insert(row.id)}
                }
                if preferences.haptics{let style:UIImpactFeedbackGenerator.FeedbackStyle=action == .trash ? .rigid:action == .album ? .medium:action == .favorite ? .soft:.light;UIImpactFeedbackGenerator(style:style).impactOccurred()}
            }catch{try? store.failPrepared(prepared);problem=L("error_native")}
        }
    }
    func chooseAlbums(_ ids:Set<String>){
        guard let row=current,let store,!busy,!shufflePaused,!ids.isEmpty else{return}
        busy=true
        Task{
            defer{finishOperation()}
            var prepared=[String]()
            do{
                await pauseScan()
                let op=OperationRow(id:UUID().uuidString,assetId:row.id,kind:"album",expected:ids.sorted().joined(separator:"\n"),prior:"",created:Int64(Date().timeIntervalSince1970))
                try store.prepare(op);prepared=[op.id]
                let added=try await photos.add(row.id,to:ids)
                try store.commit(row.id,action:.album,catalog:active?.id,nativeVerified:true,nativeOperationID:op.id,undoData:added.sorted().joined(separator:"\n"));recordAdvance()
                try await store.queue.write{db in
                    for id in ids {try db.execute(sql:"INSERT INTO albums(id,pinned,used) VALUES (?,0,?) ON CONFLICT(id) DO UPDATE SET used=excluded.used",arguments:[id,Int64(Date().timeIntervalSince1970)])}
                }
            }catch{try? store.failPrepared(prepared);problem=L("error_native")}
        }
    }
    func createAlbum(_ title:String) async -> String?{
        do{let result=try await photos.createAlbum(title);albums=photos.albums();return result}
        catch{problem=L("error_native");return nil}
    }
    func commitAnalysis(trash:Set<String>,keep:Set<String>,revisions:[String:Int64?],protectedGroups:[Set<String>]=[])->Bool{
        guard let store,!busy else{return false}
        do{try store.commitAnalysis(trash:trash,keep:keep,revisions:revisions,protectedGroups:protectedGroups);reload();return true}
        catch{problem=L("error_state");return false}
    }
    @Published var settingsSwipeTarget=false
    func openSwipeSettings(){settingsSwipeTarget=true;section = .settings}
    func returnQueued(_ ids:Set<String>,disableIndividualConfirmation:Bool=false){
        guard let store,!busy,!ids.isEmpty else{return}
        do{try store.returnQueued(ids);reload();if disableIndividualConfirmation{update{$0.confirmIndividualReturns=false}}}
        catch{problem=L("error_state")}
    }
    func cancelMark(_ row:AssetRow){guard !busy else{return};do{try store?.cancelMark(row.id);reload()}catch{problem=L("error_state")}}
    func trash(_ items:[AssetRow]){
        guard let store,!busy,!items.isEmpty else{return}
        busy=true
        Task{
            defer{finishOperation()}
            var ops=[String:String]()
            do{
                await pauseScan()
                let current=Dictionary(uniqueKeysWithValues:pending.map{($0.id,$0)})
                guard Set(items.map(\.id)).count==items.count,items.allSatisfy({current[$0.id]?.present==true}) else{throw StateError.unavailable}
                let journal=items.map{row in OperationRow(id:UUID().uuidString,assetId:row.id,kind:"trash",expected:"true",prior:"false",created:Int64(Date().timeIntervalSince1970))}
                for op in journal{ops[op.assetId]=op.id}
                try store.prepareAll(journal)
                try await photos.sendToRecentlyDeleted(ids:Set(items.map(\.id)))
                try store.recordNativeTrashGroup(ops)
            }catch{try? store.failPrepared(Array(ops.values));problem=L("error_native")}
        }
    }
    func undo(){
        guard let store,!busy else{return}
        busy=true
        Task{
            defer{finishOperation()}
            var prepared=[String]()
            do{
                guard let h=history.first(where:{!$0.undone && !$0.invalidated}),let id=h.id else{return}
                if h.native {
                    await pauseScan()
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
                }else{try store.undoLocal(id)}
                if h.catalog==active?.id{
                    queueIDs=[h.assetId]+queueIDs.filter{$0 != h.assetId}
                    if let catalog=h.catalog{let queue=try await store.queue.read{db in try QueueRow.fetchAll(db,sql:"SELECT * FROM queue WHERE catalog=? AND skipped=1 ORDER BY position",arguments:[catalog])};skipped=queue.map(\.assetId);reviewedSkipped=Set(queue.filter(\.reviewed).map(\.assetId))}
                }
            }catch{try? store.failPrepared(prepared);problem=L("error_native_undo")}
        }
    }
}
