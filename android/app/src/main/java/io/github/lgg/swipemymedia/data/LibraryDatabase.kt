package io.github.lgg.swipemymedia.data

import android.content.Context
import androidx.room.*
import kotlinx.coroutines.flow.Flow
import io.github.lgg.swipemymedia.core.*

@Entity(tableName = "assets", indices = [Index("source"), Index("decision"), Index("created"), Index("bytes"), Index("present")])
data class AssetRow(
    @PrimaryKey val id: String,
    val uri: String,
    val source: String,
    val name: String,
    val mime: String,
    val kind: String,
    val created: Long?,
    val added: Long?,
    val bytes: Long?,
    val revised: Long?,
    val present: Boolean = true,
    val decision: String = Decision.UNSORTED.name,
    val localFavorite: Boolean = false,
    val nativeFavorite: Boolean = false,
    val confirmedTrash: Boolean = false,
    val trashPrior: String? = null,
    @ColumnInfo(defaultValue="'LEGACY'") val dateSource:String = DateSource.LEGACY.name
) {
    fun media(sync: Boolean) = Media(id, created, bytes, Kind.valueOf(kind), Decision.valueOf(decision), if (sync) nativeFavorite else localFavorite)
}
@Entity(tableName = "history", indices = [Index("assetId"), Index("undone")])
data class HistoryRow(
    @PrimaryKey(autoGenerate = true) val seq: Long = 0,
    val assetId: String,
    val action: String,
    val oldDecision: String,
    val oldFavorite: Boolean,
    val oldNativeFavorite: Boolean,
    val oldSource: String,
    val oldTrashPrior: String?,
    val catalog: String?,
    val oldSkipPosition: Long?,
    val oldSkipReviewed: Boolean = false,
    val eventTime: Long = System.currentTimeMillis(),
    val undone: Boolean = false,
    val invalidated:Boolean = false,
    val native: Boolean = false,
    val nativeOperationId: String? = null
)
@Entity(tableName = "lifetime", indices = [Index("sorted"), Index("trashed")])
data class LifetimeRow(
    @PrimaryKey val assetId: String,
    val kind: String,
    val sorted: Boolean = false,
    val trashed: Boolean = false,
    val trashBytes: Long? = null,
    val albumAssigned: Boolean = false
)
@Entity(tableName = "queue", primaryKeys = ["catalog", "assetId"], indices = [Index(value=["catalog","position"])])
data class QueueRow(val catalog: String, val assetId: String, val position: Long, val skipped: Boolean, val reviewed:Boolean=false)
@Entity(tableName="queue_sessions")
data class QueueSessionRow(@PrimaryKey val catalog:String,val reviewing:Boolean=false)
@Entity(tableName = "batches", primaryKeys = ["namespace","assetId"], indices = [Index(value=["namespace","batch","slot"])])
data class BatchRow(val namespace: String, val assetId: String, val batch: Int, val slot: Int)
@Entity(tableName = "operations", indices=[Index("assetId"), Index("state")])
data class OperationRow(
    @PrimaryKey val id: String,
    val assetId: String,
    val kind: String,
    val expected: String,
    val prior: String,
    val state: String = "prepared",
    val created: Long = System.currentTimeMillis(),
    val groupId:String = id,
    val catalog:String? = null,
    val favoriteCounts:Boolean = false,
    val undoSeq:Long? = null
)
@Entity(tableName="analysis_cache")
data class AnalysisCacheRow(@PrimaryKey val assetId:String,val revision:Long,val digest:String?=null,val verifiedBytes:Long?=null,val perceptual:Long?=null)
@Entity(tableName = "albums")
data class AlbumRow(@PrimaryKey val id: String, val pinned: Boolean = false, val used: Long = 0)
@Entity(tableName = "accomplishments")
data class MilestoneRow(@PrimaryKey val id: String, val earned: Long)
@Entity(tableName = "catalog_completions")
data class CatalogCompletionRow(@PrimaryKey val id: String, val completed: Long)

@Dao
interface LibraryDao {
    @Query("SELECT * FROM assets WHERE present = 1")
    fun observeAssets(): Flow<List<AssetRow>>
    @Query("SELECT * FROM assets WHERE present = 1")
    suspend fun presentAssets(): List<AssetRow>
    @Query("SELECT * FROM assets WHERE id = :id")
    suspend fun asset(id: String): AssetRow?
    @Query("SELECT * FROM assets WHERE id IN (:ids)") suspend fun assets(ids:List<String>):List<AssetRow>
    @Query("SELECT * FROM assets WHERE present=1 OR decision='PENDING'") suspend fun trackedAssets():List<AssetRow>
    @Upsert suspend fun upsertAssets(rows:List<AssetRow>)
    @Query("SELECT * FROM assets WHERE decision = 'PENDING' AND confirmedTrash = 0 ORDER BY created DESC")
    fun observePending(): Flow<List<AssetRow>>
    @Query("SELECT * FROM assets WHERE decision = 'PENDING' AND confirmedTrash = 0")
    suspend fun allPending(): List<AssetRow>
    @Query("SELECT * FROM assets WHERE source = :source AND present = 1")
    suspend fun sourceAssets(source: String): List<AssetRow>
    @Upsert suspend fun upsertAsset(row: AssetRow)
    @Query("UPDATE assets SET present = 0 WHERE id IN (:ids)")
    suspend fun markUnavailable(ids: List<String>)
    @Insert suspend fun history(row: HistoryRow): Long
    @Query("SELECT * FROM history WHERE undone = 0 AND invalidated=0 ORDER BY seq DESC LIMIT 1")
    suspend fun latestHistory(): HistoryRow?
    @Query("SELECT * FROM history ORDER BY seq DESC")
    fun observeHistory(): Flow<List<HistoryRow>>
    @Query("UPDATE history SET undone = 1 WHERE seq = :seq")
    suspend fun markUndone(seq: Long)
    @Query("UPDATE history SET invalidated=1 WHERE assetId=:id AND undone=0") suspend fun invalidateHistory(id:String)
    @Query("UPDATE history SET invalidated=1 WHERE seq=(SELECT seq FROM history WHERE assetId=:id AND undone=0 AND invalidated=0 AND action='TRASH' ORDER BY seq DESC LIMIT 1)") suspend fun invalidateLastMark(id:String)
    @Query("DELETE FROM queue WHERE assetId=:id") suspend fun clearAssetQueues(id:String)
    @Upsert suspend fun upsertLifetime(row: LifetimeRow)
    @Query("SELECT * FROM lifetime WHERE assetId = :id") suspend fun lifetime(id: String): LifetimeRow?
    @Query("SELECT * FROM lifetime")
    fun observeLifetime(): Flow<List<LifetimeRow>>
    @Query("SELECT * FROM queue WHERE catalog = :catalog ORDER BY position")
    suspend fun queue(catalog: String): List<QueueRow>
    @Query("SELECT * FROM queue WHERE catalog LIKE '%/top/%' ORDER BY catalog,position")
    fun observeTopQueues(): Flow<List<QueueRow>>
    @Query("DELETE FROM queue WHERE catalog = :catalog AND assetId = :id")
    suspend fun removeQueueEntry(catalog: String,id: String)
    @Upsert suspend fun upsertQueue(row: QueueRow)
    @Upsert suspend fun upsertQueues(rows:List<QueueRow>)
    @Query("SELECT * FROM queue_sessions WHERE catalog = :catalog") suspend fun session(catalog:String):QueueSessionRow?
    @Upsert suspend fun upsertSession(row:QueueSessionRow)
    @Query("UPDATE queue SET reviewed=0 WHERE catalog=:catalog") suspend fun resetReview(catalog:String)
    @Query("DELETE FROM queue WHERE catalog = :catalog")
    suspend fun clearQueue(catalog: String)
    @Query("SELECT * FROM batches WHERE namespace = :namespace ORDER BY batch,slot")
    suspend fun batches(namespace: String): List<BatchRow>
    @Upsert suspend fun upsertBatches(rows: List<BatchRow>)
    @Upsert suspend fun operation(row: OperationRow)
    @Query("SELECT * FROM operations WHERE state IN ('prepared','accepted') ORDER BY created,id")
    suspend fun unfinishedOperations(): List<OperationRow>
    @Upsert suspend fun operations(rows:List<OperationRow>)
    @Query("SELECT * FROM history WHERE seq=:seq") suspend fun historyEntry(seq:Long):HistoryRow?
    @Query("SELECT * FROM operations WHERE id = :id")
    suspend fun getOperation(id: String): OperationRow?
    @Query("SELECT * FROM analysis_cache WHERE assetId=:id AND revision=:revision") suspend fun analysis(id:String,revision:Long):AnalysisCacheRow?
    @Upsert suspend fun upsertAnalysis(row:AnalysisCacheRow)
    @Query("SELECT * FROM albums") fun observeAlbums(): Flow<List<AlbumRow>>
    @Query("SELECT * FROM albums WHERE id = :id") suspend fun album(id: String): AlbumRow?
    @Upsert suspend fun upsertAlbum(row: AlbumRow)
    @Query("SELECT * FROM accomplishments") fun observeMilestones(): Flow<List<MilestoneRow>>
    @Insert(onConflict=OnConflictStrategy.IGNORE) suspend fun addMilestone(row: MilestoneRow)
    @Query("SELECT * FROM catalog_completions") fun observeCatalogCompletions(): Flow<List<CatalogCompletionRow>>
    @Insert(onConflict=OnConflictStrategy.IGNORE) suspend fun completeCatalog(row: CatalogCompletionRow)
}
@Database(entities=[AssetRow::class, HistoryRow::class, LifetimeRow::class, QueueRow::class, BatchRow::class,
    OperationRow::class, AlbumRow::class, MilestoneRow::class, CatalogCompletionRow::class,QueueSessionRow::class,AnalysisCacheRow::class], version=2, exportSchema=true)
abstract class LibraryDatabase : RoomDatabase() {
    abstract fun library(): LibraryDao
    companion object {
        val MIGRATION_1_2=object:androidx.room.migration.Migration(1,2){
            override fun migrate(db:androidx.sqlite.db.SupportSQLiteDatabase){
                db.execSQL("ALTER TABLE assets ADD COLUMN dateSource TEXT NOT NULL DEFAULT 'LEGACY'")
            }
        }
        @Volatile private var instance: LibraryDatabase? = null
        fun get(context: Context): LibraryDatabase = instance ?: synchronized(this) {
            instance ?: Room.databaseBuilder(context.applicationContext, LibraryDatabase::class.java, "media-state.sqlite")
                .addMigrations(MIGRATION_1_2).build().also { instance = it }
        }
    }
}

class LibraryState(private val db: LibraryDatabase) {
    val dao = db.library()
    suspend fun reconcile(discovered: List<AssetRow>, confirmedActiveIds: Set<String> = emptySet()):Int = db.withTransaction {
        val existing=discovered.map{it.id}.chunked(400).flatMap{dao.assets(it)}.associateBy{it.id}
        val changed=discovered.mapNotNull { incoming ->
            val old=existing[incoming.id]
            val row=if(old==null) incoming else incoming.copy(
                decision=if(old.confirmedTrash)Decision.UNSORTED.name else old.decision,
                localFavorite=old.localFavorite, confirmedTrash=false,
                trashPrior=if(old.confirmedTrash)null else old.trashPrior)
            row.takeUnless{it==old}
        }
        if(changed.isNotEmpty())dao.upsertAssets(changed)
        val seen=discovered.mapTo(HashSet()){it.id}
        confirmedActiveIds.filterNot{it in seen}.chunked(400).forEach{if(it.isNotEmpty())dao.markUnavailable(it)}
        changed.size
    }
    suspend fun reconcileMissing(id:String,exists:Boolean,trashed:Boolean,path:String?,hidden:Boolean,completeAccess:Boolean)=db.withTransaction{
        val old=dao.asset(id)?:return@withTransaction false
        val row=when{
            !completeAccess -> old.copy(present=false)
            trashed -> old.copy(present=false,decision=Decision.UNSORTED.name,trashPrior=null,confirmedTrash=true)
            !exists -> old.copy(present=false,decision=Decision.UNSORTED.name,trashPrior=null)
            hidden -> old.copy(present=false)
            path!=null -> old.copy(source=path,present=true)
            else -> old.copy(present=false)
        }
        if(row!=old)dao.upsertAsset(row)
        if(row!=old&&completeAccess&&(trashed||!exists)){dao.invalidateHistory(id);dao.clearAssetQueues(id)}
        row!=old
    }
    suspend fun commit(id: String, action: Action, catalog: String? = null, favoriteCounts: Boolean = false,
                       nativeVerified: Boolean = false, newNativeFavorite: Boolean? = null, newSource: String? = null, nativeOperationId: String? = null, skippedInReview:Boolean=false) =
        db.withTransaction {
            val row = requireNotNull(dao.asset(id))
            require(row.present && !row.confirmedTrash)
            if (action == Action.NONE) return@withTransaction
            require(action != Action.ALBUM || (nativeVerified && newSource != null))
            require(newNativeFavorite == null || nativeVerified)
            val nativeOp=if(nativeVerified)requireNotNull(dao.getOperation(requireNotNull(nativeOperationId))).also{
                require(it.assetId==id&&it.state in setOf("prepared","accepted"))
                require((action==Action.ALBUM&&it.kind=="move"&&it.expected==newSource)||(action==Action.FAVORITE&&it.kind=="favorite"&&it.expected==newNativeFavorite.toString()))
            }else null
            val rows = if (catalog != null) dao.queue(catalog) else emptyList()
            val oldSkipRow=rows.firstOrNull{it.assetId==id&&it.skipped}
            val oldSkip=oldSkipRow?.position
            dao.history(HistoryRow(assetId=id, action=action.name, oldDecision=row.decision,
                oldFavorite=row.localFavorite, oldNativeFavorite=nativeOp?.takeIf{it.kind=="favorite"}?.prior?.toBooleanStrictOrNull() ?: row.nativeFavorite, oldSource=nativeOp?.takeIf{it.kind=="move"}?.prior ?: row.source,
                oldTrashPrior=row.trashPrior, catalog=catalog, oldSkipPosition=oldSkip,oldSkipReviewed=oldSkipRow?.reviewed?:false, native=nativeVerified, nativeOperationId=nativeOperationId))
            val next = when (action) {
                Action.KEEP -> row.copy(decision=Decision.KEPT.name, trashPrior=null)
                Action.ALBUM -> row.copy(decision=Decision.ALBUM.name, source=requireNotNull(newSource), trashPrior=null)
                Action.TRASH -> row.copy(decision=Decision.PENDING.name, trashPrior=if(row.decision==Decision.PENDING.name) row.trashPrior else row.decision)
                Action.FAVORITE -> row.copy(localFavorite=if(newNativeFavorite==null) !row.localFavorite else row.localFavorite,
                    nativeFavorite=newNativeFavorite ?: row.nativeFavorite,
                    decision=if(favoriteCounts && row.decision==Decision.UNSORTED.name) Decision.KEPT.name else row.decision)
                Action.SKIP -> {
                    requireNotNull(catalog)
                    require(row.decision == Decision.UNSORTED.name)
                    dao.upsertQueue(QueueRow(catalog,id,(rows.maxOfOrNull { it.position } ?: 0L)+1,true,skippedInReview))
                    row
                }
                Action.NONE -> row
            }
            dao.upsertAsset(next)
            if (next.decision != Decision.UNSORTED.name && action != Action.SKIP) {
                val previous = dao.lifetime(id) ?: LifetimeRow(id,row.kind)
                dao.upsertLifetime(previous.copy(sorted=true,albumAssigned=previous.albumAssigned || action==Action.ALBUM))
            }
            nativeOp?.let{dao.operation(it.copy(state="confirmed"))}
        }

    suspend fun commitAnalysis(trash:Set<String>,keep:Set<String>,revisions:Map<String,Long?>,protectedGroups:List<Set<String>> = emptyList())=db.withTransaction{
        require(trash.intersect(keep).isEmpty())
        val ids=trash+keep
        require(ids.all{revisions.containsKey(it)})
        for(id in ids){
            val row=requireNotNull(dao.asset(id))
            require(row.present&&!row.confirmedTrash&&row.revised==revisions[id])
            require(row.decision!=Decision.PENDING.name)
            if(id in keep)require(row.decision==Decision.UNSORTED.name)
        }
        // Recheck the surviving copy in the same transaction as the queue mutation.
        for(group in protectedGroups.filter{it.any{member->member in trash}}){
            require((group-trash).any{id->dao.asset(id)?.let{row->row.present&&!row.confirmedTrash&&row.decision!=Decision.PENDING.name&&revisions.containsKey(id)&&row.revised==revisions[id]}==true})
        }
        for(id in keep)commit(id,Action.KEEP)
        for(id in trash)commit(id,Action.TRASH)
    }

    suspend fun cancelMark(id: String) = db.withTransaction {
        val row = dao.asset(id) ?: return@withTransaction
        if (row.decision == Decision.PENDING.name && !row.confirmedTrash){
            dao.upsertAsset(row.copy(decision=row.trashPrior ?: Decision.UNSORTED.name,trashPrior=null));dao.invalidateLastMark(id)
        }
    }

    // Returning queued items is intentionally different from reversing a mark.
    suspend fun returnQueued(ids:Set<String>):Set<String> = db.withTransaction {
        val reset=mutableSetOf<String>()
        for(id in ids) {
            val row=dao.asset(id) ?: continue
            if(row.decision==Decision.PENDING.name&&!row.confirmedTrash){
                dao.upsertAsset(row.copy(decision=Decision.UNSORTED.name,trashPrior=null))
                dao.invalidateHistory(id)
                dao.clearAssetQueues(id)
                reset.add(id)
            }
        }
        reset
    }

    /** Must be called only after the native trash state is independently verified. */
    suspend fun recordNativeTrash(operationId: String, id: String) = db.withTransaction {
        val op = requireNotNull(dao.getOperation(operationId))
        require(op.assetId == id && op.kind == "trash" && op.state in setOf("prepared","accepted"))
        val row = requireNotNull(dao.asset(id))
        require(row.decision == Decision.PENDING.name)
        val old = dao.lifetime(id) ?: LifetimeRow(id,row.kind)
        dao.upsertLifetime(old.copy(sorted=true,trashed=true,trashBytes=if(old.trashed) old.trashBytes ?: row.bytes else row.bytes))
        dao.upsertAsset(row.copy(present=false,confirmedTrash=true,decision=Decision.UNSORTED.name,trashPrior=null))
        dao.operation(op.copy(state="confirmed"));dao.invalidateHistory(id);dao.clearAssetQueues(id)
    }

    suspend fun undoLocal(history: HistoryRow) = db.withTransaction {
        require(!history.undone && !history.invalidated && !history.native)
        val current = requireNotNull(dao.asset(history.assetId))
        require(current.present && !current.confirmedTrash)
        val latest = requireNotNull(dao.latestHistory())
        require(latest.seq == history.seq)
        when(Action.valueOf(history.action)){
            Action.KEEP -> require(current.decision==Decision.KEPT.name)
            Action.TRASH -> require(current.decision==Decision.PENDING.name)
            Action.FAVORITE -> require(current.localFavorite!=history.oldFavorite)
            Action.SKIP -> require(current.decision==Decision.UNSORTED.name)
            else -> error("Invalid local reversal")
        }
        if (history.action == Action.SKIP.name) {
            val catalog = requireNotNull(history.catalog)
            dao.removeQueueEntry(catalog,current.id)
            history.oldSkipPosition?.let { dao.upsertQueue(QueueRow(catalog,current.id,it,true,history.oldSkipReviewed)) }
        } else {
            dao.upsertAsset(current.copy(decision=history.oldDecision, localFavorite=history.oldFavorite,
                trashPrior=history.oldTrashPrior))
        }
        dao.markUndone(history.seq)
    }

    suspend fun finishNativeUndo(history: HistoryRow, verifiedSource: String? = null, verifiedFavorite: Boolean? = null, undoOperationId:String?=null) = db.withTransaction {
        require(history.native && !history.undone && !history.invalidated && dao.latestHistory()?.seq == history.seq)
        val current = requireNotNull(dao.asset(history.assetId))
        require(current.present && !current.confirmedTrash)
        when(history.action) {
            Action.ALBUM.name -> require(verifiedSource == history.oldSource)
            Action.FAVORITE.name -> require(verifiedFavorite == history.oldNativeFavorite)
            else -> error("Unsupported native reversal")
        }
        dao.upsertAsset(current.copy(decision=history.oldDecision, localFavorite=history.oldFavorite,
            nativeFavorite=verifiedFavorite ?: current.nativeFavorite,
            source=verifiedSource ?: current.source,trashPrior=history.oldTrashPrior))
        dao.markUndone(history.seq)
        if(undoOperationId!=null){
            val op=requireNotNull(dao.getOperation(undoOperationId))
            require(op.assetId==history.assetId&&op.undoSeq==history.seq&&op.state in setOf("prepared","accepted"))
            dao.operation(op.copy(state="confirmed"))
        }
    }

    suspend fun resetSorting(ids: Collection<String>,onlySorted:Boolean=false):Set<String> = db.withTransaction {
        val reset=mutableSetOf<String>()
        for (id in ids.distinct()) dao.asset(id)?.let { row ->
            if(row.present && !row.confirmedTrash && (!onlySorted||row.decision!=Decision.UNSORTED.name)){
                dao.upsertAsset(row.copy(decision=Decision.UNSORTED.name,trashPrior=null));dao.invalidateHistory(id);dao.clearAssetQueues(id);reset.add(id)
            }
        }
        reset
    }
}
