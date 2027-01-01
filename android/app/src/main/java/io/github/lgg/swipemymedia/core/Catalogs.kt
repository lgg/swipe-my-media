package io.github.lgg.swipemymedia.core

import java.time.Instant
import java.time.ZoneId
import java.time.YearMonth

data class Catalog(val id: String, val titleKey: String, val assets: List<Media>, val month: YearMonth? = null,
                   val number: Int? = null) {
    // Capture the catalog kind from its stable model key, never from current preferences or display text.
    val reviewGroupsByDate get() = titleKey != "month" && titleKey != "unknown_date"
    val unsorted get() = assets.count { it.decision == Decision.UNSORTED }
    val complete get() = unsorted == 0 && assets.isNotEmpty()
    val oldest get() = assets.mapNotNull { it.created }.minOrNull()
    val knownUnsortedBytes get() = assets.filter { it.decision == Decision.UNSORTED }.let { rows ->
        if (rows.any { it.bytes == null }) null else rows.fold(0L) { total,item ->
            val bytes=requireNotNull(item.bytes)
            if (Long.MAX_VALUE-total<bytes) Long.MAX_VALUE else total+bytes
        }
    }
}
object Catalogs {
    fun build(namespace: String, assets: List<Media>, mode: Mode, batches: List<List<String>> = emptyList(),
              zone: ZoneId = ZoneId.systemDefault()): List<Catalog> {
        val known = assets.associateBy { it.id }
        return when(mode) {
            Mode.ALL -> listOf(Catalog("$namespace/all","all",assets))
            Mode.MONTH -> assets.groupBy { media -> media.created?.let { YearMonth.from(Instant.ofEpochMilli(it).atZone(zone)) } }
                .map { (month, rows) -> Catalog("$namespace/month/${month ?: "unknown"}",if(month==null)"unknown_date" else "month",rows,month) }
            Mode.SIZE -> listOf(10,50,100).map {
                Catalog("$namespace/top/$it","top",MediaRules.largestRemaining(assets,it),number=it)
            }+ assets.groupBy { MediaRules.sizeBand(it.bytes) }.map { (band,rows) ->
                Catalog("$namespace/size/$band","size_$band",rows)
            }
            Mode.BATCH -> batches.mapIndexed { index, ids ->
                Catalog("$namespace/batch/${index+1}","batch",ids.mapNotNull{known[it]},number=index+1)
            }
        }
    }
    /** Home exposes the actual frozen Top-N session while it is in progress.
     * A completed prior snapshot is reviewable without preventing the next
     * largest-remaining session, and has a distinct card key. */
    fun withTopSnapshots(catalogs:List<Catalog>,media:List<Media>,snapshots:Map<String,List<String>>):List<Catalog>{
        val known=media.associateBy{it.id}
        return catalogs.flatMap{catalog->
            if(catalog.titleKey!="top")listOf(catalog)else{
                val snapshot=snapshots[catalog.id].orEmpty().distinct().mapNotNull{known[it]}
                if(snapshot.isEmpty())listOf(catalog)
                else if(snapshot.any{it.decision==Decision.UNSORTED})listOf(catalog.copy(assets=snapshot))
                else if(catalog.assets.isEmpty())listOf(catalog.copy(assets=snapshot))
                else listOf(catalog,catalog.copy(id=catalog.id+"/previous",assets=snapshot))
            }
        }
    }
    fun ordered(catalogs: List<Catalog>, order: CatalogOrder, seed:Long=0): List<Catalog> {
        val sorted = if(order==CatalogOrder.RANDOM) catalogs.sortedBy { it.id }.shuffled(kotlin.random.Random(seed)) else {
            val increasing=order==CatalogOrder.OLDEST || order==CatalogOrder.FEWEST || order==CatalogOrder.SMALLEST
            fun value(c:Catalog): Long?=when(order) {
                CatalogOrder.OLDEST,CatalogOrder.NEWEST -> c.oldest
                CatalogOrder.FEWEST,CatalogOrder.MOST -> c.unsorted.toLong()
                CatalogOrder.LARGEST,CatalogOrder.SMALLEST -> c.knownUnsortedBytes
                CatalogOrder.RANDOM -> null
            }
            val keys=catalogs.associate{it.id to value(it)}
            catalogs.sortedWith(Comparator { a,b ->
                val x=keys[a.id]; val y=keys[b.id]
                when {
                    x==null && y==null -> a.id.compareTo(b.id)
                    x==null -> 1
                    y==null -> -1
                    else -> (if(increasing)x.compareTo(y) else y.compareTo(x)).let{if(it==0)a.id.compareTo(b.id) else it}
                }
            })
        }
        return sorted.filterNot { it.complete } + sorted.filter { it.complete }
    }
}
