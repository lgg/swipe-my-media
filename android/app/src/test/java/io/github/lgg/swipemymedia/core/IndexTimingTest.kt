package io.github.lgg.swipemymedia.core
import org.junit.Assert.*
import org.junit.Test
class IndexTimingTest {
    @Test fun exactDeadlines(){
        assertEquals(31_000L,IndexTiming.expiresAt(1000L,true))
        assertEquals(11_000L,IndexTiming.expiresAt(1000L,false))
        assertTrue(IndexTiming.visible(10_999L,11_000L))
        assertFalse(IndexTiming.visible(11_000L,11_000L))
        assertFalse(IndexTiming.visible(1000L,null))
    }
}
