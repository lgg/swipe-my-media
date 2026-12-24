import Foundation
import BackgroundTasks
import UserNotifications
import Photos

enum ReminderSchedule{
    static let identifier="io.github.lgg.swipemymedia.threshold"
    static func register(){
        BGTaskScheduler.shared.register(forTaskWithIdentifier:identifier,using:nil){task in
            guard let refresh=task as? BGAppRefreshTask else{task.setTaskCompleted(success:false);return}
            run(refresh)
        }
    }
    static func configure(_ preferences:Preferences) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier:identifier)
        if !preferences.notificationEnabled{
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:[identifier])
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:[identifier])
            return
        }
        let request=BGAppRefreshTaskRequest(identifier:identifier)
        let calendar=Calendar.current
        var parts=DateComponents();parts.hour=preferences.notificationMinute/60;parts.minute=preferences.notificationMinute%60
        request.earliestBeginDate=calendar.nextDate(after:Date(),matching:parts,matchingPolicy:.nextTime)
        do{try BGTaskScheduler.shared.submit(request)}catch{}
    }
    static func run(_ task:BGAppRefreshTask){
        let execution=Task{
            do{
                let p=try PreferenceStore().read()
                guard p.notificationEnabled else{task.setTaskCompleted(success:true);return}
                configure(p)
                guard PhotoLibrary.authorization == .authorized else{task.setTaskCompleted(success:true);return}
                let auth=await UNUserNotificationCenter.current().notificationSettings()
                guard auth.authorizationStatus == .authorized || auth.authorizationStatus == .provisional else{task.setTaskCompleted(success:true);return}
                let db=try LibraryDatabase.persistent()
                let known=Dictionary(uniqueKeysWithValues:try db.assets().map{($0.id,$0)})
                var unsorted=0
                try PhotoLibrary().enumerate{rows,_,_ in
                    try Task.checkCancellation()
                    for row in rows{
                        let old=known[row.id]
                        if p.eligibility.permits(row.media(sync:p.systemFavorites)) && (old==nil || old?.confirmedTrash==true || old?.decision==Decision.unsorted.rawValue){unsorted+=1}
                    }
                }
                let day=Calendar.current.dateComponents([.day],from:Date(timeIntervalSince1970:0),to:Date()).day ?? 0
                let period=String(day/p.notificationFrequencyDays)
                let defaults=UserDefaults.standard
                if MediaRules.thresholdAlert(unsorted:unsorted,threshold:p.notificationThreshold,adequateAccess:true,scanComplete:true,enabled:p.notificationEnabled,period:period,previousPeriod:defaults.string(forKey:"threshold.period")){
                    let content=UNMutableNotificationContent();content.title=L("app_name");content.body=String(format:L("reminder_message"),unsorted);content.sound = .default
                    try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:identifier,content:content,trigger:nil))
                    defaults.set(period,forKey:"threshold.period")
                }
                task.setTaskCompleted(success:true)
            }catch{task.setTaskCompleted(success:false)}
        }
        task.expirationHandler={execution.cancel()}
    }
}
