package io.github.lgg.swipemymedia.core
import android.content.Context
class CompletionTracker(context:Context){
    private val data=context.getSharedPreferences("completion-cycles",Context.MODE_PRIVATE)
    fun check(source:String,progress:MediaRules.Progress,credible:Boolean):Boolean{
        if(!credible)return false
        val key="closed:"+source
        if(!progress.complete){
            if(progress.total>0&&progress.processed<progress.total)data.edit().putBoolean(key,false).apply()
            return false
        }
        if(data.getBoolean(key,false))return false
        return data.edit().putBoolean(key,true).putInt("cycles",data.getInt("cycles",0)+1).commit()
    }
    val offers get()=data.getInt("offers",0)
    val cycles get()=data.getInt("cycles",0)
    fun recordOffer():Int{
        val value=offers+1
        check(data.edit().putInt("offers",value).commit())
        return value
    }
}

// Unlock definitions are internal; only persisted unlocked keys enter the UI.
object AchievementRules {
    fun earned(sorted:Int,trashBytes:Long,catalogs:Int,cycles:Int):Set<String> = buildSet {
        listOf(100,500,1000,5000,10000,25000,50000,100000).filter{sorted>=it}.forEach{add("sorted:$it")}
        listOf(100_000_000L,1_000_000_000L,5_000_000_000L,10_000_000_000L,25_000_000_000L,50_000_000_000L,100_000_000_000L).filter{trashBytes>=it}.forEach{add("volume:$it")}
        listOf(1,5,10,25,50,100).filter{catalogs>=it}.forEach{add("catalog:$it")}
        if(cycles>=1)add("completion:1")
        if(cycles>=2)add("completion:2")
    }
}
class AchievementStore(context:Context){
    private val prefs=context.getSharedPreferences("achievement-unlocks",Context.MODE_PRIVATE)
    val unlocked get()=prefs.getStringSet("unlocked",emptySet())!!.toSet()
    fun update(earned:Set<String>):Set<String>{
        val previous=unlocked
        val added=earned-previous
        if(added.isNotEmpty())check(prefs.edit().putStringSet("unlocked",previous+added).commit())
        return added
    }
}
