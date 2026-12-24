package io.github.lgg.swipemymedia

import android.app.Application
import android.app.PendingIntent
import android.database.ContentObserver as DbObserver
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import androidx.compose.runtime.*
import io.github.lgg.swipemymedia.core.*
import io.github.lgg.swipemymedia.data.*
import io.github.lgg.swipemymedia.platform.*
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import java.util.UUID

class AppController(application: Application) : AndroidViewModel(application) {
    val preferences=PreferenceStore(application)
    val completion=CompletionTracker(application)
    private val achievementStore=AchievementStore(application)
    var unlocked by mutableStateOf(achievementStore.unlocked);private set
    var achievementNotice by mutableStateOf(false);private set
    private var achievementTimeout:Job?=null
    private fun updateAchievements(){
        val earned=AchievementRules.earned(lifetime.count{it.sorted},lifetime.filter{it.trashed}.sumOf{it.trashBytes?:0},catalogCompletions.size,completion.cycles)
        try{
            val added=achievementStore.update(earned);unlocked=achievementStore.unlocked
            if(added.isNotEmpty()&&prefs.achievements&&prefs.achievementAnimation){achievementNotice=true;achievementTimeout?.cancel();achievementTimeout=viewModelScope.launch{delay(2200);achievementNotice=false}}
        }catch(_:Exception){problem=R.string.error_state}
    }
    val state=LibraryState(LibraryDatabase.get(application))
    val library=MediaStoreLibrary(application)
    var prefs by mutableStateOf(preferences.read()); private set
    var scope by mutableStateOf(Scope.ALL);private set
    fun selectScope(next:Scope){scope=next;viewModelScope.launch{updateBatches()}}
    var section by mutableStateOf(Section.HOME)
    var syncing by mutableStateOf(false); private set
    var scanComplete by mutableStateOf(false); private set
    var adequateAccess by mutableStateOf(false); private set
    fun setAccess(full:Boolean){adequateAccess=full}
    var indexed by mutableIntStateOf(0); private set
    var problem by mutableStateOf<Int?>(null)
    var sessionAudio by mutableStateOf(prefs.audio)
    var rows by mutableStateOf<List<AssetRow>>(emptyList()); private set
    var pending by mutableStateOf<List<AssetRow>>(emptyList()); private set
    var lifetime by mutableStateOf<List<LifetimeRow>>(emptyList()); private set
    var history by mutableStateOf<List<HistoryRow>>(emptyList()); private set
    var batches by mutableStateOf<List<List<String>>>(emptyList()); private set
    var activeCatalog by mutableStateOf<Catalog?>(null); private set
    var queueIDs by mutableStateOf<List<String>>(emptyList()); private set
    var skippedIDs by mutableStateOf<List<String>>(emptyList()); private set
    var passSkipped by mutableStateOf(false); private set
    var reviewedSkipped by mutableStateOf<Set<String>>(emptySet());private set
    var busy by mutableStateOf(false); private set
    var reviewSorted by mutableStateOf<Catalog?>(null)
    var catalogCompletions by mutableStateOf<List<CatalogCompletionRow>>(emptyList());private set
    var albumPrefs by mutableStateOf<List<AlbumRow>>(emptyList());private set
    var nativeAlbums by mutableStateOf<List<String>>(emptyList());private set
    var celebrate by mutableStateOf(false)
    var story by mutableStateOf(false)
    var stopStoryPrompt by mutableStateOf(false)
    var storyOffers by mutableIntStateOf(completion.offers)
    private var scan:Job?=null
    private var observer:DbObserver?=null
    private var refreshDelay:Job?=null
    private var nativeRequest:NativeRequest?=null
    val currentSource get()=Source(prefs.source,prefs.recursive,prefs.sourceVolume)
    val activeRows get()=rows.filter{currentSource.contains(it)}
    val media get()=MediaRules.eligible(activeRows.map{it.media(prefs.systemFavorites)},prefs.eligibility)
    val scopedMedia get()=MediaRules.eligible(media,prefs.eligibility,scope)
    val catalogs get()=Catalogs.ordered(Catalogs.build(namespace(),scopedMedia,prefs.mode,batches),prefs.catalogOrder)
    val current get():AssetRow? {
        val known=rows.associateBy{it.id}
        return queueIDs.firstNotNullOfOrNull{ id ->
            if((!passSkipped && id in skippedIDs)||(passSkipped&&id in reviewedSkipped)) null else known[id]?.takeIf{it.present && it.decision==Decision.UNSORTED.name}
        }
    }
    private fun namespace()="${prefs.sourceVolume}:${prefs.source}:${prefs.recursive}:${scope.name}:${prefs.batchSize}"
    init {
        viewModelScope.launch { state.dao.observeAssets().collect { rows=it; updateBatches() } }
        viewModelScope.launch { state.dao.observePending().collect { pending=it } }
        viewModelScope.launch { state.dao.observeLifetime().collect { lifetime=it;updateAchievements() } }
        viewModelScope.launch { state.dao.observeHistory().collect { history=it } }
        viewModelScope.launch { state.dao.observeCatalogCompletions().collect{catalogCompletions=it;updateAchievements()} }
        viewModelScope.launch { state.dao.observeAlbums().collect{albumPrefs=it} }
    }
    fun checkCompletion(credible:Boolean){
        val progress=MediaRules.progress(media,pending.size,scanComplete,credible&&adequateAccess)
        if(completion.check(prefs.sourceVolume+":"+prefs.source,progress,credible&&adequateAccess&&scanComplete) ){updateAchievements();if(prefs.congratulations){celebrate=true;if(prefs.stories){storyOffers=completion.recordOffer();if(storyOffers==2)stopStoryPrompt=true}}}
    }
    fun offerStory(){
        story=true;celebrate=false
    }
    fun settings(update:(Preferences)->Preferences) {
        try {
            val old=prefs
            val next=update(old); preferences.write(next); prefs=next
            if(old.audio!=next.audio) sessionAudio=next.audio
            if(old.notificationEnabled!=next.notificationEnabled||old.notificationThreshold!=next.notificationThreshold||old.notificationFrequencyDays!=next.notificationFrequencyDays||old.notificationMinute!=next.notificationMinute)ReminderSchedule.configure(getApplication(),next)
            if(old.source!=next.source || old.sourceVolume!=next.sourceVolume || old.recursive!=next.recursive){scan?.cancel();scan=null;refresh()}
            viewModelScope.launch { updateBatches() }
        } catch (_:Exception){problem=R.string.error_settings}
    }
    fun refresh() {
        if(scan?.isActive==true)return
        scan=viewModelScope.launch {
            syncing=true;scanComplete=false;indexed=0
            try {
                val source=currentSource
                val previous=state.dao.presentAssets().filter{source.contains(it)}.associateBy{it.id}
                val seen=HashSet<String>()
                library.enumerate(source){batch,count->
                    state.reconcile(batch)
                    seen.addAll(batch.map{it.id})
                    withContext(Dispatchers.Main){indexed=count}
                }
                for(id in previous.keys-seen){
                    val old=previous.getValue(id)
                    if(adequateAccess){
                        val observed=library.observeAsset(old)
                        when{
                            observed.trashed -> state.dao.upsertAsset(old.copy(present=false,decision=Decision.UNSORTED.name,trashPrior=null,confirmedTrash=true))
                            !observed.exists -> state.dao.upsertAsset(old.copy(present=false,decision=Decision.UNSORTED.name,trashPrior=null))
                            observed.path!=null -> state.dao.upsertAsset(old.copy(source=observed.path,present=true))
                            else -> state.dao.markUnavailable(listOf(id))
                        }
                    }else state.dao.markUnavailable(listOf(id))
                }
                scanComplete=true
            } catch(_:SecurityException){problem=R.string.error_access}
              catch(e:CancellationException){throw e}
              catch(_:Exception){problem=R.string.error_scan}
            finally{syncing=false}
        }
    }
    fun observe() {
        if(observer!=null)return
        observer=object:DbObserver(Handler(Looper.getMainLooper())){
            override fun onChange(selfChange:Boolean){
                refreshDelay?.cancel()
                refreshDelay=viewModelScope.launch{delay(650);refresh()}
            }
        }
        getApplication<Application>().contentResolver.registerContentObserver(MediaStore.Files.getContentUri("external"),true,observer!!)
    }
    override fun onCleared(){observer?.let{getApplication<Application>().contentResolver.unregisterContentObserver(it)};super.onCleared()}
    suspend fun updateBatches() {
        if(prefs.mode!=Mode.BATCH)return
        val namespace=namespace()
        val previous=state.dao.batches(namespace).groupBy{it.batch}.toSortedMap().values.map{batch->batch.sortedBy{it.slot}.map{it.assetId}}
        val next=MediaRules.extendBatches(previous,MediaRules.ordered(scopedMedia,Order.OLDEST).map{it.id},prefs.batchSize)
        val inserts=next.flatMapIndexed{batch,ids->ids.mapIndexed{slot,id->BatchRow(namespace,id,batch,slot)}}
        val known=previous.flatten().toHashSet()
        val additions=inserts.filter{it.assetId !in known}
        if(additions.isNotEmpty())state.dao.upsertBatches(additions)
        batches=next
    }
    fun start(catalog:Catalog,shuffle:Boolean=false) {
        viewModelScope.launch {
            try {
                val stored=state.dao.queue(catalog.id)
                val eligible=MediaRules.ordered(catalog.assets.filter{it.decision==Decision.UNSORTED},if(shuffle)Order.RANDOM else prefs.assetOrder,System.nanoTime()).map{it.id}
                val frozen=catalog.titleKey=="top" || shuffle
                val initial=stored.filterNot{it.skipped}.map{it.assetId}
                val current=rows.associate{it.id to it.media(prefs.systemFavorites)}
                val remaining=stored.any{current[it.assetId]?.decision==Decision.UNSORTED}
                val snapshot=if(frozen && remaining) stored.map{it.assetId} else if(frozen) eligible else (initial+eligible).distinct()
                if(!remaining && frozen)state.dao.clearQueue(catalog.id)
                val skip=if(!remaining && frozen)emptyList()else stored.filter{it.skipped}.map{it.assetId}
                snapshot.forEachIndexed{index,id->if(id !in skip)state.dao.upsertQueue(QueueRow(catalog.id,id,index.toLong(),false))}
                queueIDs=MediaRules.queue(snapshot,skip,current)
                skippedIDs=skip;reviewedSkipped=stored.filter{it.reviewed}.mapTo(HashSet()){it.assetId}
                passSkipped=remaining && state.dao.session(catalog.id)?.reviewing==true
                if(!remaining)state.dao.upsertSession(QueueSessionRow(catalog.id,false))
                activeCatalog=catalog
            } catch(_:Exception){problem=R.string.error_state}
        }
    }
    fun exit(){activeCatalog=null;queueIDs=emptyList();skippedIDs=emptyList();passSkipped=false;reviewedSkipped=emptySet()}
    fun reviewSkipped(){val id=activeCatalog?.id?:return;viewModelScope.launch{state.dao.resetReview(id);state.dao.upsertSession(QueueSessionRow(id,true));reviewedSkipped=emptySet();passSkipped=true}}
    private fun haptic(action:Action){
        if(!prefs.haptics)return
        val context=getApplication<Application>()
        if(android.provider.Settings.System.getInt(context.contentResolver,android.provider.Settings.System.HAPTIC_FEEDBACK_ENABLED,1)==0)return
        val vibrator=if(android.os.Build.VERSION.SDK_INT>=31)context.getSystemService(android.os.VibratorManager::class.java).defaultVibrator else context.getSystemService(android.os.Vibrator::class.java)
        if(vibrator.hasVibrator()){
            val duration=when(action){Action.KEEP->20L;Action.TRASH->45L;Action.ALBUM->28L;Action.SKIP->12L;Action.FAVORITE->32L;Action.NONE->0L}
            if(duration>0)vibrator.vibrate(android.os.VibrationEffect.createOneShot(duration,android.os.VibrationEffect.DEFAULT_AMPLITUDE))
        }
    }
    fun localAction(action:Action) {
        val row=current ?: return
        if(busy)return
        if(action==Action.ALBUM || (action==Action.FAVORITE && prefs.systemFavorites)) return
        viewModelScope.launch {
            busy=true
            try{
                state.commit(row.id,action,activeCatalog?.id,prefs.favoriteCounts,skippedInReview=passSkipped)
                haptic(action)
                if(action==Action.SKIP){
                    skippedIDs=MediaRules.skip(skippedIDs,row.id)
                    queueIDs=queueIDs.filterNot{it==row.id}+row.id
                    if(passSkipped)reviewedSkipped=reviewedSkipped+row.id
                }
            }catch(_:Exception){problem=R.string.error_state}
            finally{busy=false}
        }
    }
    fun commitAnalysis(trash:Set<String>,keep:Set<String>){
        viewModelScope.launch {
            if(busy)return@launch
            busy=true
            try {
                for(id in keep-trash) if(state.dao.asset(id)?.decision==Decision.UNSORTED.name)state.commit(id,Action.KEEP)
                for(id in trash) if(state.dao.asset(id)?.decision==Decision.UNSORTED.name)state.commit(id,Action.TRASH)
            }catch(_:Exception){problem=R.string.error_state}
            finally{busy=false}
        }
    }
    fun resetSorting(ids:Set<String>){viewModelScope.launch{try{state.resetSorting(ids)}catch(_:Exception){problem=R.string.error_state}}}
    fun completeCatalog(){
        val catalog=activeCatalog ?: return
        if(catalog.assets.isNotEmpty()&&queueIDs.none{id->rows.any{it.id==id&&it.decision==Decision.UNSORTED.name}}){
            viewModelScope.launch{state.dao.completeCatalog(CatalogCompletionRow(catalog.id,System.currentTimeMillis()))}
        }
    }
    fun clearMarks(){viewModelScope.launch{try{for(row in pending)state.cancelMark(row.id)}catch(_:Exception){problem=R.string.error_state}}}
    fun loadAlbums(){viewModelScope.launch{try{nativeAlbums=library.albums(current?.id?.substringBefore(':')?:prefs.sourceVolume)}catch(_:Exception){problem=R.string.error_access}}}
    fun pinAlbum(id:String){viewModelScope.launch{val old=state.dao.album(id)?:AlbumRow(id);state.dao.upsertAlbum(old.copy(pinned=!old.pinned))}}
    fun cancelMark(row:AssetRow){viewModelScope.launch{try{state.cancelMark(row.id)}catch(_:Exception){problem=R.string.error_state}}}
    fun undo(launch: (PendingIntent)->Unit) {
        if(busy)return
        viewModelScope.launch {
            try{
                val latest=state.dao.latestHistory() ?: return@launch
                if(latest.native){
                    val row=state.dao.asset(latest.assetId) ?: error("Asset unavailable")
                    require(row.present && !row.confirmedTrash)
                    busy=true
                    when(latest.action) {
                        Action.FAVORITE.name -> {
                            require(library.verifiedFavorite(row) == !latest.oldNativeFavorite)
                            val ids=prepare(listOf(row),"undoFavorite",latest.oldNativeFavorite.toString())
                            nativeRequest=NativeRequest("undoFavorite",listOf(row),ids,undo=latest)
                            launch(library.requestFavorite(row,latest.oldNativeFavorite))
                        }
                        Action.ALBUM.name -> {
                            val original=requireNotNull(state.dao.getOperation(requireNotNull(latest.nativeOperationId)))
                            require(original.state=="confirmed" && row.source==original.expected)
                            val ids=prepare(listOf(row),"undoMove",latest.oldSource)
                            nativeRequest=NativeRequest("undoMove",listOf(row),ids,latest.oldSource,latest)
                            launch(library.requestWrite(row))
                        }
                        else -> error("Unknown reversal")
                    }
                    return@launch
                }
                state.undoLocal(latest)
                if(latest.catalog==activeCatalog?.id){
                    val queue=state.dao.queue(latest.catalog!!)
                    skippedIDs=queue.filter{it.skipped}.map{it.assetId};reviewedSkipped=queue.filter{it.reviewed}.mapTo(HashSet()){it.assetId}
                    queueIDs=listOf(latest.assetId)+queueIDs.filterNot{it==latest.assetId}
                }
            }catch(_:Exception){busy=false;nativeRequest=null;problem=R.string.error_native_undo}
        }
    }
    private data class NativeRequest(val action:String,val rows:List<AssetRow>,val operations:Map<String,String>,val destination:String?=null,val undo:HistoryRow?=null)
    fun prepareTrash(items:List<AssetRow>,launch:(PendingIntent)->Unit) {
        if(busy || items.isEmpty())return
        viewModelScope.launch {
            busy=true
            try {
                val ids=prepare(items,"trash","true")
                nativeRequest=NativeRequest("trash",items,ids)
                launch(library.requestTrash(items))
            }catch(_:Exception){busy=false;nativeRequest=null;problem=R.string.error_native}
        }
    }
    fun prepareFavorite(row:AssetRow,launch:(PendingIntent)->Unit) {
        if(busy)return
        viewModelScope.launch {
            busy=true
            try{
                val desired=!row.nativeFavorite
                val ids=prepare(listOf(row),"favorite",desired.toString())
                nativeRequest=NativeRequest("favorite",listOf(row),ids)
                launch(library.requestFavorite(row,desired))
            }catch(_:Exception){busy=false;nativeRequest=null;problem=R.string.error_native}
        }
    }
    fun prepareMove(row:AssetRow,destination:String,launch:(PendingIntent)->Unit) {
        if(busy)return
        viewModelScope.launch {
            busy=true
            try {
                val ids=prepare(listOf(row),"move",destination)
                nativeRequest=NativeRequest("move",listOf(row),ids,destination)
                if(row.source==destination)nativeResult(true) else launch(library.requestWrite(row))
            }catch(_:Exception){busy=false;nativeRequest=null;problem=R.string.error_native}
        }
    }
    private suspend fun prepare(items:List<AssetRow>,kind:String,target:String):Map<String,String> =
        items.associate{row->
            val id=UUID.randomUUID().toString()
            state.dao.operation(OperationRow(id,row.id,kind,target,when(kind){"move"->row.source;"favorite"->row.nativeFavorite.toString();else->"false"}))
            row.id to id
        }
    fun nativeResult(accepted:Boolean) {
        val request=nativeRequest ?: return
        nativeRequest=null
        viewModelScope.launch {
            try {
                for(row in request.rows){
                    val op=requireNotNull(state.dao.getOperation(request.operations.getValue(row.id)))
                    if(!accepted){state.dao.operation(op.copy(state="cancelled"));continue}
                    when(request.action){
                        "trash" -> if(library.verifyTrash(row))state.recordNativeTrash(op.id,row.id) else {
                            state.dao.operation(op.copy(state="failed"));problem=R.string.error_native
                        }
                        "favorite" -> {
                            val value=library.verifiedFavorite(row)
                            if(value==null || value==row.nativeFavorite){state.dao.operation(op.copy(state="failed"));problem=R.string.error_native}
                            else {
                                state.commit(row.id,Action.FAVORITE,activeCatalog?.id,prefs.favoriteCounts,true,value,nativeOperationId=op.id)
                                haptic(Action.FAVORITE)
                            }
                        }
                        "undoFavorite" -> {
                            val h=requireNotNull(request.undo)
                            val value=library.verifiedFavorite(row)
                            if(value==h.oldNativeFavorite){state.finishNativeUndo(h,verifiedFavorite=value);state.dao.operation(op.copy(state="confirmed"))}
                            else{state.dao.operation(op.copy(state="failed"));problem=R.string.error_native_undo}
                        }
                        "undoMove" -> {
                            val h=requireNotNull(request.undo)
                            if(library.moveAfterGrant(row,h.oldSource)){state.finishNativeUndo(h,verifiedSource=h.oldSource);state.dao.operation(op.copy(state="confirmed"))}
                            else{state.dao.operation(op.copy(state="failed"));problem=R.string.error_native_undo}
                        }
                        "move" -> {
                            val destination=requireNotNull(request.destination)
                            if(library.moveAfterGrant(row,destination)){
                                state.commit(row.id,Action.ALBUM,activeCatalog?.id,nativeVerified=true,newSource=destination,nativeOperationId=op.id)
                                haptic(Action.ALBUM)
                                val old=state.dao.album(destination) ?: AlbumRow(destination)
                                state.dao.upsertAlbum(old.copy(used=System.currentTimeMillis()))
                                state.dao.operation(op.copy(state="confirmed"))
                            } else {state.dao.operation(op.copy(state="failed"));problem=R.string.error_native}
                        }
                    }
                }
            }catch(_:Exception){problem=R.string.error_native}
            finally{busy=false;refresh()}
        }
    }
}
