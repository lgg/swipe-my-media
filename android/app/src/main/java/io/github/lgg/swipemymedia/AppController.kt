package io.github.lgg.swipemymedia

import android.app.Application
import android.app.PendingIntent
import android.database.ContentObserver as DbObserver
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.viewModelScope
import androidx.compose.runtime.*
import io.github.lgg.swipemymedia.core.*
import io.github.lgg.swipemymedia.data.*
import io.github.lgg.swipemymedia.platform.*
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.util.UUID

class AppController(application: Application,private val savedState:SavedStateHandle) : AndroidViewModel(application) {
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
    var scope by mutableStateOf(Scope.entries.find{it.name==savedState.get<String>("scope")}?:Scope.ALL);private set
    fun selectScope(next:Scope){if(scope!=next){scope=next;savedState["scope"]=next.name;batches=emptyList();viewModelScope.launch{safeUpdateBatches()}}}
    var navigation by mutableStateOf(NavigationHistory.restore(savedState.get<ArrayList<String>>("routes"),savedState.get<Long>("nextRouteID")?:1L));private set
    val section get()=navigation.section
    var settingsSwipeTarget by mutableStateOf(false)
    private val homeScopes=savedState.get<ArrayList<String>>("homeScopes").orEmpty().mapNotNull{entry->
        val id=entry.substringBefore(':').toLongOrNull()?:return@mapNotNull null
        Scope.entries.find{it.name==entry.substringAfter(':')}?.let{id to it}
    }.toMap().toMutableMap()
    private fun updateNavigation(next:NavigationHistory){
        if(next==navigation)return
        if(navigation.current.destination==Destination.HOME)homeScopes[navigation.current.id]=scope
        val liveIDs=next.entries.mapTo(HashSet()){it.id}
        homeScopes.keys.retainAll(liveIDs)
        if(next.current.destination==Destination.HOME)homeScopes[next.current.id]?.let{selectScope(it)}
        navigation=next
        savedState["routes"]=next.durableEntries()
        savedState["nextRouteID"]=next.nextID
        savedState["homeScopes"]=ArrayList(homeScopes.map{(id,value)->"$id:${value.name}"})
    }
    fun navigate(section:Section){
        if(busy||navigation.current.destination.section==null)return
        updateNavigation(navigation.push(Destination.main(section)))
    }
    fun openSwipeSettings(){if(!busy){settingsSwipeTarget=true;navigate(Section.SETTINGS)}}
    fun openAnalysis(duplicates:Boolean){
        if(!busy&&navigation.current.destination.section!=null)updateNavigation(navigation.push(if(duplicates)Destination.DUPLICATES else Destination.SERIES))
    }
    fun openSetup(){if(!busy&&navigation.current.destination.section!=null)updateNavigation(navigation.push(Destination.SETUP))}
    fun openReview(catalog:Catalog){
        if(busy||(navigation.current.destination.section==null&&navigation.current.destination!=Destination.VIEWER))return
        reviewSorted=catalog
        reviewInitialRows=catalog.assets.mapNotNull{rowFor(it.id)}.associateBy{it.id}.toMutableMap()
        updateNavigation(navigation.push(Destination.SORTED))
    }
    fun openQueueFromViewer(){
        val current=navigation.current
        val catalog=activeCatalog?:return
        if(busy||current.destination!=Destination.VIEWER)return
        suspendedViewers[current.id]=ViewerSnapshot(catalog,ViewerQueueState(queueIDs,skippedIDs,reviewedSkipped),passSkipped,
            viewerScope,shufflePaused,shuffleCount,ShuffleClock.remaining(shuffleDeadline,android.os.SystemClock.elapsedRealtime()))
        clearViewer()
        updateNavigation(navigation.push(Destination.QUEUE))
    }
    fun back(){
        if(busy||!navigation.canBack)return
        when(navigation.current.destination){
            Destination.VIEWER->clearViewer()
            Destination.SORTED->{reviewSorted=null;reviewInitialRows.clear()}
            else->Unit
        }
        val next=navigation.pop()
        if(next.current.destination==Destination.VIEWER)suspendedViewers.remove(next.current.id)?.let{snapshot->
            activeCatalog=snapshot.catalog
            restoreViewerQueue(snapshot.state)
            passSkipped=snapshot.reviewing
            viewerScope=snapshot.scope
            shufflePaused=snapshot.paused
            shuffleCount=snapshot.count
            if(!shufflePaused)scheduleShuffleTimer(snapshot.remainingMillis)
        }
        updateNavigation(next)
    }
    var syncing by mutableStateOf(false); private set
    var scanComplete by mutableStateOf(false); private set
    var adequateAccess by mutableStateOf(false); private set
    private var hasAccess by mutableStateOf(false)
    private var accessGeneration=0L
    private var permissions=MediaPermissionSnapshot()
    var mediaAccessState by mutableStateOf(MediaAccessState.NONE); private set
    fun setAccess(snapshot:MediaPermissionSnapshot):Boolean{
        val adequate=snapshot.adequate(prefs.includeVideos)
        if(permissions==snapshot && adequateAccess==adequate)return false
        permissions=snapshot;mediaAccessState=snapshot.state
        hasAccess=snapshot.available;adequateAccess=adequate;accessGeneration++
        scanComplete=false;invalidateIndex();scan?.cancel()
        if(hasAccess){observe();refresh()}else{refreshGate.clear();stopObserving()}
        return true
    }
    var indexed by mutableIntStateOf(0); private set
    var problem by mutableStateOf<Int?>(null)
    var sessionAudio by mutableStateOf(prefs.audio)
    var rows by mutableStateOf<List<AssetRow>>(emptyList()); private set
    private val rowById by derivedStateOf{rows.associateBy{it.id}}
    fun rowFor(id:String)=rowById[id]
    var pending by mutableStateOf<List<AssetRow>>(emptyList()); private set
    var pendingLoaded by mutableStateOf(false);private set
    private var topSnapshots by mutableStateOf<Map<String,List<String>>>(emptyMap())
    var lifetime by mutableStateOf<List<LifetimeRow>>(emptyList()); private set
    var history by mutableStateOf<List<HistoryRow>>(emptyList()); private set
    var batches by mutableStateOf<List<List<String>>>(emptyList()); private set
    var activeCatalog by mutableStateOf<Catalog?>(null); private set
    var shufflePaused by mutableStateOf(false);private set
    private var shuffleCount=0
    private var shuffleTimer:Job?=null
    private var shuffleDeadline:Long?=null
    private var viewerScope=Scope.ALL
    private fun scheduleShuffleTimer(remainingMillis:Long?){
        shuffleTimer?.cancel()
        shuffleTimer=null
        shuffleDeadline=null
        if(remainingMillis==null||activeCatalog?.titleKey!="shuffle")return
        if(remainingMillis<=0L){shufflePaused=true;return}
        shuffleDeadline=android.os.SystemClock.elapsedRealtime()+remainingMillis
        shuffleTimer=viewModelScope.launch{
            delay(remainingMillis)
            shuffleDeadline=null
            shufflePaused=true
        }
    }
    fun restartShuffleLimit(){
        shufflePaused=false;shuffleCount=0
        scheduleShuffleTimer(prefs.shuffleLimitMinutes.takeIf{it>0}?.times(60_000L))
    }
    private fun recordAdvance(){if(activeCatalog?.titleKey=="shuffle"){shuffleCount++;if(prefs.shuffleLimitCount>0&&shuffleCount>=prefs.shuffleLimitCount)shufflePaused=true}}
    var queueIDs by mutableStateOf<List<String>>(emptyList()); private set
    var skippedIDs by mutableStateOf<List<String>>(emptyList()); private set
    var passSkipped by mutableStateOf(false); private set
    var reviewedSkipped by mutableStateOf<Set<String>>(emptySet());private set
    var busy by mutableStateOf(savedState.get<String>("nativeGroup")!=null); private set
    var reviewSorted by mutableStateOf<Catalog?>(null);private set
    private var reviewInitialRows:MutableMap<String,AssetRow> = mutableMapOf()
    fun reviewRowsSnapshot():Map<String,AssetRow> = reviewInitialRows.toMap()
    fun rememberReviewRows(rows:List<AssetRow>){if(navigation.current.destination==Destination.SORTED)rows.forEach{reviewInitialRows[it.id]=it}}
    private data class ViewerSnapshot(val catalog:Catalog,val state:ViewerQueueState,val reviewing:Boolean,val scope:Scope,
        val paused:Boolean,val count:Int,val remainingMillis:Long?)
    private val suspendedViewers=mutableMapOf<Long,ViewerSnapshot>()
    private fun restoreViewerQueue(state:ViewerQueueState){
        queueIDs=state.queue
        skippedIDs=state.skipped
        reviewedSkipped=state.reviewed
    }
    private fun reconcileViewerResets(resetIDs:Set<String>){
        if(resetIDs.isEmpty())return
        activeCatalog?.let{catalog->
            restoreViewerQueue(ViewerQueueState(queueIDs,skippedIDs,reviewedSkipped).afterReset(catalog.assets.map{it.id},resetIDs))
        }
        suspendedViewers.replaceAll{_,snapshot->
            snapshot.copy(state=snapshot.state.afterReset(snapshot.catalog.assets.map{it.id},resetIDs))
        }
    }
    var catalogCompletions by mutableStateOf<List<CatalogCompletionRow>>(emptyList());private set
    var albumPrefs by mutableStateOf<List<AlbumRow>>(emptyList());private set
    private var nativeAlbums by mutableStateOf<List<MediaStoreLibrary.NativeAlbum>>(emptyList())
    private var albumOwner by mutableStateOf<Pair<String,Long?>?>(null)
    private var albumRequest:Job?=null
    fun albumsFor(row:AssetRow):List<MediaStoreLibrary.NativeAlbum> =
        if(albumOwner==(row.id to row.revised))nativeAlbums else emptyList()
    var celebrate by mutableStateOf(false)
    var story by mutableStateOf(false)
    var stopStoryPrompt by mutableStateOf(false)
    var storyOffers by mutableIntStateOf(completion.offers)
    private var scan:Job?=null
    private var observer:DbObserver?=null
    private var refreshDelay:Job?=null
    private val refreshGate=RefreshGate()
    private val batchLock=Mutex()
    private var indexHide:Job?=null
    private var lastStamp:Map<String,MediaStoreLibrary.MediaStamp>?=null
    private var meaningfulPending=false
    private var fullPending=false
    private class ProviderChanged:Exception()
    var discovered by mutableIntStateOf(0);private set
    var indexStatus by mutableStateOf(false);private set
    var indexDone by mutableStateOf(false);private set
    var indexFull by mutableStateOf(false);private set
    var indexFailed by mutableStateOf(false);private set
    var indexChecked by mutableStateOf(false);private set
    private fun invalidateIndex(){lastStamp=null;meaningfulPending=false;fullPending=false;indexHide?.cancel();indexStatus=false;indexDone=false;indexChecked=false;indexFailed=false}
    val currentSource get()=Source(prefs.source,prefs.recursive,prefs.sourceVolume)
    val activeRows by derivedStateOf{val source=currentSource;rows.filter{source.contains(it)}}
    val media by derivedStateOf{MediaRules.eligible(activeRows.filter{it.present}.map{it.media(prefs.systemFavorites)},prefs.eligibility)}
    val scopedMedia by derivedStateOf{MediaRules.eligible(media,prefs.eligibility,scope)}
    val catalogs by derivedStateOf{Catalogs.ordered(Catalogs.withTopSnapshots(Catalogs.build(namespace(),scopedMedia,prefs.mode,batches),scopedMedia,topSnapshots),prefs.catalogOrder)}
    val canUndo get()=!busy && history.any{!it.undone&&!it.invalidated}
    val viewerProgress by derivedStateOf{
        val ids=activeCatalog?.assets.orEmpty().map{it.id}+queueIDs
        MediaRules.sessionProgress(ids,ids.distinct().mapNotNull{id->rowById[id]?.let{id to Decision.valueOf(it.decision)}}.toMap())
    }
    val current get():AssetRow? {
        if(!hasAccess)return null
        val known=rowById;val skipped=skippedIDs.toHashSet()
        val source=currentSource;val eligibility=prefs.eligibility
        return queueIDs.firstNotNullOfOrNull{ id ->
            if((!passSkipped && id in skipped)||(passSkipped&&id in reviewedSkipped)) null else known[id]?.takeIf{row->row.present&&row.decision==Decision.UNSORTED.name&&source.contains(row)&&MediaRules.eligible(listOf(row.media(prefs.systemFavorites)),eligibility,viewerScope).isNotEmpty()}
        }
    }
    private fun sourceNamespace()="${prefs.sourceVolume}:${prefs.source}:${prefs.recursive}:${scope.name}"
    private fun namespace()=sourceNamespace()+if(prefs.mode==Mode.BATCH)":batch:${prefs.batchSize}"else ""
    fun shuffleCatalog()=Catalog(sourceNamespace()+"/shuffle","shuffle",scopedMedia)
    init {
        viewModelScope.launch { state.dao.observeAssets().collect { rows=it; safeUpdateBatches() } }
        viewModelScope.launch { snapshotFlow{busy}.collect{if(!it && refreshGate.pending)refresh()} }
        viewModelScope.launch { state.dao.observePending().collect { pending=it;pendingLoaded=true } }
        viewModelScope.launch { state.dao.observeTopQueues().collect{queued->topSnapshots=queued.groupBy{it.catalog}.mapValues{(_,rows)->rows.map{it.assetId}}} }
        viewModelScope.launch { state.dao.observeLifetime().collect { lifetime=it;updateAchievements() } }
        viewModelScope.launch { state.dao.observeHistory().collect { history=it } }
        viewModelScope.launch { state.dao.observeCatalogCompletions().collect{catalogCompletions=it;updateAchievements()} }
        viewModelScope.launch { state.dao.observeAlbums().collect{albumPrefs=it} }
    }
    fun checkCompletion(credible:Boolean){
        val progress=MediaRules.progress(media,pending.size,scanComplete,credible&&adequateAccess)
        try{if(completion.check(prefs.sourceVolume+":"+prefs.source+":"+prefs.recursive,progress,credible&&adequateAccess&&scanComplete) ){updateAchievements();if(prefs.congratulations){celebrate=true;if(prefs.stories){storyOffers=completion.recordOffer();if(storyOffers==2)stopStoryPrompt=true}}}}catch(_:Exception){problem=R.string.error_state}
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
            if(old.source!=next.source || old.sourceVolume!=next.sourceVolume || old.recursive!=next.recursive){accessGeneration++;scanComplete=false;invalidateIndex();scan?.cancel();refresh()}
            if(old.mode!=next.mode||old.batchSize!=next.batchSize||old.source!=next.source||old.sourceVolume!=next.sourceVolume||old.recursive!=next.recursive)batches=emptyList()
            viewModelScope.launch { safeUpdateBatches() }
        } catch (_:Exception){problem=R.string.error_settings}
    }
    fun refresh() {
        if(!refreshGate.request(hasAccess,busy||scan!=null))return
        val generation=accessGeneration
        val permissionSnapshot=permissions
        val source=currentSource
        scan=viewModelScope.launch(start=CoroutineStart.LAZY) {
            syncing=true;scanComplete=false;indexed=0;discovered=0;indexFailed=false;indexFull=lastStamp==null
            if(indexFull){indexHide?.cancel();indexDone=false;indexStatus=true}
            try {
                recoverInterrupted()
                val stamp=library.snapshotStamp()
                suspend fun verifyStamp(){
                    currentCoroutineContext().ensureActive()
                    val current=library.snapshotStamp()
                    withContext(Dispatchers.Main){
                        if(generation!=accessGeneration)throw CancellationException("Access changed")
                        if(current!=stamp)throw ProviderChanged()
                    }
                }
                if(stamp==lastStamp&&!meaningfulPending&&!fullPending&&mediaAccessState==MediaAccessState.FULL){
                    scanComplete=!refreshGate.pending;indexChecked=scanComplete;return@launch
                }
                val previous=state.dao.trackedAssets().filter{source.contains(it)||it.decision==Decision.PENDING.name}.associateBy{it.id}
                val seen=HashSet<String>()
                var changed=0
                val first=indexFull||fullPending
                fullPending=first
                library.enumerate(source,known=previous,onDiscovered={total->withContext(Dispatchers.Main){discovered=total;if(first&&total>0){indexStatus=true;indexDone=false}}},validate={verifyStamp()}){batch,count->
                    withContext(Dispatchers.Main){if(generation!=accessGeneration)throw CancellationException("Access changed")}
                    changed+=state.reconcile(batch)
                    seen.addAll(batch.map{it.id})
                    withContext(Dispatchers.Main){if(generation!=accessGeneration)throw CancellationException("Access changed");indexed=count;if(changed>0){meaningfulPending=true;indexChecked=false};if(changed>0&&!indexFull){indexHide?.cancel();indexStatus=true;indexDone=false}}
                }
                if(generation!=accessGeneration||currentSource!=source)return@launch
                verifyStamp()
                val potentiallyMissing=ArrayList<AssetRow>()
                for(id in previous.keys-seen){
                    ensureActive()
                    if(generation!=accessGeneration)return@launch
                    val old=previous.getValue(id)
                    if(permissionSnapshot.canVerifyMissing(Kind.entries.firstOrNull{it.name==old.kind})&&library.volumeAvailable(old.id.substringBefore(':'))){
                        val observed=library.observeAsset(old)
                        verifyStamp()
                        if(generation!=accessGeneration)return@launch
                        if(!observed.exists){potentiallyMissing.add(old);continue}
                        if(state.reconcileMissing(id,observed.exists,observed.trashed,observed.path,observed.hidden,true)){changed++;meaningfulPending=true;indexHide?.cancel();indexStatus=true;indexDone=false}
                    }else state.reconcileMissing(id,false,false,null,false,false)
                }
                // Screenshot editors can replace a row between the collection snapshot and a direct lookup.
                // Recheck absence after the provider has settled before invalidating decisions/history.
                if(potentiallyMissing.isNotEmpty()){
                    delay(350)
                    for(old in potentiallyMissing){
                        ensureActive();if(generation!=accessGeneration)return@launch
                        if(!library.volumeAvailable(old.id.substringBefore(':'))){state.reconcileMissing(old.id,false,false,null,false,false);continue}
                        val observed=library.observeAsset(old)
                        verifyStamp()
                        if(generation!=accessGeneration)return@launch
                        if(observed.exists&&!observed.hidden&&!observed.trashed)refreshGate.defer()
                        if(state.reconcileMissing(old.id,observed.exists,observed.trashed,observed.path,observed.hidden,true)){changed++;meaningfulPending=true;indexHide?.cancel();indexStatus=true;indexDone=false}
                    }
                }
                verifyStamp()
                lastStamp=stamp
                scanComplete=generation==accessGeneration&&hasAccess&&!refreshGate.pending
                indexChecked=scanComplete&&mediaAccessState==MediaAccessState.FULL
                if(indexChecked&&(first||meaningfulPending)){discovered=indexed;indexDone=true;indexStatus=true;indexHide?.cancel();indexHide=viewModelScope.launch{delay(IndexTiming.holdMillis(first));indexStatus=false};meaningfulPending=false;fullPending=false}
                else if(!indexChecked){indexHide?.cancel();indexStatus=false;indexDone=false}
                else{fullPending=false}
            } catch(_:ProviderChanged){indexChecked=false;indexDone=false;indexStatus=meaningfulPending||fullPending;indexHide?.cancel();refreshGate.defer();delay(350)}
              catch(_:SecurityException){problem=R.string.error_access;invalidateIndex();indexFailed=true}
              catch(e:CancellationException){throw e}
              catch(_:Exception){problem=R.string.error_scan;invalidateIndex();indexFailed=true}
            finally{
                syncing=false;scan=null
                if(refreshGate.pending&&!busy&&hasAccess)viewModelScope.launch{yield();if(refreshGate.pending)refresh()}
            }
        }
        scan?.start()
    }
    fun observe() {
        if(observer!=null||!hasAccess)return
        observer=object:DbObserver(Handler(Looper.getMainLooper())){
            override fun onChange(selfChange:Boolean){
                refreshDelay?.cancel()
                refreshDelay=viewModelScope.launch{
                    val changed=try{library.snapshotStamp()!=lastStamp}catch(e:CancellationException){throw e}catch(_:Exception){true}
                    if(changed&&!syncing){indexChecked=false;indexDone=false;indexStatus=false;indexHide?.cancel()}
                    delay(650);refresh()
                }
            }
        }
        try{getApplication<Application>().contentResolver.registerContentObserver(MediaStore.Files.getContentUri("external"),true,observer!!)}
        catch(_:SecurityException){observer=null;problem=R.string.error_access}
    }
    private fun stopObserving(){
        refreshDelay?.cancel()
        observer?.let{getApplication<Application>().contentResolver.unregisterContentObserver(it)};observer=null
    }
    override fun onCleared(){stopObserving();super.onCleared()}
    private suspend fun safeUpdateBatches(){
        try{updateBatches()}catch(e:CancellationException){throw e}catch(_:Exception){problem=R.string.error_state}
    }
    suspend fun updateBatches(){batchLock.withLock {
        if(prefs.mode!=Mode.BATCH)return@withLock
        val ns=namespace()
        val size=prefs.batchSize
        val ids=MediaRules.ordered(scopedMedia,Order.OLDEST).map{it.id}
        val previous=state.dao.batches(ns).groupBy{it.batch}.toSortedMap().values.map{batch->batch.sortedBy{it.slot}.map{it.assetId}}
        val next=MediaRules.extendBatches(previous,ids,size)
        val inserts=next.flatMapIndexed{batch,ids->ids.mapIndexed{slot,id->BatchRow(ns,id,batch,slot)}}
        val known=previous.flatten().toHashSet()
        val additions=inserts.filter{it.assetId !in known}
        if(additions.isNotEmpty())state.dao.upsertBatches(additions)
        if(ns==namespace()&&prefs.mode==Mode.BATCH)batches=next
    }}
    fun start(catalog:Catalog,shuffle:Boolean=false) {
        if(busy||navigation.current.destination.section==null)return
        busy=true
        val sessionScope=scope
        viewModelScope.launch {
            try {
                val stored=state.dao.queue(catalog.id)
                val eligible=MediaRules.ordered(catalog.assets.filter{it.decision==Decision.UNSORTED},if(shuffle)Order.RANDOM else prefs.assetOrder,System.nanoTime()).map{it.id}
                val frozen=catalog.titleKey=="top" || shuffle
                val initial=stored.filterNot{it.skipped}.map{it.assetId}
                val current=scopedMedia.associateBy{it.id}
                val remaining=stored.any{current[it.assetId]?.decision==Decision.UNSORTED}
                val snapshot=(if(frozen && remaining) stored.map{it.assetId} else if(frozen) eligible else (initial+eligible).distinct()).filter{it in current}
                if(!remaining && frozen)state.dao.clearQueue(catalog.id)
                val skip=if(!remaining && frozen)emptyList()else stored.filter{it.skipped&&it.assetId in current}.map{it.assetId}
                val skipSet=skip.toHashSet()
                val updates=snapshot.mapIndexedNotNull{index,id->if(id !in skipSet)QueueRow(catalog.id,id,index.toLong(),false)else null}
                updates.chunked(500).forEach{state.dao.upsertQueues(it)}
                queueIDs=MediaRules.queue(snapshot,skip,current)
                skippedIDs=skip;reviewedSkipped=stored.filter{it.reviewed}.mapTo(HashSet()){it.assetId}
                passSkipped=remaining && state.dao.session(catalog.id)?.reviewing==true
                if(!remaining)state.dao.upsertSession(QueueSessionRow(catalog.id,false))
                viewerScope=sessionScope
                activeCatalog=if(frozen)catalog.copy(assets=snapshot.mapNotNull{current[it]})else catalog
                updateNavigation(navigation.push(Destination.VIEWER))
                restartShuffleLimit()
            } catch(e:CancellationException){throw e} catch(_:Exception){problem=R.string.error_state}
            finally{busy=false}
        }
    }
    fun exit(){if(navigation.current.destination==Destination.VIEWER)back()}
    private fun clearViewer(){
        scheduleShuffleTimer(null)
        albumRequest?.cancel();albumOwner=null;nativeAlbums=emptyList()
        shufflePaused=false;activeCatalog=null;queueIDs=emptyList();skippedIDs=emptyList();passSkipped=false;reviewedSkipped=emptySet()
    }
    fun reviewSkipped(){
        val id=activeCatalog?.id?:return
        if(busy)return
        busy=true
        viewModelScope.launch{
            try{state.dao.resetReview(id);state.dao.upsertSession(QueueSessionRow(id,true));reviewedSkipped=emptySet();passSkipped=true}
            catch(e:CancellationException){throw e}
            catch(_:Exception){problem=R.string.error_state}
            finally{busy=false}
        }
    }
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
        if(busy||shufflePaused||action==Action.NONE)return
        if(action==Action.ALBUM || (action==Action.FAVORITE && prefs.systemFavorites)) return
        viewModelScope.launch {
            busy=true
            try{
                state.commit(row.id,action,activeCatalog?.id,prefs.favoriteCounts,skippedInReview=passSkipped)
                haptic(action)
                if(action==Action.KEEP||action==Action.TRASH||action==Action.SKIP||action==Action.FAVORITE&&prefs.favoriteCounts)recordAdvance()
                if(action==Action.SKIP){
                    skippedIDs=MediaRules.skip(skippedIDs,row.id)
                    queueIDs=queueIDs.filterNot{it==row.id}+row.id
                    if(passSkipped)reviewedSkipped=reviewedSkipped+row.id
                }
            }catch(_:Exception){problem=R.string.error_state}
            finally{busy=false;if(refreshGate.pending)refresh()}
        }
    }
    suspend fun commitAnalysis(trash:Set<String>,keep:Set<String>,revisions:Map<String,Long?>,protectedGroups:List<Set<String>> = emptyList()):Boolean{
        if(busy)return false
        busy=true
        return try{
            state.commitAnalysis(trash,keep,revisions,protectedGroups);true
        }catch(_:Exception){problem=R.string.error_state;false}
        finally{busy=false;if(refreshGate.pending)refresh()}
    }
    fun resetSorting(ids:Set<String>,onlySorted:Boolean=false){
        if(busy||ids.isEmpty())return
        busy=true
        val confirmedIDs=ids.toSet()
        viewModelScope.launch{
            try{reconcileViewerResets(state.resetSorting(confirmedIDs,onlySorted))}
            catch(e:CancellationException){throw e}
            catch(_:Exception){problem=R.string.error_state}
            finally{busy=false;if(refreshGate.pending)refresh()}
        }
    }
    fun completeCatalog(){
        val catalog=activeCatalog ?: return
        if(catalog.assets.isNotEmpty()&&scanComplete&&adequateAccess&&queueIDs.none{id->rowById[id]?.decision==Decision.UNSORTED.name}){
            viewModelScope.launch{try{state.dao.completeCatalog(CatalogCompletionRow(catalog.id,System.currentTimeMillis()))}catch(e:CancellationException){throw e}catch(_:Exception){problem=R.string.error_state}}
        }
    }
    fun clearMarks(){if(busy)return;viewModelScope.launch{try{for(row in pending)state.cancelMark(row.id)}catch(_:Exception){problem=R.string.error_state}}}
    fun loadAlbums(){
        val row=current?:return
        val owner=row.id to row.revised
        albumRequest?.cancel()
        if(albumOwner!=owner){nativeAlbums=emptyList();albumOwner=owner}
        albumRequest=viewModelScope.launch{
            try{
                val result=library.albums(row.id.substringBefore(':'),row.media(prefs.systemFavorites).video)
                if(current?.let{it.id to it.revised}==owner&&albumOwner==owner)nativeAlbums=result
            }catch(e:CancellationException){throw e}
            catch(_:Exception){if(current?.let{it.id to it.revised}==owner&&albumOwner==owner)problem=R.string.error_access}
        }
    }
    fun pinAlbum(id:String){viewModelScope.launch{val old=state.dao.album(id)?:AlbumRow(id);state.dao.upsertAlbum(old.copy(pinned=!old.pinned))}}
    fun returnQueued(ids:Set<String>,disableIndividualConfirmation:Boolean=false){
        if(busy||ids.isEmpty())return
        busy=true
        viewModelScope.launch {
            try{
                reconcileViewerResets(state.returnQueued(ids))
                if(disableIndividualConfirmation)settings{it.copy(confirmIndividualReturns=false)}
            }catch(e:CancellationException){throw e}
            catch(_:Exception){problem=R.string.error_state}
            finally{busy=false;if(refreshGate.pending)refresh()}
        }
    }
    fun cancelMark(row:AssetRow){if(busy)return;viewModelScope.launch{try{state.cancelMark(row.id)}catch(_:Exception){problem=R.string.error_state}}}
    fun undo(launch:(PendingIntent)->Unit){
        if(busy)return
        viewModelScope.launch {
            busy=true
            try{
                val latest=state.dao.latestHistory()?:return@launch
                if(latest.native){
                    val row=requireNotNull(state.dao.asset(latest.assetId))
                    require(row.present&&!row.confirmedTrash)
                    stopScanForNative()
                    when(latest.action){
                        Action.FAVORITE.name -> {
                            require(library.verifiedFavorite(row)==!latest.oldNativeFavorite)
                            startNative(listOf(row),"undoFavorite",latest.oldNativeFavorite.toString(),latest,launch){library.requestFavorite(row,latest.oldNativeFavorite)}
                        }
                        Action.ALBUM.name -> {
                            val original=requireNotNull(state.dao.getOperation(requireNotNull(latest.nativeOperationId)))
                            require(original.state=="confirmed"&&library.observeAsset(row).path==original.expected)
                            startNative(listOf(row),"undoMove",latest.oldSource,latest,launch){library.requestWrite(row)}
                        }
                        else -> error("Unknown reversal")
                    }
                    return@launch
                }
                state.undoLocal(latest);restoreQueue(latest)
            }catch(_:Exception){failPrepared();problem=R.string.error_native_undo}
            finally{if(savedState.get<String>("nativeGroup")==null){busy=false;refresh()}}
        }
    }
    private suspend fun restoreQueue(latest:HistoryRow){
        if(latest.catalog==activeCatalog?.id&&latest.catalog!=null){
            val queue=state.dao.queue(latest.catalog)
            skippedIDs=queue.filter{it.skipped}.map{it.assetId};reviewedSkipped=queue.filter{it.reviewed}.mapTo(HashSet()){it.assetId}
            queueIDs=listOf(latest.assetId)+queueIDs.filterNot{it==latest.assetId}
        }
    }
    private suspend fun stopScanForNative(){scan?.cancelAndJoin();refreshGate.defer()}
    private var remainingTrash:List<String> = emptyList()
    private var trashLauncher:((PendingIntent)->Unit)?=null
    private fun clearTrashContinuation(){remainingTrash=emptyList();trashLauncher=null}
    fun prepareTrash(items:List<AssetRow>,launch:(PendingIntent)->Unit){
        if(busy||items.isEmpty())return
        busy=true
        remainingTrash=items.map{it.id}.distinct()
        trashLauncher=launch
        viewModelScope.launch {
            try{
                stopScanForNative()
                launchNextTrash()
            }catch(e:CancellationException){clearTrashContinuation();throw e}
            catch(_:Exception){clearTrashContinuation();failPrepared();busy=false;problem=R.string.error_native;refresh()}
        }
    }
    private suspend fun launchNextTrash(){
        val launch=requireNotNull(trashLauncher)
        val limit=TrashRequests.limit(android.os.Build.VERSION.SDK_INT,getApplication<Application>().applicationInfo.targetSdkVersion)
        val batch=remainingTrash.take(limit)
        val valid=batch.map{requireNotNull(state.dao.asset(it))}.filter{it.present&&it.decision==Decision.PENDING.name}
        require(valid.size==batch.size&&valid.all{library.observeAsset(it).let{obs->obs.exists&&!obs.trashed&&!obs.hidden}})
        remainingTrash=remainingTrash.drop(batch.size)
        startNative(valid,"trash","true",null,launch){library.requestTrash(valid)}
    }
    fun prepareFavorite(row:AssetRow,launch:(PendingIntent)->Unit){
        if(busy||current?.id!=row.id||current?.revised!=row.revised)return
        busy=true
        viewModelScope.launch {
            try{
                stopScanForNative()
                val status=requireNotNull(library.verifiedFavorite(row))
                val desired=!status
                val actual=row.copy(nativeFavorite=status)
                startNative(listOf(actual),"favorite",desired.toString(),null,launch){library.requestFavorite(actual,desired)}
            }catch(_:Exception){failPrepared();busy=false;problem=R.string.error_native;refresh()}
        }
    }
    fun prepareMove(row:AssetRow,destination:String,launch:(PendingIntent)->Unit){
        if(busy||current?.id!=row.id||current?.revised!=row.revised)return
        busy=true
        viewModelScope.launch {
            try{
                stopScanForNative()
                val observation=library.observeAsset(row)
                require(observation.exists&&!observation.trashed&&!observation.hidden)
                val actual=row.copy(source=requireNotNull(observation.path))
                require(Source(destination).relativePath==destination)
                if(actual.source==destination){
                    prepare(listOf(actual),"move",destination,null);nativeResult(true)
                }else startNative(listOf(actual),"move",destination,null,launch){library.requestWrite(actual)}
            }catch(_:Exception){failPrepared();busy=false;problem=R.string.error_native;refresh()}
        }
    }
    private suspend fun prepare(items:List<AssetRow>,kind:String,target:String,undo:HistoryRow?):String{
        val group=UUID.randomUUID().toString()
        val ops=items.map{row->
            OperationRow(UUID.randomUUID().toString(),row.id,kind,target,when(kind){"move","undoMove"->row.source;"favorite","undoFavorite"->row.nativeFavorite.toString();else->"false"},
                groupId=group,catalog=activeCatalog?.id,favoriteCounts=prefs.favoriteCounts,undoSeq=undo?.seq)
        }
        check(ops.isNotEmpty())
        state.dao.operations(ops)
        savedState["nativeGroup"]=group
        return group
    }
    private suspend fun startNative(items:List<AssetRow>,kind:String,target:String,undo:HistoryRow?,launch:(PendingIntent)->Unit,request:()->PendingIntent){
        prepare(items,kind,target,undo)
        launch(request())
    }
    private suspend fun failPrepared(){
        val group=savedState.get<String>("nativeGroup")?:return
        val pending=state.dao.unfinishedOperations().filter{it.groupId==group&&it.state=="prepared"}
        if(pending.isNotEmpty())state.dao.operations(pending.map{it.copy(state="failed")})
        savedState.remove<String>("nativeGroup")
    }
    private var nativeResultInFlight=false
    fun onForeground(){
        if(savedState.get<String>("nativeGroup")!=null&&!nativeResultInFlight){
            val group=savedState.get<String>("nativeGroup")
            viewModelScope.launch{delay(1500);if(savedState.get<String>("nativeGroup")==group&&!nativeResultInFlight){savedState.remove<String>("nativeGroup");busy=false;refresh()}}
        }else refresh()
    }
    fun nativeResult(accepted:Boolean){
        if(nativeResultInFlight)return
        val group=savedState.get<String>("nativeGroup")?:return
        nativeResultInFlight=true
        viewModelScope.launch {
            var nextLaunched=false
            try{
                val ops=state.dao.unfinishedOperations().filter{it.groupId==group&&it.state=="prepared"}
                state.dao.operations(ops.map{it.copy(state=if(accepted)"accepted"else"cancelled")})
                savedState.remove<String>("nativeGroup")
                if(accepted)for(op in ops)applyAccepted(op.copy(state="accepted"),live=true)
                if(accepted&&ops.isNotEmpty()&&ops.all{it.kind=="trash"}&&remainingTrash.isNotEmpty()){
                    val verified=ops.all{state.dao.getOperation(it.id)?.state=="confirmed"}
                    if(verified){launchNextTrash();nextLaunched=true}
                }
            }catch(e:CancellationException){throw e}
            catch(_:Exception){failPrepared();problem=R.string.error_native}
            finally{
                nativeResultInFlight=false
                if(!nextLaunched){clearTrashContinuation();savedState.remove<String>("nativeGroup");busy=false;refresh()}
            }
        }
    }
    // A grant is journaled before any local success. Recovery checks actual state without replaying changes.
    private suspend fun applyAccepted(op:OperationRow,live:Boolean){
        val row=state.dao.asset(op.assetId)?:return state.dao.operation(op.copy(state="failed"))
        try{
            when(op.kind){
                "trash" -> {
                    require(library.verifyTrash(row))
                    state.recordNativeTrash(op.id,row.id)
                }
                "favorite" -> {
                    val value=op.expected.toBooleanStrict()
                    require(library.verifiedFavorite(row)==value)
                    state.commit(row.id,Action.FAVORITE,op.catalog,op.favoriteCounts,true,value,nativeOperationId=op.id)
                    if(live){haptic(Action.FAVORITE);if(op.favoriteCounts)recordAdvance()}
                }
                "move" -> {
                    require(if(live)library.moveAfterGrant(row,op.expected)else library.observeAsset(row).let{it.exists&&!it.trashed&&!it.hidden&&it.path==op.expected})
                    state.commit(row.id,Action.ALBUM,op.catalog,nativeVerified=true,newSource=op.expected,nativeOperationId=op.id)
                    if(live){haptic(Action.ALBUM);recordAdvance()}
                    val albumKey=row.id.substringBefore(':')+":"+op.expected
                    val old=state.dao.album(albumKey)?:AlbumRow(albumKey)
                    state.dao.upsertAlbum(old.copy(used=System.currentTimeMillis()))
                }
                "undoFavorite" -> {
                    val h=requireNotNull(state.dao.historyEntry(requireNotNull(op.undoSeq)))
                    val value=op.expected.toBooleanStrict()
                    require(library.verifiedFavorite(row)==value)
                    state.finishNativeUndo(h,verifiedFavorite=value,undoOperationId=op.id);restoreQueue(h)
                }
                "undoMove" -> {
                    val h=requireNotNull(state.dao.historyEntry(requireNotNull(op.undoSeq)))
                    require(if(live)library.moveAfterGrant(row,op.expected)else library.observeAsset(row).let{it.exists&&!it.trashed&&!it.hidden&&it.path==op.expected})
                    state.finishNativeUndo(h,verifiedSource=op.expected,undoOperationId=op.id);restoreQueue(h)
                }
                else -> error("Unknown native operation")
            }
        }catch(e:CancellationException){throw e}
        catch(_:Exception){
            // A confirmed transaction must not be overwritten by a subsequent nonessential failure.
            if(state.dao.getOperation(op.id)?.state=="accepted")state.dao.operation(op.copy(state="failed"))
            problem=if(op.kind.startsWith("undo"))R.string.error_native_undo else R.string.error_native
        }
    }
    private suspend fun recoverInterrupted(){
        val current=savedState.get<String>("nativeGroup")
        for(op in state.dao.unfinishedOperations()){
            if(op.state=="accepted"){
                if(adequateAccess)applyAccepted(op,live=false)
            }else if(op.groupId!=current){
                state.dao.operation(op.copy(state="interrupted"));problem=R.string.error_interrupted
            }
        }
    }
}
