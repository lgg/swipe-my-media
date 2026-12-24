package io.github.lgg.swipemymedia.core

data class Candidate(val id:String,val bytes:Long?,val kind:Kind,val created:Long?,val added:Long?,val favorite:Boolean,val albumMemberships:Int=0)
data class DuplicateGroup(val digest:String,val items:List<Candidate>){
    val suggested:Candidate get()=items.sortedWith(compareByDescending<Candidate>{it.favorite}.thenByDescending{it.albumMemberships}.thenBy{it.added?:Long.MAX_VALUE}.thenBy{it.id}).first()
    val extraBytes:Long? get()=suggested.bytes?.let{it*(items.size-1L)}
}
object AnalysisRules {
    fun duplicateCandidates(assets:List<Candidate>)=assets.filter{it.bytes!=null&&it.bytes>0}.groupBy{Pair(it.bytes,it.kind==Kind.VIDEO||it.kind==Kind.SCREEN_RECORDING)}.values.filter{it.size>1}
    fun exactGroups(candidates:List<Candidate>,hashes:Map<String,String>):List<DuplicateGroup> =
        candidates.filter{!hashes[it.id].isNullOrEmpty()}.groupBy{Pair(it.bytes,hashes.getValue(it.id))}
            .values.filter{it.size>1}.map{DuplicateGroup(hashes.getValue(it.first().id),it)}
    fun series(candidates:List<Candidate>,hashes:Map<String,Long>):List<List<Candidate>>{
        val sorted=candidates.filter{it.kind==Kind.PHOTO||it.kind==Kind.SCREENSHOT}.filter{it.created!=null&&it.id in hashes}
            .sortedWith(compareBy<Candidate>{it.created}.thenBy{it.id})
        val result=mutableListOf<MutableList<Candidate>>()
        for(candidate in sorted){
            val last=result.lastOrNull()
            if(last!=null&&last.any{old->requireNotNull(candidate.created)-requireNotNull(old.created) in 0..15_000 &&
                java.lang.Long.bitCount(hashes.getValue(candidate.id) xor hashes.getValue(old.id))<=8})last.add(candidate)
            else result.add(mutableListOf(candidate))
        }
        return result.filter{it.size>1}
    }
}
