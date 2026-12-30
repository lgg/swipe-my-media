package io.github.lgg.swipemymedia.data

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.github.lgg.swipemymedia.core.*
import kotlinx.coroutines.runBlocking
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class LibraryStateTest {
    private lateinit var db:LibraryDatabase
    private lateinit var state:LibraryState
    @Before fun init() {
        db=Room.inMemoryDatabaseBuilder(ApplicationProvider.getApplicationContext<Context>(),LibraryDatabase::class.java).build()
        state=LibraryState(db)
    }
    @After fun close(){db.close()}
    private fun row()=AssetRow("external:1","content://media/external/images/media/1","DCIM/","photo.jpg","image/jpeg",Kind.PHOTO.name,1,1,100,1)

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
}
