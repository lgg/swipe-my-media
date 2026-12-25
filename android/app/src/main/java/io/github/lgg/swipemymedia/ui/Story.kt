package io.github.lgg.swipemymedia.ui

import android.content.Context
import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color as AColor
import android.graphics.Paint
import android.graphics.RectF
import android.os.Build
import android.provider.MediaStore
import androidx.core.content.FileProvider
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import io.github.lgg.swipemymedia.*
import io.github.lgg.swipemymedia.R
import io.github.lgg.swipemymedia.data.LifetimeRow
import io.github.lgg.swipemymedia.core.Kind
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.launch

object StoryImage{
    fun render(context:Context,variant:Int,rows:List<LifetimeRow>):Bitmap{
        val image=Bitmap.createBitmap(1080,1920,Bitmap.Config.ARGB_8888)
        val canvas=Canvas(image)
        val emerald=AColor.rgb(38,185,106)
        val background=when(variant){1->emerald;2->AColor.rgb(250,250,250);else->AColor.BLACK}
        val foreground=if(variant==2)AColor.rgb(24,24,27)else if(variant==1)AColor.BLACK else AColor.rgb(231,231,231)
        canvas.drawColor(background)
        val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply{textAlign=Paint.Align.CENTER}
        fun text(value:String,y:Float,size:Float,color:Int=foreground,bold:Boolean=false){
            paint.color=color;paint.textSize=size;paint.typeface=if(bold)android.graphics.Typeface.DEFAULT_BOLD else android.graphics.Typeface.DEFAULT
            if(paint.measureText(value)>900f)paint.textSize=size*900f/paint.measureText(value)
            canvas.drawText(value,540f,y,paint)
        }
        val icon=BitmapFactory.decodeResource(context.resources,R.drawable.app_icon)
        canvas.drawBitmap(icon,null,RectF(464f,104f,616f,256f),paint);icon.recycle()
        text(context.getString(R.string.app_name),326f,44f,bold=true)
        val headline=context.getString(when(variant){1->R.string.story_emerald;2->R.string.story_white;else->R.string.story_amoled})
        val words=headline.split(" ");val lines=mutableListOf<String>();var line=""
        paint.textSize=74f
        for(word in words){val next=if(line.isEmpty())word else "$line $word";if(paint.measureText(next)>870&&line.isNotEmpty()){lines.add(line);line=word}else line=next}
        if(line.isNotEmpty())lines.add(line)
        lines.forEachIndexed{i,v->text(v,450f+i*94f,74f,bold=true)}
        val statColor=if(variant==1)AColor.rgb(231,231,231)else foreground
        if(variant==1){paint.color=AColor.rgb(24,24,27);canvas.drawRoundRect(90f,730f,990f,1800f,54f,54f,paint)}
        text(java.text.NumberFormat.getIntegerInstance().format(rows.count{it.sorted}),970f,140f,emerald.takeIf{variant!=1&&variant!=2}?:statColor,true)
        text(context.getString(R.string.sorted),1050f,44f,statColor)
        text(bytesText(knownVolume(rows)) ?: context.getString(R.string.unknown_size),1280f,116f,statColor,true)
        text(context.getString(R.string.sent_to_trash),1360f,44f,statColor)
        val photos=rows.count{it.trashed&&(it.kind==Kind.PHOTO.name||it.kind==Kind.SCREENSHOT.name)}
        val videos=rows.count{it.trashed&&(it.kind==Kind.VIDEO.name||it.kind==Kind.SCREEN_RECORDING.name)}
        text(context.getString(R.string.story_photos,photos),1530f,55f,statColor)
        text(context.getString(R.string.story_videos,videos),1630f,55f,statColor)
        return image
    }
    fun share(context:Context,image:Bitmap){
        val directory=File(context.cacheDir,"stories").apply{mkdirs()}
        val file=File(directory,"swipe-my-media-story.png")
        file.outputStream().use{check(image.compress(Bitmap.CompressFormat.PNG,100,it))}
        val uri=FileProvider.getUriForFile(context,context.packageName+".files",file)
        context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply{type="image/png";putExtra(Intent.EXTRA_STREAM,uri);addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)},null))
    }
    fun save(context:Context,image:Bitmap){
        val values=ContentValues().apply{put(MediaStore.MediaColumns.DISPLAY_NAME,"Swipe My Media story ${System.currentTimeMillis()}.png");put(MediaStore.MediaColumns.MIME_TYPE,"image/png");put(MediaStore.MediaColumns.RELATIVE_PATH,"Pictures/Swipe My Media/");put(MediaStore.MediaColumns.IS_PENDING,1)}
        val uri=context.contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values) ?: error("No export destination")
        try{
            context.contentResolver.openOutputStream(uri)?.use{check(image.compress(Bitmap.CompressFormat.PNG,100,it))}?:error("Unable to write export")
            context.contentResolver.update(uri,ContentValues().apply{put(MediaStore.MediaColumns.IS_PENDING,0)},null,null)
        }catch(e:Exception){
            // Only our own failed, unpublished export is cleaned up, never user library media.
            context.contentResolver.delete(uri,null,null);throw e
        }
    }
}
@Composable fun StoryDialog(c:AppController,dismiss:()->Unit){
    val context=LocalContext.current;val scope=rememberCoroutineScope()
    val pager=rememberPagerState{3}
    val images=remember(c.lifetime){(0..2).map{StoryImage.render(context,it,c.lifetime)}}
    AlertDialog(onDismissRequest=dismiss,text={
        HorizontalPager(pager){page->Image(images[page].asImageBitmap(),stringResource(R.string.story_preview),Modifier.fillMaxWidth().height(440.dp))}
    },confirmButton={TextButton({try{StoryImage.share(context,images[pager.currentPage])}catch(_:Exception){c.problem=R.string.error_native}}){Text(stringResource(R.string.share))}},
        dismissButton={TextButton({scope.launch{try{withContext(Dispatchers.IO){StoryImage.save(context,images[pager.currentPage])}}catch(_:Exception){c.problem=R.string.error_native}}}){Text(stringResource(R.string.save))}})
}
