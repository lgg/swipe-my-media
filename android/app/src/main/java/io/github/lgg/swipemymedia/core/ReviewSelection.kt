package io.github.lgg.swipemymedia.core

import java.time.Instant
import java.time.YearMonth
import java.time.ZoneId

/** Date and ID selection rules shared by both review surfaces. The selected ID
 * set survives presentation/filter changes; confirmation is an immutable subset. */
object ReviewSelection {
    fun month(created:Long?,zone:ZoneId=ZoneId.systemDefault()):YearMonth? =
        created?.let{YearMonth.from(Instant.ofEpochMilli(it).atZone(zone))}
    fun period(created:Long?,zone:ZoneId=ZoneId.systemDefault()):String=month(created,zone)?.toString()?:"unknown"
    fun validPeriod(requested:String?,available:Collection<String>):String?=requested?.takeIf{it in available}
    fun selectVisible(selected:Set<String>,visible:Set<String>,valid:Set<String>):Set<String> =
        selected.intersect(valid)+visible.intersect(valid)
    fun confirmation(snapshot:Set<String>,valid:Set<String>):Set<String> = snapshot.intersect(valid)
    fun hidden(selected:Set<String>,visible:Set<String>):Int=(selected-visible).size
}
