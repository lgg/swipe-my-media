package io.github.lgg.swipemymedia.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

enum class Mark { HOME, TRASH, STATS, SETTINGS, GUIDE, HISTORY, AWARD, BACK, UNDO, MORE, KEEP, ALBUM, SKIP, FAVORITE, EMPTY, GRID, LIST, SHUFFLE, SERIES, DUPLICATES, SEARCH, MUTE, SOUND, PLAY, PAUSE, ADD, CLOSE, REORDER, CHECK_CIRCLE, BOOKMARK, CHEVRON, DOWN, SCAN, MONITOR, VIDEO, DETAILED, FEEDBACK, STAR }
@Composable fun AppIcon(mark:Mark,label:String,modifier:Modifier=Modifier,color:Color=LocalContentColor.current) {
    Canvas(modifier.size(24.dp).semantics{contentDescription=label}) {
        scale(size.width/24f,size.height/24f,pivot=Offset.Zero) {
            val stroke=Stroke(width=1.75f,cap=StrokeCap.Round,join=StrokeJoin.Round)
            fun line(x:Float,y:Float,x2:Float,y2:Float)=drawLine(color,Offset(x,y),Offset(x2,y2),1.75f,StrokeCap.Round)
            fun path(vararg points:Float,close:Boolean=false){
                val p=Path();p.moveTo(points[0],points[1])
                for(i in 2 until points.size step 2)p.lineTo(points[i],points[i+1])
                if(close)p.close();drawPath(p,color,style=stroke)
            }
            fun rect(x:Float,y:Float,w:Float,h:Float,r:Float=2f)=drawRoundRect(color,Offset(x,y),Size(w,h),androidx.compose.ui.geometry.CornerRadius(r),style=stroke)
            when(mark){
                Mark.HOME->{rect(3f,3f,18f,18f,4f);path(6f,16f,10f,11f,14f,15f,18f,9f);drawCircle(color,1.4f,Offset(8f,7f))}
                Mark.TRASH->{path(6f,7f,7f,20f,17f,20f,18f,7f);line(4f,7f,20f,7f);path(9f,7f,9f,4f,15f,4f,15f,7f);line(10f,10f,10f,17f);line(14f,10f,14f,17f)}
                Mark.STATS->{rect(3f,3f,18f,18f,4f);line(7f,16f,7f,13f);line(12f,16f,12f,8f);line(17f,16f,17f,11f)}
                Mark.SETTINGS->{line(4f,6f,20f,6f);line(4f,12f,20f,12f);line(4f,18f,20f,18f);listOf(Offset(9f,6f),Offset(15f,12f),Offset(10f,18f)).forEach{drawCircle(color,2.1f,it)}}
                Mark.GUIDE->{path(3f,4f,10f,5f,12f,7f,14f,5f,21f,4f,21f,19f,14f,20f,12f,22f,10f,20f,3f,19f,close=true);line(12f,8f,12f,19f)}
                Mark.HISTORY->{drawCircle(color,8f,Offset(12f,12f),style=stroke);path(12f,7f,12f,12f,16f,14f);line(4f,4f,4f,9f);line(4f,4f,9f,4f)}
                Mark.AWARD->{path(12f,3f,17f,6f,20f,12f,17f,17f,12f,20f,7f,17f,4f,12f,7f,6f,close=true);path(9f,12f,11f,14f,15f,10f)}
                Mark.BACK->{path(12f,5f,5f,12f,12f,19f);line(5f,12f,21f,12f)}
                Mark.UNDO->{path(9f,4f,3f,10f,9f,16f);val p=Path();p.moveTo(3f,10f);p.cubicTo(22f,4f,24f,20f,13f,20f);drawPath(p,color,style=stroke)}
                Mark.MORE->{listOf(5f,12f,19f).forEach{drawCircle(color,1.7f,Offset(it,12f))}}
                Mark.KEEP->{rect(3f,3f,18f,18f,5f);path(7f,12f,10f,15f,17f,8f)}
                Mark.ALBUM->{path(3f,7f,3f,20f,21f,20f,21f,7f,13f,7f,11f,4f,3f,4f,close=true);line(8f,13f,16f,13f);line(12f,9f,12f,17f)}
                Mark.SKIP->{path(4f,5f,14f,12f,4f,19f,close=true);line(19f,5f,19f,19f)}
                Mark.FAVORITE->{val p=Path();p.moveTo(12f,20f);p.cubicTo(-1f,12f,3f,3f,9f,5f);p.lineTo(12f,8f);p.lineTo(15f,5f);p.cubicTo(21f,3f,25f,12f,12f,20f);drawPath(p,color,style=stroke)}
                Mark.EMPTY->{rect(4f,5f,16f,14f,4f);line(8f,15f,16f,9f)}
                Mark.GRID->{for(x in listOf(3f,13f))for(y in listOf(3f,13f))rect(x,y,8f,8f)}
                Mark.LIST->{for(y in listOf(5f,12f,19f)){drawCircle(color,1.5f,Offset(5f,y));line(9f,y,21f,y)}}
                Mark.SHUFFLE->{path(3f,6f,8f,6f,16f,18f,21f,18f);path(17f,14f,21f,18f,17f,22f);path(3f,18f,8f,18f,16f,6f,21f,6f);path(17f,2f,21f,6f,17f,10f)}
                Mark.SERIES->{rect(2f,5f,9f,14f);rect(13f,5f,9f,14f);path(4f,15f,7f,10f,9f,14f);path(15f,15f,18f,10f,20f,14f)}
                Mark.DUPLICATES->{rect(3f,3f,13f,13f);rect(8f,8f,13f,13f)}
                Mark.SEARCH->{drawCircle(color,6f,Offset(10f,10f),style=stroke);line(15f,15f,21f,21f)}
                Mark.MUTE,Mark.SOUND->{path(3f,9f,7f,9f,12f,5f,12f,19f,7f,15f,3f,15f,close=true);if(mark==Mark.MUTE){line(16f,9f,21f,15f);line(21f,9f,16f,15f)}else{path(15f,8f,18f,12f,15f,16f);path(19f,5f,22f,12f,19f,19f)}}
                Mark.PLAY->path(6f,4f,20f,12f,6f,20f,close=true)
                Mark.PAUSE->{line(9f,5f,9f,19f);line(15f,5f,15f,19f)}
                Mark.ADD->{line(5f,12f,19f,12f);line(12f,5f,12f,19f)}
                Mark.CLOSE->{line(6f,6f,18f,18f);line(18f,6f,6f,18f)}
                Mark.CHECK_CIRCLE->{drawCircle(color,9f,Offset(12f,12f),style=stroke);path(7f,12f,10f,15f,17f,8f)}
                Mark.BOOKMARK->path(6f,3f,18f,3f,18f,21f,12f,17f,6f,21f,close=true)
                Mark.CHEVRON->path(9f,5f,16f,12f,9f,19f)
                Mark.DOWN->path(6f,9f,12f,15f,18f,9f)
                Mark.SCAN->{path(3f,8f,3f,3f,8f,3f);path(16f,3f,21f,3f,21f,8f);path(21f,16f,21f,21f,16f,21f);path(8f,21f,3f,21f,3f,16f)}
                Mark.MONITOR->{rect(3f,4f,18f,13f);path(10f,7f,15f,10.5f,10f,14f,close=true);line(12f,17f,12f,21f);line(8f,21f,16f,21f)}
                Mark.VIDEO->{rect(3f,5f,12f,14f);path(15f,10f,21f,6f,21f,18f,15f,14f)}
                Mark.DETAILED->{rect(3f,3f,18f,13f);line(6f,19f,18f,19f);line(9f,22f,15f,22f)}
                Mark.FEEDBACK->{path(3f,4f,21f,4f,21f,17f,10f,17f,4f,22f,4f,17f,3f,17f,close=true);line(7f,9f,17f,9f);line(7f,13f,14f,13f)}
                Mark.STAR->{path(12f,2f,15f,8.5f,22f,9f,17f,14f,18.5f,21f,12f,17.5f,5.5f,21f,7f,14f,2f,9f,9f,8.5f,close=true)}
                Mark.REORDER->{for(y in listOf(7f,12f,17f))line(5f,y,19f,y)}
            }
        }
    }
}
