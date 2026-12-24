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
        try{
            MediaStoreLibrary(applicationContext).enumerate(Source(p.source,p.recursive,p.sourceVolume)){batch,_->
                for(row in batch){
                    val old=db.asset(row.id)
                    if(p.eligibility.permits(row.media(p.systemFavorites))&&(old==null||old.confirmedTrash||old.decision==Decision.UNSORTED.name))unsorted++
                }
            }
        }catch(e:kotlinx.coroutines.CancellationException){throw e}
        catch(_:Exception){return Result.success()}
        val period=ZonedDateTime.now().toLocalDate().toEpochDay()/p.notificationFrequencyDays
        val preferences=applicationContext.getSharedPreferences("reminder-history",Context.MODE_PRIVATE)
        val last=preferences.getString("period",null)
        val key=period.toString()
        if(MediaRules.thresholdAlert(unsorted,p.notificationThreshold,true,true,p.notificationEnabled,key,last)){
            val manager=applicationContext.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel(ReminderSchedule.channel,applicationContext.getString(R.string.notification_enabled),NotificationManager.IMPORTANCE_DEFAULT))
            if(!preferences.edit().putString("period",key).commit())return Result.success()
            manager.notify(ReminderSchedule.notification,NotificationCompat.Builder(applicationContext,ReminderSchedule.channel)
                .setSmallIcon(R.drawable.notification_icon)
                .setContentTitle(applicationContext.getString(R.string.app_name))
                .setContentText(applicationContext.getString(R.string.reminder_message,unsorted))
                .setAutoCancel(true).build())
        }
        return Result.success()
    }
}
