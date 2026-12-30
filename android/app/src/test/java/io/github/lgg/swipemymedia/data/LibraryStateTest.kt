package io.github.lgg.swipemymedia.data

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import io.github.lgg.swipemymedia.core.*
import kotlinx.coroutines.runBlocking
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[34])
class LibraryStateTest {
    private lateinit var db:LibraryDatabase
    private lateinit var state:LibraryState
    @Before fun init() {
        db=Room.inMemoryDatabaseBuilder(ApplicationProvider.getApplicationContext<Context>(),LibraryDatabase::class.java).build()
        state=LibraryState(db)
    }
    @After fun close(){db.close()}
    private fun row()=AssetRow("external:1","content://media/external/images/media/1","DCIM/","photo.jpg","image/jpeg",Kind.PHOTO.name,1,1,100,1)

    @Test fun duplicateConfirmationCannotLoseNewlyQueuedSurvivor()=runBlocking{
        val first=row();val second=first.copy(id="external:2",uri="content://media/external/images/media/2")
        state.reconcile(listOf(first,second));state.commit(second.id,Action.TRASH)
        val revisions=mapOf(first.id to first.revised,second.id to second.revised)
        var rejected=false
        try{state.commitAnalysis(setOf(first.id),emptySet(),revisions,listOf(setOf(first.id,second.id)))}catch(_:IllegalArgumentException){rejected=true}
        assertTrue(rejected);assertEquals(Decision.UNSORTED.name,state.dao.asset(first.id)?.decision)
        state.commitAnalysis(setOf(first.id),emptySet(),revisions)
        assertEquals(Decision.PENDING.name,state.dao.asset(first.id)?.decision)
    }

    @Test fun indexCountOnlyIncludesActuallyVisibleSourceFiles(){
        val source=io.github.lgg.swipemymedia.platform.Source("DCIM/",true)
        assertTrue(source.visibleFile("DCIM/Camera/","edited.jpg"))
        assertFalse(source.visibleFile("DCIM/.temporary/","edited.jpg"))
        assertFalse(source.visibleFile("DCIM/Camera/",".pending.jpg"))
        assertFalse(source.visibleFile("dcim/Camera/","edited.jpg"))
        assertFalse(source.copy(recursive=false).visibleFile("DCIM/Camera/","edited.jpg"))
    }

    @Test fun markCancelAndUndoNeverCountNativeTrash()=runBlocking {
        state.reconcile(listOf(row()))
        state.commit(row().id,Action.TRASH)
        assertEquals(Decision.PENDING.name,state.dao.asset(row().id)?.decision)
        assertFalse(requireNotNull(state.dao.lifetime(row().id)).trashed)
        state.undoLocal(requireNotNull(state.dao.latestHistory()))
        assertEquals(Decision.UNSORTED.name,state.dao.asset(row().id)?.decision)
        assertTrue(state.dao.allPending().isEmpty())
    }

    @Test fun confirmedTrashRestorationAndRepeatDoNotInflateLifetime()=runBlocking {
        val row=row()
        state.reconcile(listOf(row))
        state.commit(row.id,Action.TRASH)
        val op=OperationRow("first",row.id,"trash","true","false")
        state.dao.operation(op)
        state.recordNativeTrash(op.id,row.id)
        assertEquals(100L,state.dao.lifetime(row.id)?.trashBytes)
        state.reconcile(listOf(row.copy(bytes=200)))
        assertEquals(Decision.UNSORTED.name,state.dao.asset(row.id)?.decision)
        state.commit(row.id,Action.TRASH)
        val again=op.copy(id="again")
        state.dao.operation(again)
        state.recordNativeTrash(again.id,row.id)
        assertEquals(100L,state.dao.lifetime(row.id)?.trashBytes)
    }

    @Test fun albumCannotCommitWithoutNativeProof()=runBlocking {
        state.reconcile(listOf(row()))
        try {
            state.commit(row().id,Action.ALBUM,newSource="Pictures/")
            fail("Unconfirmed move must not commit")
        } catch (_:IllegalArgumentException) {}
        assertEquals(Decision.UNSORTED.name,state.dao.asset(row().id)?.decision)
        assertNull(state.dao.latestHistory())
    }
    @Test fun nativeCommitRequiresMatchingJournal()=runBlocking {
        state.reconcile(listOf(row()))
        try {
            state.commit(row().id,Action.FAVORITE,nativeVerified=true,newNativeFavorite=true,nativeOperationId="missing")
            fail("Missing native journal must fail")
        } catch (_:IllegalArgumentException) {}
        val op=OperationRow("favorite",row().id,"favorite","true","false")
        state.dao.operation(op)
        state.commit(row().id,Action.FAVORITE,nativeVerified=true,newNativeFavorite=true,nativeOperationId=op.id)
        assertEquals("confirmed",state.dao.getOperation(op.id)?.state)
        assertEquals(op.id,state.dao.latestHistory()?.nativeOperationId)
    }
    @Test fun skipReviewPersistsAndUndoRestoresPriorSkip()=runBlocking {
        state.reconcile(listOf(row()))
        state.commit(row().id,Action.SKIP,"cat")
        state.commit(row().id,Action.SKIP,"cat",skippedInReview=true)
        assertTrue(state.dao.queue("cat").single().reviewed)
        state.undoLocal(requireNotNull(state.dao.latestHistory()))
        assertFalse(state.dao.queue("cat").single().reviewed)
        assertEquals(Decision.UNSORTED.name,state.dao.asset(row().id)?.decision)
    }
    @Test fun analysisRevisionMismatchRollsBackAllDecisions()=runBlocking {
        val first=row()
        val second=first.copy(id="external:2")
        state.reconcile(listOf(first,second))
        try {
            state.commitAnalysis(setOf(first.id),setOf(second.id),mapOf(first.id to first.revised,second.id to 999L))
            fail("Stale analysis must not write any decisions")
        } catch (_:IllegalArgumentException) {}
        assertEquals(Decision.UNSORTED.name,state.dao.asset(first.id)?.decision)
        assertEquals(Decision.UNSORTED.name,state.dao.asset(second.id)?.decision)
        assertNull(state.dao.latestHistory())
        state.commitAnalysis(setOf(first.id),setOf(second.id),mapOf(first.id to first.revised,second.id to second.revised))
        assertEquals(Decision.PENDING.name,state.dao.asset(first.id)?.decision)
        assertEquals(Decision.KEPT.name,state.dao.asset(second.id)?.decision)
    }
    @Test fun resetInvalidatesUndoButPreservesLifetime()=runBlocking {
        val row=row()
        state.reconcile(listOf(row))
        state.commit(row.id,Action.KEEP)
        state.resetSorting(setOf(row.id))
        assertNull(state.dao.latestHistory())
        assertTrue(requireNotNull(state.dao.lifetime(row.id)).sorted)
        assertEquals(Decision.UNSORTED.name,state.dao.asset(row.id)?.decision)
    }
    @Test fun preferencesPersistOptionalShuffleLimits() {
        val context=ApplicationProvider.getApplicationContext<Context>()
        val store=PreferenceStore(context)
        val defaults=Preferences()
        assertFalse(defaults.notificationEnabled)
        assertEquals(780,defaults.notificationMinute)
        assertEquals(0,defaults.shuffleLimitMinutes)
        assertEquals(0,defaults.shuffleLimitCount)
        store.write(defaults.copy(shuffleLimitCount=25,shuffleLimitMinutes=10))
        assertEquals(25,store.read().shuffleLimitCount)
        assertEquals(10,store.read().shuffleLimitMinutes)
        assertEquals(0,store.reset().shuffleLimitCount)
    }

    @Test fun isolatedPreferenceResetsPersistAndDoNotTouchLibrary()=runBlocking{
        val context=ApplicationProvider.getApplicationContext<Context>()
        val store=PreferenceStore(context)
        val old=Preferences(theme=Theme.AMOLED,progress=false,creationDate=false,filename=true,onboarded=true,
            bindings=MediaRules.defaultBindings+(Direction.UP to Action.SKIP),bottomNavigation=false,sections=listOf(Section.HOME,Section.GUIDE))
        state.reconcile(listOf(row()))
        state.commit(row().id,Action.TRASH,"cat")
        store.write(old)
        // Dismissal leaves the stored customization exactly intact.
        assertEquals(old,store.read())
        store.write(old.reset(PreferenceReset.SWIPES))
        assertEquals(old.copy(bindings=MediaRules.defaultBindings),store.read())
        store.write(old.reset(PreferenceReset.NAVIGATION))
        assertEquals(old.copy(bottomNavigation=true,sections=Preferences().sections),store.read())
        assertEquals(Decision.PENDING.name,state.dao.asset(row().id)?.decision)
        assertEquals(1,state.dao.allPending().size)
        assertNotNull(state.dao.latestHistory())
    }

    @Test fun repeatedScreenshotReconciliationPreservesSessionAndPermissionState()=runBlocking{
        val original=row()
        val second=original.copy(id="external:2")
        state.reconcile(listOf(original,second))
        state.commit(original.id,Action.TRASH,"session")
        state.commit(second.id,Action.SKIP,"session")
        val shot=original.copy(id="external:3",name="Screenshot.png",kind=Kind.SCREENSHOT.name)
        repeat(5){state.reconcile(listOf(original,second,shot.copy(revised=it.toLong())))}
        assertEquals(setOf(original.id,second.id,shot.id),state.dao.presentAssets().map{it.id}.toSet())
        assertEquals(1,state.dao.allPending().size)
        assertEquals(Decision.UNSORTED.name,state.dao.asset(shot.id)?.decision)
        assertTrue(state.dao.queue("session").any{it.assetId==second.id&&it.skipped})
        state.reconcileMissing(original.id,false,false,null,false,false)
        assertEquals(Decision.PENDING.name,state.dao.asset(original.id)?.decision)
        state.reconcile(listOf(original,second,shot))
        assertTrue(state.dao.asset(original.id)!!.present)
        assertEquals(Decision.PENDING.name,state.dao.asset(original.id)?.decision)
        assertFalse(state.dao.latestHistory()!!.invalidated)
    }
    @Test fun missingVideoWithoutVideoPermissionPreservesPendingAndUndo()=runBlocking{
        val video=row().copy(kind=Kind.VIDEO.name,name="video.mp4",mime="video/mp4")
        state.reconcile(listOf(video))
        state.commit(video.id,Action.TRASH,"session")
        val photoOnly=MediaPermissionSnapshot(images=true)
        assertTrue(photoOnly.adequate(false))
        state.reconcileMissing(video.id,false,false,null,false,photoOnly.canVerifyMissing(Kind.VIDEO))
        assertEquals(Decision.PENDING.name,state.dao.asset(video.id)?.decision)
        assertFalse(requireNotNull(state.dao.asset(video.id)).present)
        assertFalse(requireNotNull(state.dao.latestHistory()).invalidated)
        state.reconcile(listOf(video))
        assertTrue(requireNotNull(state.dao.asset(video.id)).present)
        assertEquals(Decision.PENDING.name,state.dao.asset(video.id)?.decision)
        val full=MediaPermissionSnapshot(images=true,videos=true)
        state.reconcileMissing(video.id,false,false,null,false,full.canVerifyMissing(Kind.VIDEO))
        assertEquals(Decision.UNSORTED.name,state.dao.asset(video.id)?.decision)
        assertNull(state.dao.latestHistory())
    }
    @Test fun dateRepairPreservesStateAndHistory()=runBlocking{
        val old=row().copy(created=null)
        state.reconcile(listOf(old))
        state.commit(old.id,Action.TRASH,"session")
        val fixed=old.copy(created=1735164000000L,dateSource=DateSource.ADDED.name)
        assertEquals(1,state.reconcile(listOf(fixed)))
        assertEquals(0,state.reconcile(listOf(fixed)))
        val saved=requireNotNull(state.dao.asset(old.id))
        assertEquals(fixed.created,saved.created)
        assertEquals(DateSource.ADDED.name,saved.dateSource)
        assertEquals(Decision.PENDING.name,saved.decision)
        assertEquals(1,state.dao.allPending().size)
        assertNotNull(state.dao.latestHistory())
    }
    @Test fun actionLabelPreferenceMigrationDoesNotResetOldValues(){
        val context=ApplicationProvider.getApplicationContext<Context>()
        val store=PreferenceStore(context)
        val original=Preferences(theme=Theme.AMOLED,notificationMinute=555,sections=listOf(Section.HOME,Section.GUIDE))
        store.write(original)
        val prefs=context.getSharedPreferences("settings",Context.MODE_PRIVATE)
        val json=org.json.JSONObject(prefs.getString("preferences",null)!!)
        json.remove("swipeActionLabels")
        assertTrue(prefs.edit().putString("preferences",json.toString()).commit())
        assertEquals(original,store.read())
        store.write(original.copy(swipeActionLabels=false))
        assertFalse(store.read().swipeActionLabels)
    }
    @Test fun queueReturnDoesNotRestorePriorSortedStateOrTouchOtherFiles()=runBlocking {
        val a=row();val b=a.copy(id="other",uri="content://media/external/images/media/2")
        state.reconcile(listOf(a,b))
        state.commit(a.id,Action.KEEP);state.commit(a.id,Action.TRASH);state.commit(b.id,Action.TRASH)
        state.returnQueued(setOf(a.id,"stale"))
        assertEquals(Decision.UNSORTED.name,state.dao.asset(a.id)?.decision)
        assertNull(state.dao.asset(a.id)?.trashPrior)
        assertEquals(setOf(b.id),state.dao.allPending().map{it.id}.toSet())
        assertTrue(requireNotNull(state.dao.lifetime(a.id)).sorted)
        assertFalse(requireNotNull(state.dao.lifetime(a.id)).trashed)
        assertEquals(b.id,state.dao.latestHistory()?.assetId)
    }
    @Test fun editedScreenshotReconcileDoesNotDuplicateOrResetDecision()=runBlocking {
        val original=row().copy(kind=Kind.SCREENSHOT.name,created=1700000000000L,revised=1)
        state.reconcile(listOf(original));state.commit(original.id,Action.TRASH)
        state.reconcileMissing(original.id,true,false,original.source,true,true)
        assertEquals(Decision.PENDING.name,state.dao.asset(original.id)?.decision)
        val edited=original.copy(revised=2,name="edited.png",bytes=300)
        state.reconcile(listOf(edited));state.reconcile(listOf(edited))
        assertEquals(1,state.dao.presentAssets().size)
        assertEquals(Decision.PENDING.name,state.dao.asset(original.id)?.decision)
        assertEquals(300L,state.dao.asset(original.id)?.bytes)
    }

    @Test fun repeatedMissingReconciliationIsNotMeaningfulWork()=runBlocking{
        val item=row()
        state.reconcile(listOf(item))
        state.commit(item.id,Action.TRASH)
        assertTrue(state.reconcileMissing(item.id,true,false,item.source,true,true))
        assertFalse(state.reconcileMissing(item.id,true,false,item.source,true,true))
        assertEquals(Decision.PENDING.name,state.dao.asset(item.id)?.decision)
        assertEquals(1,state.reconcile(listOf(item)))
        assertEquals(Decision.PENDING.name,state.dao.asset(item.id)?.decision)
    }
    @Test fun individualReturnMigrationDefaultsOnAndPersistsOptOut(){
        val context=ApplicationProvider.getApplicationContext<Context>()
        val store=PreferenceStore(context)
        val original=Preferences(theme=Theme.AMOLED,confirmIndividualReturns=false)
        store.write(original)
        assertFalse(store.read().confirmIndividualReturns)
        val prefs=context.getSharedPreferences("settings",Context.MODE_PRIVATE)
        val json=org.json.JSONObject(prefs.getString("preferences",null)!!)
        json.remove("confirmIndividualReturns")
        assertTrue(prefs.edit().putString("preferences",json.toString()).commit())
        assertTrue(store.read().confirmIndividualReturns)
        assertEquals(Theme.AMOLED,store.read().theme)
    }
}
