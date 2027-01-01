@file:OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
package io.github.lgg.swipemymedia.ui

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.lgg.swipemymedia.AppController
import io.github.lgg.swipemymedia.R
import io.github.lgg.swipemymedia.core.*
import io.github.lgg.swipemymedia.data.AssetRow
import io.github.lgg.swipemymedia.platform.MediaStoreLibrary
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private val selectionSaver=Saver<Set<String>,ArrayList<String>>(save={ArrayList(it)},restore={it.toSet()})

@Composable private fun modeLabel(mode:ReviewMode)=stringResource(when(mode){
    ReviewMode.DETAILED->R.string.review_detailed
    ReviewMode.LIST->R.string.review_list
    ReviewMode.GRID->R.string.review_grid
})
private fun modeIcon(mode:ReviewMode)=when(mode){ReviewMode.DETAILED->Mark.DETAILED;ReviewMode.LIST->Mark.LIST;ReviewMode.GRID->Mark.GRID}

@Composable internal fun ReviewModeSelector(mode:ReviewMode,change:(ReviewMode)->Unit){
    var expanded by remember{mutableStateOf(false)}
    Box{
        IconButton({expanded=true}){AppIcon(modeIcon(mode),stringResource(R.string.review_display_mode)+": "+modeLabel(mode))}
        DropdownMenu(expanded,{expanded=false}){
            ReviewMode.entries.forEach{item->
                DropdownMenuItem(text={Text(modeLabel(item))},leadingIcon={AppIcon(modeIcon(item),"")},
                    trailingIcon={if(item==mode)AppIcon(Mark.KEEP,"",color=MaterialTheme.colorScheme.primary)},
                    modifier=Modifier.semantics{selected=item==mode},onClick={change(item);expanded=false})
            }
        }
    }
}

private data class MonthGroup(val key:String,val rows:List<AssetRow>)
private fun months(rows:List<AssetRow>):List<MonthGroup> =
    rows.groupBy{ReviewSelection.month(it.created)}
        .entries.sortedWith(compareByDescending<Map.Entry<YearMonth?,List<AssetRow>>>{it.key!=null}.thenByDescending{it.key})
        .map{MonthGroup(it.key?.toString()?:"unknown",it.value)}

@Composable private fun monthLabel(key:String?)=when(key){
    null->stringResource(R.string.all_dates)
    "unknown"->stringResource(R.string.unknown_date)
    else->YearMonth.parse(key).format(DateTimeFormatter.ofPattern("LLLL yyyy"))
}

@Composable internal fun ReviewControls(mode:ReviewMode,change:(ReviewMode)->Unit,grouped:Boolean,
    periodKeys:List<String>,period:String?,onPeriod:(String?)->Unit,canSelect:Boolean,selectAll:()->Unit){
    FlowRow(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(4.dp,Alignment.CenterHorizontally),
        verticalArrangement=Arrangement.Center,maxItemsInEachRow=3){
        ReviewModeSelector(mode,change)
        if(grouped)Choice("",listOf<String?>(null)+periodKeys,period,{monthLabel(it)},choose=onPeriod)
        TextButton(selectAll,enabled=canSelect){Text(stringResource(R.string.select_all))}
    }
}

@Composable fun reviewDate(row:AssetRow,prefs:Preferences):String {
    val date=row.created?.let{dateTimeText(it,prefs)}
    return if(date==null)stringResource(R.string.unknown_date)else when(row.dateSource){
        DateSource.ADDED.name->stringResource(R.string.date_added_value,date)
        DateSource.MODIFIED.name->stringResource(R.string.date_modified_value,date)
        else->date
    }
}
@Composable private fun reviewMetadata(row:AssetRow,prefs:Preferences)=
    (bytesText(row.bytes)?:stringResource(R.string.unknown_size))+" · "+reviewDate(row,prefs)

@Composable fun ReviewPreview(row:AssetRow,modifier:Modifier,compact:Boolean=false,preview:()->Unit){
    val context=LocalContext.current
    val video=row.kind==Kind.VIDEO.name||row.kind==Kind.SCREEN_RECORDING.name
    val duration by produceState<Long?>(null,row.id,row.revised,row.present){
        value=null
        if(video&&row.present)value=withContext(Dispatchers.IO){MediaStoreLibrary(context).durationMillis(row)}
    }
    Box(modifier){
        Thumbnail(row,Modifier.fillMaxSize().clip(RoundedCornerShape(if(compact)8.dp else 12.dp)).clickable(enabled=row.present,onClickLabel=stringResource(R.string.preview),onClick=preview))
        if(video)Surface(Modifier.align(Alignment.BottomEnd).padding(if(compact)2.dp else 6.dp),shape=RoundedCornerShape(if(compact)6.dp else 8.dp),color=Color.Black.copy(alpha=.65f),contentColor=Color.White){
            Row(Modifier.padding(if(compact)3.dp else 6.dp),verticalAlignment=Alignment.CenterVertically){
                AppIcon(Mark.PLAY,stringResource(R.string.preview),Modifier.size(if(compact)12.dp else 16.dp),Color.White)
                duration?.let{millis->Text(" %d:%02d".format(millis/60000,(millis/1000)%60),style=MaterialTheme.typography.labelSmall)}
            }
        }
    }
}

@Composable fun ReviewFilename(row:AssetRow,modifier:Modifier=Modifier,compact:Boolean=false){
    val name=row.name.ifBlank{stringResource(R.string.unknown_filename)}
    var showName by remember{mutableStateOf(false)}
    Text(name,modifier.clickable(onClickLabel=stringResource(R.string.full_filename)){showName=true},
        style=MaterialTheme.typography.bodySmall,textAlign=if(compact)TextAlign.Start else TextAlign.Center,
        maxLines=if(compact)1 else Int.MAX_VALUE,overflow=TextOverflow.Ellipsis)
    if(showName)AlertDialog(onDismissRequest={showName=false},title={Text(stringResource(R.string.full_filename))},
        text={Text(name)},confirmButton={TextButton({showName=false}){Text(stringResource(R.string.dismiss))}})
}

/** Keep the accessible 48 dp targets above the visible bottom edge, not below the glyphs. */
@Composable fun ReviewAction(mark:Mark,label:Int,enabled:Boolean,onClick:()->Unit){
    Box(Modifier.size(48.dp).clickable(enabled=enabled,role=Role.Button,onClick=onClick),
        contentAlignment=Alignment.BottomCenter){
        AppIcon(mark,stringResource(label),Modifier.padding(bottom=4.dp).size(24.dp),
            color=if(enabled)LocalContentColor.current else LocalContentColor.current.copy(alpha=.38f))
    }
}
@Composable fun ReviewCheckbox(checked:Boolean,enabled:Boolean,filename:String,onChange:(Boolean)->Unit){
    val label=stringResource(R.string.select_file,filename.ifBlank{stringResource(R.string.unknown_filename)})
    Box(Modifier.size(48.dp).toggleable(checked,enabled=enabled,role=Role.Checkbox,onValueChange=onChange).semantics{contentDescription=label},
        contentAlignment=Alignment.BottomCenter){
        Checkbox(checked,null,Modifier.padding(bottom=6.dp).size(24.dp),enabled=enabled)
    }
}

@Composable private fun CompactReviewCard(row:AssetRow,c:AppController,mode:ReviewMode,selected:Boolean,
    selectable:Boolean,onToggle:(Boolean)->Unit,preview:()->Unit,actionLabel:Int,action:()->Unit){
    val shape=RoundedCornerShape(12.dp)
    Card(Modifier.fillMaxWidth().border(if(selected)2.dp else 0.dp,if(selected)MaterialTheme.colorScheme.primary else Color.Transparent,shape),shape=shape){
        val controls:@Composable ()->Unit={
            Row(verticalAlignment=Alignment.CenterVertically){
                SmallIcon(Mark.UNDO,actionLabel,!c.busy&&selectable,action)
                val selectionLabel=stringResource(R.string.select_file,row.name.ifBlank{stringResource(R.string.unknown_filename)})
                Checkbox(selected,onToggle,modifier=Modifier.semantics{contentDescription=selectionLabel},enabled=!c.busy&&selectable)
            }
        }
        val metadata=reviewMetadata(row,c.prefs)
        val text:@Composable ()->Unit={
            ReviewFilename(row,Modifier.fillMaxWidth(),compact=true)
            Text(metadata,style=MaterialTheme.typography.labelSmall,modifier=Modifier.fillMaxWidth())
            if(!row.present||row.confirmedTrash)Text(stringResource(R.string.limited),style=MaterialTheme.typography.labelSmall)
        }
        if(mode==ReviewMode.LIST){
            BoxWithConstraints(Modifier.fillMaxWidth().padding(8.dp)){
                val density=LocalDensity.current
                val measurer=rememberTextMeasurer()
                val metadataWidth=with(density){measurer.measure(AnnotatedString(metadata),MaterialTheme.typography.labelSmall,softWrap=false,maxLines=1).size.width.toDp()}
                // Keep the intended two-line text block whenever it fits; move
                // the independent targets to the next row before folding metadata.
                val separateActions=maxWidth-152.dp<maxOf(96.dp*density.fontScale,metadataWidth)
                Column{
                    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)){
                        ReviewPreview(row,Modifier.size(48.dp),compact=true,preview=preview)
                        Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(2.dp)){text()}
                        if(!separateActions)controls()
                    }
                    if(separateActions)Box(Modifier.fillMaxWidth(),contentAlignment=Alignment.CenterEnd){controls()}
                }
            }
        }else{
            Column(Modifier.fillMaxWidth().padding(8.dp),verticalArrangement=Arrangement.spacedBy(2.dp)){
                ReviewPreview(row,Modifier.fillMaxWidth().aspectRatio(1.4f),compact=true,preview=preview)
                text()
                Box(Modifier.fillMaxWidth(),contentAlignment=Alignment.Center){controls()}
            }
        }
    }
}

@Composable private fun ReviewGrid(rows:List<AssetRow>,groups:List<MonthGroup>,grouped:Boolean,mode:ReviewMode,
    c:AppController,selected:Set<String>,validIDs:Set<String>,toggle:(String,Boolean)->Unit,preview:(AssetRow)->Unit,
    actionLabel:Int,action:(AssetRow)->Unit,modifier:Modifier=Modifier){
    Box(modifier.fillMaxWidth()){
        val density=LocalDensity.current
        val measurer=rememberTextMeasurer()
        val style=MaterialTheme.typography.labelSmall
        // At normal widths use two compact cards when the actual metadata fits.
        val samples=remember(rows,mode){if(mode==ReviewMode.GRID)(rows.take(12)+rows.takeLast(12)+rows.groupBy{it.dateSource}.values.mapNotNull{group->group.maxByOrNull{it.bytes?:0L}}).distinctBy{it.id}else emptyList()}
        val sampleWidths=if(mode==ReviewMode.GRID)samples.map{reviewMetadata(it,c.prefs)}.distinct().map{
            measurer.measure(AnnotatedString(it),style,softWrap=false,maxLines=1).size.width
        }else emptyList()
        val minCompact=with(density){(sampleWidths.maxOrNull()?:0).toDp()+16.dp}.coerceIn(150.dp,330.dp)
        val columns=when(mode){
            ReviewMode.DETAILED->GridCells.Adaptive((245*maxOf(1f,density.fontScale)).dp)
            ReviewMode.LIST->GridCells.Fixed(1)
            ReviewMode.GRID->GridCells.Adaptive(minCompact)
        }
        LazyVerticalGrid(columns=columns,modifier=Modifier.fillMaxSize(),verticalArrangement=Arrangement.spacedBy(8.dp),horizontalArrangement=Arrangement.spacedBy(8.dp),
            contentPadding=PaddingValues(top=if(grouped)16.dp else 0.dp)){
            fun LazyGridScope.cards(groupRows:List<AssetRow>){
                items(groupRows,key={it.id}){row->
                    val checked=row.id in selected
                    val enabled=row.id in validIDs
                    if(mode==ReviewMode.DETAILED)ReviewCard(row,c,checked,{toggle(row.id,it)},{preview(row)},returnAction={action(row)},selectable=enabled,actionLabel=actionLabel)
                    else CompactReviewCard(row,c,mode,checked,enabled,{toggle(row.id,it)},{preview(row)},actionLabel){action(row)}
                }
            }
            if(grouped)groups.forEachIndexed{index,group->
                item(key="month:"+group.key,span={GridItemSpan(maxLineSpan)}){
                    Text(monthLabel(group.key),Modifier.fillMaxWidth().padding(top=if(index==0)0.dp else 8.dp),
                        style=MaterialTheme.typography.titleMedium.copy(fontSize=18.sp,fontWeight=FontWeight.SemiBold),textAlign=TextAlign.Center)
                }
                cards(group.rows)
            }else cards(rows)
        }
    }
}

/** Single selection/filter implementation for queue and sorted review, with independent persisted modes. */
@Composable fun ReviewScreen(c:AppController,catalog:Catalog?=null,close:()->Unit={},native:((android.app.PendingIntent)->Unit)?=null){
    val sorted=catalog!=null
    val grouped=catalog?.reviewGroupsByDate?:true
    val catalogIDs=remember(catalog){catalog?.assets?.mapTo(HashSet()){it.id}.orEmpty()}
    val liveSorted=if(sorted)c.rows.filter{it.id in catalogIDs}else emptyList()
    // Preserve last known metadata when access or a row disappears mid-review.
    // Unavailable rows are never actionable in SortedReview.
    val lastSeen=remember(catalog){if(sorted)c.reviewRowsSnapshot().toMutableMap()else mutableMapOf<String,AssetRow>()}
    val rows=if(sorted){
        val liveIDs=liveSorted.mapTo(HashSet()){it.id}
        (liveSorted+lastSeen.values.filter{it.id !in liveIDs}.map{it.copy(present=false)}).filter{it.decision!=Decision.UNSORTED.name}
    }else c.pending
    SideEffect{liveSorted.forEach{lastSeen[it.id]=it};if(sorted)c.rememberReviewRows(liveSorted)}
    val validIDs=rows.filter{!sorted||it.present&&!it.confirmedTrash}.mapTo(HashSet()){it.id}
    var selected by rememberSaveable(stateSaver=selectionSaver){mutableStateOf<Set<String>>(emptySet())}
    var period by rememberSaveable{mutableStateOf<String?>(null)}
    var confirmIDs by remember{mutableStateOf<Set<String>?>(null)}
    var entireCatalog by remember{mutableStateOf(false)}
    var individual by remember{mutableStateOf(false)}
    var optOut by remember{mutableStateOf(false)}
    var previewId by rememberSaveable{mutableStateOf<String?>(null)}
    val groups=remember(rows){months(rows)}
    LaunchedEffect(validIDs,c.pendingLoaded){if(sorted||c.pendingLoaded)selected=selected.intersect(validIDs)}
    LaunchedEffect(groups.map{it.key},c.pendingLoaded){if(sorted||c.pendingLoaded)period=ReviewSelection.validPeriod(period,groups.map{it.key})}
    val effectivePeriod=ReviewSelection.validPeriod(period,groups.map{it.key})
    val visible=groups.filter{effectivePeriod==null||it.key==effectivePeriod}
    val visibleIDs=(if(grouped)visible.flatMap{it.rows}else rows).mapTo(HashSet()){it.id}
    val selection=rows.filter{it.id in selected&&it.id in validIDs}
    val hidden=ReviewSelection.hidden(selection.mapTo(HashSet()){it.id},visibleIDs)
    val mode=if(sorted)c.prefs.sortedMode else c.prefs.queueMode
    fun chooseMode(next:ReviewMode){c.settings{if(sorted)it.copy(sortedMode=next)else it.copy(queueMode=next)}}
    fun confirm(ids:Set<String>,one:Boolean=false,all:Boolean=false){
        individual=one;entireCatalog=all;optOut=false;confirmIDs=ids.toSet()
    }
    fun toggle(id:String,checked:Boolean){if(!c.busy&&id in validIDs)selected=if(checked)selected+id else selected-id}
    BoxWithConstraints(Modifier.fillMaxSize()){
    val shortViewport=maxHeight<400.dp||(LocalDensity.current.fontScale>1.5f&&maxHeight<600.dp)
    val gridHeight=(maxHeight*.65f).coerceAtLeast(150.dp)
    val scroll=rememberScrollState()
    Column(Modifier.fillMaxSize().then(if(shortViewport)Modifier.verticalScroll(scroll)else Modifier).padding(horizontal=16.dp)){
        if(catalog!=null)FlowRow(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween){
            Row(verticalAlignment=Alignment.CenterVertically){
                SmallIcon(Mark.BACK,R.string.back,!c.busy,close)
                Text(catalog.title(),style=MaterialTheme.typography.titleLarge)
            }
            TextButton({confirm(catalogIDs,all=true)},enabled=!c.busy&&validIDs.isNotEmpty()){Text(stringResource(R.string.reset_sorting))}
        }
        if(rows.isEmpty())Text(stringResource(if(sorted)R.string.no_media else R.string.no_pending),
            modifier=Modifier.fillMaxWidth().padding(top=16.dp),textAlign=TextAlign.Center)
        else{
            if(!sorted){
                val photos=rows.count{it.kind==Kind.PHOTO.name||it.kind==Kind.SCREENSHOT.name}
                AlignedMetricRow(listOf(0,1,2),{index->Text(when(index){0->photos.toString();1->(rows.size-photos).toString();else->queueSize(rows)},style=MaterialTheme.typography.titleMedium,textAlign=TextAlign.Center)},
                    {index->Text(stringResource(when(index){0->R.string.photos;1->R.string.videos;else->R.string.total_size}),style=MaterialTheme.typography.labelSmall.copy(lineHeight=13.sp),textAlign=TextAlign.Center)},compact=true)
            }
            ReviewControls(mode,::chooseMode,grouped,groups.map{it.key},effectivePeriod,{period=it},!c.busy&&visibleIDs.any{it in validIDs}){selected=ReviewSelection.selectVisible(selected,visibleIDs,validIDs)}
            ReviewGrid(rows,visible,grouped,mode,c,selected,validIDs,::toggle,{previewId=it.id},
                if(sorted)R.string.reset_item else R.string.mark_unsorted,{row->
                    if(sorted||c.prefs.confirmIndividualReturns)confirm(setOf(row.id),one=true)
                    else c.returnQueued(setOf(row.id))
                },if(shortViewport)Modifier.height(gridHeight)else Modifier.weight(1f))
            SelectionFooter(selection){selected=emptySet()}
            if(hidden>0)Text(stringResource(R.string.hidden_selection,hidden),style=MaterialTheme.typography.bodySmall)
            if(sorted){
                Button({confirm(selection.mapTo(HashSet()){it.id})},enabled=!c.busy&&selection.isNotEmpty(),modifier=Modifier.fillMaxWidth()){Text(stringResource(R.string.reset_selected_sorting))}
            }else{
                val returnLabel=when{selection.isEmpty()->stringResource(R.string.return_selected);selection.size==rows.size->stringResource(R.string.return_all);selection.size==1->stringResource(R.string.return_one_count);else->stringResource(R.string.return_count,selection.size)}
                val trashLabel=when(selection.size){0->stringResource(R.string.trash_selected);1->stringResource(R.string.trash_one_count);else->stringResource(R.string.trash_count,selection.size)}
                OutlinedButton({confirm(selection.mapTo(HashSet()){it.id})},enabled=!c.busy&&selection.isNotEmpty(),modifier=Modifier.fillMaxWidth()){Text(returnLabel)}
                Button({native?.let{c.prepareTrash(selection,it)}},enabled=!c.busy&&selection.isNotEmpty()&&selection.all{it.present},modifier=Modifier.fillMaxWidth(),colors=ButtonDefaults.buttonColors(containerColor=MaterialTheme.colorScheme.error,contentColor=MaterialTheme.colorScheme.onError)){Text(trashLabel)}
            }
        }
    }
    }
    // Snapshot IDs at the initiating tap. Never re-read the changing selection on confirmation.
    confirmIDs?.let{snapshot->
        val ids=if(entireCatalog)snapshot.intersect(catalogIDs)else ReviewSelection.confirmation(snapshot,validIDs)
        if(ids.isNotEmpty())AlertDialog(onDismissRequest={confirmIDs=null},
            title={Text(if(sorted)stringResource(if(entireCatalog)R.string.reset_sorting else if(individual)R.string.reset_item else R.string.reset_selected_sorting)else if(individual)stringResource(R.string.mark_unsorted_question)else (if(ids.size==1)stringResource(R.string.return_one_count)else stringResource(R.string.return_count,ids.size))+"?")},
            text={Column{
                Text(if(sorted){if(individual||entireCatalog)stringResource(R.string.sorting_reset_prompt)else stringResource(R.string.reset_selected_prompt,ids.size)}
                    else if(individual)stringResource(R.string.return_one_explanation)else stringResource(R.string.bulk_return_prompt,ids.size))
                val outside=ids.count{it !in visibleIDs}
                if(!individual&&!entireCatalog&&outside>0)Text(stringResource(R.string.hidden_selection,outside))
                if(individual&&!sorted)Row(verticalAlignment=Alignment.CenterVertically){Checkbox(optOut,{optOut=it});Text(stringResource(R.string.dont_ask_individual))}
            }},
            confirmButton={TextButton({if(sorted)c.resetSorting(ids,onlySorted=!entireCatalog)else c.returnQueued(ids,individual&&optOut);confirmIDs=null},enabled=!c.busy){Text(stringResource(if(sorted)R.string.reset else R.string.mark_unsorted))}},
            dismissButton={TextButton({confirmIDs=null}){Text(stringResource(R.string.cancel))}})
        else LaunchedEffect(snapshot){confirmIDs=null}
    }
    previewId?.let{id->rows.find{it.id==id&&it.present}?.let{row->FullscreenPreview(row,c){previewId=null}}?:LaunchedEffect(id,c.pendingLoaded){if(sorted||c.pendingLoaded)previewId=null}}
}
