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
    @Published var preferences:Preferences
    @Published var rows:[AssetRow]=[]
    @Published var pending:[AssetRow]=[]
    @Published var lifetime:[LifetimeRow]=[]
    @Published var history:[HistoryRow]=[]
    @Published var section:Section = .home
    @Published var scope:Scope = .all
    @Published var syncing=false
    @Published var scanComplete=false
    @Published var indexingCount=0
    @Published var localAvailability:[String:Bool]=[:]
    @Published var indexedTotal=0
    @Published var problem:String?
    @Published var active:Catalog?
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
    @Published var batches:[[String]]=[]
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
        reload()
    }
    deinit { PHPhotoLibrary.shared().unregisterChangeObserver(self);scanTask?.cancel();changeTask?.cancel() }
    var access:Bool { PhotoLibrary.authorization == .authorized || PhotoLibrary.authorization == .limited }
    var fullAccess:Bool { PhotoLibrary.authorization == .authorized }
    var eligible:[Media] { MediaRules.eligible(rows.map{$0.media(sync:preferences.systemFavorites)},preferences.eligibility) }
    var scoped:[Media] { MediaRules.eligible(eligible,preferences.eligibility,scope) }
    private var namespace:String { "\(scope.rawValue):\(preferences.batchSize)" }
    var catalogs:[Catalog] { Catalogs.ordered(Catalogs.build(namespace:namespace,assets:scoped,mode:preferences.mode,batches:batches),order:preferences.catalogOrder) }
    var current:AssetRow? {
        let map=Dictionary(uniqueKeysWithValues:rows.map{($0.id,$0)})
        for id in queueIDs where (reviewPass ? !reviewedSkipped.contains(id):!skipped.contains(id)) {
            if let row=map[id],row.present,row.decision==Decision.unsorted.rawValue{return row}
        }
        return nil
    }
    func resolveSize(_ row:AssetRow) async {
        guard let store,preferences.fileSize||preferences.availability else{return}
        if row.bytes != nil && localAvailability[row.id] != nil{return}
        do{
            let size=try await photos.localSize(row.id)
            try store.queue.write{db in try db.execute(sql:"UPDATE assets SET bytes=? WHERE id=? AND revised IS ?",arguments:[size,row.id,row.revised])}
            localAvailability[row.id]=true;reload()
        }catch{localAvailability.removeValue(forKey:row.id)}
    }
    func update(_ change:(inout Preferences)->Void) {
        do{
            var next=preferences;change(&next)
            try preferenceStore.write(next)
            if preferences.audio != next.audio { sessionAudio=next.audio }
            preferences=next;try updateBatches()
            ReminderSchedule.configure(next)
        }catch{problem=L("error_settings")}
    }
    func requestAccess() {
        Task{
            let result=await PhotoLibrary.requestAccess()
            if result == .authorized || result == .limited { observe();refresh() }
            else{problem=L("error_access")}
        }
    }
    func observe(){
        guard access,!observing else{return}
        observing=true;PHPhotoLibrary.shared().register(self)
    }
    nonisolated func photoLibraryDidChange(_ changeInstance:PHChange) {
        Task{@MainActor [weak self] in
            self?.changeTask?.cancel()
            self?.changeTask=Task{
                try? await Task.sleep(nanoseconds:500_000_000)
                if !Task.isCancelled { self?.refresh() }
            }
        }
    }
    func checkCompletion(){
        let progress=MediaRules.progress(eligible,globalPending:pending.count,scanComplete:scanComplete,adequateAccess:fullAccess)
        if completion.check(progress,credible:scanComplete && fullAccess) && preferences.congratulations{celebrate=true;if preferences.stories{storyOffers=completion.recordOffer();if storyOffers==2{stopStoryPrompt=true}}}
    }
    func reload(){
        guard let store else{return}
        do{rows=try store.assets();pending=try store.pending();lifetime=try store.lifetime();history=try store.history()
            catalogCompletions=try store.queue.read{try Int.fetchOne($0,sql:"SELECT COUNT(*) FROM catalog_completions") ?? 0}
            albumPreferences=try store.queue.read{db in Dictionary(uniqueKeysWithValues:try AlbumPreference.fetchAll(db,sql:"SELECT * FROM albums").map{($0.id,$0)})}
            try updateBatches();checkCompletion();updateAchievements()}
        catch{problem=L("error_state")}
    }
    func refresh(){
        guard access,let store,!syncing else {return}
        syncing=true;scanComplete=false;indexingCount=0
        let photoLibrary=photos
        scanTask=Task{
            do {
                try await Task.detached(priority:.utility){ [weak self] in
                    let previous=Set(try store.assets().map(\.id))
                    var seen=Set<String>()
                    try photoLibrary.enumerate { batch,count,total in
                        try store.reconcile(batch)
                        seen.formUnion(batch.map(\.id))
                        Task{@MainActor in self?.indexingCount=count;self?.indexedTotal=total;self?.reload()}
                    }
                    let missing=previous.subtracting(seen)
                    if PhotoLibrary.authorization == .authorized {
                        let options=PHFetchOptions();options.includeHiddenAssets=true
                        let accessible=PHAsset.fetchAssets(withLocalIdentifiers:Array(missing),options:options)
                        var hidden=Set<String>()
                        accessible.enumerateObjects{asset,_,_ in hidden.insert(asset.localIdentifier)}
                        try store.queue.write{db in
                            for id in missing{
                                if hidden.contains(id){try db.execute(sql:"UPDATE assets SET present=0 WHERE id=?",arguments:[id])}
                                else{try db.execute(sql:"UPDATE assets SET present=0, decision='unsorted',trashPrior=NULL WHERE id=?",arguments:[id])}
                            }
                        }
                    }else{try store.reconcile([],completeAccessIDs:missing)}
                }.value
                scanComplete=true
            } catch{problem=L("error_scan")}
            syncing=false;reload()
        }
    }
    func updateBatches() throws {
        guard preferences.mode == .batch,let store else{return}
        let ns=namespace
        let existing=try store.queue.read{db in try BatchRow.fetchAll(db,sql:"SELECT * FROM batches WHERE namespace=? ORDER BY batch,slot",arguments:[ns])}
        let grouped=Dictionary(grouping:existing,by:{$0.batch})
        let old=grouped.keys.sorted().compactMap{grouped[$0]?.sorted{$0.slot<$1.slot}.map(\.assetId)}
        let next=MediaRules.extendBatches(old,MediaRules.ordered(scoped,.oldest).map(\.id),size:preferences.batchSize)
        try store.queue.write{db in
            for (batch,ids) in next.enumerated(){for (slot,id) in ids.enumerated(){try BatchRow(namespace:ns,assetId:id,batch:batch,slot:slot).save(db)}}
        }
        batches=next
    }
    func start(_ catalog:Catalog,shuffle:Bool=false) {
        guard let store else{return}
        do{
            let stored=try store.queue.read{db in try QueueRow.fetchAll(db,sql:"SELECT * FROM queue WHERE catalog=? ORDER BY position",arguments:[catalog.id])}
            let map=Dictionary(uniqueKeysWithValues:rows.map{($0.id,$0.media(sync:preferences.systemFavorites))})
            let hasRemaining=stored.contains{map[$0.assetId]?.decision == .unsorted}
            let eligible=MediaRules.ordered(catalog.assets.filter{$0.decision == .unsorted},shuffle ? .random : preferences.assetOrder,seed:UInt64.random(in:0...UInt64.max)).map(\.id)
            let frozen=catalog.titleKey=="top" || shuffle
            let snapshot:[String]
            if frozen&&hasRemaining{snapshot=stored.map(\.assetId)}
            else if frozen{snapshot=eligible}
            else {
                var seen=Set<String>()
                snapshot=(stored.filter{!$0.skipped}.map(\.assetId)+eligible).filter{seen.insert($0).inserted}
            }
            skipped=frozen && !hasRemaining ? [] : stored.filter(\.skipped).map(\.assetId)
            try store.queue.write{db in
                if frozen && !hasRemaining{try db.execute(sql:"DELETE FROM queue WHERE catalog=?",arguments:[catalog.id])}
                for (index,id) in snapshot.enumerated() where !skipped.contains(id){
                    try QueueRow(catalog:catalog.id,assetId:id,position:Int64(index),skipped:false).save(db)
                }
            }
            queueIDs=MediaRules.queue(snapshot,skipped:skipped,current:map)
            reviewedSkipped=Set(stored.filter(\.reviewed).map(\.assetId))
            if hasRemaining{reviewPass=try store.queue.read{db in try Bool.fetchOne(db,sql:"SELECT reviewing FROM queue_sessions WHERE catalog=?",arguments:[catalog.id]) ?? false}}else{reviewPass=false}
            if !hasRemaining{try store.queue.write{db in try db.execute(sql:"INSERT OR REPLACE INTO queue_sessions(catalog,reviewing) VALUES (?,0)",arguments:[catalog.id])}}
            active=catalog
        }catch{problem=L("error_state")}
    }
    func exit(){active=nil;queueIDs=[];skipped=[];reviewPass=false;reviewedSkipped=[]}
    func reviewSkipped(){guard let catalog=active,let store else{return};do{try store.queue.write{db in try db.execute(sql:"UPDATE queue SET reviewed=0 WHERE catalog=?",arguments:[catalog.id]);try db.execute(sql:"INSERT OR REPLACE INTO queue_sessions(catalog,reviewing) VALUES (?,1)",arguments:[catalog.id])};reviewedSkipped=[];reviewPass=true}catch{problem=L("error_state")}}
    func completeCatalog(){
        guard let catalog=active,!catalog.assets.isEmpty,let store,queueIDs.allSatisfy({id in !rows.contains{$0.id==id&&$0.decision==Decision.unsorted.rawValue}})else{return}
        do{try store.queue.write{db in try db.execute(sql:"INSERT OR IGNORE INTO catalog_completions(id,completed) VALUES (?,?)",arguments:[catalog.id,Int64(Date().timeIntervalSince1970)])};reload()}catch{problem=L("error_state")}
    }
    func clearMarks(){guard let store else{return};do{for row in pending{try store.cancelMark(row.id)};reload()}catch{problem=L("error_state")}}
    func resetSorting(_ ids:Set<String>){do{try store?.resetSorting(ids);reload()}catch{problem=L("error_state")}}
    struct AlbumPreference:Codable,FetchableRecord{let id:String;let pinned:Bool;let used:Int64}
    func togglePin(_ id:String){guard let store else{return};do{let old=albumPreferences[id];try store.queue.write{db in try db.execute(sql:"INSERT INTO albums(id,pinned,used) VALUES (?,?,?) ON CONFLICT(id) DO UPDATE SET pinned=excluded.pinned",arguments:[id,!(old?.pinned ?? false),old?.used ?? 0])};reload()}catch{problem=L("error_state")}}
    func action(_ action:SortAction) {
        guard let row=current,let store,!busy,action != .album,action != .none else{return}
        busy=true
        Task{
            defer {busy=false;reload()}
            do{
                if action == .favorite && preferences.systemFavorites{
                    let value = !row.nativeFavorite
                    let op=OperationRow(id:UUID().uuidString,assetId:row.id,kind:"favorite",expected:String(value),prior:String(row.nativeFavorite),created:Int64(Date().timeIntervalSince1970))
                    try store.prepare(op)
                    try await photos.setFavorite(row.id,value:value)
                    try store.commit(row.id,action:action,catalog:active?.id,favoriteCounts:preferences.favoriteCounts,nativeVerified:true,newNativeFavorite:value,nativeOperationID:op.id)
                }else{try store.commit(row.id,action:action,catalog:active?.id,favoriteCounts:preferences.favoriteCounts,skippedInReview:reviewPass)}
                if action == .skip{
                    skipped=MediaRules.skip(skipped,row.id);queueIDs=queueIDs.filter{$0 != row.id}+[row.id];if reviewPass{reviewedSkipped.insert(row.id)}
                }
                if preferences.haptics{let style:UIImpactFeedbackGenerator.FeedbackStyle=action == .trash ? .rigid:action == .album ? .medium:action == .favorite ? .soft:.light;UIImpactFeedbackGenerator(style:style).impactOccurred()}
            }catch{problem=L("error_native")}
        }
    }
    func chooseAlbums(_ ids:Set<String>){
        guard let row=current,let store,!busy,!ids.isEmpty else{return}
        busy=true
        Task{
            defer{busy=false;reload()}
            do{
                let op=OperationRow(id:UUID().uuidString,assetId:row.id,kind:"album",expected:ids.sorted().joined(separator:"\n"),prior:"",created:Int64(Date().timeIntervalSince1970))
                try store.prepare(op)
                let added=try await photos.add(row.id,to:ids)
                try store.commit(row.id,action:.album,catalog:active?.id,nativeVerified:true,nativeOperationID:op.id,undoData:added.sorted().joined(separator:"\n"))
                try store.queue.write{db in
                    for id in ids {try db.execute(sql:"INSERT INTO albums(id,pinned,used) VALUES (?,0,?) ON CONFLICT(id) DO UPDATE SET used=excluded.used",arguments:[id,Int64(Date().timeIntervalSince1970)])}
                }
            }catch{problem=L("error_native")}
        }
    }
    func createAlbum(_ title:String) async -> String?{
        do{let result=try await photos.createAlbum(title);albums=photos.albums();return result}
        catch{problem=L("error_native");return nil}
    }
    func commitAnalysis(trash:Set<String>,keep:Set<String>){
        guard let store else{return}
        do{
            for id in keep.subtracting(trash) where rows.first(where:{$0.id==id})?.decision==Decision.unsorted.rawValue{try store.commit(id,action:.keep)}
            for id in trash where rows.first(where:{$0.id==id})?.decision==Decision.unsorted.rawValue{try store.commit(id,action:.trash)}
            reload()
        }catch{problem=L("error_state")}
    }
    func cancelMark(_ row:AssetRow){do{try store?.cancelMark(row.id);reload()}catch{problem=L("error_state")}}
    func trash(_ items:[AssetRow]){
        guard let store,!busy,!items.isEmpty else{return}
        busy=true
        Task{
            defer{busy=false;reload();refresh()}
            do{
                var ops=[String:String]()
                for row in items {
                    let op=OperationRow(id:UUID().uuidString,assetId:row.id,kind:"trash",expected:"true",prior:"false",created:Int64(Date().timeIntervalSince1970))
                    try store.prepare(op);ops[row.id]=op.id
                }
                try await photos.sendToRecentlyDeleted(ids:Set(items.map(\.id)))
                for(id,opID) in ops{try store.recordNativeTrash(operationID:opID,assetID:id)}
            }catch{problem=L("error_native")}
        }
    }
    func undo(){
        guard let store,!busy else{return}
        busy=true
        Task{
            defer{busy=false;reload()}
            do{
                guard let h=history.first(where:{!$0.undone}),let id=h.id else{return}
                if h.native {
                    if h.action==SortAction.favorite.rawValue{
                        guard photos.asset(h.assetId)?.isFavorite == !h.oldNativeFavorite else{throw StateError.staleHistory}
                        try await photos.setFavorite(h.assetId,value:h.oldNativeFavorite)
                        try store.finishNativeUndo(id,verifiedFavorite:h.oldNativeFavorite)
                    }else if h.action==SortAction.album.rawValue{
                        guard let operationID=h.nativeOperationID,let operation=try store.queue.read({db in try OperationRow.fetchOne(db,key:operationID)}),operation.state=="confirmed" else{throw StateError.invalidOperation}
                        let additions=Set(operation.prior.split(separator:"\n").map(String.init))
                        try await photos.remove(h.assetId,from:additions)
                        try store.finishNativeUndo(id,verifiedAlbum:true)
                    }else{throw StateError.nativeConfirmationRequired}
                }else{try store.undoLocal(id)}
                if h.catalog==active?.id{
                    queueIDs=[h.assetId]+queueIDs.filter{$0 != h.assetId}
                    if let catalog=h.catalog{let queue=try store.queue.read{db in try QueueRow.fetchAll(db,sql:"SELECT * FROM queue WHERE catalog=? AND skipped=1 ORDER BY position",arguments:[catalog])};skipped=queue.map(\.assetId);reviewedSkipped=Set(queue.filter(\.reviewed).map(\.assetId))}
                }
            }catch{problem=L("error_native_undo")}
        }
    }
}
