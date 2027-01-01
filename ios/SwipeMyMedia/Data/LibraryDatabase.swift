import Foundation
import GRDB

struct AssetRow: Codable, FetchableRecord, PersistableRecord, Identifiable, Equatable {
    static let databaseTableName = "assets"
    var id: String
    var name: String
    var kind: String
    var created: Int64?
    var added: Int64?
    var bytes: Int64?
    var revised: Int64?
    var present = true
    var decision = Decision.unsorted.rawValue
    var localFavorite = false
    var nativeFavorite = false
    var confirmedTrash = false
    var trashPrior: String?
    var duration:Double?=nil
    var indexGeneration:Int64=0
    func media(sync: Bool) -> Media {
        Media(id: id, created: created, bytes: bytes, kind: MediaKind(rawValue: kind) ?? .photo,
              decision: Decision(rawValue: decision) ?? .unsorted, favorite: sync ? nativeFavorite : localFavorite)
    }
}
struct LifetimeRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "lifetime"
    let assetId: String
    let kind: String
    var sorted = false
    var trashed = false
    var trashBytes: Int64?
    var albumAssigned = false
}
struct HistoryRow: Codable, FetchableRecord, PersistableRecord, Identifiable {
    static let databaseTableName = "history"
    var id: Int64?
    let assetId: String
    let action: String
    let oldDecision: String
    let oldFavorite: Bool
    let oldNativeFavorite: Bool
    let oldTrashPrior: String?
    let catalog: String?
    let oldSkipPosition: Int64?
    var oldSkipReviewed:Bool=false
    let native: Bool
    var nativeOperationID: String? = nil
    let eventTime: Int64
    var undone = false
    var invalidated=false
}
struct OperationRow: Codable, FetchableRecord, PersistableRecord, Identifiable {
    static let databaseTableName = "operations"
    let id: String
    let assetId: String
    let kind: String
    let expected: String
    let prior: String
    var state = "prepared"
    let created: Int64
}
struct QueueRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "queue"
    let catalog: String
    let assetId: String
    let position: Int64
    let skipped: Bool
    var reviewed:Bool=false
}
struct BatchRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "batches"
    let namespace: String
    let assetId: String
    let batch: Int
    let slot: Int
}
enum StateError: Error { case unavailable, invalidOperation, staleHistory, nativeConfirmationRequired }

final class LibraryDatabase {
    let queue: DatabaseQueue
    init(path: String) throws {
        queue = try DatabaseQueue(path: path)
        var migrations = DatabaseMigrator()
        migrations.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE assets (
                  id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, kind TEXT NOT NULL,
                  created INTEGER, added INTEGER, bytes INTEGER, revised INTEGER, present INTEGER NOT NULL,
                  decision TEXT NOT NULL, localFavorite INTEGER NOT NULL, nativeFavorite INTEGER NOT NULL,
                  confirmedTrash INTEGER NOT NULL, trashPrior TEXT
                );
                CREATE INDEX asset_present ON assets(present);
                CREATE INDEX asset_decision ON assets(decision);
                CREATE INDEX asset_created ON assets(created);
                CREATE INDEX asset_bytes ON assets(bytes);
                CREATE TABLE lifetime (
                  assetId TEXT PRIMARY KEY NOT NULL, kind TEXT NOT NULL, sorted INTEGER NOT NULL,
                  trashed INTEGER NOT NULL, trashBytes INTEGER, albumAssigned INTEGER NOT NULL
                );
                CREATE TABLE history (
                  id INTEGER PRIMARY KEY AUTOINCREMENT, assetId TEXT NOT NULL, action TEXT NOT NULL,
                  oldDecision TEXT NOT NULL, oldFavorite INTEGER NOT NULL, oldNativeFavorite INTEGER NOT NULL,
                  oldTrashPrior TEXT, catalog TEXT, oldSkipPosition INTEGER, oldSkipReviewed INTEGER NOT NULL,
                  native INTEGER NOT NULL, nativeOperationID TEXT, eventTime INTEGER NOT NULL, undone INTEGER NOT NULL,invalidated INTEGER NOT NULL
                );
                CREATE INDEX history_undo ON history(undone,id);
                CREATE TABLE queue (
                  catalog TEXT NOT NULL, assetId TEXT NOT NULL, position INTEGER NOT NULL, skipped INTEGER NOT NULL, reviewed INTEGER NOT NULL,
                  PRIMARY KEY(catalog,assetId)
                );
                CREATE INDEX queue_order ON queue(catalog,position);
                CREATE TABLE queue_sessions (catalog TEXT PRIMARY KEY NOT NULL,reviewing INTEGER NOT NULL);
                CREATE TABLE batches (
                  namespace TEXT NOT NULL, assetId TEXT NOT NULL, batch INTEGER NOT NULL, slot INTEGER NOT NULL,
                  PRIMARY KEY(namespace,assetId)
                );
                CREATE INDEX batch_order ON batches(namespace,batch,slot);
                CREATE TABLE operations (
                  id TEXT PRIMARY KEY NOT NULL, assetId TEXT NOT NULL, kind TEXT NOT NULL,
                  expected TEXT NOT NULL, prior TEXT NOT NULL, state TEXT NOT NULL, created INTEGER NOT NULL
                );
                CREATE INDEX operation_state ON operations(state);
                CREATE TABLE analysis_cache (assetId TEXT PRIMARY KEY NOT NULL,revision INTEGER NOT NULL,digest TEXT,verifiedBytes INTEGER,perceptual TEXT);
                CREATE TABLE albums (id TEXT PRIMARY KEY NOT NULL,pinned INTEGER NOT NULL,used INTEGER NOT NULL);
                CREATE TABLE accomplishments (id TEXT PRIMARY KEY NOT NULL,earned INTEGER NOT NULL);
                CREATE TABLE catalog_completions (id TEXT PRIMARY KEY NOT NULL,completed INTEGER NOT NULL);
                """)
        }
        migrations.registerMigration("v2-index-checkpoint") { db in
            try db.execute(sql:"CREATE TABLE index_checkpoint (id INTEGER PRIMARY KEY CHECK(id=1), scope INTEGER NOT NULL, token BLOB NOT NULL)")
        }
        migrations.registerMigration("v3-current-resource-sizes"){db in
            try db.execute(sql:"UPDATE assets SET bytes=NULL WHERE confirmedTrash=0")
            try db.execute(sql:"DELETE FROM analysis_cache")
        }
        migrations.registerMigration("v4-video-duration"){db in try db.execute(sql:"ALTER TABLE assets ADD COLUMN duration REAL")}
        migrations.registerMigration("v5-index-generation"){db in try db.execute(sql:"ALTER TABLE assets ADD COLUMN indexGeneration INTEGER NOT NULL DEFAULT 0")}
        try migrations.migrate(queue)
    }
    static func persistent() throws -> LibraryDatabase {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
        return try LibraryDatabase(path: directory.appendingPathComponent("media-state.sqlite").path)
    }
    func indexCheckpoint(scope:Int) throws -> Data? {
        try queue.read { db in try Data.fetchOne(db,sql:"SELECT token FROM index_checkpoint WHERE id=1 AND scope=?",arguments:[scope]) }
    }
    func saveIndexCheckpoint(_ token:Data,scope:Int) throws {
        try queue.write { db in try db.execute(sql:"INSERT OR REPLACE INTO index_checkpoint(id,scope,token) VALUES (1,?,?)",arguments:[scope,token]) }
    }
    func invalidateIndexCheckpoint() throws {
        try queue.write { db in try db.execute(sql:"DELETE FROM index_checkpoint") }
    }
    func presentIDs() throws -> Set<String> {
        try queue.read { db in Set(try String.fetchAll(db,sql:"SELECT id FROM assets WHERE present=1")) }
    }
    struct DecisionUpdate {
        let row:AssetRow
        let lifetime:LifetimeRow?
        let history:HistoryRow?
    }
    /// Validate the accepted card inside the same transaction as the decision.
    func commitAccepted(_ row:AssetRow, action:SortAction, catalog:String, favoriteCounts:Bool, skippedInReview:Bool, nativeVerified:Bool=false,newNativeFavorite:Bool?=nil,nativeOperationID:String?=nil,undoData:String?=nil) async throws -> DecisionUpdate {
        try await queue.write { db in
            guard let actual=try AssetRow.fetchOne(db,key:row.id),actual.present,actual.revised==row.revised,actual.indexGeneration==row.indexGeneration,actual.decision==Decision.unsorted.rawValue else {throw StateError.staleHistory}
            try self.commitInDB(db,row.id,action:action,catalog:catalog,favoriteCounts:favoriteCounts,nativeVerified:nativeVerified,newNativeFavorite:newNativeFavorite,nativeOperationID:nativeOperationID,undoData:undoData,skippedInReview:skippedInReview)
            guard let updated=try AssetRow.fetchOne(db,key:row.id) else {throw StateError.unavailable}
            return DecisionUpdate(row:updated,lifetime:try LifetimeRow.fetchOne(db,key:row.id),history:try HistoryRow.fetchOne(db,sql:"SELECT * FROM history ORDER BY id DESC LIMIT 1"))
        }
    }
    struct SessionPreparation {
        let catalog:Catalog
        let snapshot:[String]
        let queueIDs:[String]
        let skipped:[String]
        let reviewed:Set<String>
        let reviewing:Bool
    }

    /// Build and persist the queue on the database executor in one transaction.
    /// The caller captures the visible membership; refreshes can invalidate it
    /// but cannot add unrelated files to the newly opened sorting session.
    func prepareSession(_ catalog:Catalog,visible:[Media],eligibility:Eligibility,scope:Scope,
                        syncFavorites:Bool,order:AssetOrder,shuffle:Bool,seed:UInt64)async throws->SessionPreparation{
        try await queue.write{db in
            let visibleIDs=Set(visible.map(\.id))
            let accessible=try AssetRow.fetchAll(db,sql:"SELECT * FROM assets WHERE present=1")
            let current=MediaRules.eligible(accessible.filter{visibleIDs.contains($0.id)}.map{$0.media(sync:syncFavorites)},eligibility,scope)
            let map=Dictionary(uniqueKeysWithValues:current.map{($0.id,$0)})
            let stored=try QueueRow.fetchAll(db,sql:"SELECT * FROM queue WHERE catalog=? ORDER BY position,assetId",arguments:[catalog.id])
            let frozen=catalog.titleKey=="top" || shuffle
            let members=Set(catalog.assets.map(\.id))
            let hasRemaining=stored.contains{row in map[row.assetId]?.decision == .unsorted && (frozen || members.contains(row.assetId))}
            let selected=catalog.assets.compactMap{map[$0.id]}
            let eligible=MediaRules.ordered(selected.filter{$0.decision == .unsorted},shuffle ? .random:order,seed:seed).map(\.id)
            var seen=Set<String>()
            let candidates:[String]
            if frozen && hasRemaining{candidates=stored.map(\.assetId)}
            else if frozen{candidates=eligible}
            else{candidates=stored.filter{!$0.skipped}.map(\.assetId)+eligible}
            let snapshot=candidates.filter{map[$0] != nil && (frozen || members.contains($0)) && seen.insert($0).inserted}
            let skipped=frozen && !hasRemaining ? []:stored.filter{$0.skipped && map[$0.assetId] != nil && (frozen || members.contains($0.assetId))}.map(\.assetId)
            if frozen && !hasRemaining{try db.execute(sql:"DELETE FROM queue WHERE catalog=?",arguments:[catalog.id])}
            let skipSet=Set(skipped)
            for (position,id) in snapshot.enumerated() where !skipSet.contains(id){
                try QueueRow(catalog:catalog.id,assetId:id,position:Int64(position),skipped:false).save(db)
            }
            let reviewing:Bool
            if hasRemaining{reviewing=try Bool.fetchOne(db,sql:"SELECT reviewing FROM queue_sessions WHERE catalog=?",arguments:[catalog.id]) ?? false}
            else{
                reviewing=false
                try db.execute(sql:"INSERT OR REPLACE INTO queue_sessions(catalog,reviewing) VALUES (?,0)",arguments:[catalog.id])
            }
            let active=Catalog(id:catalog.id,titleKey:catalog.titleKey,assets:frozen ? snapshot.compactMap{map[$0]}:selected,date:catalog.date,number:catalog.number)
            return SessionPreparation(catalog:active,snapshot:snapshot,queueIDs:MediaRules.queue(snapshot,skipped:skipped,current:map),
                                      skipped:skipped,reviewed:hasRemaining ? Set(stored.filter(\.reviewed).map(\.assetId)):[],reviewing:reviewing)
        }
    }

    /// Only award a completion when the same captured catalog has no present
    /// unsorted members in SQLite. Avoid blocking the last card on a full reload.
    func recordCatalogCompletion(_ id:String,members:Set<String>)async throws->Int?{
        try await queue.write{db in
            guard !members.isEmpty else{return nil}
            var anyPresent=false
            for member in members{
                if let row=try AssetRow.fetchOne(db,key:member),row.present{
                    anyPresent=true
                    if row.decision==Decision.unsorted.rawValue{return nil}
                }
            }
            guard anyPresent else{return nil}
            try db.execute(sql:"INSERT OR IGNORE INTO catalog_completions(id,completed) VALUES (?,?)",arguments:[id,Int64(Date().timeIntervalSince1970)])
            return try Int.fetchOne(db,sql:"SELECT COUNT(*) FROM catalog_completions") ?? 0
        }
    }

    /// One namespace per scope and requested batch size; switching back
    /// restores existing slots without updating decisions or the deletion queue.
    func ensureBatches(namespace:String,visible:[Media],size:Int)throws->[[String]]{
        guard size>0 else{throw StateError.invalidOperation}
        return try queue.write{db in
            let existing=try BatchRow.fetchAll(db,sql:"SELECT * FROM batches WHERE namespace=? ORDER BY batch,slot",arguments:[namespace])
            let grouped=Dictionary(grouping:existing,by:{$0.batch})
            let old=grouped.keys.sorted().compactMap{grouped[$0]?.sorted{$0.slot<$1.slot}.map(\.assetId)}
            // Do not trap on a corrupted or incompatible saved namespace.
            guard old.allSatisfy({$0.count<=size})else{throw StateError.invalidOperation}
            let next=MediaRules.extendBatches(old,MediaRules.ordered(visible,.oldest).map(\.id),size:size)
            let known=Set(old.flatMap{$0})
            for (batch,ids) in next.enumerated(){
                for (slot,id) in ids.enumerated() where !known.contains(id){
                    try BatchRow(namespace:namespace,assetId:id,batch:batch,slot:slot).save(db)
                }
            }
            return next
        }
    }

    func persistSizes(_ sizes:[ResolvedAssetSize]) async throws -> [ResolvedAssetSize] {
        try await queue.write { db in
            var accepted=[ResolvedAssetSize]()
            for size in sizes {
                try db.execute(sql:"UPDATE assets SET bytes=? WHERE id=? AND revised IS ? AND indexGeneration=? AND present=1 AND confirmedTrash=0",arguments:[size.bytes,size.id,size.revision,size.indexGeneration])
                if db.changesCount==1 {accepted.append(size)}
            }
            return accepted
        }
    }
    func assets() throws -> [AssetRow] {
        try queue.read { db in try AssetRow.fetchAll(db, sql: "SELECT * FROM assets WHERE present=1") }
    }
    func affectedAssets(_ ids:Set<String>)throws->[AssetRow]{
        try queue.read{db in try ids.compactMap{try AssetRow.fetchOne(db,key:$0)}}
    }
    func pending() throws -> [AssetRow] {
        try queue.read { db in try AssetRow.fetchAll(db, sql: "SELECT * FROM assets WHERE decision='pending' AND confirmedTrash=0 ORDER BY created DESC") }
    }
    func lifetime() throws -> [LifetimeRow] { try queue.read { try LifetimeRow.fetchAll($0) } }
    func history() throws -> [HistoryRow] { try queue.read { try HistoryRow.fetchAll($0, sql:"SELECT * FROM history ORDER BY id DESC") } }

    @discardableResult func reconcile(_ discovered: [AssetRow], completeAccessIDs: Set<String> = [],invalidateUnversioned:Set<String>=[]) throws -> Int {
        try queue.write { db in
            var changed=0
            for var incoming in discovered {
                let prior=try AssetRow.fetchOne(db,key:incoming.id)
                if let old=prior {
                    incoming.decision = old.confirmedTrash ? Decision.unsorted.rawValue : old.decision
                    incoming.localFavorite = old.localFavorite
                    incoming.trashPrior = old.confirmedTrash ? nil : old.trashPrior
                    let sameRevision=old.revised==incoming.revised && (incoming.revised != nil || !invalidateUnversioned.contains(incoming.id))
                    incoming.indexGeneration=old.indexGeneration+(sameRevision && old.present ? 0:1)
                    if sameRevision && incoming.bytes==nil{incoming.bytes=old.bytes}
                }
                if incoming != prior{try incoming.save(db);changed+=1}
            }
            let seen = Set(discovered.map(\.id))
            for id in completeAccessIDs.subtracting(seen) {
                try db.execute(sql: "UPDATE assets SET present=0 WHERE id=?", arguments: [id]);changed+=db.changesCount
            }
            return changed
        }
    }
    func trackedIDs()throws->Set<String>{try queue.read{db in Set(try String.fetchAll(db,sql:"SELECT id FROM assets WHERE present=1 OR decision='pending'"))}}
    @discardableResult func reconcileMissing(_ missing:Set<String>,hidden:Set<String>,fullAccess:Bool)throws->Int{
        try queue.write{db in
            var changed=0
            for id in missing{
                guard let old=try AssetRow.fetchOne(db,key:id) else{continue}
                if !fullAccess||hidden.contains(id){
                    if old.present{try db.execute(sql:"UPDATE assets SET present=0 WHERE id=?",arguments:[id]);changed+=1}
                }else if old.present||old.decision != Decision.unsorted.rawValue||old.trashPrior != nil{
                    try db.execute(sql:"UPDATE assets SET present=0, decision='unsorted',trashPrior=NULL WHERE id=?",arguments:[id])
                    try db.execute(sql:"UPDATE history SET invalidated=1 WHERE assetId=? AND undone=0",arguments:[id])
                    try db.execute(sql:"DELETE FROM queue WHERE assetId=?",arguments:[id]);changed+=1
                }
            }
            return changed
        }
    }

    func commit(_ id: String, action: SortAction, catalog: String? = nil, favoriteCounts: Bool = false,
                nativeVerified: Bool = false, newNativeFavorite: Bool? = nil, nativeOperationID: String? = nil, undoData: String? = nil, skippedInReview:Bool=false) throws {
        try queue.write{db in try commitInDB(db,id,action:action,catalog:catalog,favoriteCounts:favoriteCounts,nativeVerified:nativeVerified,newNativeFavorite:newNativeFavorite,nativeOperationID:nativeOperationID,undoData:undoData,skippedInReview:skippedInReview)}
    }
    private func commitInDB(_ db:Database,_ id:String,action:SortAction,catalog:String?=nil,favoriteCounts:Bool=false,nativeVerified:Bool=false,newNativeFavorite:Bool?=nil,nativeOperationID:String?=nil,undoData:String?=nil,skippedInReview:Bool=false)throws{
            guard var row = try AssetRow.fetchOne(db, key: id), row.present, !row.confirmedTrash else { throw StateError.unavailable }
            if action == .none { return }
            if (action == .album || newNativeFavorite != nil) && !nativeVerified { throw StateError.nativeConfirmationRequired }
            let oldSkip:QueueRow?
            if let catalog{oldSkip=try QueueRow.fetchOne(db,sql:"SELECT * FROM queue WHERE catalog=? AND assetId=? AND skipped=1",arguments:[catalog,id])}else{oldSkip=nil}
            var nativeOperation:OperationRow?
            if nativeVerified {
                guard let nativeOperationID, let operation=try OperationRow.fetchOne(db,key:nativeOperationID),
                    operation.assetId==id,operation.state=="prepared" else{throw StateError.invalidOperation}
                guard (action == .album && operation.kind=="album") || (action == .favorite && operation.kind=="favorite" && operation.expected==newNativeFavorite.map({String($0)})) else{throw StateError.invalidOperation}
                nativeOperation=operation
            }
            let history = HistoryRow(assetId: id, action: action.rawValue, oldDecision: row.decision,
                    oldFavorite: row.localFavorite, oldNativeFavorite: nativeOperation.flatMap{ $0.kind=="favorite" ? Bool($0.prior):nil } ?? row.nativeFavorite,
                    oldTrashPrior: row.trashPrior, catalog: catalog, oldSkipPosition: oldSkip?.position,oldSkipReviewed:oldSkip?.reviewed ?? false,
                    native: nativeVerified, nativeOperationID:nativeOperationID, eventTime: Int64(Date().timeIntervalSince1970))
            try history.insert(db)
            switch action {
            case .none: return
            case .keep: row.decision = Decision.kept.rawValue; row.trashPrior = nil
            case .album: row.decision = Decision.album.rawValue; row.trashPrior = nil
            case .trash:
                if row.decision != Decision.pending.rawValue { row.trashPrior = row.decision }
                row.decision = Decision.pending.rawValue
            case .favorite:
                if let newNativeFavorite { row.nativeFavorite = newNativeFavorite } else { row.localFavorite.toggle() }
                if favoriteCounts && row.decision == Decision.unsorted.rawValue { row.decision = Decision.kept.rawValue }
            case .skip:
                guard let catalog, row.decision == Decision.unsorted.rawValue else { throw StateError.invalidOperation }
                let position = (try Int64.fetchOne(db, sql:"SELECT MAX(position) FROM queue WHERE catalog=?", arguments:[catalog]) ?? 0) + 1
                try QueueRow(catalog: catalog, assetId: id, position: position, skipped: true,reviewed:skippedInReview).save(db)
            }
            try row.save(db)
            if row.decision != Decision.unsorted.rawValue && action != .skip {
                var old = try LifetimeRow.fetchOne(db, key: id) ?? LifetimeRow(assetId: id, kind: row.kind)
                old.sorted = true
                old.albumAssigned = old.albumAssigned || action == .album
                try old.save(db)
            }
            if var nativeOperation {
                nativeOperation.state="confirmed"
                try nativeOperation.save(db)
                if let undoData{try db.execute(sql:"UPDATE operations SET prior=? WHERE id=?",arguments:[undoData,nativeOperation.id])}
            }
    }
    func commitAnalysis(trash:Set<String>,keep:Set<String>,revisions:[String:Int64?],protectedGroups:[Set<String>]=[])throws{
        try queue.write{db in
            guard trash.isDisjoint(with:keep)else{throw StateError.invalidOperation}
            for id in trash.union(keep){
                guard let expected=revisions[id],let row=try AssetRow.fetchOne(db,key:id),row.present,!row.confirmedTrash,row.revised==expected,row.decision != Decision.pending.rawValue else{throw StateError.staleHistory}
                if keep.contains(id)&&row.decision != Decision.unsorted.rawValue{throw StateError.staleHistory}
            }
            for group in protectedGroups where !group.isDisjoint(with:trash){
                var survives=false
                for id in group.subtracting(trash){
                    if let expected=revisions[id],let row=try AssetRow.fetchOne(db,key:id),row.present,!row.confirmedTrash,row.decision != Decision.pending.rawValue,row.revised==expected{survives=true;break}
                }
                guard survives else{throw StateError.staleHistory}
            }
            for id in keep{try commitInDB(db,id,action:.keep)}
            for id in trash{try commitInDB(db,id,action:.trash)}
        }
    }
    func cancelMark(_ id: String) throws {
        try queue.write { db in
            guard var row = try AssetRow.fetchOne(db, key:id), row.decision == Decision.pending.rawValue, !row.confirmedTrash else { return }
            row.decision = row.trashPrior ?? Decision.unsorted.rawValue
            row.trashPrior = nil
            try row.save(db)
            try db.execute(sql:"UPDATE history SET invalidated=1 WHERE id=(SELECT id FROM history WHERE assetId=? AND action='trash' AND undone=0 AND invalidated=0 ORDER BY id DESC LIMIT 1)",arguments:[id])
        }
    }

    // Queue return is not Undo: a previously sorted item becomes unsorted.
    @discardableResult func returnQueued(_ ids:Set<String>,revisions:[String:Int64?]?=nil,presence:[String:Bool]?=nil,generations:[String:Int64]?=nil) throws -> Int {
        try queue.write { db in
            if let revisions{
                for id in ids{
                    guard let expected=revisions[id],let row=try AssetRow.fetchOne(db,key:id),row.revised==expected,row.decision==Decision.pending.rawValue,!row.confirmedTrash,presence==nil || presence?[id]==row.present,generations==nil || generations?[id]==row.indexGeneration else{throw StateError.staleHistory}
                }
            }
            var count=0
            for id in ids {
                try db.execute(sql:"UPDATE assets SET decision='unsorted',trashPrior=NULL WHERE id=? AND decision='pending' AND confirmedTrash=0",arguments:[id])
                if db.changesCount>0{
                    count+=1
                    try db.execute(sql:"UPDATE history SET invalidated=1 WHERE assetId=? AND undone=0",arguments:[id])
                    try db.execute(sql:"DELETE FROM queue WHERE assetId=?",arguments:[id])
                }
            }
            return count
        }
    }

    func prepare(_ operation: OperationRow) throws { try prepareAll([operation]) }
    func prepareAll(_ operations:[OperationRow])throws{try queue.write{db in for op in operations{try op.insert(db)}}}
    func prepareTrashGroup(_ operations:[OperationRow],targets:[AssetRow])throws{
        try queue.write{db in
            let ids=Set(targets.map(\.id))
            guard ids.count==targets.count,operations.count==targets.count,
                  Set(operations.map(\.assetId))==ids,operations.allSatisfy({$0.kind=="trash"}) else{throw StateError.invalidOperation}
            for target in targets{
                guard let row=try AssetRow.fetchOne(db,key:target.id),row.present,!row.confirmedTrash,
                      row.decision==Decision.pending.rawValue,row.revised==target.revised,
                      row.indexGeneration==target.indexGeneration else{throw StateError.staleHistory}
            }
            for operation in operations{try operation.insert(db)}
        }
    }
    func failPrepared(_ ids:[String])throws{try queue.write{db in for id in ids{try db.execute(sql:"UPDATE operations SET state='failed' WHERE id=? AND state='prepared'",arguments:[id])}}}
    func interruptUnconfirmed()throws->Int{try queue.write{db in try db.execute(sql:"UPDATE operations SET state='interrupted' WHERE state='prepared'");return db.changesCount}}

    // Only call after a successful PhotoKit change transaction for the matching prepared operation.
    func recordNativeTrash(operationID:String,assetID:String)throws{try recordNativeTrashGroup([assetID:operationID])}
    func recordNativeTrashGroup(_ operations:[String:String])throws{
        try queue.write{db in
          for (assetID,operationID) in operations{
            guard var op = try OperationRow.fetchOne(db, key: operationID),
                  op.assetId == assetID, op.state == "prepared", op.kind == "trash",
                  var row = try AssetRow.fetchOne(db, key: assetID), row.decision == Decision.pending.rawValue else {
                throw StateError.invalidOperation
            }
            var old = try LifetimeRow.fetchOne(db, key: assetID) ?? LifetimeRow(assetId:assetID,kind:row.kind)
            old.sorted = true
            if !old.trashed || old.trashBytes == nil { old.trashBytes = row.bytes }
            old.trashed = true
            try old.save(db)
            row.present = false; row.confirmedTrash = true; row.decision = Decision.unsorted.rawValue; row.trashPrior = nil
            try row.save(db)
            op.state = "confirmed"
            try op.save(db)
            try db.execute(sql:"UPDATE history SET invalidated=1 WHERE assetId=? AND undone=0",arguments:[assetID])
            try db.execute(sql:"DELETE FROM queue WHERE assetId=?",arguments:[assetID])
          }
        }
    }

    func undoLocal(_ historyID:Int64)throws{
        try queue.write{db in _=try self.undoLocalInDB(db,historyID)}
    }
    func undoAccepted(_ historyID:Int64)async throws->DecisionUpdate{
        try await queue.write{db in try self.undoLocalInDB(db,historyID)}
    }
    private func undoLocalInDB(_ db:Database,_ historyID:Int64)throws->DecisionUpdate{
            guard var h = try HistoryRow.fetchOne(db, sql: "SELECT * FROM history WHERE undone=0 AND invalidated=0 ORDER BY id DESC LIMIT 1"),
                  h.id == historyID, !h.native else { throw StateError.staleHistory }
            guard var current = try AssetRow.fetchOne(db, key: h.assetId), current.present, !current.confirmedTrash else { throw StateError.unavailable }
            switch SortAction(rawValue:h.action){
            case .keep: guard current.decision==Decision.kept.rawValue else{throw StateError.staleHistory}
            case .trash: guard current.decision==Decision.pending.rawValue else{throw StateError.staleHistory}
            case .favorite: guard current.localFavorite != h.oldFavorite else{throw StateError.staleHistory}
            case .skip: guard current.decision==Decision.unsorted.rawValue else{throw StateError.staleHistory}
            default: throw StateError.invalidOperation
            }
            if h.action == SortAction.skip.rawValue {
                guard let catalog = h.catalog else { throw StateError.invalidOperation }
                try db.execute(sql:"DELETE FROM queue WHERE catalog=? AND assetId=?",arguments:[catalog,current.id])
                if let position = h.oldSkipPosition { try QueueRow(catalog:catalog,assetId:current.id,position:position,skipped:true,reviewed:h.oldSkipReviewed).save(db) }
            } else {
                current.decision=h.oldDecision; current.localFavorite=h.oldFavorite; current.trashPrior=h.oldTrashPrior
                try current.save(db)
            }
            h.undone = true
            try h.save(db)
            return DecisionUpdate(row:current,lifetime:try LifetimeRow.fetchOne(db,key:current.id),history:h)
    }
    func finishNativeUndo(_ historyID:Int64,verifiedFavorite:Bool?=nil,verifiedAlbum:Bool=false,undoOperationID:String?=nil)throws{
        try queue.write{db in
            guard var h=try HistoryRow.fetchOne(db,sql:"SELECT * FROM history WHERE undone=0 AND invalidated=0 ORDER BY id DESC LIMIT 1"),
                  h.id==historyID,h.native,let operationID=h.nativeOperationID,
                  let operation=try OperationRow.fetchOne(db,key:operationID),operation.state=="confirmed",
                  var current=try AssetRow.fetchOne(db,key:h.assetId),current.present,!current.confirmedTrash else{throw StateError.staleHistory}
            if h.action==SortAction.favorite.rawValue{guard verifiedFavorite==h.oldNativeFavorite else{throw StateError.nativeConfirmationRequired}}
            else if h.action==SortAction.album.rawValue{guard verifiedAlbum else{throw StateError.nativeConfirmationRequired}}
            else{throw StateError.invalidOperation}
            current.decision=h.oldDecision;current.nativeFavorite=verifiedFavorite ?? current.nativeFavorite
            current.localFavorite=h.oldFavorite;current.trashPrior=h.oldTrashPrior
            try current.save(db);h.undone=true;try h.save(db)
            if let undoOperationID{
                guard var op=try OperationRow.fetchOne(db,key:undoOperationID),op.assetId==h.assetId,op.state=="prepared" else{throw StateError.invalidOperation}
                op.state="confirmed";try op.save(db)
            }
        }
    }
    @discardableResult func resetSorting(_ ids: Set<String>,onlySorted:Bool=false,revisions:[String:Int64?]?=nil,generations:[String:Int64]?=nil) throws -> Int {
        try queue.write { db in
            if let revisions{
                for id in ids{
                    guard let expected=revisions[id],let row=try AssetRow.fetchOne(db,key:id),row.revised==expected,row.present,!row.confirmedTrash,(!onlySorted || row.decision != Decision.unsorted.rawValue),generations==nil || generations?[id]==row.indexGeneration else{throw StateError.staleHistory}
                }
            }
            var count=0
            for id in ids {
                try db.execute(sql:"UPDATE assets SET decision='unsorted',trashPrior=NULL WHERE id=? AND present=1 AND confirmedTrash=0"+(onlySorted ? " AND decision!='unsorted'":""),arguments:[id])
                if db.changesCount>0{count+=1;try db.execute(sql:"UPDATE history SET invalidated=1 WHERE assetId=? AND undone=0",arguments:[id]);try db.execute(sql:"DELETE FROM queue WHERE assetId=?",arguments:[id])}
            }
            return count
        }
    }
}
