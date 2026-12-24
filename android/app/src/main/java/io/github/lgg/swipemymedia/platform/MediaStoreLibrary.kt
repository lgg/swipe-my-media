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
import io.github.lgg.swipemymedia.data.AssetRow
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlin.coroutines.coroutineContext

data class Source(val relativePath: String = "DCIM/", val recursive: Boolean = true, val volume: String? = "external_primary") {
    init { require(relativePath.isNotEmpty() && relativePath.endsWith("/") && !relativePath.startsWith("/") && relativePath.split('/').none { it==".." || it=="." }) }
    fun contains(path: String) = if (recursive) path.startsWith(relativePath) else path == relativePath
    fun contains(row:AssetRow)=(volume==null||row.id.substringBefore(':')==volume)&&contains(row.source)
}

class MediaStoreLibrary(private val context: Context) {
    private val resolver: ContentResolver get() = context.contentResolver
    private fun isVideo(type: Int) = type == MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO

    suspend fun enumerate(source: Source, onBatch: suspend (List<AssetRow>, Int) -> Unit): Int = withContext(Dispatchers.IO) {
        var processed=0
        val projection = arrayOf(MC._ID, MC.RELATIVE_PATH, MC.DISPLAY_NAME, MC.MIME_TYPE, MC.DATE_TAKEN, MC.DATE_ADDED,
            MC.SIZE, MC.GENERATION_MODIFIED, MC.IS_FAVORITE, MediaStore.Files.FileColumns.MEDIA_TYPE)
        for (volume in MediaStore.getExternalVolumeNames(context).filter { source.volume==null||it==source.volume }.sorted()) {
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
                val batch=ArrayList<AssetRow>(256)
                while(it.moveToNext()) {
                    coroutineContext.ensureActive()
                    fun number(index:Int) = if(it.isNull(index)) null else it.getLong(index)
                    val id=it.getLong(0); val path=it.getString(1) ?: continue
                    val name=it.getString(2) ?: ""
                    if(!source.contains(path) || path.split('/').any { part -> part.startsWith(".") } || name.startsWith(".")) continue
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
                    batch.add(AssetRow("$volume:$id:${number(5) ?: 0}",itemUri.toString(),path,name,it.getString(3) ?: "",
                        kind.name,number(4)?.takeIf{ n->n>0 },number(5)?.takeIf{ n->n>0 },number(6)?.takeIf{ n->n>=0 },
                        number(7),nativeFavorite=(number(8)==1L)))
                    processed++
                    if(batch.size==256) { onBatch(batch.toList(),processed); batch.clear() }
                }
                if(batch.isNotEmpty()) onBatch(batch,processed)
            }
        }
        processed
    }

    suspend fun albums(selectedVolume:String):List<String> = withContext(Dispatchers.IO){
        val directories=linkedSetOf<String>()
        val kind=MediaStore.Files.FileColumns.MEDIA_TYPE
        for(volume in MediaStore.getExternalVolumeNames(context).filter{it==selectedVolume}){
            resolver.query(MediaStore.Files.getContentUri(volume),arrayOf(MC.RELATIVE_PATH),
                "($kind = ? OR $kind = ?) AND ${MC.IS_TRASHED}=0 AND ${MC.IS_PENDING}=0",
                arrayOf(MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE.toString(),MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toString()),null)?.use{cursor->
                while(cursor.moveToNext()){
                    coroutineContext.ensureActive()
                    val path=cursor.getString(0) ?: continue
                    if(path.endsWith("/")&&!path.split('/').any{it.startsWith(".")}&&(path.startsWith("DCIM/")||path.startsWith("Pictures/")||path.startsWith("Movies/")))directories.add(path)
                }
            }
        }
        directories.toList()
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

    data class Observation(val exists:Boolean,val trashed:Boolean,val path:String?)
    suspend fun observeAsset(row:AssetRow):Observation = withContext(Dispatchers.IO){
        val params=android.os.Bundle().apply{putInt(MediaStore.QUERY_ARG_MATCH_TRASHED,MediaStore.MATCH_INCLUDE);putInt(MediaStore.QUERY_ARG_MATCH_PENDING,MediaStore.MATCH_INCLUDE)}
        val cursor=resolver.query(Uri.parse(row.uri),arrayOf(MC.IS_TRASHED,MC.RELATIVE_PATH,MC.DATE_ADDED),params,null)?:error("Media index unavailable")
        cursor.use {
            if(!it.moveToFirst())Observation(false,false,null)
            else if(row.added!=null&&!it.isNull(2)&&row.added!=it.getLong(2))Observation(false,false,null)
            else Observation(true,it.getInt(0)==1,it.getString(1))
        }
    }

    suspend fun verifyTrash(row: AssetRow): Boolean = withContext(Dispatchers.IO) {
        val params=android.os.Bundle().apply {
            putInt(MediaStore.QUERY_ARG_MATCH_TRASHED, MediaStore.MATCH_INCLUDE)
        }
        resolver.query(Uri.parse(row.uri),arrayOf(MediaStore.MediaColumns.IS_TRASHED),params,null)?.use {
            it.moveToFirst() && it.getInt(0)==1
        } ?: false
    }
    suspend fun verifiedFavorite(row: AssetRow): Boolean? = withContext(Dispatchers.IO) {
        resolver.query(Uri.parse(row.uri),arrayOf(MediaStore.MediaColumns.IS_FAVORITE),null,null,null)?.use {
            if(it.moveToFirst()) it.getInt(0)==1 else null
        }
    }
    suspend fun moveAfterGrant(row: AssetRow,destination:String): Boolean = withContext(Dispatchers.IO) {
        val normalized=Source(destination).relativePath
        val uri=Uri.parse(row.uri)
        if(row.source!=normalized) {
            val values=ContentValues().apply { put(MediaStore.MediaColumns.RELATIVE_PATH,normalized) }
            if(resolver.update(uri,values,null,null)!=1) return@withContext false
        }
        resolver.query(uri,arrayOf(MediaStore.MediaColumns.RELATIVE_PATH),null,null,null)?.use {
            it.moveToFirst() && it.getString(0)==normalized
        } ?: false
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
