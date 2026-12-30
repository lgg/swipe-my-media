package io.github.lgg.swipemymedia.platform

import android.app.PendingIntent
import android.content.ContentResolver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.provider.MediaStore.MediaColumns as MC
import android.provider.MediaStore
import io.github.lgg.swipemymedia.core.Kind
import io.github.lgg.swipemymedia.core.MediaDates
import io.github.lgg.swipemymedia.core.DateSource
import io.github.lgg.swipemymedia.core.ResolvedDate
import io.github.lgg.swipemymedia.data.AssetRow
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlin.coroutines.coroutineContext

data class Source(val relativePath: String = "DCIM/", val recursive: Boolean = true, val volume: String? = "external_primary") {
    init { require(relativePath.isNotEmpty() && relativePath.endsWith("/") && !relativePath.startsWith("/") && relativePath.split('/').none { it==".." || it=="." }) }
    fun contains(path: String) = if (recursive) path.startsWith(relativePath) else path == relativePath
    fun contains(row:AssetRow)=(volume==null||row.id.substringBefore(':')==volume)&&contains(row.source)
    fun visibleFile(path:String,name:String)=contains(path)&&path.split('/').none{it.startsWith(".")}&&!name.startsWith(".")
}

class MediaStoreLibrary(private val context: Context) {
    private val resolver: ContentResolver get() = context.contentResolver
    private fun isVideo(type: Int) = type == MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO

    data class MediaStamp(val version:String,val generation:Long)
    suspend fun snapshotStamp():Map<String,MediaStamp> = withContext(Dispatchers.IO){
        MediaStore.getExternalVolumeNames(context).associateWith{volume->
            MediaStamp(requireNotNull(MediaStore.getVersion(context,volume)){"Media volume unavailable"},MediaStore.getGeneration(context,volume))
        }.also{require(it.isNotEmpty()){"Media volumes unavailable"}}
    }
    fun volumeAvailable(volume:String)=volume in MediaStore.getExternalVolumeNames(context)
    suspend fun enumerate(source: Source,known:Map<String,AssetRow> = emptyMap(),onDiscovered:suspend (Int)->Unit={}, validate:suspend ()->Unit={}, onBatch: suspend (List<AssetRow>, Int) -> Unit): Int = withContext(Dispatchers.IO) {
        validate()
        val seen=HashSet<String>()
        var processed=0
        val projection = arrayOf(MC._ID, MC.RELATIVE_PATH, MC.DISPLAY_NAME, MC.MIME_TYPE, MC.DATE_TAKEN, MC.DATE_ADDED,
            MC.SIZE, MC.GENERATION_MODIFIED, MC.IS_FAVORITE, MediaStore.Files.FileColumns.MEDIA_TYPE, MC.DATE_MODIFIED)
        val volumes=MediaStore.getExternalVolumeNames(context).filter { source.volume==null||it==source.volume }.sorted()
        require(volumes.isNotEmpty()) { "Selected media volume is unavailable" }
        var discovered=0
        val now=System.currentTimeMillis()
        for (volume in volumes) {
            validate()
            val uri = MediaStore.Files.getContentUri(volume)
            // Escape the LIKE wildcard metacharacters, including a literal backslash.
            val escaped = source.relativePath.replace("\\","\\\\").replace("%","\\%").replace("_","\\_")
            val pathClause = if (source.recursive) "${MC.RELATIVE_PATH} LIKE ? ESCAPE '\\'" else "${MC.RELATIVE_PATH} = ?"
            val typeColumn=MediaStore.Files.FileColumns.MEDIA_TYPE
            val where = "($pathClause) AND ($typeColumn = ? OR $typeColumn = ?) AND ${MC.IS_TRASHED} = 0 AND ${MC.IS_PENDING} = 0"
            val args = arrayOf(if(source.recursive) "$escaped%" else source.relativePath,
                MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE.toString(),MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toString())
            val cursor = resolver.query(uri,projection,where,args,"${MC._ID} ASC") ?: error("Media index unavailable")
            cursor.use {
                // Count only eligible rows, not cursor rows that will be skipped below.
                // Multi-volume snapshots remain indeterminate until all volumes have been read.
                if(volumes.size==1){
                    while(it.moveToNext()){
                        coroutineContext.ensureActive()
                        val path=it.getString(1) ?: continue
                        val name=it.getString(2) ?: ""
                        if(source.visibleFile(path,name))discovered++
                    }
                    it.moveToPosition(-1)
                    validate();onDiscovered(discovered)
                }else onDiscovered(0)
                val batch=ArrayList<AssetRow>(256)
                while(it.moveToNext()) {
                    coroutineContext.ensureActive()
                    fun number(index:Int) = if(it.isNull(index)) null else it.getLong(index)
                    val id=it.getLong(0); val path=it.getString(1) ?: continue
                    val name=it.getString(2) ?: ""
                    if(!source.visibleFile(path,name)) continue
                    val video=isVideo(it.getInt(9))
                    val folder=path.lowercase().replace("_","").replace(" ","")
                    val lowerName=name.lowercase()
                    val kind=when {
                        video && (folder.contains("screenrecord") || lowerName.startsWith("screenrecord")) -> Kind.SCREEN_RECORDING
                        video -> Kind.VIDEO
                        folder.contains("screenshot") || lowerName.startsWith("screenshot") -> Kind.SCREENSHOT
                        else -> Kind.PHOTO
                    }
                    val itemUri=ContentUris.withAppendedId(if(video) MediaStore.Video.Media.getContentUri(volume) else MediaStore.Images.Media.getContentUri(volume),id)
                    val identity="$volume:$id:${number(5) ?: 0}"
                    if(!seen.add(identity))continue
                    val mime=it.getString(3) ?: ""
                    val revision=number(7)
                    val prior=known[identity]
                    val date=if(prior!=null&&revision!=null&&prior.revised==revision&&prior.dateSource!=DateSource.LEGACY.name){
                        ResolvedDate(prior.created,DateSource.valueOf(prior.dateSource))
                    }else MediaDates.resolve(number(4),number(5),number(10),now){embeddedDate(itemUri,video,mime)}
                    batch.add(AssetRow(identity,itemUri.toString(),path,name,mime,
                        kind.name,date.millis,number(5)?.takeIf{ n->n>0 },number(6)?.takeIf{ n->n>=0 },
                        revision,nativeFavorite=(number(8)==1L),dateSource=date.source.name))
                    processed++
                    if(batch.size==256) { validate();onBatch(batch.toList(),processed); batch.clear() }
                }
                if(batch.isNotEmpty()){validate();onBatch(batch,processed)}
            }
        }
        processed
    }

    fun durationMillis(row:AssetRow):Long?=try{
        resolver.query(Uri.parse(row.uri),arrayOf(MediaStore.Video.VideoColumns.DURATION),null,null,null)?.use{
            if(it.moveToFirst()&&!it.isNull(0))it.getLong(0).takeIf{n->n>0L}else null
        }
    }catch(_:Exception){null}

    fun reviewThumbnail(row:AssetRow):android.graphics.Bitmap?{
        if(!row.present)return null
        val uri=Uri.parse(row.uri)
        val video=row.kind==Kind.VIDEO.name||row.kind==Kind.SCREEN_RECORDING.name
        fun usable(bitmap:android.graphics.Bitmap?):Boolean{
            if(bitmap==null||bitmap.width==0||bitmap.height==0)return false
            if(!video)return true
            val readable=if(bitmap.config==android.graphics.Bitmap.Config.HARDWARE)bitmap.copy(android.graphics.Bitmap.Config.ARGB_8888,false)?:return false else bitmap
            return (1..4).any{x->(1..4).any{y->
                val pixel=readable.getPixel(readable.width*x/5,readable.height*y/5)
                android.graphics.Color.red(pixel)+android.graphics.Color.green(pixel)+android.graphics.Color.blue(pixel)>36
            }}
        }
        val thumbnail=try{resolver.loadThumbnail(uri,android.util.Size(320,320),null)}catch(_:Exception){null}
        if(usable(thumbnail))return thumbnail
        if(!video)return null
        // Some providers return a black first frame for a video; try a later actual frame,
        // never a fabricated preview. Keep the explicit video fallback if it is unavailable.
        val retriever=android.media.MediaMetadataRetriever()
        return try{
            retriever.setDataSource(context,uri)
            val midpoint=(retriever.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()?:0)*500
            retriever.getScaledFrameAtTime(midpoint,android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC,320,320).takeIf{usable(it)}
        }catch(_:Exception){null}finally{runCatching{retriever.release()}}
    }

    private fun embeddedDate(uri:Uri,video:Boolean,mime:String):Long?=try{
        if(video){
            val retriever=android.media.MediaMetadataRetriever()
            try{retriever.setDataSource(context,uri);MediaDates.video(retriever.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DATE))}
            finally{retriever.release()}
        }else if(mime in setOf("image/jpeg","image/heic","image/heif","image/png","image/webp","image/tiff")){
            resolver.openInputStream(uri)?.use{stream->
                val exif=android.media.ExifInterface(stream)
                MediaDates.exif(exif.getAttribute(android.media.ExifInterface.TAG_DATETIME_ORIGINAL),
                    exif.getAttribute("OffsetTimeOriginal"),java.time.ZoneId.systemDefault())
            }
        }else null
    }catch(_:Exception){null}

    data class NativeAlbum(val volume:String,val path:String,val cover:AssetRow?,val count:Int){
        val id get()=volume+":"+path
        val title get()=path.trimEnd('/').substringAfterLast('/')
    }
    suspend fun albums(selectedVolume:String,video:Boolean):List<NativeAlbum> = withContext(Dispatchers.IO){
        val directories=linkedMapOf<String,NativeAlbum>()
        val kind=MediaStore.Files.FileColumns.MEDIA_TYPE
        val allowed=if(video)listOf("DCIM/","Movies/","Pictures/")else listOf("DCIM/","Pictures/")
        for(volume in MediaStore.getExternalVolumeNames(context).filter{it==selectedVolume}){
            resolver.query(MediaStore.Files.getContentUri(volume),arrayOf(MC.RELATIVE_PATH,MC._ID,MC.DISPLAY_NAME,MC.MIME_TYPE,MC.DATE_ADDED,kind,MC.SIZE,MC.GENERATION_MODIFIED),
                "($kind = ? OR $kind = ?) AND ${MC.IS_TRASHED}=0 AND ${MC.IS_PENDING}=0",
                arrayOf(MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE.toString(),MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toString()),"${MC.DATE_ADDED} DESC")?.use{cursor->
                while(cursor.moveToNext()){
                    coroutineContext.ensureActive()
                    val path=cursor.getString(0)?:continue
                    val name=cursor.getString(2)?:""
                    if(!path.endsWith("/")||path.split('/').any{it.startsWith(".")}||name.startsWith(".")||allowed.none{path.startsWith(it)})continue
                    val prior=directories[path]
                    if(prior!=null){directories[path]=prior.copy(count=prior.count+1);continue}
                    val id=cursor.getLong(1)
                    val added=cursor.getLong(4)
                    val isVideo=isVideo(cursor.getInt(5))
                    val itemUri=ContentUris.withAppendedId(if(isVideo)MediaStore.Video.Media.getContentUri(volume)else MediaStore.Images.Media.getContentUri(volume),id)
                    val row=AssetRow("$volume:$id:$added",itemUri.toString(),path,name,cursor.getString(3)?:"",if(isVideo)Kind.VIDEO.name else Kind.PHOTO.name,null,added,cursor.getLong(6).takeIf{!cursor.isNull(6)},cursor.getLong(7).takeIf{!cursor.isNull(7)})
                    directories[path]=NativeAlbum(volume,path,row,1)
                }
            }
        }
        directories.values.toList()
    }

    // Only the system-owned trash request is used; there is deliberately no permanent-delete API.
    fun requestTrash(rows: Collection<AssetRow>): PendingIntent {
        require(rows.isNotEmpty())
        return MediaStore.createTrashRequest(resolver, rows.map { Uri.parse(it.uri) }, true)
    }
    fun requestFavorite(row: AssetRow,value: Boolean): PendingIntent =
        MediaStore.createFavoriteRequest(resolver,listOf(Uri.parse(row.uri)),value)
    fun requestWrite(row: AssetRow): PendingIntent =
        MediaStore.createWriteRequest(resolver,listOf(Uri.parse(row.uri)))

    data class Observation(val exists:Boolean,val trashed:Boolean,val path:String?,val hidden:Boolean=false,val favorite:Boolean?=null)
    suspend fun observeAsset(row:AssetRow):Observation = withContext(Dispatchers.IO){
        val params=android.os.Bundle().apply{putInt(MediaStore.QUERY_ARG_MATCH_TRASHED,MediaStore.MATCH_INCLUDE);putInt(MediaStore.QUERY_ARG_MATCH_PENDING,MediaStore.MATCH_INCLUDE)}
        val cursor=resolver.query(Uri.parse(row.uri),arrayOf(MC.IS_TRASHED,MC.RELATIVE_PATH,MC.DATE_ADDED,MC.DISPLAY_NAME,MC.IS_FAVORITE,MC.IS_PENDING),params,null)?:error("Media index unavailable")
        cursor.use {
            if(!it.moveToFirst())Observation(false,false,null)
            else if(row.added!=null&&!it.isNull(2)&&row.added!=it.getLong(2))Observation(false,false,null)
            else {
                val path=it.getString(1)
                val hidden=it.getInt(5)==1||path?.split('/')?.any{part->part.startsWith(".")}==true||it.getString(3)?.startsWith(".")==true
                Observation(true,it.getInt(0)==1,path,hidden,it.getInt(4)==1)
            }
        }
    }

    suspend fun verifyTrash(row:AssetRow):Boolean=observeAsset(row).let{it.exists&&it.trashed}
    suspend fun verifiedFavorite(row:AssetRow):Boolean?=observeAsset(row).let{if(it.exists&&!it.trashed&&!it.hidden)it.favorite else null}
    suspend fun moveAfterGrant(row: AssetRow,destination:String): Boolean = withContext(Dispatchers.IO) {
        val normalized=Source(destination).relativePath
        val uri=Uri.parse(row.uri)
        val observed=observeAsset(row)
        if(!observed.exists||observed.trashed||observed.hidden)return@withContext false
        if(observed.path!=normalized) {
            val values=ContentValues().apply { put(MediaStore.MediaColumns.RELATIVE_PATH,normalized) }
            if(resolver.update(uri,values,null,null)!=1) return@withContext false
        }
        observeAsset(row).let{it.exists&&!it.trashed&&!it.hidden&&it.path==normalized}
    }

    data class Digest(val sha256:String,val bytes:Long)
    suspend fun exactHash(row: AssetRow): Digest? = withContext(Dispatchers.IO) {
        val digest=java.security.MessageDigest.getInstance("SHA-256")
        val stream=resolver.openInputStream(Uri.parse(row.uri)) ?: return@withContext null
        var total=0L
        stream.use {
            val buffer=ByteArray(128*1024)
            while(true) {
                coroutineContext.ensureActive()
                val count=it.read(buffer)
                if(count<0) break
                if(count>0){digest.update(buffer,0,count);total+=count}
            }
        }
        Digest(digest.digest().joinToString("") { "%02x".format(it.toInt() and 255) },total)
    }
}
