package io.github.lgg.swipemymedia.core

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class MediaRulesTest {
    @Test fun trashLimitDependsOnActualApiAndTarget(){
        assertEquals(Int.MAX_VALUE,TrashRequests.limit(35,35))
        assertEquals(Int.MAX_VALUE,TrashRequests.limit(36,35))
        assertEquals(2000,TrashRequests.limit(36,36))
        assertEquals(listOf(1200),(1..1200).toList().chunked(TrashRequests.limit(35,35)).map{it.size})
        assertEquals(listOf(2000,1),(1..2001).toList().chunked(TrashRequests.limit(36,36)).map{it.size})
    }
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

    @Test fun sessionProgressTracksDecisionsNotSkippedOrNewMedia(){
        val members=listOf("a","b","c","a")
        val initial=mapOf("a" to Decision.KEPT,"b" to Decision.UNSORTED,"c" to Decision.UNSORTED)
        assertEquals(MediaRules.Progress(1,3,false),MediaRules.sessionProgress(members,initial))
        assertEquals(MediaRules.Progress(1,3,false),MediaRules.sessionProgress(MediaRules.skip(members,"b"),initial+("new" to Decision.KEPT)))
        assertEquals(MediaRules.Progress(2,3,false),MediaRules.sessionProgress(members,initial+("b" to Decision.PENDING)))
        assertEquals(MediaRules.Progress(1,3,false),MediaRules.sessionProgress(members,initial- "a"+("b" to Decision.PENDING)))
        assertEquals(MediaRules.Progress(0,3,false),MediaRules.sessionProgress(members,initial+("a" to Decision.UNSORTED)))
        val defaults=Preferences()
        assertTrue(defaults.progress&&defaults.creationDate&&defaults.fileSize)
        assertFalse(defaults.filename||defaults.actionButtons||defaults.quickAlbums)
    }
    @Test fun refreshGateCoalescesRapidEventsAndPermissionTransitions(){
        val gate=RefreshGate()
        assertTrue(gate.request(true,false))
        repeat(100){assertFalse(gate.request(true,true))}
        assertTrue(gate.pending)
        assertFalse(gate.request(true,true))
        assertTrue(gate.request(true,false))
        assertFalse(gate.pending)
        gate.defer()
        assertFalse(gate.request(false,false))
        assertFalse(gate.pending)
        assertTrue(gate.request(true,false))
    }

    @Test fun screenshotArrivalDoesNotDuplicateCatalogKeys(){
        val initial=assets()
        val shot=Media("new-shot",1735164000000L,1024,Kind.SCREENSHOT)
        val next=initial+shot
        for(mode in Mode.entries){
            val before=Catalogs.build("test",initial,mode,MediaRules.extendBatches(emptyList(),initial.map{it.id},2))
            val after=Catalogs.build("test",next,mode,MediaRules.extendBatches(emptyList(),next.map{it.id},2))
            assertEquals(after.size,after.map{it.id}.toSet().size)
            assertTrue(after.any{it.assets.any{a->a.id==shot.id}})
            assertTrue(before.map{it.id}.toSet().all{key->after.any{it.id==key}})
        }
    }
    @Test fun resolvesDatesWithHonestProvenance(){
        val now=java.time.Instant.parse("2026-12-26T00:00:00Z").toEpochMilli()
        val capture=java.time.Instant.parse("2025-01-02T03:04:05Z").toEpochMilli()
        val imported=capture/1000+100
        assertEquals(ResolvedDate(capture,DateSource.CAPTURE),MediaDates.resolve(capture,imported,imported,now){error("No embedded read for a valid capture")})
        assertEquals(ResolvedDate(capture,DateSource.EMBEDDED),MediaDates.resolve(0,imported,null,now){capture})
        assertEquals(ResolvedDate(imported*1000,DateSource.ADDED),MediaDates.resolve(null,imported,null,now){null})
        assertEquals(ResolvedDate(imported*1000,DateSource.MODIFIED),MediaDates.resolve(now+999_999_999,null,imported,now){null})
        assertEquals(ResolvedDate(null,DateSource.UNKNOWN),MediaDates.resolve(0,0,Long.MAX_VALUE,now){null})
        assertEquals(capture,MediaDates.exif("2025:01:02 06:04:05","+03:00",java.time.ZoneOffset.UTC))
        assertNull(MediaDates.exif("2025:02:30 06:04:05",null,java.time.ZoneOffset.UTC))
        assertEquals(capture,MediaDates.video("20250102T030405.000Z"))
    }
    @Test fun chainedSeriesAndExtremeDates(){
        val records=(0 until 7000).map{Candidate(it.toString(),10,Kind.PHOTO,it.toLong()*10_000,1,false)}
        val hashes=records.associate{it.id to 0L}
        assertEquals(7000,AnalysisRules.eligibleSeriesCandidates(records).size)
        assertEquals(7000,AnalysisRules.series(records,hashes).single().size)
        val extremes=listOf(Candidate("min",1,Kind.PHOTO,Long.MIN_VALUE,1,false),Candidate("max",1,Kind.PHOTO,Long.MAX_VALUE,1,false))
        assertTrue(AnalysisRules.eligibleSeriesCandidates(extremes).isEmpty())
        assertTrue(AnalysisRules.series(extremes,mapOf("min" to 0L,"max" to 0L)).isEmpty())
    }
    @Test fun defaultNavigationAndDragInsertion(){
        val defaults=listOf(Section.HOME,Section.DELETION_QUEUE,Section.STATISTICS,Section.SETTINGS)
        assertEquals(defaults,Preferences().sections)
        assertEquals(0,NavigationOrder.slot(29f,60f,4))
        assertEquals(1,NavigationOrder.slot(31f,60f,4))
        assertEquals(3,NavigationOrder.slot(400f,60f,4))
        assertEquals(0,NavigationOrder.slot(-100f,60f,4))
        val moved=NavigationOrder.moving(defaults,Section.HOME,3)
        assertEquals(listOf(Section.DELETION_QUEUE,Section.STATISTICS,Section.SETTINGS,Section.HOME),moved)
        assertEquals(defaults,NavigationOrder.moving(moved,Section.HOME,0))
        assertEquals(moved,NavigationOrder.moving(moved,Section.HISTORY,0))
        assertEquals(defaults.toSet(),moved.toSet())
        assertEquals(defaults,Preferences(sections=moved).reset(PreferenceReset.NAVIGATION).sections)
        assertEquals(MediaAccessState.NONE,MediaAccessState.from(false,false))
        assertEquals(MediaAccessState.LIMITED,MediaAccessState.from(true,false))
        assertEquals(MediaAccessState.FULL,MediaAccessState.from(true,true))
    }
    @Test fun permissionScopeIsIndependentOfEligibility(){
        for(images in listOf(false,true))for(videos in listOf(false,true))for(selected in listOf(false,true)){
            val access=MediaPermissionSnapshot(images,videos,selected)
            assertEquals(images||videos||selected,access.available)
            assertEquals(images&&videos,access.fullLibrary)
            assertEquals(images,access.adequate(false))
            assertEquals(images&&videos,access.adequate(true))
            assertEquals(images,access.canVerifyMissing(Kind.PHOTO))
            assertEquals(images,access.canVerifyMissing(Kind.SCREENSHOT))
            assertEquals(videos,access.canVerifyMissing(Kind.VIDEO))
            assertEquals(videos,access.canVerifyMissing(Kind.SCREEN_RECORDING))
            assertFalse(access.canVerifyMissing(null))
        }
    }
    @Test fun completedReorderRejectsCancelledStaleAndInvalidDrops(){
        val original=Preferences().sections
        val moved=NavigationOrder.moving(original,Section.HOME,3)
        assertEquals(moved,NavigationOrder.committed(original,moved,original,true))
        assertNull(NavigationOrder.committed(original,moved,original,false))
        assertNull(NavigationOrder.committed(original,moved,original.reversed(),true))
        assertNull(NavigationOrder.committed(original,original,original,true))
        assertNull(NavigationOrder.committed(original,moved+Section.HOME,original,true))
        assertEquals(0,NavigationOrder.targetSlot(31f,60f,4,0))
        assertEquals(1,NavigationOrder.targetSlot(35f,60f,4,0))
        assertEquals(1,NavigationOrder.targetSlot(29f,60f,4,1))
        assertEquals(0,NavigationOrder.targetSlot(25f,60f,4,1))
        assertEquals(3,NavigationOrder.targetSlot(300f,60f,4,0))
        assertEquals(0,NavigationOrder.targetSlot(-40f,60f,4,3))
    }
    @Test fun navigationUsesEnabledListAndRetainsHome(){
        val original=Preferences(sections=listOf(Section.HOME,Section.GUIDE,Section.SETTINGS))
        val moved=original.moveSection(Section.SETTINGS,Section.HOME)
        assertEquals(listOf(Section.SETTINGS,Section.HOME,Section.GUIDE),moved.sections)
        assertEquals(moved,moved.setSection(Section.HOME,false))
        assertEquals(moved,moved.setSection(Section.GUIDE,false).setSection(Section.GUIDE,true))
        assertTrue(moved.swipeActionLabels)
    }
    @Test fun duplicateWarningConsidersQueuedCopiesAndOnlyAffectedGroups(){
        fun candidate(id:String)=Candidate(id,100,Kind.PHOTO,null,null,false)
        val a=DuplicateGroup("a",listOf(candidate("a1"),candidate("a2")))
        val b=DuplicateGroup("b",listOf(candidate("b1"),candidate("b2")))
        assertTrue(AnalysisRules.losesAllCopies(listOf(a,b),setOf("a1"),setOf("a1")))
        assertFalse(AnalysisRules.losesAllCopies(listOf(a,b),setOf("a1"),setOf("a1","a2")))
        assertFalse(AnalysisRules.losesAllCopies(listOf(a,b),emptySet(),emptySet()))
    }
}
