package io.github.lgg.swipemymedia.core

import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeFormatterBuilder
import java.time.temporal.ChronoField

// Catalog dates may fall back to a known import or modification date, but never claim capture provenance.
enum class DateSource { LEGACY, CAPTURE, EMBEDDED, ADDED, MODIFIED, UNKNOWN }
data class ResolvedDate(val millis:Long?,val source:DateSource)
object MediaDates {
    private const val DAY=86_400_000L
    private val first=Instant.parse("1900-01-01T00:00:00Z").toEpochMilli()
    fun validMillis(value:Long?,now:Long):Long?=value?.takeIf{it!=0L&&it>=first&&it<=now+DAY}
    fun seconds(value:Long?,now:Long):Long?=value?.takeIf{it>0&&it<=Long.MAX_VALUE/1000}?.let{validMillis(it*1000,now)}
    fun resolve(taken:Long?,added:Long?,modified:Long?,now:Long,embedded:()->Long?):ResolvedDate{
        validMillis(taken,now)?.let{return ResolvedDate(it,DateSource.CAPTURE)}
        validMillis(embedded(),now)?.let{return ResolvedDate(it,DateSource.EMBEDDED)}
        seconds(added,now)?.let{return ResolvedDate(it,DateSource.ADDED)}
        seconds(modified,now)?.let{return ResolvedDate(it,DateSource.MODIFIED)}
        return ResolvedDate(null,DateSource.UNKNOWN)
    }
    fun exif(original:String?,offset:String?,zone:ZoneId):Long?=try{
        if(original==null)null else{
            val date=LocalDateTime.parse(original,DateTimeFormatter.ofPattern("uuuu:MM:dd HH:mm:ss").withResolverStyle(java.time.format.ResolverStyle.STRICT))
            val source=if(offset.isNullOrBlank())zone else ZoneOffset.of(offset)
            date.atZone(source).toInstant().toEpochMilli()
        }
    }catch(_:Exception){null}
    fun video(raw:String?):Long? {
        if(raw.isNullOrBlank())return null
        return try{Instant.parse(raw).toEpochMilli()}catch(_:Exception){
            try{
                val pattern=DateTimeFormatterBuilder().appendPattern("uuuuMMdd'T'HHmmss")
                    .optionalStart().appendFraction(ChronoField.NANO_OF_SECOND,0,9,true).optionalEnd()
                    .appendOffsetId().toFormatter().withResolverStyle(java.time.format.ResolverStyle.STRICT)
                java.time.OffsetDateTime.parse(raw,pattern).toInstant().toEpochMilli()
            }catch(_:Exception){null}
        }
    }
}
