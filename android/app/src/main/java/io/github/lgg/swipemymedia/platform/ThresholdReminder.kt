package io.github.lgg.swipemymedia.platform

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.work.*
import io.github.lgg.swipemymedia.R
import io.github.lgg.swipemymedia.core.*
import io.github.lgg.swipemymedia.data.LibraryDatabase
import java.time.ZonedDateTime
import java.time.Duration
import java.time.LocalDate
import java.util.concurrent.TimeUnit

object ReminderSchedule {
    private const val name="threshold-reminder"
    const val channel="library_threshold"
    const val notification=12001
    fun configure(context:Context,p:Preferences){
        val manager=WorkManager.getInstance(context)
        if(!p.notificationEnabled){
            manager.cancelUniqueWork(name)
            context.getSystemService(NotificationManager::class.java).cancel(notification)
            return
        }
        val now=ZonedDateTime.now()
        var preferred=now.withHour(p.notificationMinute/60).withMinute(p.notificationMinute%60).withSecond(0).withNano(0)
        if(!preferred.isAfter(now))preferred=preferred.plusDays(1)
        val checked=context.getSharedPreferences("reminder-history",Context.MODE_PRIVATE).getLong("last-check",Long.MIN_VALUE)
        if(checked!=Long.MIN_VALUE){
            val earliest=LocalDate.ofEpochDay(checked).plusDays(p.notificationFrequencyDays.toLong())
            if(preferred.toLocalDate().isBefore(earliest))preferred=earliest.atTime(p.notificationMinute/60,p.notificationMinute%60).atZone(now.zone)
        }
        val work=PeriodicWorkRequestBuilder<ThresholdWorker>(p.notificationFrequencyDays.toLong(),TimeUnit.DAYS)
            .setInitialDelay(Duration.between(now,preferred).toMillis(),TimeUnit.MILLISECONDS).build()
        manager.enqueueUniquePeriodicWork(name,ExistingPeriodicWorkPolicy.UPDATE,work)
    }
}
class ThresholdWorker(context:Context,parameters:WorkerParameters):CoroutineWorker(context,parameters){
    override suspend fun doWork():Result{
        val p=PreferenceStore(applicationContext).read()
        if(!p.notificationEnabled)return Result.success()
        if(Build.VERSION.SDK_INT>=33 && applicationContext.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)return Result.success()
        val mediaAccess=if(Build.VERSION.SDK_INT>=33){
            applicationContext.checkSelfPermission(Manifest.permission.READ_MEDIA_IMAGES)==PackageManager.PERMISSION_GRANTED &&
                (!p.includeVideos||applicationContext.checkSelfPermission(Manifest.permission.READ_MEDIA_VIDEO)==PackageManager.PERMISSION_GRANTED)
        }else applicationContext.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE)==PackageManager.PERMISSION_GRANTED
        if(!mediaAccess)return Result.success()
        val db=LibraryDatabase.get(applicationContext).library()
        var unsorted=0
        fun current():Boolean{val latest=PreferenceStore(applicationContext).read();return latest.notificationEnabled&&latest.eligibility==p.eligibility&&latest.source==p.source&&latest.sourceVolume==p.sourceVolume&&latest.recursive==p.recursive}
        try{
            MediaStoreLibrary(applicationContext).enumerate(Source(p.source,p.recursive,p.sourceVolume),validate={if(!current())throw kotlinx.coroutines.CancellationException("Reminder scope changed")}){batch,_->
                if(!current())throw kotlinx.coroutines.CancellationException("Reminder scope changed")
                val known=db.assets(batch.map{it.id}).associateBy{it.id}
                for(row in batch){
                    val old=known[row.id]
                    if(p.eligibility.permits(row.media(p.systemFavorites))&&(old==null||old.confirmedTrash||old.decision==Decision.UNSORTED.name))unsorted++
                }
            }
        }catch(e:kotlinx.coroutines.CancellationException){throw e}
        catch(_:Exception){return Result.success()}
        val latest=PreferenceStore(applicationContext).read()
        if(!latest.notificationEnabled||latest.eligibility!=p.eligibility||latest.source!=p.source||latest.sourceVolume!=p.sourceVolume||latest.recursive!=p.recursive)return Result.success()
        val day=LocalDate.now().toEpochDay()
        val preferences=applicationContext.getSharedPreferences("reminder-history",Context.MODE_PRIVATE)
        val lastCheck=preferences.getLong("last-check",Long.MIN_VALUE)
        if(lastCheck!=Long.MIN_VALUE&&day-lastCheck<latest.notificationFrequencyDays)return Result.success()
        if(!preferences.edit().putLong("last-check",day).commit())return Result.success()
        val last=preferences.getLong("last-alert",Long.MIN_VALUE)
        if(unsorted>latest.notificationThreshold&&(last==Long.MIN_VALUE||day-last>=latest.notificationFrequencyDays)){
            val manager=applicationContext.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel(ReminderSchedule.channel,applicationContext.getString(R.string.notification_enabled),NotificationManager.IMPORTANCE_DEFAULT))
            if(!preferences.edit().putLong("last-alert",day).commit())return Result.success()
            if(!PreferenceStore(applicationContext).read().notificationEnabled)return Result.success()
            manager.notify(ReminderSchedule.notification,NotificationCompat.Builder(applicationContext,ReminderSchedule.channel)
                .setSmallIcon(R.drawable.notification_icon)
                .setContentTitle(applicationContext.getString(R.string.app_name))
                .setContentText(applicationContext.getString(R.string.reminder_message,unsorted))
                .setAutoCancel(true).build())
        }
        return Result.success()
    }
}
