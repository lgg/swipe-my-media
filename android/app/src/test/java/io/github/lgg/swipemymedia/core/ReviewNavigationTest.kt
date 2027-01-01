package io.github.lgg.swipemymedia.core

import java.time.Instant
import java.time.ZoneOffset
import org.junit.Test
import org.junit.Assert.*

class ReviewNavigationTest {
    @Test fun tabsDeepLinkSetupAndNestedReviewPopInOrder(){
        var nav=NavigationHistory()
        val root=nav.current
        nav=nav.push(Destination.QUEUE)
        val queue=nav.current
        nav=nav.push(Destination.GUIDE)
        val guide=nav.current
        nav=nav.push(Destination.SETTINGS)
        val settings=nav.current
        assertEquals(nav,nav.push(Destination.SETTINGS))
        nav=nav.push(Destination.SETUP)
        assertEquals(settings,nav.pop().current)
        nav=nav.pop()
        assertEquals(guide,nav.pop().current)
        nav=nav.pop().pop()
        assertEquals(queue,nav.current)
        assertEquals(root,nav.pop().current)
        assertFalse(nav.pop().canBack)
        assertEquals(nav.pop(),nav.pop().pop())
        val nested=nav.pop().push(Destination.VIEWER).push(Destination.SORTED)
        assertEquals(Destination.VIEWER,nested.pop().current.destination)
        assertEquals(root,nested.pop().pop().current)
        val viewerQueue=nav.pop().push(Destination.VIEWER).push(Destination.QUEUE).push(Destination.SETTINGS)
        assertEquals(Destination.QUEUE,viewerQueue.pop().current.destination)
        assertEquals(Destination.VIEWER,viewerQueue.pop().pop().current.destination)
        assertEquals(listOf(Destination.HOME,Destination.QUEUE,Destination.SETTINGS),NavigationHistory.restore(viewerQueue.durableEntries(),viewerQueue.nextID).entries.map{it.destination})
    }

    @Test fun repeatedVisitsHaveSeparateStateAndTransientRoutesNeverRestoreStaleIDs(){
        val nav=NavigationHistory().push(Destination.QUEUE).push(Destination.HOME).push(Destination.QUEUE)
        assertNotEquals(nav.entries[1].id,nav.current.id)
        assertEquals(nav.entries[1],nav.pop().pop().current)
        val transient=nav.push(Destination.VIEWER).push(Destination.SORTED)
        val restored=NavigationHistory.restore(transient.durableEntries(),transient.nextID)
        assertEquals(nav.entries,restored.entries)
        assertTrue(restored.push(Destination.SORTED).current.id>transient.current.id)
        val setup=nav.push(Destination.SETTINGS).push(Destination.SETUP)
        assertEquals(setup.entries,NavigationHistory.restore(setup.durableEntries()).entries)
    }

    @Test fun selectionAcrossMonthsUsesFrozenConfirmationAndPrunesStaleIDs(){
        val all=(1..10).map{it.toString()}.toSet()
        val jan=setOf("1","2","3")
        val feb=setOf("4","5","6")
        val selected=ReviewSelection.selectVisible(setOf("7"),jan,all)
        assertEquals(setOf("1","2","3","7"),selected)
        assertEquals(4,ReviewSelection.hidden(selected,feb))
        val confirmed=selected.toSet()
        val laterSelection=ReviewSelection.selectVisible(selected,feb,all)
        assertEquals(setOf("1","2","3","4","5","6","7"),laterSelection)
        assertEquals(confirmed,ReviewSelection.confirmation(confirmed,all))
        assertEquals(setOf("1","2","7"),ReviewSelection.confirmation(confirmed,all-"3"))
        assertNull(ReviewSelection.validPeriod("2026-01",listOf("2026-02","unknown")))
        assertEquals("unknown",ReviewSelection.validPeriod("unknown",listOf("unknown")))
        assertEquals("2026-01",ReviewSelection.period(Instant.parse("2026-01-31T23:59:59Z").toEpochMilli(),ZoneOffset.UTC))
        assertEquals("unknown",ReviewSelection.period(null,ZoneOffset.UTC))
    }

    @Test fun dateGroupingDependsOnCapturedCatalogNotPreferenceOrNumberOfMonths(){
        val known=Media("a",0L,100L,Kind.PHOTO,Decision.KEPT)
        val unknown=known.copy(id="b",created=null)
        val data=listOf(known,unknown)
        assertTrue(Catalogs.build("n",data,Mode.MONTH).all{!it.reviewGroupsByDate})
        assertTrue(Catalogs.build("n",data,Mode.BATCH,listOf(listOf("a"))).all{it.reviewGroupsByDate})
        assertTrue(Catalogs.build("n",data,Mode.SIZE).all{it.reviewGroupsByDate})
        assertTrue(Catalogs.build("n",data,Mode.ALL).single().reviewGroupsByDate)
    }

    @Test fun frozenTopCatalogKeepsExactMembershipAndNextRankAvailable(){
        val a=Media("a",null,300L,Kind.PHOTO,Decision.KEPT)
        val b=a.copy(id="b",bytes=200L,decision=Decision.UNSORTED)
        val c=b.copy(id="c",bytes=400L)
        val rows=listOf(a,b,c)
        val top=Catalog("s/top/10","top",listOf(c,b),number=10)
        val partial=Catalogs.withTopSnapshots(listOf(top),rows,mapOf(top.id to listOf("a","b"))).single()
        assertEquals(listOf("a","b"),partial.assets.map{it.id})
        assertEquals(1,partial.unsorted)
        assertTrue(partial.reviewGroupsByDate)
        val completedRows=listOf(a,b.copy(decision=Decision.PENDING),c)
        val next=top.copy(assets=listOf(c))
        val result=Catalogs.withTopSnapshots(listOf(next),completedRows,mapOf(top.id to listOf("a","b")))
        assertEquals(listOf(c),result.first().assets)
        assertEquals(setOf("a","b"),result.last().assets.map{it.id}.toSet())
        assertTrue(result.last().complete)
        assertNotEquals(result.first().id,result.last().id)
    }

    @Test fun suspendedViewerRestoresOnlyExactReturnedCatalogMembers(){
        val original=ViewerQueueState(listOf("a","c"),listOf("c"),setOf("c"))
        val restored=original.afterReset(listOf("a","b","c","d"),setOf("b","c","unrelated"))
        assertEquals(listOf("a","c","b"),restored.queue)
        assertTrue(restored.skipped.isEmpty())
        assertTrue(restored.reviewed.isEmpty())
        assertEquals(original,original.afterReset(listOf("a","b","c","d"),setOf("unrelated")))
        assertEquals(restored,restored.afterReset(listOf("a","b","c","d"),setOf("b","c")))
    }

    @Test fun suspendedShufflePreservesRemainingDurationAndNoLimit(){
        assertNull(ShuffleClock.remaining(null,1000L))
        assertEquals(42000L,ShuffleClock.remaining(60000L,18000L))
        assertEquals(0L,ShuffleClock.remaining(60000L,61000L))
    }
}
