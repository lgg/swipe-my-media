@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class, androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
package io.github.lgg.swipemymedia.ui

import android.app.PendingIntent
import android.graphics.Bitmap
import android.net.Uri
import android.util.Size
import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import io.github.lgg.swipemymedia.platform.MediaStoreLibrary
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import io.github.lgg.swipemymedia.*
import io.github.lgg.swipemymedia.R
import io.github.lgg.swipemymedia.core.*
import io.github.lgg.swipemymedia.data.AssetRow
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.abs
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.style.TextDecoration

@Composable fun SwipeTheme(prefs:Preferences,content:@Composable () -> Unit){
    val dark=when(prefs.theme){Theme.SYSTEM->isSystemInDarkTheme();Theme.AMOLED->true;Theme.LIGHT->false}
    val accent=Color(prefs.accent)
    // Keep the selected palette swatch; darken only interactive foregrounds on light surfaces.
    val foregroundAccent=if(dark)accent else readableAccent(accent)
    val scheme=if(dark)darkColorScheme(primary=foregroundAccent,background=Color.Black,surface=Color(0xff18181b),
        onBackground=Color(0xffe7e7e7),onSurface=Color(0xffe7e7e7),onPrimary=Color.Black,
        secondaryContainer=Color(0xff303038),onSecondaryContainer=Color(0xffe7e7e7),
        onSurfaceVariant=Color(0xffb7b7bf))
        else lightColorScheme(primary=foregroundAccent,background=Color(0xfffafafa),surface=Color.White,onBackground=Color(0xff18181b),onSurface=Color(0xff18181b),onPrimary=Color.White,
        secondaryContainer=Color(0xffe6e7ea),onSecondaryContainer=Color(0xff18181b),
        onSurfaceVariant=Color(0xff494950))
    MaterialTheme(colorScheme=scheme){
        // MaterialTheme alone does not provide LocalContentColor for bare layouts.
        Surface(color=scheme.background,contentColor=scheme.onBackground,modifier=Modifier.fillMaxSize(),content=content)
    }
}
internal fun readableAccent(accent:Color):Color {
    var color=accent
    while((1.05f)/(color.luminance()+0.05f)<4.8f){
        color=Color(color.red*0.9f,color.green*0.9f,color.blue*0.9f)
    }
    return color
}
fun Section.label()=when(this){Section.HOME->R.string.home;Section.DELETION_QUEUE->R.string.deletion_queue;Section.STATISTICS->R.string.statistics;Section.SETTINGS->R.string.settings;Section.GUIDE->R.string.guide;Section.HISTORY->R.string.history;Section.ACHIEVEMENTS->R.string.achievements}
fun Section.icon()=when(this){Section.HOME->Mark.HOME;Section.DELETION_QUEUE->Mark.TRASH;Section.STATISTICS->Mark.STATS;Section.SETTINGS->Mark.SETTINGS;Section.GUIDE->Mark.GUIDE;Section.HISTORY->Mark.HISTORY;Section.ACHIEVEMENTS->Mark.AWARD}
fun Action.label()=when(this){Action.KEEP->R.string.keep;Action.ALBUM->R.string.album;Action.SKIP->R.string.skip;Action.TRASH->R.string.trash;Action.FAVORITE->R.string.favorite;Action.NONE->R.string.none}
fun Action.icon()=when(this){Action.KEEP->Mark.KEEP;Action.ALBUM->Mark.ALBUM;Action.SKIP->Mark.SKIP;Action.TRASH->Mark.TRASH;Action.FAVORITE->Mark.FAVORITE;Action.NONE->Mark.EMPTY}
fun Action.tint()=when(this){Action.KEEP->Color(0xff26b96a);Action.ALBUM->Color(0xff409cff);Action.SKIP->Color(0xffff9f0a);Action.TRASH->Color(0xffff453a);Action.FAVORITE->Color(0xfff472b6);Action.NONE->Color.Gray}
fun Scope.label()=when(this){Scope.ALL->R.string.all;Scope.SCREENSHOTS->R.string.screenshots;Scope.SCREEN_RECORDINGS->R.string.screen_recordings;Scope.VIDEOS->R.string.videos}
fun Mode.label()=when(this){Mode.MONTH->R.string.month;Mode.SIZE->R.string.size;Mode.BATCH->R.string.batch;Mode.ALL->R.string.ungrouped}
fun Order.label()=when(this){Order.OLDEST->R.string.oldest;Order.NEWEST->R.string.newest;Order.LARGEST->R.string.largest;Order.SMALLEST->R.string.smallest;Order.RANDOM->R.string.random}
fun CatalogOrder.label()=when(this){CatalogOrder.OLDEST->R.string.oldest;CatalogOrder.NEWEST->R.string.newest;CatalogOrder.LARGEST->R.string.largest;CatalogOrder.SMALLEST->R.string.smallest;CatalogOrder.FEWEST->R.string.fewest;CatalogOrder.MOST->R.string.most;CatalogOrder.RANDOM->R.string.random}
@Composable fun SmallIcon(mark:Mark,label:Int,enabled:Boolean=true,click:()->Unit){IconButton(onClick=click,enabled=enabled){AppIcon(mark,stringResource(label),color=LocalContentColor.current)}}
fun knownVolume(rows:List<io.github.lgg.swipemymedia.data.LifetimeRow>):Long? {
    val trashed=rows.filter{it.trashed}
    return if(trashed.isNotEmpty()&&trashed.none{it.trashBytes!=null})null else trashed.sumOf{it.trashBytes?:0}
}
@Composable fun dateTimeText(epochMillis:Long,prefs:Preferences):String {
    val context=LocalContext.current
    val date=java.util.Date(epochMillis)
    val d=if(prefs.dateFormat=="automatic")android.text.format.DateFormat.getDateFormat(context) else java.text.SimpleDateFormat(prefs.dateFormat,java.util.Locale.getDefault())
    val t=if(prefs.timeFormat=="automatic")android.text.format.DateFormat.getTimeFormat(context) else java.text.SimpleDateFormat(if(prefs.timeFormat=="24")"HH:mm" else "h:mm a",java.util.Locale.getDefault())
    return d.format(date)+" "+t.format(date)
}
fun bytesText(value:Long?):String?=value?.let{
    val scales=listOf("B","KB","MB","GB","TB")
    var n=it.toDouble();var idx=0
    while(n>=1000 && idx<scales.lastIndex){n/=1000;idx++}
    java.text.NumberFormat.getNumberInstance().apply{maximumFractionDigits=if(idx==0)0 else 1}.format(n)+" "+scales[idx]
}
@Composable fun Catalog.title():String=when(titleKey){
    "month"->month?.format(DateTimeFormatter.ofPattern("LLLL yyyy")) ?: stringResource(R.string.unknown_date)
    "unknown_date"->stringResource(R.string.unknown_date)
    "top"->stringResource(R.string.top,number?:0)
    "batch"->stringResource(R.string.batch_number,number?:0)
    "size_gb"->stringResource(R.string.size_gb)
    "size_100mb"->stringResource(R.string.size_100mb)
    "size_10mb"->stringResource(R.string.size_10mb)
    "size_small"->stringResource(R.string.size_small)
    "size_unknown"->stringResource(R.string.unknown_size)
    "shuffle"->stringResource(R.string.shuffle)
    else->stringResource(R.string.all)
}
@Composable fun <T> Choice(title:String,values:List<T>,selected:T,label:@Composable (T) -> String,choose:(T)->Unit){
    var expanded by remember{mutableStateOf(false)}
    Box {
        Row(verticalAlignment=Alignment.CenterVertically){
            if(title.isNotBlank())Text(title,modifier=Modifier.weight(1f),style=MaterialTheme.typography.bodyMedium)
            OutlinedButton(onClick={expanded=true},shape=RoundedCornerShape(10.dp)){Text(label(selected));Spacer(Modifier.width(6.dp));AppIcon(Mark.DOWN,"",Modifier.size(16.dp))}
        }
        DropdownMenu(expanded=expanded,onDismissRequest={expanded=false}){
            values.forEach{item->val chosen=item==selected;DropdownMenuItem(text={Text(label(item),color=if(chosen)MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface)},trailingIcon={if(chosen)AppIcon(Mark.KEEP,"",Modifier.size(20.dp),MaterialTheme.colorScheme.primary)},modifier=Modifier.semantics{this.selected=chosen},onClick={choose(item);expanded=false})}
        }
    }
}
@Composable fun SwipeApp(c:AppController,access:Boolean,requestAccess:()->Unit,native:(PendingIntent)->Unit,chooseDirectory:()->Unit){
    var wizard by remember{mutableStateOf(false)}
    var analysisMode by remember{mutableStateOf<Boolean?>(null)}
    LaunchedEffect(c.rows,c.pending,c.scanComplete,c.prefs.includeVideos,c.prefs.includeScreenshots,c.prefs.includeRecordings){c.checkCompletion(access)}
    if(!c.prefs.onboarded || wizard){
        Wizard(c,requestAccess,chooseDirectory){c.settings{it.copy(onboarded=true)};wizard=false}
        ProblemDialog(c)
        return
    }
    Box(Modifier.fillMaxSize()){
    if(!access&&(c.activeCatalog!=null||c.reviewSorted!=null)){
        Column(Modifier.fillMaxSize().padding(24.dp),verticalArrangement=Arrangement.Center,horizontalAlignment=Alignment.CenterHorizontally){Text(stringResource(R.string.access));Button(requestAccess){Text(stringResource(R.string.grant_access))};TextButton({c.exit();c.reviewSorted=null}){Text(stringResource(R.string.back))}}
    }else if(c.reviewSorted!=null){
        SortedReview(c,c.reviewSorted!!){c.reviewSorted=null}
    }else if(analysisMode!=null){
        AnalysisReview(c,analysisMode!!){analysisMode=null}
    }else if(c.activeCatalog!=null){
        Viewer(c,native)
    }else{
        Scaffold(
            topBar={
                SectionHeader(c)
            },
            bottomBar={if(c.prefs.bottomNavigation)NavigationBar(containerColor=MaterialTheme.colorScheme.surface){
                c.prefs.sections.forEach{section->NavigationBarItem(
                    selected=c.section==section,onClick={c.section=section},icon={AppIcon(section.icon(),stringResource(section.label()))},
                    label={Text(stringResource(section.label()))},alwaysShowLabel=false,
                    colors=NavigationBarItemDefaults.colors(selectedIconColor=MaterialTheme.colorScheme.onSecondaryContainer,selectedTextColor=MaterialTheme.colorScheme.onSurface,indicatorColor=MaterialTheme.colorScheme.secondaryContainer,unselectedIconColor=MaterialTheme.colorScheme.onSurfaceVariant))
                }
            }}
        ){padding->
            Box(Modifier.fillMaxSize().padding(padding)){
                when(c.section){
                    Section.HOME->if(access)Home(c){analysisMode=it}else Column(Modifier.align(Alignment.Center),horizontalAlignment=Alignment.CenterHorizontally){Text(stringResource(R.string.access));Button(requestAccess){Text(stringResource(R.string.grant_access))}}
                    Section.DELETION_QUEUE->TrashQueue(c,native)
                    Section.STATISTICS->Statistics(c)
                    Section.SETTINGS->Settings(c,chooseDirectory,requestAccess,{wizard=true})
                    Section.GUIDE->Guide(c)
                    Section.HISTORY->LazyColumn(Modifier.fillMaxSize().padding(16.dp),verticalArrangement=Arrangement.spacedBy(12.dp)){
                        if(c.history.isEmpty())item{Text(stringResource(R.string.no_history))}
                        items(c.history,key={it.seq}){h->Row(verticalAlignment=Alignment.CenterVertically){AppIcon(Action.valueOf(h.action).icon(),stringResource(Action.valueOf(h.action).label()));Spacer(Modifier.width(10.dp));Column{Text(stringResource(Action.valueOf(h.action).label()));Text(dateTimeText(h.eventTime,c.prefs),style=MaterialTheme.typography.bodySmall);if(h.undone||h.invalidated)Text(stringResource(if(h.undone)R.string.action_undone else R.string.undo_unavailable),style=MaterialTheme.typography.labelSmall)}}}
                    }
                    Section.ACHIEVEMENTS->Achievements(c)
                }
            }
        }
    }
    if(c.prefs.achievements&&c.prefs.achievementAnimation)AnimatedVisibility(c.achievementNotice,modifier=Modifier.align(Alignment.TopCenter).padding(top=8.dp),enter=fadeIn(),exit=fadeOut()){
        Surface(shape=RoundedCornerShape(22.dp),color=MaterialTheme.colorScheme.surface,tonalElevation=4.dp){Row(Modifier.padding(12.dp),verticalAlignment=Alignment.CenterVertically){AppIcon(Mark.AWARD,stringResource(R.string.achievement_unlocked));Spacer(Modifier.width(6.dp));Text(stringResource(R.string.achievement_unlocked))}}
    }
    }
    if(c.celebrate)AlertDialog(onDismissRequest={c.celebrate=false},title={Text(stringResource(R.string.library_complete))},confirmButton={if(c.prefs.stories)TextButton({c.offerStory()}){Text(stringResource(R.string.share))}else TextButton({c.celebrate=false}){Text(stringResource(R.string.dismiss))}},dismissButton={TextButton({c.celebrate=false}){Text(stringResource(R.string.dismiss))}})
    if(c.story)StoryDialog(c){c.story=false}
    if(c.stopStoryPrompt&&!c.story&&!c.celebrate)AlertDialog(onDismissRequest={c.stopStoryPrompt=false},text={Text(stringResource(R.string.stop_story))},confirmButton={TextButton({c.settings{it.copy(stories=false)};c.stopStoryPrompt=false}){Text(stringResource(R.string.confirm))}},dismissButton={TextButton({c.stopStoryPrompt=false}){Text(stringResource(R.string.cancel))}})
    ProblemDialog(c)
}
@Composable private fun ProblemDialog(c:AppController){
    c.problem?.let{message->AlertDialog(onDismissRequest={c.problem=null},text={Text(stringResource(message))},confirmButton={TextButton({c.problem=null}){Text(stringResource(R.string.dismiss))}})}
}
@Composable private fun SectionHeader(c:AppController){
    BoxWithConstraints(Modifier.fillMaxWidth()){
        val fontScale=androidx.compose.ui.platform.LocalDensity.current.fontScale
        val inline=c.prefs.bottomNavigation||maxWidth>=20.dp+48.dp*(c.prefs.sections.size+1)+140.dp*fontScale
        var menu by remember{mutableStateOf(false)}
        Column{
            Row(Modifier.fillMaxWidth().padding(start=16.dp,end=4.dp,top=6.dp,bottom=6.dp),verticalAlignment=Alignment.CenterVertically){
                Text(stringResource(c.section.label()),style=MaterialTheme.typography.titleLarge,modifier=Modifier.weight(1f))
                if(!c.prefs.bottomNavigation&&inline)c.prefs.sections.forEach{section->SmallIcon(section.icon(),section.label()){c.section=section}}
                Box{SmallIcon(Mark.MORE,R.string.overflow){menu=true}
                    DropdownMenu(menu,{menu=false}){Section.entries.forEach{section->DropdownMenuItem(text={Text(stringResource(section.label()))},onClick={c.section=section;menu=false})}}
                }
            }
            if(!c.prefs.bottomNavigation&&!inline)Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal=16.dp),horizontalArrangement=Arrangement.Center){
                c.prefs.sections.forEach{section->SmallIcon(section.icon(),section.label()){c.section=section}}
            }
        }
    }
}
@Composable fun Home(c:AppController,analysis:(Boolean)->Unit){
    val overall=MediaRules.progress(c.media,c.pending.size,c.scanComplete,c.adequateAccess)
    val ratio=if(overall.total==0)0f else overall.processed.toFloat()/overall.total
    val catalogs=c.catalogs.filter{!c.prefs.hideCompleted || !it.complete}
    var scopePrompt by remember{mutableStateOf<Scope?>(null)}
    LazyVerticalGrid(columns=if(c.prefs.grid)GridCells.Adaptive(150.dp)else GridCells.Fixed(1),
        modifier=Modifier.fillMaxSize().padding(horizontal=16.dp),
        verticalArrangement=Arrangement.spacedBy(8.dp),horizontalArrangement=Arrangement.spacedBy(8.dp)){
        item(key="home-header",span={GridItemSpan(maxLineSpan)}){
        Column(Modifier.fillMaxWidth()){
        Summary(c)
        Spacer(Modifier.height(16.dp))
        Row(horizontalArrangement=Arrangement.spacedBy(8.dp)){
            OutlinedButton(onClick={c.start(c.shuffleCatalog(),true)},modifier=Modifier.weight(1f)){AppIcon(Mark.SHUFFLE,stringResource(R.string.shuffle));Text(stringResource(R.string.shuffle),modifier=Modifier.padding(start=8.dp))}
        }
        Row(horizontalArrangement=Arrangement.spacedBy(8.dp)){
            OutlinedButton(onClick={analysis(false)},modifier=Modifier.weight(1f)){AppIcon(Mark.SERIES,stringResource(R.string.series));Spacer(Modifier.width(8.dp));Text(stringResource(R.string.series))}
            OutlinedButton(onClick={analysis(true)},modifier=Modifier.weight(1f)){AppIcon(Mark.DUPLICATES,stringResource(R.string.duplicates));Spacer(Modifier.width(8.dp));Text(stringResource(R.string.duplicates))}
        }
        BoxWithConstraints(Modifier.fillMaxWidth()){
            val columns=if(maxWidth<330.dp||androidx.compose.ui.platform.LocalDensity.current.fontScale>1.3f)2 else 4
            Column(verticalArrangement=Arrangement.spacedBy(4.dp)){
                Scope.entries.chunked(columns).forEach{scopes->Row(horizontalArrangement=Arrangement.spacedBy(4.dp)){
                    scopes.forEach{scope->val chosen=c.scope==scope
                        Surface(Modifier.weight(1f).clip(RoundedCornerShape(10.dp)).clickable{
                            val excluded=when(scope){Scope.ALL->false;Scope.SCREENSHOTS->!c.prefs.includeScreenshots;Scope.VIDEOS->!c.prefs.includeVideos;Scope.SCREEN_RECORDINGS->!c.prefs.includeRecordings||!c.prefs.includeVideos}
                            if(excluded)scopePrompt=scope else c.selectScope(scope)
                        },shape=RoundedCornerShape(10.dp),color=if(chosen)MaterialTheme.colorScheme.secondaryContainer else MaterialTheme.colorScheme.surface){
                            Column(Modifier.fillMaxWidth().heightIn(min=56.dp).padding(5.dp),horizontalAlignment=Alignment.CenterHorizontally){
                                AppIcon(when(scope){Scope.ALL->Mark.SERIES;Scope.SCREENSHOTS->Mark.SCAN;Scope.SCREEN_RECORDINGS->Mark.MONITOR;Scope.VIDEOS->Mark.VIDEO},stringResource(scope.label()),color=if(chosen)MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
                                Text(stringResource(scope.label()),style=MaterialTheme.typography.labelSmall,textAlign=androidx.compose.ui.text.style.TextAlign.Center)
                            }
                        }
                    }
                }}
            }
        }
        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(4.dp,Alignment.CenterHorizontally),verticalAlignment=Alignment.CenterVertically){
            SmallIcon(if(c.prefs.grid)Mark.LIST else Mark.GRID,if(c.prefs.grid)R.string.list else R.string.grid){c.settings{it.copy(grid=!it.grid)}}
            Choice("",Mode.entries,c.prefs.mode,{stringResource(it.label())}){c.settings{p->p.copy(mode=it)}}
            Choice("",CatalogOrder.entries,c.prefs.catalogOrder,{stringResource(it.label())}){c.settings{p->p.copy(catalogOrder=it)}}
        }
        if(catalogs.isEmpty()&&!c.syncing)Text(stringResource(R.string.no_media),Modifier.padding(20.dp))
        }
        }
            var completedSection=false
            catalogs.forEach{catalog->
                if(catalog.complete&&!completedSection){completedSection=true;item(span={GridItemSpan(maxLineSpan)},key="completed-section"){Text(stringResource(R.string.completed),style=MaterialTheme.typography.titleMedium,modifier=Modifier.padding(top=6.dp))}}
                item(key=catalog.id){
                CatalogCard(c,catalog)
            }
            }
    }
    scopePrompt?.let{scope->AlertDialog(onDismissRequest={scopePrompt=null},text={Text(stringResource(R.string.scope_disabled))},confirmButton={TextButton({
        c.settings{p->when(scope){Scope.VIDEOS->p.copy(includeVideos=true);Scope.SCREENSHOTS->p.copy(includeScreenshots=true);Scope.SCREEN_RECORDINGS->p.copy(includeVideos=true,includeRecordings=true);Scope.ALL->p}}
        c.selectScope(scope);scopePrompt=null
    }){Text(stringResource(R.string.enable_scope))}},dismissButton={TextButton({scopePrompt=null}){Text(stringResource(R.string.cancel))}})}
}
@Composable fun CleanProgress(value:Float,modifier:Modifier=Modifier){
    Box(modifier.fillMaxWidth().height(5.dp).clip(RoundedCornerShape(8.dp)).background(MaterialTheme.colorScheme.surfaceVariant)){
        if(value>0f)Box(Modifier.fillMaxWidth(value.coerceIn(0f,1f)).fillMaxHeight().background(MaterialTheme.colorScheme.primary))
    }
}
/** Measure the shared value row first, then place each interactive metric as a single column. */
@Composable fun AlignedMetricRow(indices:List<Int>,value:@Composable (Int)->Unit,label:@Composable (Int)->Unit,action:((Int)->Unit)?=null,interactive:Set<Int> = emptySet()){
    SubcomposeLayout(Modifier.fillMaxWidth()){constraints->
        val gap=4.dp.roundToPx()
        val width=constraints.maxWidth
        val available=(width-gap*(indices.size-1)).coerceAtLeast(0)
        val sizes=indices.indices.map{offset->available/indices.size+if(offset<available%indices.size)1 else 0}
        val valueHeight=indices.mapIndexed{offset,index->
            subcompose("measure-$index"){Box(Modifier.fillMaxWidth(),contentAlignment=Alignment.Center){value(index)}}.single().measure(Constraints(maxWidth=sizes[offset])).height
        }.maxOrNull()?.coerceAtLeast(44.dp.roundToPx())?:44.dp.roundToPx()
        val cells=indices.mapIndexed{offset,index->
            subcompose("cell-$index"){
                Column(Modifier.fillMaxWidth().then(if(index in interactive&&action!=null)Modifier.clickable{action(index)}else Modifier),horizontalAlignment=Alignment.CenterHorizontally){
                    Box(Modifier.fillMaxWidth().height(valueHeight.toDp()),contentAlignment=Alignment.Center){value(index)}
                    label(index)
                }
            }.single().measure(Constraints.fixedWidth(sizes[offset]))
        }
        layout(width,cells.maxOfOrNull{it.height}?:0){
            var x=0
            cells.forEachIndexed{offset,cell->cell.placeRelative(x,0);x+=sizes[offset]+gap}
        }
    }
}
@Composable fun Summary(c:AppController){
    val p=MediaRules.progress(c.media,c.pending.size,c.scanComplete,c.adequateAccess)
    val ratio=if(p.total==0)0f else p.processed.toFloat()/p.total
    val indexLabel=when{
        c.indexFailed->R.string.index_failed
        c.syncing&&c.indexFull->R.string.index_indexing
        c.syncing&&c.indexStatus&&!c.indexDone->R.string.index_updating
        c.mediaAccessState!=MediaAccessState.FULL->R.string.limited
        c.indexChecked->R.string.index_complete
        else->R.string.index_unchecked
    }
    Column(Modifier.fillMaxWidth(),verticalArrangement=Arrangement.spacedBy(16.dp)){
        Column(verticalArrangement=Arrangement.spacedBy(4.dp)){
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween){
                Text(stringResource(R.string.percent,(ratio*100).toInt()));Text(stringResource(R.string.count_total,p.processed,p.total))
            }
            CleanProgress(ratio)
        }
        BoxWithConstraints(Modifier.fillMaxWidth()){
            val columns=if(maxWidth<360.dp||androidx.compose.ui.platform.LocalDensity.current.fontScale>1.2f)2 else 4
            val trashed=c.lifetime.filter{it.trashed}
            val trashSize=if(trashed.any{it.trashBytes==null})stringResource(R.string.partial_size,bytesText(knownVolume(c.lifetime))?:stringResource(R.string.unknown_size))else bytesText(knownVolume(c.lifetime))?:stringResource(R.string.unknown_size)
            Column(verticalArrangement=Arrangement.spacedBy(8.dp)){
                (0..3).toList().chunked(columns).forEach{indices->
                    AlignedMetricRow(indices,{index->
                        when(index){
                            0->if(c.syncing&&c.indexStatus&&!c.indexDone)CircularProgressIndicator(Modifier.size(24.dp),strokeWidth=2.dp)else AppIcon(if(indexLabel==R.string.index_complete)Mark.CHECK_CIRCLE else Mark.HISTORY,stringResource(indexLabel),color=if(indexLabel==R.string.index_complete)MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
                            1->Text(c.lifetime.count{it.sorted}.toString(),style=MaterialTheme.typography.titleMedium)
                            2->Text(c.pending.size.toString()+" / "+queueSize(c.pending),style=MaterialTheme.typography.titleMedium,textAlign=androidx.compose.ui.text.style.TextAlign.Center)
                            else->Text(trashed.size.toString()+" / "+trashSize,style=MaterialTheme.typography.titleMedium,textAlign=androidx.compose.ui.text.style.TextAlign.Center)
                        }
                    },{index->Text(stringResource(when(index){0->indexLabel;1->R.string.sorted;2->R.string.in_deletion_queue;else->R.string.sent_to_trash}),style=MaterialTheme.typography.labelSmall,textAlign=androidx.compose.ui.text.style.TextAlign.Center)},action={c.section=Section.DELETION_QUEUE},interactive=setOf(2))
                }
            }
        }
        if(c.indexStatus)Column(Modifier.fillMaxWidth(),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(4.dp)){
            if(c.indexDone){CleanProgress(1f);Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)){AppIcon(Mark.CHECK_CIRCLE,"",Modifier.size(16.dp),MaterialTheme.colorScheme.primary);Text(stringResource(R.string.index_complete),style=MaterialTheme.typography.bodySmall)}}
            else if(c.indexFull&&c.discovered>0){CleanProgress(c.indexed.toFloat()/c.discovered);Text(stringResource(R.string.index_full_progress,c.indexed,c.discovered),style=MaterialTheme.typography.bodySmall)}
            else{LinearProgressIndicator(Modifier.fillMaxWidth());Text(stringResource(if(c.indexFull)R.string.index_indexing else R.string.index_updating_progress),style=MaterialTheme.typography.bodySmall)}
        }
    }
}
@Composable fun CatalogCard(c:AppController,catalog:Catalog){
    val total=catalog.assets.size
    val done=total-catalog.unsorted
    val ratio=if(total==0)0f else done.toFloat()/total
    val cover=catalog.assets.firstOrNull()?.id?.let(c::rowFor)
    val open={if(catalog.complete)c.reviewSorted=catalog else c.start(catalog)}
    Card(onClick=open){
        if(c.prefs.grid){
            Column(Modifier.fillMaxWidth().padding(8.dp),verticalArrangement=Arrangement.spacedBy(4.dp)){
                if(cover!=null)Thumbnail(cover,Modifier.fillMaxWidth().height(100.dp).clip(RoundedCornerShape(8.dp)))else Box(Modifier.fillMaxWidth().height(100.dp),contentAlignment=Alignment.Center){AppIcon(Mark.EMPTY,stringResource(R.string.preview))}
                CatalogCount(catalog,done,total)
                Row(verticalAlignment=Alignment.CenterVertically){
                    Box(Modifier.weight(1f)){CleanProgress(ratio)}
                    if(catalog.complete)AppIcon(Mark.CHECK_CIRCLE,stringResource(R.string.completed),Modifier.padding(start=6.dp),Color(0xff26b96a))
                    else if(done>0)SmallIcon(Mark.HISTORY,R.string.review_sorted){c.reviewSorted=catalog}
                }
            }
        }else Row(Modifier.fillMaxWidth().padding(8.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
            if(cover!=null)Thumbnail(cover,Modifier.size(44.dp).clip(RoundedCornerShape(8.dp)))else AppIcon(Mark.EMPTY,stringResource(R.string.preview),Modifier.size(44.dp))
            Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(4.dp)){CatalogCount(catalog,done,total);CleanProgress(ratio)}
            if(catalog.complete)AppIcon(Mark.CHECK_CIRCLE,stringResource(R.string.completed),color=Color(0xff26b96a))
            else if(done>0)SmallIcon(Mark.HISTORY,R.string.review_sorted){c.reviewSorted=catalog}
            SmallIcon(Mark.CHEVRON,R.string.review,click=open)
        }
    }
}
@Composable private fun CatalogCount(catalog:Catalog,done:Int,total:Int){
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)){
        Text(catalog.title(),modifier=Modifier.weight(1f),style=MaterialTheme.typography.titleSmall)
        Text(stringResource(R.string.count_total,done,total),style=MaterialTheme.typography.bodySmall)
    }
}
@Composable fun Metric(number:String,label:String,modifier:Modifier=Modifier){Column(modifier,horizontalAlignment=Alignment.CenterHorizontally){Text(number,style=MaterialTheme.typography.titleLarge.copy(fontFeatureSettings="tnum",fontWeight=androidx.compose.ui.text.font.FontWeight.Medium),textAlign=androidx.compose.ui.text.style.TextAlign.Center);Text(label,style=MaterialTheme.typography.bodySmall,textAlign=androidx.compose.ui.text.style.TextAlign.Center)}}
@Composable fun Thumbnail(row:AssetRow,modifier:Modifier=Modifier){
    val context=LocalContext.current
    val image by produceState<Bitmap?>(null,row.id,row.uri,row.revised){value=null;value=withContext(Dispatchers.IO){MediaStoreLibrary(context).reviewThumbnail(row)}}
    Box(modifier.background(MaterialTheme.colorScheme.surface),contentAlignment=Alignment.Center){
        image?.let{Image(it.asImageBitmap(),row.name,Modifier.fillMaxSize(),contentScale=ContentScale.Crop)}
            ?: AppIcon(if(row.kind==Kind.VIDEO.name||row.kind==Kind.SCREEN_RECORDING.name)Mark.VIDEO else Mark.EMPTY,stringResource(R.string.preview))
    }
}
@Composable fun Viewer(c:AppController,native:(PendingIntent)->Unit){
    val row=c.current
    var chooseAlbum by remember{mutableStateOf(false)}
    val catalog=c.activeCatalog?:return
    val context=LocalContext.current
    val unsortedIDs=remember(c.rows){c.rows.filter{it.decision==Decision.UNSORTED.name}.mapTo(HashSet()){it.id}}
    BackHandler{c.exit()}
    LaunchedEffect(row?.id,c.queueIDs,c.skippedIDs,c.scanComplete){if(row==null)c.completeCatalog()}
    fun perform(action:Action){
        if(c.busy||c.shufflePaused)return
        when(action){
            Action.ALBUM->{c.loadAlbums();chooseAlbum=true}
            Action.FAVORITE->if(c.prefs.systemFavorites && row!=null)c.prepareFavorite(row,native)else c.localAction(action)
            else->c.localAction(action)
        }
    }
    var dx by remember(row?.id){mutableFloatStateOf(0f)};var dy by remember(row?.id){mutableFloatStateOf(0f)}
    fun direction()=if(abs(dx)>=abs(dy)){if(dx>0)Direction.RIGHT else Direction.LEFT}else{if(dy>0)Direction.DOWN else Direction.UP}
    Box(Modifier.fillMaxSize()){
    Column(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).padding(10.dp)){
        Row(verticalAlignment=Alignment.CenterVertically){
            SmallIcon(Mark.BACK,R.string.back){c.exit()};Spacer(Modifier.weight(1f))
            if(c.prefs.progress)Column(Modifier.weight(3f),horizontalAlignment=Alignment.CenterHorizontally){val progress=c.viewerProgress;val total=progress.total;val processed=progress.processed;LinearProgressIndicator(progress={if(total==0)0f else processed.toFloat()/total},modifier=Modifier.fillMaxWidth());Text(stringResource(R.string.count_total,processed,total))}
            Spacer(Modifier.weight(1f));SmallIcon(Mark.UNDO,R.string.undo,c.canUndo){c.undo(native)}
        }
        if(c.shufflePaused && row!=null){Column(Modifier.weight(1f).fillMaxWidth(),verticalArrangement=Arrangement.Center,horizontalAlignment=Alignment.CenterHorizontally){Text(stringResource(R.string.session_limit));Button({c.restartShuffleLimit()}){Text(stringResource(R.string.continue_label))};TextButton({c.exit()}){Text(stringResource(R.string.back))}}}
        else if(row==null){
            Column(Modifier.weight(1f).fillMaxWidth(),verticalArrangement=Arrangement.Center,horizontalAlignment=Alignment.CenterHorizontally){
                val skipped=c.skippedIDs.count{it in unsortedIDs}
                if(skipped>0){Text(stringResource(R.string.skipped_remaining,skipped));Button({c.reviewSkipped()}){Text(stringResource(R.string.review_skipped))}}
                else{Text(stringResource(R.string.finished));if(c.pending.isNotEmpty())Button({c.exit();c.section=Section.DELETION_QUEUE}){Text(stringResource(R.string.review))}}
                TextButton({c.exit()}){Text(stringResource(R.string.back))}
            }
        }else{
            if(c.prefs.creationDate||c.prefs.fileSize)Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp,Alignment.CenterHorizontally)){
                if(c.prefs.creationDate)Text(if(row.created!=null){
                    val date=dateTimeText(row.created,c.prefs)
                    when(row.dateSource){DateSource.ADDED.name->stringResource(R.string.date_added_value,date);DateSource.MODIFIED.name->stringResource(R.string.date_modified_value,date);else->date}
                } else stringResource(R.string.unknown_date),style=MaterialTheme.typography.bodySmall,modifier=Modifier.weight(1f,fill=false))
                if(c.prefs.fileSize)Text(bytesText(row.bytes)?:stringResource(R.string.unknown_size),style=MaterialTheme.typography.bodySmall)
            }
            if(c.prefs.filename)Text(row.name.ifBlank{stringResource(R.string.unknown_filename)},style=MaterialTheme.typography.bodySmall,maxLines=2,overflow=androidx.compose.ui.text.style.TextOverflow.Ellipsis)
            var zoom by remember(row.id){mutableFloatStateOf(1f)};var pan by remember(row.id){mutableStateOf(Offset.Zero)}
            val animatedX by animateFloatAsState(dx,label="x");val animatedY by animateFloatAsState(dy,label="y")
            Box(Modifier.weight(1f).fillMaxWidth(),contentAlignment=Alignment.Center){
                Box(Modifier.fillMaxSize().semantics{customActions=Action.entries.filter{it!=Action.NONE}.map{action->CustomAccessibilityAction(context.getString(action.label())){perform(action);true}}}
                    .pointerInput(row.id){detectTapGestures(onDoubleTap={zoom=if(zoom>1f)1f else 2f;if(zoom==1f)pan=Offset.Zero})}
                    .pointerInput(row.id,c.prefs.bindings,c.prefs.sensitivity){
                        awaitEachGesture{
                            dx=0f;dy=0f
                            try{
                            awaitFirstDown(requireUnconsumed=false)
                            var multiple=false
                            var interrupted=false
                            var pressed=true
                            while(pressed){
                                val event=awaitPointerEvent()
                                pressed=event.changes.any{it.pressed}
                                if(event.changes.count{it.pressed}>1){multiple=true;zoom=(zoom*event.calculateZoom()).coerceIn(1f,4f);dx=0f;dy=0f}
                                if(multiple||zoom>1f){
                                    val motion=event.calculatePan()
                                    val boundX=size.width*(zoom-1f)/2;val boundY=size.height*(zoom-1f)/2
                                    pan=Offset((pan.x+motion.x).coerceIn(-boundX,boundX),(pan.y+motion.y).coerceIn(-boundY,boundY))
                                    event.changes.forEach{if(it.pressed)it.consume()}
                                }else if(event.changes.none{it.isConsumed}){
                                    val motion=event.changes.firstOrNull()?.positionChange()?:Offset.Zero
                                    dx+=motion.x;dy+=motion.y
                                    if(abs(dx)+abs(dy)>12f)event.changes.forEach{it.consume()}
                                }else if(event.changes.any{it.isConsumed}){
                                    interrupted=true;dx=0f;dy=0f
                                }
                            }
                            if(!interrupted&&!multiple&&zoom<=1f){
                                val limit=(if(abs(dx)>=abs(dy))size.width else size.height)*when(c.prefs.sensitivity){Sensitivity.EASY->0.13f;Sensitivity.STANDARD->0.22f;Sensitivity.STRICT->0.33f}
                                if(maxOf(abs(dx),abs(dy))>=limit)perform(c.prefs.bindings.getValue(direction()))
                            }
                            }finally{dx=0f;dy=0f}
                        }
                    }.graphicsLayer{translationX=animatedX+pan.x;translationY=animatedY+pan.y;rotationZ=animatedX/50f;scaleX=zoom;scaleY=zoom}){
                    MediaView(row,c.prefs,c.sessionAudio,{c.sessionAudio=!c.sessionAudio}){if(c.prefs.autoAdvance)c.localAction(Action.SKIP)}
                }
            }
            if(c.prefs.quickAlbums){
                LaunchedEffect(row.id){c.loadAlbums()}
                val recent=orderedAlbums(c.nativeAlbums,c.albumPrefs,c.prefs.albumOrder).filter{album->c.albumPrefs.any{it.id==album.id&&(it.pinned||it.used>0)}}.take(6)
                LazyRow(horizontalArrangement=Arrangement.spacedBy(4.dp)){items(recent,key={it.id}){album->AssistChip(onClick={c.prepareMove(row,album.path,native)},label={Text(album.title)})}}
            }
            if(c.prefs.actionButtons)Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceEvenly){
                Action.entries.filter{it!=Action.NONE}.forEach{action->IconButton(onClick={perform(action)},enabled=!c.busy){AppIcon(action.icon(),stringResource(action.label()),color=action.tint())}}
            }
        }
    }
    if(row!=null && abs(dx)+abs(dy)>18 && !c.shufflePaused){SwipeFeedback(c.prefs.bindings.getValue(direction()),c.prefs.swipeActionLabels,Modifier.align(Alignment.Center))}
    }
    if(chooseAlbum&&row!=null)AlbumPicker(c,row,{chooseAlbum=false},{dest->chooseAlbum=false;c.prepareMove(row,dest,native)})
}
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
@Composable fun MediaView(row:AssetRow,p:Preferences,audio:Boolean,toggleAudio:()->Unit,end:()->Unit={}){
    val context=LocalContext.current
    val video=row.kind==Kind.VIDEO.name||row.kind==Kind.SCREEN_RECORDING.name
    if(video){
        var retry by remember(row.id){mutableIntStateOf(0)}
        val player=remember(row.id,row.revised,retry){ExoPlayer.Builder(context).build().apply{setMediaItem(MediaItem.fromUri(Uri.parse(row.uri)));prepare();playWhenReady=p.autoplay}}
        var showControls by remember(row.id){mutableStateOf(p.alwaysScrubber)}
        var playing by remember(player){mutableStateOf(player.isPlaying)}
        var failed by remember(player){mutableStateOf(false)}
        var loading by remember(player){mutableStateOf(true)}
        var position by remember(row.id){mutableLongStateOf(0)}
        var duration by remember(row.id){mutableLongStateOf(0)}
        val currentEnd by rememberUpdatedState(end)
        val currentPrefs by rememberUpdatedState(p)
        DisposableEffect(player){
            val listener=object:Player.Listener{
                override fun onIsPlayingChanged(isPlaying:Boolean){playing=isPlaying}
                override fun onPlayerError(error:androidx.media3.common.PlaybackException){failed=true;loading=false}
                override fun onPlaybackStateChanged(state:Int){
                    loading=state==Player.STATE_BUFFERING
                    if(state==Player.STATE_ENDED&&currentPrefs.autoAdvance)currentEnd()
                }
            }
            player.addListener(listener)
            onDispose{player.removeListener(listener);player.release()}
        }
        LaunchedEffect(player){while(true){position=player.currentPosition;duration=player.duration.coerceAtLeast(0);kotlinx.coroutines.delay(250)}}
        LaunchedEffect(audio,p.loop,p.autoAdvance){player.volume=if(audio)1f else 0f;player.repeatMode=if(p.loop&&!p.autoAdvance)Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF}
        Box(Modifier.fillMaxSize()){
            AndroidView(factory={PlayerView(it).apply{useController=false;this.player=player;setOnClickListener{showControls=!showControls}}},modifier=Modifier.fillMaxSize(),update={it.player=player})
            if(failed)Column(Modifier.align(Alignment.Center),horizontalAlignment=Alignment.CenterHorizontally){Text(stringResource(R.string.error_access));TextButton({retry++}){Text(stringResource(R.string.retry))}}
            else if(loading)CircularProgressIndicator(Modifier.align(Alignment.Center))
            Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth()){
                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.End){
                    if(showControls||p.alwaysScrubber)SmallIcon(if(playing)Mark.PAUSE else Mark.PLAY,if(playing)R.string.pause else R.string.play){if(playing)player.pause()else player.play()}
                    SmallIcon(if(audio)Mark.SOUND else Mark.MUTE,if(audio)R.string.mute else R.string.unmute){toggleAudio()}
                }
                if((showControls||p.alwaysScrubber)&&duration>0)Slider(value=(position.toFloat()/duration).coerceIn(0f,1f),onValueChange={player.seekTo((duration*it).toLong());position=(duration*it).toLong()})
            }
        }
    }else{
        var imageRetry by remember(row.id){mutableIntStateOf(0)}
        var imageLoading by remember(row.id,row.revised,imageRetry){mutableStateOf(true)}
        val drawable by produceState<android.graphics.drawable.Drawable?>(null,row.uri,imageRetry){
            value=withContext(Dispatchers.IO){try{
                val source=android.graphics.ImageDecoder.createSource(context.contentResolver,Uri.parse(row.uri))
                android.graphics.ImageDecoder.decodeDrawable(source){decoder,info,_->
                    val max=maxOf(info.size.width,info.size.height)
                    if(max>2560){val scale=2560f/max;decoder.setTargetSize((info.size.width*scale).toInt().coerceAtLeast(1),(info.size.height*scale).toInt().coerceAtLeast(1))}
                }
            }catch(_:Exception){null}}
            imageLoading=false
        }
        Box(Modifier.fillMaxSize(),contentAlignment=Alignment.Center){
            if(imageLoading)CircularProgressIndicator()
            else drawable?.let{image->AndroidView(factory={android.widget.ImageView(it).apply{scaleType=android.widget.ImageView.ScaleType.FIT_CENTER}},modifier=Modifier.fillMaxSize(),update={view->view.setImageDrawable(image);if(image is android.graphics.drawable.AnimatedImageDrawable)image.start()})}?:Column(horizontalAlignment=Alignment.CenterHorizontally){Text(stringResource(R.string.error_access));TextButton({imageRetry++}){Text(stringResource(R.string.retry))}}
        }
    }
}
fun orderedAlbums(albums:List<MediaStoreLibrary.NativeAlbum>,preferences:List<io.github.lgg.swipemymedia.data.AlbumRow>,order:AlbumOrder):List<MediaStoreLibrary.NativeAlbum>{
    val pins=preferences.associateBy{it.id}
    return albums.sortedWith(compareByDescending<MediaStoreLibrary.NativeAlbum>{pins[it.id]?.pinned==true}.thenByDescending{if(order==AlbumOrder.RECENT)pins[it.id]?.used?:0 else 0}.thenBy{it.title.lowercase()}.thenBy{it.path})
}
@Composable fun AlbumPicker(c:AppController,row:AssetRow,dismiss:()->Unit,select:(String)->Unit){
    var filter by remember{mutableStateOf("")};var name by remember{mutableStateOf("")}
    val pins=c.albumPrefs.associateBy{it.id}
    val albums=orderedAlbums(c.nativeAlbums,c.albumPrefs,c.prefs.albumOrder).filter{it.title.contains(filter,true)||it.path.contains(filter,true)}
    val root=if(row.media(c.prefs.systemFavorites).video)"Movies/" else "Pictures/"
    AlertDialog(onDismissRequest=dismiss,title={Text(stringResource(R.string.album_picker))},text={
        Column{
            OutlinedTextField(filter,{filter=it},label={Text(stringResource(R.string.album_search))},singleLine=true)
            LazyVerticalGrid(columns=GridCells.Adaptive(97.dp),modifier=Modifier.fillMaxWidth().heightIn(max=300.dp),verticalArrangement=Arrangement.spacedBy(6.dp),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                items(albums,key={it.id}){album->
                    Column(Modifier.fillMaxWidth().clickable{select(album.path)}.padding(4.dp)){
                        Box(Modifier.height(84.dp).fillMaxWidth()){
                            if(album.cover!=null)Thumbnail(album.cover,Modifier.fillMaxSize())else AppIcon(Mark.ALBUM,album.title,Modifier.align(Alignment.Center))
                            Box(Modifier.align(Alignment.TopEnd)){SmallIcon(Mark.AWARD,if(pins[album.id]?.pinned==true)R.string.unpin_album else R.string.pin_album){c.pinAlbum(album.id)}}
                        }
                        Text(album.title,maxLines=2,style=MaterialTheme.typography.bodyMedium)
                        Text(album.count.toString(),style=MaterialTheme.typography.labelSmall)
                    }
                }
            }
            OutlinedTextField(name,{name=it},label={Text(stringResource(R.string.directory_name))},singleLine=true)
            TextButton(onClick={select(root+name.trim()+"/")},enabled=name.trim().isNotBlank()&&name.none{it=='/'||it=='\\'}&&!name.trim().startsWith(".")){Text(stringResource(R.string.new_album))}
        }
    },confirmButton={TextButton(dismiss){Text(stringResource(R.string.cancel))}})
}
@Composable fun FullscreenPreview(row:AssetRow,c:AppController,dismiss:()->Unit){
    Dialog(onDismissRequest=dismiss,properties=DialogProperties(usePlatformDefaultWidth=false)){
        Column(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).padding(10.dp)){
            SmallIcon(Mark.BACK,R.string.back,click=dismiss)
            Box(Modifier.fillMaxWidth().weight(1f)){MediaView(row,c.prefs,c.sessionAudio,{c.sessionAudio=!c.sessionAudio})}
        }
    }
}
@Composable fun SortedReview(c:AppController,catalog:Catalog,close:()->Unit){
    var reset by remember{mutableStateOf<Set<String>?>(null)}
    var preview by remember{mutableStateOf<AssetRow?>(null)}
    val catalogIDs=catalog.assets.map{it.id}.toSet()
    val rows=c.rows.filter{it.id in catalogIDs&&it.decision!=Decision.UNSORTED.name}
    Column(Modifier.fillMaxSize().padding(12.dp)){
        Row(verticalAlignment=Alignment.CenterVertically){SmallIcon(Mark.BACK,R.string.back,click=close);Text(catalog.title());Spacer(Modifier.weight(1f));TextButton({reset=catalogIDs}){Text(stringResource(R.string.reset_sorting))}}
        LazyVerticalGrid(columns=GridCells.Adaptive(140.dp),modifier=Modifier.weight(1f)){
            items(rows,key={it.id}){row->Column(Modifier.padding(6.dp)){Thumbnail(row,Modifier.fillMaxWidth().height(100.dp).clickable{preview=row});TextButton({reset=setOf(row.id)}){Text(stringResource(R.string.reset_item))}}}
        }
    }
    if(reset!=null)AlertDialog(onDismissRequest={reset=null},text={Text(stringResource(R.string.sorting_reset_prompt))},confirmButton={TextButton({c.resetSorting(reset!!);reset=null}){Text(stringResource(R.string.reset))}},dismissButton={TextButton({reset=null}){Text(stringResource(R.string.cancel))}})
    preview?.let{row->FullscreenPreview(row,c){preview=null}}
}

// Byte totals are never represented as exact when an item has unresolved size.
@Composable fun queueSize(rows:List<AssetRow>):String {
    val total=bytesText(rows.sumOf{it.bytes?:0L}) ?: stringResource(R.string.unknown_size)
    return when{
        rows.isNotEmpty()&&rows.all{it.bytes==null}->stringResource(R.string.unknown_size)
        rows.any{it.bytes==null}->stringResource(R.string.partial_size,total)
        else->total
    }
}
@Composable fun ReviewCard(row:AssetRow,c:AppController,selected:Boolean,onToggle:(Boolean)->Unit,preview:()->Unit,recommended:Boolean?=null,returnAction:(()->Unit)?=null,selectable:Boolean=true){
    val shape=RoundedCornerShape(12.dp)
    Card(Modifier.fillMaxWidth().border(if(selected)2.dp else 0.dp,if(selected)MaterialTheme.colorScheme.primary else Color.Transparent,shape),shape=shape){
        Column(Modifier.fillMaxWidth().padding(8.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(4.dp)){
            val context=LocalContext.current
            val video=row.kind==Kind.VIDEO.name||row.kind==Kind.SCREEN_RECORDING.name
            val duration by produceState<Long?>(null,row.id,row.revised){value=null;if(video&&row.present)value=withContext(Dispatchers.IO){MediaStoreLibrary(context).durationMillis(row)}}
            Box(Modifier.fillMaxWidth().aspectRatio(1.4f)){
                Thumbnail(row,Modifier.fillMaxSize().clip(shape).clickable(enabled=row.present,onClick=preview))
                if(video)Surface(Modifier.align(Alignment.BottomEnd).padding(6.dp),shape=RoundedCornerShape(8.dp),color=Color.Black.copy(alpha=.65f),contentColor=Color.White){Row(Modifier.padding(6.dp),verticalAlignment=Alignment.CenterVertically){AppIcon(Mark.PLAY,stringResource(R.string.preview),Modifier.size(16.dp),Color.White);duration?.let{millis->Text(" %d:%02d".format(millis/60000,(millis/1000)%60),style=MaterialTheme.typography.labelSmall)}}}
            }
            Text(row.name.ifBlank{stringResource(R.string.unknown_filename)},style=MaterialTheme.typography.bodySmall,textAlign=androidx.compose.ui.text.style.TextAlign.Center,modifier=Modifier.fillMaxWidth())
            if(recommended!=null)Surface(Modifier.fillMaxWidth().heightIn(min=36.dp),shape=RoundedCornerShape(8.dp),color=MaterialTheme.colorScheme.surfaceVariant){
                Row(Modifier.padding(6.dp),horizontalArrangement=Arrangement.Center,verticalAlignment=Alignment.CenterVertically){
                    if(recommended){AppIcon(Mark.BOOKMARK,"",Modifier.size(16.dp));Spacer(Modifier.width(4.dp))}
                    Text(stringResource(if(recommended)R.string.suggested_keep else R.string.extra_copy),style=MaterialTheme.typography.labelSmall,textAlign=androidx.compose.ui.text.style.TextAlign.Center)
                }
            }
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                if(returnAction!=null)SmallIcon(Mark.UNDO,R.string.mark_unsorted,!c.busy,returnAction)
                FlowRow(Modifier.weight(1f),horizontalArrangement=Arrangement.spacedBy(4.dp,if(returnAction==null)Alignment.Start else Alignment.CenterHorizontally),verticalArrangement=Arrangement.spacedBy(3.dp)){
                    val date=row.created?.let{dateTimeText(it,c.prefs)}
                    val dateLabel=if(date==null)stringResource(R.string.unknown_date)else when(row.dateSource){DateSource.ADDED.name->stringResource(R.string.date_added_value,date);DateSource.MODIFIED.name->stringResource(R.string.date_modified_value,date);else->date}
                    MetadataChip(bytesText(row.bytes)?:stringResource(R.string.unknown_size))
                    MetadataChip(dateLabel)
                }
                Checkbox(selected,onToggle,enabled=!c.busy&&selectable)
            }
            if(!row.present)Text(stringResource(R.string.limited),style=MaterialTheme.typography.labelSmall)
        }
    }
}
@Composable private fun MetadataChip(value:String){Surface(shape=RoundedCornerShape(6.dp),color=MaterialTheme.colorScheme.surfaceVariant){Text(value,Modifier.padding(horizontal=5.dp,vertical=3.dp),style=MaterialTheme.typography.labelSmall)}}
@Composable fun SelectionFooter(rows:List<AssetRow>,clear:()->Unit){
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
        Text(stringResource(R.string.selected_summary,rows.size,queueSize(rows)),modifier=Modifier.weight(1f),style=MaterialTheme.typography.bodySmall)
        TextButton(clear,enabled=rows.isNotEmpty()){Text(stringResource(R.string.clear_selection))}
    }
}
@Composable fun TrashQueue(c:AppController,native:(PendingIntent)->Unit){
    var selected by remember{mutableStateOf<Set<String>>(emptySet())}
    var returnIDs by remember{mutableStateOf<Set<String>?>(null)}
    var individual by remember{mutableStateOf(false)}
    var optOut by remember{mutableStateOf(false)}
    var preview by remember{mutableStateOf<AssetRow?>(null)}
    val rows=c.pending
    val currentIDs=rows.mapTo(HashSet()){it.id}
    LaunchedEffect(currentIDs){selected=selected.intersect(currentIDs);returnIDs=returnIDs?.intersect(currentIDs)?.takeIf{it.isNotEmpty()}}
    val selection=rows.filter{it.id in selected}
    var period by remember { mutableStateOf<String?>(null) }
    val groups=rows.groupBy{it.created?.let{date->java.time.YearMonth.from(Instant.ofEpochMilli(date).atZone(ZoneId.systemDefault()))}}
        .entries.sortedWith(compareByDescending<Map.Entry<java.time.YearMonth?,List<AssetRow>>>{it.key!=null}.thenByDescending{it.key})
    val periodKeys=groups.map{it.key?.toString()?:"unknown"}
    LaunchedEffect(periodKeys){if(period!=null&&period !in periodKeys)period=null}
    val visible=groups.filter{period==null||period==(it.key?.toString()?:"unknown")}
    val visibleIDs=visible.flatMap{it.value}.mapTo(HashSet()){it.id}
    val hidden=selection.count{it.id !in visibleIDs}
    Column(Modifier.fillMaxSize().padding(horizontal=16.dp)){
        if(rows.isEmpty())Text(stringResource(R.string.no_pending),modifier=Modifier.fillMaxWidth().padding(top=16.dp),textAlign=androidx.compose.ui.text.style.TextAlign.Center)
        else{
            val photos=rows.count{it.kind==Kind.PHOTO.name||it.kind==Kind.SCREENSHOT.name}
            AlignedMetricRow(listOf(0,1,2),{index->Text(when(index){0->photos.toString();1->(rows.size-photos).toString();else->queueSize(rows)},style=MaterialTheme.typography.titleMedium,textAlign=androidx.compose.ui.text.style.TextAlign.Center)},{index->Text(stringResource(when(index){0->R.string.photos;1->R.string.videos;else->R.string.total_size}),style=MaterialTheme.typography.labelSmall,textAlign=androidx.compose.ui.text.style.TextAlign.Center)})
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                val periods=listOf<String?>(null)+groups.map{it.key?.toString()?:"unknown"}
                Choice("",periods,period,{value->if(value==null)stringResource(R.string.all_dates)else if(value=="unknown")stringResource(R.string.unknown_date)else java.time.YearMonth.parse(value).format(DateTimeFormatter.ofPattern("LLLL yyyy"))}){period=it}
                Spacer(Modifier.weight(1f))
                TextButton({selected=selected+visibleIDs},enabled=!c.busy){Text(stringResource(R.string.select_all))}
            }
            LazyVerticalGrid(columns=GridCells.Adaptive(245.dp),modifier=Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(8.dp),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                visible.forEach{(date,groupRows)->
                    item(span={GridItemSpan(maxLineSpan)}){Text(date?.format(DateTimeFormatter.ofPattern("LLLL yyyy"))?:stringResource(R.string.unknown_date),style=MaterialTheme.typography.titleSmall)}
                    items(groupRows,key={it.id}){row->
                        ReviewCard(row,c,row.id in selected,{checked->selected=if(checked)selected+row.id else selected-row.id},{preview=row},returnAction={
                            if(c.prefs.confirmIndividualReturns){individual=true;optOut=false;returnIDs=setOf(row.id)}
                            else c.returnQueued(setOf(row.id))
                        })
                    }
                }
            }
            SelectionFooter(selection){selected=emptySet()}
            if(hidden>0)Text(stringResource(R.string.hidden_selection,hidden),style=MaterialTheme.typography.bodySmall)
            val returnLabel=when{selection.isEmpty()->stringResource(R.string.return_selected);selection.size==rows.size->stringResource(R.string.return_all);selection.size==1->stringResource(R.string.return_one_count);else->stringResource(R.string.return_count,selection.size)}
            val trashLabel=when(selection.size){0->stringResource(R.string.trash_selected);1->stringResource(R.string.trash_one_count);else->stringResource(R.string.trash_count,selection.size)}
            OutlinedButton({individual=false;returnIDs=selection.mapTo(HashSet()){it.id}},enabled=!c.busy&&selection.isNotEmpty(),modifier=Modifier.fillMaxWidth()){Text(returnLabel)}
            Button({c.prepareTrash(selection,native)},enabled=!c.busy&&selection.isNotEmpty()&&selection.all{it.present},modifier=Modifier.fillMaxWidth(),colors=ButtonDefaults.buttonColors(containerColor=MaterialTheme.colorScheme.error,contentColor=MaterialTheme.colorScheme.onError)){Text(trashLabel)}
        }
    }
    returnIDs?.intersect(currentIDs)?.takeIf{it.isNotEmpty()}?.let{ids->
        val title=if(individual)stringResource(R.string.mark_unsorted_question)else (if(ids.size==1)stringResource(R.string.return_one_count)else stringResource(R.string.return_count,ids.size))+"?"
        AlertDialog(onDismissRequest={returnIDs=null},title={Text(title)},text={Column{
            Text(if(individual)stringResource(R.string.return_one_explanation)else stringResource(R.string.bulk_return_prompt,ids.size))
            val outside=ids.count{it !in visibleIDs}
            if(!individual&&outside>0)Text(stringResource(R.string.hidden_selection,outside))
            if(individual)Row(verticalAlignment=Alignment.CenterVertically){Checkbox(optOut,{optOut=it});Text(stringResource(R.string.dont_ask_individual))}
        }},confirmButton={TextButton({c.returnQueued(ids,individual&&optOut);returnIDs=null}){Text(stringResource(R.string.mark_unsorted))}},dismissButton={TextButton({returnIDs=null}){Text(stringResource(R.string.cancel))}})
    }
    preview?.let{row->FullscreenPreview(row,c){preview=null}}
}
@Composable fun Statistics(c:AppController){
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),verticalArrangement=Arrangement.spacedBy(20.dp)){
        Summary(c)
        Row{Metric(c.lifetime.count{it.trashed&&(it.kind==Kind.PHOTO.name||it.kind==Kind.SCREENSHOT.name)}.toString(),stringResource(R.string.photos),Modifier.weight(1f));Metric(c.lifetime.count{it.trashed&&(it.kind==Kind.VIDEO.name||it.kind==Kind.SCREEN_RECORDING.name)}.toString(),stringResource(R.string.videos),Modifier.weight(1f))}
        Metric(c.lifetime.count{it.albumAssigned}.toString(),stringResource(R.string.album_count),Modifier.fillMaxWidth())
        Metric(c.catalogCompletions.size.toString(),stringResource(R.string.completed_catalogs),Modifier.fillMaxWidth())
        if(c.prefs.achievements)Metric(c.unlocked.size.toString(),stringResource(R.string.achievements),Modifier.fillMaxWidth())
        Row{Metric(c.lifetime.count{it.sorted&&(it.kind==Kind.PHOTO.name||it.kind==Kind.SCREENSHOT.name)}.toString(),stringResource(R.string.sorted_photos),Modifier.weight(1f));Metric(c.lifetime.count{it.sorted&&(it.kind==Kind.VIDEO.name||it.kind==Kind.SCREEN_RECORDING.name)}.toString(),stringResource(R.string.sorted_videos),Modifier.weight(1f))}
    }
}
@Composable fun PracticeCard(c:AppController){
    var direction by remember{mutableStateOf<Direction?>(null)}
    var preview by remember{mutableStateOf<Direction?>(null)}
    val action=(preview?:direction)?.let{c.prefs.bindings[it]}
    Card(Modifier.fillMaxWidth().height(170.dp).pointerInput(Unit){
        var x=0f;var y=0f
        fun mapped()=if(abs(x)>=abs(y)){if(x>0)Direction.RIGHT else Direction.LEFT}else{if(y>0)Direction.DOWN else Direction.UP}
        detectDragGestures(onDragStart={x=0f;y=0f;preview=null},onDragEnd={if(maxOf(abs(x),abs(y))>60f)direction=mapped();preview=null},onDragCancel={preview=null}){change,offset->
            change.consume();x+=offset.x;y+=offset.y;preview=if(maxOf(abs(x),abs(y))>18f)mapped()else null
        }
    }){
        Box(Modifier.fillMaxSize(),contentAlignment=Alignment.Center){if(action!=null)SwipeFeedback(action,c.prefs.swipeActionLabels)else Text(stringResource(R.string.practice_card))}
    }
}
@Composable fun Guide(c:AppController){
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal=16.dp),verticalArrangement=Arrangement.spacedBy(16.dp),horizontalAlignment=Alignment.CenterHorizontally){
        Column(horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(6.dp)){
            Text(stringResource(R.string.current_swipe_mappings),style=MaterialTheme.typography.titleMedium)
            Direction.entries.forEach{direction->
                val action=c.prefs.bindings.getValue(direction)
                Row(verticalAlignment=Alignment.CenterVertically){AppIcon(action.icon(),stringResource(action.label()));Spacer(Modifier.width(8.dp));Text(stringResource(when(direction){Direction.UP->R.string.up;Direction.DOWN->R.string.down;Direction.LEFT->R.string.left;Direction.RIGHT->R.string.right})+" · "+stringResource(action.label()))}
            }
        }
        PracticeCard(c)
        Column(horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(6.dp)){
            Text(stringResource(R.string.how_it_works),style=MaterialTheme.typography.titleMedium)
            Column(Modifier.widthIn(max=420.dp),verticalArrangement=Arrangement.spacedBy(6.dp)){
                listOf(R.string.guide_practice,R.string.guide_settings_prefix,R.string.guide_trash,R.string.guide_undo,R.string.guide_albums).forEach{id->
                    Row(horizontalArrangement=Arrangement.spacedBy(8.dp)){
                        Text("–",color=MaterialTheme.colorScheme.onSurfaceVariant)
                        if(id==R.string.guide_settings_prefix){
                            val prefix=stringResource(id);val link=stringResource(R.string.settings)
                            val linkColor=MaterialTheme.colorScheme.primary
                            val annotated=androidx.compose.ui.text.buildAnnotatedString{
                                append(prefix);append(" ")
                                withLink(LinkAnnotation.Clickable("settings",TextLinkStyles(style=SpanStyle(color=linkColor,textDecoration=TextDecoration.Underline)),linkInteractionListener={c.openSwipeSettings()})){append(link)}
                            }
                            Text(annotated,modifier=Modifier.weight(1f),style=MaterialTheme.typography.bodyMedium)
                        }else Text(stringResource(id),modifier=Modifier.weight(1f))
                    }
                }
            }
        }
    }
}
@Composable fun Achievements(c:AppController){
    val keys=c.unlocked.sortedWith(compareBy<String>{it.substringBefore(':')}.thenBy{it.substringAfter(':').toLongOrNull()?:0L})
    if(!c.prefs.achievements||keys.isEmpty()){
        Box(Modifier.fillMaxSize().padding(16.dp),contentAlignment=Alignment.TopCenter){Text(stringResource(R.string.no_achievements))}
    }else BoxWithConstraints(Modifier.fillMaxSize().padding(horizontal=16.dp)){
        val minCard=if(androidx.compose.ui.platform.LocalDensity.current.fontScale>1.3f)175.dp else 140.dp
        val columns=maxOf(1,((maxWidth+8.dp)/(minCard+8.dp)).toInt())
        val width=if(keys.size==1)minOf(maxWidth,180.dp)else(maxWidth-8.dp*(columns-1))/columns
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(8.dp)){
            keys.chunked(columns).forEach{group->Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min),horizontalArrangement=Arrangement.spacedBy(8.dp,Alignment.CenterHorizontally)){
                group.forEach{key->
                    val n=key.substringAfter(':').toLongOrNull()?:0L
                    val label=when(key.substringBefore(':')){"sorted"->R.string.sorted;"volume"->R.string.volume;"catalog"->R.string.completed_catalogs;else->R.string.library_complete}
                    val number=if(label==R.string.volume)bytesText(n)?:"" else java.text.NumberFormat.getIntegerInstance().format(n)
                    Card(Modifier.width(width).fillMaxHeight().heightIn(min=112.dp)){Column(Modifier.fillMaxSize().padding(12.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){AppIcon(Mark.AWARD,stringResource(label),color=MaterialTheme.colorScheme.primary);Metric(number,stringResource(label))}}
                }
            }}
        }
    }
}

@Composable private fun SwipeFeedback(action:Action,showLabel:Boolean,modifier:Modifier=Modifier){
    val label=stringResource(action.label())
    Surface(color=Color(0xff18181b),contentColor=Color(0xffe7e7e7),shape=RoundedCornerShape(14.dp),
        modifier=modifier.widthIn(max=300.dp)){
        Column(Modifier.padding(horizontal=16.dp,vertical=10.dp),horizontalAlignment=Alignment.CenterHorizontally){
            AppIcon(action.icon(),label,Modifier.size(40.dp),action.tint())
            if(showLabel)Text(label,style=MaterialTheme.typography.labelLarge,textAlign=androidx.compose.ui.text.style.TextAlign.Center,modifier=Modifier.padding(top=6.dp))
        }
    }
}
