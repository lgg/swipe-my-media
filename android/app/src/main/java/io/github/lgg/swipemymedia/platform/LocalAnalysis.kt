package io.github.lgg.swipemymedia.platform

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.util.Size
import io.github.lgg.swipemymedia.core.*
import io.github.lgg.swipemymedia.data.AssetRow
import io.github.lgg.swipemymedia.data.LibraryDatabase
import io.github.lgg.swipemymedia.data.AnalysisCacheRow
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlin.coroutines.coroutineContext

class LocalAnalysis(private val context:Context,private val library:MediaStoreLibrary){
    var unreadable=0;private set
    private val cache=LibraryDatabase.get(context).library()
    private fun candidate(row:AssetRow,sync:Boolean)=Candidate(row.id,row.bytes,Kind.valueOf(row.kind),row.created.takeUnless{row.dateSource==DateSource.ADDED.name||row.dateSource==DateSource.MODIFIED.name},row.added,
        if(sync)row.nativeFavorite else row.localFavorite,1)
    suspend fun duplicates(rows:List<AssetRow>,sync:Boolean,progress:suspend(Int,Int)->Unit):List<DuplicateGroup> = withContext(Dispatchers.IO){
        unreadable=0
        val candidates=rows.map{candidate(it,sync)}
        val eligible=if(candidates.any{it.bytes==null})candidates else AnalysisRules.duplicateCandidates(candidates).flatten()
        val known=rows.associateBy{it.id}
        val hashes=HashMap<String,String>()
        val verified=ArrayList<Candidate>()
        for((index,item)in eligible.withIndex()){
            coroutineContext.ensureActive()
            try{
                val row=known.getValue(item.id)
                val old=row.revised?.let{cache.analysis(row.id,it)}
                val digest=if(old?.digest!=null && old.verifiedBytes!=null)MediaStoreLibrary.Digest(old.digest,old.verifiedBytes)else library.exactHash(row)
                if(digest!=null){
                    hashes[item.id]=digest.sha256;verified.add(item.copy(bytes=digest.bytes))
                    row.revised?.let{cache.upsertAnalysis((old?:AnalysisCacheRow(row.id,it)).copy(digest=digest.sha256,verifiedBytes=digest.bytes))}
                }else{unreadable++}
            }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(_:Exception){unreadable++}
            progress(index+1,eligible.size)
        }
        AnalysisRules.exactGroups(verified,hashes)
    }
    suspend fun series(rows:List<AssetRow>,sync:Boolean,progress:suspend(Int,Int)->Unit):List<List<Candidate>> = withContext(Dispatchers.IO){
        unreadable=0
        val eligible=AnalysisRules.eligibleSeriesCandidates(rows.map{candidate(it,sync)})
        val known=rows.associateBy{it.id};val hashes=HashMap<String,Long>()
        for((index,item)in eligible.withIndex()){
            coroutineContext.ensureActive()
            try{
                val row=known.getValue(item.id)
                val old=row.revised?.let{cache.analysis(row.id,it)}
                if(old?.perceptual!=null){hashes[item.id]=old.perceptual;progress(index+1,eligible.size);continue}
                val thumb=context.contentResolver.loadThumbnail(Uri.parse(known.getValue(item.id).uri),Size(32,32),null)
                val hash=try{
                    val small=Bitmap.createScaledBitmap(thumb,8,8,true)
                    try{
                        val luminance=IntArray(64){i->val p=small.getPixel(i%8,i/8);(android.graphics.Color.red(p)*299+android.graphics.Color.green(p)*587+android.graphics.Color.blue(p)*114)/1000}
                        val average=luminance.average()
                        var value=0L;luminance.forEachIndexed{i,v->if(v>=average)value=value or (1L shl i)}
                        value
                    }finally{if(small!==thumb)small.recycle()}
                }finally{thumb.recycle()}
                coroutineContext.ensureActive()
                hashes[item.id]=hash
                row.revised?.let{cache.upsertAnalysis((old?:AnalysisCacheRow(row.id,it)).copy(perceptual=hash))}
            }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(_:Exception){unreadable++}
            progress(index+1,eligible.size)
        }
        AnalysisRules.series(eligible,hashes)
    }
}
