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
