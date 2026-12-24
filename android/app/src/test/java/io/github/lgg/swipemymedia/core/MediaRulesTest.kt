package io.github.lgg.swipemymedia.core

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class MediaRulesTest {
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
}
