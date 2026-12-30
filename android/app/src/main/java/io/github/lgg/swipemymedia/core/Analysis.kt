package io.github.lgg.swipemymedia.core

data class Candidate(val id:String,val bytes:Long?,val kind:Kind,val created:Long?,val added:Long?,val favorite:Boolean,val albumMemberships:Int=0)
data class DuplicateGroup(val digest:String,val items:List<Candidate>){
    val suggested:Candidate get()=items.sortedWith(compareByDescending<Candidate>{it.favorite}.thenByDescending{it.albumMemberships}.thenBy{it.added?:Long.MAX_VALUE}.thenBy{it.id}).first()
    val extraBytes:Long? get()=suggested.bytes?.let{it*(items.size-1L)}
}
object AnalysisRules {
    /** Warn only about affected groups where every known copy is selected or already unavailable/queued. */
    fun losesAllCopies(groups:List<DuplicateGroup>,selected:Set<String>,surviving:Set<String>):Boolean =
        groups.any{group->group.items.any{it.id in selected}&&group.items.none{it.id in surviving&&it.id !in selected}}
    fun duplicateCandidates(assets:List<Candidate>)=assets.filter{it.bytes!=null&&it.bytes>0}.groupBy{Pair(it.bytes,it.kind==Kind.VIDEO||it.kind==Kind.SCREEN_RECORDING)}.values.filter{it.size>1}
    fun exactGroups(candidates:List<Candidate>,hashes:Map<String,String>):List<DuplicateGroup> =
        candidates.filter{!hashes[it.id].isNullOrEmpty()}.groupBy{Pair(it.bytes,hashes.getValue(it.id))}
            .values.filter{it.size>1}.map{DuplicateGroup(hashes.getValue(it.first().id),it)}
    private fun near(later:Long,earlier:Long):Boolean= later>=earlier && (earlier>Long.MAX_VALUE-15_000 || later<=earlier+15_000)
    fun eligibleSeriesCandidates(all:List<Candidate>):List<Candidate>{
        val dated=all.filter{it.created!=null&&(it.kind==Kind.PHOTO||it.kind==Kind.SCREENSHOT)}.sortedWith(compareBy<Candidate>{it.created}.thenBy{it.id})
        return dated.filterIndexed{index,item->
            val date=requireNotNull(item.created)
            dated.getOrNull(index-1)?.created?.let{near(date,it)}==true ||
                dated.getOrNull(index+1)?.created?.let{near(it,date)}==true
        }
    }
    fun series(candidates:List<Candidate>,hashes:Map<String,Long>):List<List<Candidate>>{
        val sorted=candidates.filter{it.kind==Kind.PHOTO||it.kind==Kind.SCREENSHOT}.filter{it.created!=null&&it.id in hashes}
            .sortedWith(compareBy<Candidate>{it.created}.thenBy{it.id})
        val result=mutableListOf<MutableList<Candidate>>()
        for(candidate in sorted){
            val last=result.lastOrNull()
            var match=false
            if(last!=null)for(old in last.asReversed()){
                if(!near(requireNotNull(candidate.created),requireNotNull(old.created)))break
                if(java.lang.Long.bitCount(hashes.getValue(candidate.id) xor hashes.getValue(old.id))<=8){match=true;break}
            }
            if(match&&last!=null)last.add(candidate)else result.add(mutableListOf(candidate))
        }
        return result.filter{it.size>1}
    }
}

enum class DuelChoice { LEFT, RIGHT, BOTH, SKIP }
data class DuelStep(val champion:String,val next:Int,val retained:Set<String> = emptySet(),val untouched:Set<String> = emptySet())
data class DuelState(val step:DuelStep,val undo:List<DuelStep> = emptyList(),val selected:Set<String> = emptySet()){
    fun choose(ids:List<String>,choice:DuelChoice):DuelState{
        require(step.next in 1 until ids.size && step.champion in ids)
        val a=step.champion;val b=ids[step.next]
        val next=when(choice){
            DuelChoice.LEFT -> step.copy(next=step.next+1,untouched=step.untouched-a-b)
            DuelChoice.RIGHT -> step.copy(champion=b,next=step.next+1,untouched=step.untouched-a-b)
            DuelChoice.BOTH -> step.copy(champion=b,next=step.next+1,retained=step.retained+a,untouched=step.untouched-a-b)
            DuelChoice.SKIP -> step.copy(next=step.next+1,untouched=(step.untouched+b+(if(step.next==1)setOf(a)else emptySet()))-step.retained)
        }
        val result=DuelState(next,undo+step)
        return if(next.next==ids.size)result.copy(selected=result.proposed(ids))else result
    }
    fun reverse()=if(undo.isEmpty())this else DuelState(undo.last(),undo.dropLast(1))
    val winners get()=(step.retained+step.champion)-step.untouched
    fun proposed(ids:List<String>)=ids.toSet()-winners-step.untouched
    companion object{fun start(ids:List<String>)=DuelState(DuelStep(ids.first(),1))}
}
class DuelStore(context:android.content.Context){
    private val prefs=context.getSharedPreferences("duel-checkpoints",android.content.Context.MODE_PRIVATE)
    private fun encodeStep(step:DuelStep)=org.json.JSONObject().put("champion",step.champion).put("next",step.next).put("retained",org.json.JSONArray(step.retained.toList())).put("untouched",org.json.JSONArray(step.untouched.toList()))
    private fun readSet(j:org.json.JSONArray)= (0 until j.length()).map{j.getString(it)}.toSet()
    private fun decodeStep(j:org.json.JSONObject)=DuelStep(j.getString("champion"),j.getInt("next"),readSet(j.getJSONArray("retained")),readSet(j.getJSONArray("untouched")))
    fun read(key:String,ids:List<String>):DuelState=try{
        val j=org.json.JSONObject(requireNotNull(prefs.getString(key,null)))
        val step=decodeStep(j.getJSONObject("step"))
        val history=j.getJSONArray("undo")
        val state=DuelState(step,(0 until history.length()).map{decodeStep(history.getJSONObject(it))},readSet(j.getJSONArray("selected")))
        val validIDs=ids.toHashSet()
        fun valid(s:DuelStep)=s.next in 1..ids.size && s.champion in validIDs && (s.retained+s.untouched).all{it in validIDs}
        require(valid(step)&&state.undo.all(::valid)&&state.selected.all{it in validIDs})
        state
    }catch(_:Exception){DuelState.start(ids)}
    fun save(key:String,state:DuelState){
        val data=org.json.JSONObject().put("step",encodeStep(state.step)).put("undo",org.json.JSONArray(state.undo.map{encodeStep(it)})).put("selected",org.json.JSONArray(state.selected.toList()))
        check(prefs.edit().putString(key,data.toString()).commit())
    }
    fun clear(key:String){prefs.edit().remove(key).apply()}
}
