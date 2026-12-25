package io.github.lgg.swipemymedia.core

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class MediaRulesTest {
    @Test fun achievementsOnlyRealThresholds(){
        assertTrue(AchievementRules.earned(99,99_999_999,0,0).isEmpty())
        assertEquals(setOf("sorted:100","volume:100000000","catalog:1","completion:1"),AchievementRules.earned(100,100_000_000,1,1))
        assertTrue("completion:2" in AchievementRules.earned(100,100_000_000,1,2))
    }
    private val fixture = JSONObject(requireNotNull(javaClass.classLoader?.getResourceAsStream("catalog-contract.json")).bufferedReader().use { it.readText() })
    private fun assets(): List<Media> {
        val items = fixture.getJSONArray("assets")
        return (0 until items.length()).map {
            val a = items.getJSONObject(it)
            Media(a.getString("id"), if (a.isNull("created")) null else a.getLong("created"),
                if (a.isNull("bytes")) null else a.getLong("bytes"), Kind.valueOf(a.getString("kind")))
        }
    }
    @Test fun orderingAndUnknownValues() {
        val orders = fixture.getJSONObject("orders")
        for (order in listOf(Order.OLDEST, Order.NEWEST, Order.LARGEST, Order.SMALLEST)) {
            val expected = orders.getJSONArray(order.name.lowercase())
            assertEquals((0 until expected.length()).map { expected.getString(it) }, MediaRules.ordered(assets(), order).map { it.id })
        }
        assertEquals("gb", MediaRules.sizeBand(1_000_000_000L))
        assertEquals("100mb", MediaRules.sizeBand(999_999_999L))
        assertEquals("10mb", MediaRules.sizeBand(10_000_000L))
        assertEquals("small", MediaRules.sizeBand(9_999_999L))
        assertEquals("unknown", MediaRules.sizeBand(null))
    }
    @Test fun independentEligibility() {
        assertEquals(listOf("a","b","e"), MediaRules.eligible(assets(), Eligibility(videos=false)).map { it.id })
        assertEquals(listOf("a","b","c","d"), MediaRules.eligible(assets(), Eligibility(screenshots=false)).map { it.id })
        assertEquals(listOf("a","b","c","e"), MediaRules.eligible(assets(), Eligibility(recordings=false)).map { it.id })
        assertEquals(listOf("c","d"), MediaRules.eligible(assets(), Eligibility(), Scope.VIDEOS).map { it.id })
    }
    @Test fun batchStabilityAndSkipOrder() {
        val batches = MediaRules.extendBatches(emptyList(), listOf("a","b","c"), 2)
        assertEquals(listOf(listOf("a","b"), listOf("c","d"), listOf("e")), MediaRules.extendBatches(batches, listOf("d","e","a"), 2))
        val records = assets().associateBy { it.id }
        assertEquals(listOf("c","a","b"), MediaRules.queue(listOf("a","b","c"), listOf("a","b"), records))
        assertEquals(listOf("b","a"), MediaRules.skip(listOf("a","b"), "a"))
        assertEquals(listOf("c","b"), MediaRules.queue(listOf("a","b","c"), listOf("a","b"), records + ("a" to records.getValue("a").copy(decision=Decision.KEPT))))
    }
    @Test fun topSnapshotExcludesProcessedAndUnknown() {
        assertEquals(listOf("d","e"), MediaRules.largestRemaining(assets(),2).map { it.id })
        assertEquals(listOf("e","a"), MediaRules.largestRemaining(assets().map { if (it.id=="d") it.copy(decision=Decision.PENDING) else it },2).map { it.id })
    }
    @Test fun completionAndNotificationsFailClosed() {
        val sorted = assets().map { it.copy(decision=Decision.KEPT) }
        assertTrue(MediaRules.progress(sorted,0,true,true).complete)
        assertFalse(MediaRules.progress(sorted,1,true,true).complete)
        assertFalse(MediaRules.progress(sorted,0,false,true).complete)
        assertFalse(MediaRules.progress(sorted,0,true,false).complete)
        assertFalse(MediaRules.progress(emptyList(),0,true,true).complete)
        assertTrue(MediaRules.thresholdAlert(101,100,true,true,true,"today","yesterday"))
        assertFalse(MediaRules.thresholdAlert(100,100,true,true,true,"today","yesterday"))
        assertFalse(MediaRules.thresholdAlert(101,100,true,true,true,"today","today"))
        assertFalse(MediaRules.thresholdAlert(101,100,false,true,true,"today","yesterday"))
    }
    @Test fun largeLibraryOrderingPreservesEveryID() {
        val records=(0 until 100_000).map{Media(it.toString(),(100_000-it).toLong(),if(it%100==0)null else it.toLong(),Kind.PHOTO)}
        val sorted=MediaRules.ordered(records,Order.SMALLEST)
        assertEquals(100_000,sorted.size)
        assertEquals(100_000,sorted.map{it.id}.toSet().size)
        assertTrue(sorted.takeLast(1_000).all{it.bytes==null})
    }
    @Test fun exactHashesAndPerceptualGroupsRemainSeparate(){
        val a=Candidate("a",10,Kind.PHOTO,1000,1,false)
        val b=Candidate("b",10,Kind.PHOTO,1100,2,true)
        val c=Candidate("c",10,Kind.PHOTO,1200,3,false)
        val groups=AnalysisRules.exactGroups(listOf(a,b,c),mapOf("a" to "same","b" to "same","c" to "different"))
        assertEquals(listOf("a","b"),groups.single().items.map{it.id})
        assertEquals("b",groups.single().suggested.id)
        assertEquals(3,AnalysisRules.series(listOf(a,b,c),mapOf("a" to 0L,"b" to 1L,"c" to 3L)).single().size)
    }
    @Test fun duelSkipsDoNotErasePriorChoiceAndReviewIsExplicit(){
        val ids=listOf("a","b","c","d")
        val first=DuelState.start(ids).choose(ids,DuelChoice.LEFT)
        val skip=first.choose(ids,DuelChoice.SKIP)
        assertEquals("a",skip.step.champion)
        assertEquals(setOf("c"),skip.step.untouched)
        val review=skip.choose(ids,DuelChoice.RIGHT)
        assertEquals(setOf("d"),review.winners)
        assertEquals(setOf("a","b"),review.selected)
        assertEquals(skip,review.reverse())
        val skipped=ids.drop(2).let{pair->DuelState.start(pair).choose(pair,DuelChoice.SKIP)}
        assertTrue(skipped.selected.isEmpty())
        assertTrue(skipped.winners.isEmpty())
    }
}
