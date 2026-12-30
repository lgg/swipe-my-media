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
        let now=Date()
        let next=calendar.nextDate(after:now,matching:parts,matchingPolicy:.nextTime)
        if let checked=UserDefaults.standard.object(forKey:"threshold.lastCheck") as? Date,
           let earliest=calendar.date(byAdding:.day,value:preferences.notificationFrequencyDays,to:calendar.startOfDay(for:checked)),
           let preferred=calendar.date(bySettingHour:preferences.notificationMinute/60,minute:preferences.notificationMinute%60,second:0,of:earliest),let next{
            request.earliestBeginDate=max(next,preferred)
        }else{request.earliestBeginDate=next}
        do{try BGTaskScheduler.shared.submit(request)}catch{}
    }
    static func run(_ task:BGAppRefreshTask){
        let execution=Task{
            do{
                let p=try PreferenceStore().read()
                guard p.notificationEnabled else{task.setTaskCompleted(success:true);return}
                defer{if let current=try? PreferenceStore().read(){configure(current)}}
                guard PhotoLibrary.authorization == .authorized else{task.setTaskCompleted(success:true);return}
                let auth=await UNUserNotificationCenter.current().notificationSettings()
                guard auth.authorizationStatus == .authorized || auth.authorizationStatus == .provisional else{task.setTaskCompleted(success:true);return}
                let current=try PreferenceStore().read()
                guard current.notificationEnabled,current.eligibility==p.eligibility else{task.setTaskCompleted(success:true);return}
                let db=try LibraryDatabase.persistent()
                let known=Dictionary(uniqueKeysWithValues:try db.assets().map{($0.id,$0)})
                var unsorted=0
                let library=PhotoLibrary()
                try library.enumerate(library.visibleAssets()){rows,_,_ in
                    try Task.checkCancellation()
                    let latest=try PreferenceStore().read()
                    guard latest.notificationEnabled,latest.eligibility==p.eligibility else{throw CancellationError()}
                    for row in rows{
                        let old=known[row.id]
                        if p.eligibility.permits(row.media(sync:p.systemFavorites)) && (old==nil || old?.confirmedTrash==true || old?.decision==Decision.unsorted.rawValue){unsorted+=1}
                    }
                }
                try Task.checkCancellation()
                let latest=try PreferenceStore().read()
                guard latest.notificationEnabled,latest.eligibility==p.eligibility,PhotoLibrary.authorization == .authorized else{task.setTaskCompleted(success:true);return}
                let defaults=UserDefaults.standard
                let calendar=Calendar.current
                let day=calendar.startOfDay(for:Date())
                func elapsed(_ key:String)->Bool{
                    guard let prior=defaults.object(forKey:key) as? Date else{return true}
                    return (calendar.dateComponents([.day],from:calendar.startOfDay(for:prior),to:day).day ?? 0)>=latest.notificationFrequencyDays
                }
                guard elapsed("threshold.lastCheck")else{task.setTaskCompleted(success:true);return}
                defaults.set(day,forKey:"threshold.lastCheck")
                if unsorted>latest.notificationThreshold && elapsed("threshold.lastAlert"){
                    let content=UNMutableNotificationContent();content.title=L("app_name");content.body=String(format:L("reminder_message"),unsorted);content.sound = .default
                    guard try PreferenceStore().read().notificationEnabled else{task.setTaskCompleted(success:true);return}
                    try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:identifier,content:content,trigger:nil))
                    defaults.set(day,forKey:"threshold.lastAlert")
                }
                task.setTaskCompleted(success:true)
            }catch{task.setTaskCompleted(success:false)}
        }
        task.expirationHandler={execution.cancel()}
    }
}
