package io.github.lgg.swipemymedia.core

/** A route entry has an identity separate from its destination, so Back restores
 * the state of that visit even after visiting the same screen along another path. */
enum class Destination(val section:Section?=null) {
    HOME(Section.HOME), QUEUE(Section.DELETION_QUEUE), STATISTICS(Section.STATISTICS),
    SETTINGS(Section.SETTINGS), GUIDE(Section.GUIDE), HISTORY(Section.HISTORY),
    ACHIEVEMENTS(Section.ACHIEVEMENTS), VIEWER, SORTED, DUPLICATES, SERIES, SETUP;
    companion object {
        fun main(section:Section)=entries.first{it.section==section}
    }
}
data class NavigationEntry(val id:Long,val destination:Destination)
data class NavigationHistory(val entries:List<NavigationEntry> = listOf(NavigationEntry(0,Destination.HOME)),val nextID:Long=1) {
    val current get()=entries.last()
    val canBack get()=entries.size>1
    val section get()=entries.last{it.destination.section!=null}.destination.section!!
    fun push(destination:Destination):NavigationHistory =
        if(current.destination==destination)this else copy(entries=entries+NavigationEntry(nextID,destination),nextID=nextID+1)
    fun pop():NavigationHistory=if(canBack)copy(entries=entries.dropLast(1))else this

    // Only durable routes are restored after process death. Catalog/analysis
    // sessions are backed by the database, not an unbounded SavedState bundle.
    // Reopen the catalog to resume saved sorting decisions and queue membership.
    fun durableEntries():ArrayList<String> = ArrayList(entries.filter{it.destination.section!=null||it.destination==Destination.SETUP}
        .map{"${it.id}:${it.destination.name}"})

    companion object {
        fun restore(saved:List<String>?,nextHint:Long=1):NavigationHistory {
            val parsed=saved.orEmpty().mapNotNull{value->
                val id=value.substringBefore(':').toLongOrNull()?:return@mapNotNull null
                val destination=Destination.entries.find{it.name==value.substringAfter(':')}?:return@mapNotNull null
                NavigationEntry(id,destination)
            }.filter{it.destination.section!=null||it.destination==Destination.SETUP}
            if(parsed.isEmpty()||parsed.first().destination!=Destination.HOME||parsed.map{it.id}.distinct().size!=parsed.size)return NavigationHistory()
            return NavigationHistory(parsed,maxOf(nextHint,parsed.maxOf{it.id}+1))
        }
    }
}

/** A live viewer retains its original membership when another route resets assets.
 * The database still owns actual decisions; this only repairs presentation order. */
data class ViewerQueueState(val queue:List<String>,val skipped:List<String>,val reviewed:Set<String>){
    fun afterReset(members:List<String>,resetIDs:Set<String>):ViewerQueueState {
        val affected=resetIDs.intersect(members.toSet()+queue)
        if(affected.isEmpty())return this
        return ViewerQueueState(
            (queue+members.filter{it in affected}).distinct(),
            skipped.filterNot{it in affected},
            reviewed-affected
        )
    }
}

/** A nested route pauses the remaining time rather than restarting or dropping the limit. */
object ShuffleClock {
    fun remaining(deadline:Long?,now:Long):Long?=deadline?.let{(it-now).coerceAtLeast(0L)}
}
