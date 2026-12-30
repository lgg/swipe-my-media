package io.github.lgg.swipemymedia.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.clickable
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import io.github.lgg.swipemymedia.*
import io.github.lgg.swipemymedia.R
import io.github.lgg.swipemymedia.core.*
import io.github.lgg.swipemymedia.platform.LocalAnalysis
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.launch

@Composable fun AnalysisReview(c:AppController,duplicates:Boolean,close:()->Unit){
    val context=LocalContext.current
    val known=remember(c.rows){c.rows.associateBy{it.id}}
    val checkpoint=remember{DuelStore(context)}
    val scope=rememberCoroutineScope()
    var exact by remember{mutableStateOf<List<DuplicateGroup>>(emptyList())}
    var series by remember{mutableStateOf<List<List<Candidate>>>(emptyList())}
    var revisions by remember{mutableStateOf<Map<String,Long?>>(emptyMap())}
    var scanning by remember{mutableStateOf(true)}
    var count by remember{mutableIntStateOf(0)}
    var total by remember{mutableIntStateOf(0)}
    var unreadable by remember{mutableIntStateOf(0)}
    var selected by remember{mutableStateOf<Set<String>>(emptySet())}
    var preview by remember{mutableStateOf<String?>(null)}
    var seriesIndex by remember{mutableIntStateOf(0)}
    var duel by remember{mutableStateOf<DuelState?>(null)}
    var confirm by remember{mutableStateOf(false)}
    var warned by remember{mutableStateOf(false)}
    var confirmedSelection by remember{mutableStateOf<Set<String>>(emptySet())}
    fun losesAllCopies(ids:Set<String>)=AnalysisRules.losesAllCopies(exact,ids,known.values.filter{it.present&&it.decision!=Decision.PENDING.name&&it.revised==revisions[it.id]}.map{it.id}.toSet())
    var submitting by remember{mutableStateOf(false)}
    fun key(group:List<Candidate>):String{
        val value=group.joinToString("\u0000"){it.id+":"+revisions[it.id]}
        return java.security.MessageDigest.getInstance("SHA-256").digest(value.toByteArray()).joinToString(""){"%02x".format(it.toInt()and 255)}
    }
    fun setDuel(group:List<Candidate>,next:DuelState){
        try{checkpoint.save(key(group),next);duel=next}catch(_:Exception){c.problem=R.string.error_state}
    }
    BackHandler(enabled=!submitting){close()}
    LaunchedEffect(duplicates){
        val analyzer=LocalAnalysis(context,c.library)
        val rows=c.scopedMedia.mapNotNull{known[it.id]}.filter{duplicates||it.decision==Decision.UNSORTED.name}
        revisions=rows.associate{it.id to it.revised}
        if(duplicates)exact=analyzer.duplicates(rows,c.prefs.systemFavorites){a,b->withContext(Dispatchers.Main){count=a;total=b}}
        else{
            series=analyzer.series(rows,c.prefs.systemFavorites){a,b->withContext(Dispatchers.Main){count=a;total=b}}
            if(series.isNotEmpty())duel=checkpoint.read(key(series[0]),series[0].map{it.id})
        }
        unreadable=analyzer.unreadable
        scanning=false
    }
    Column(Modifier.fillMaxSize().padding(16.dp)){
        Row(verticalAlignment=Alignment.CenterVertically){SmallIcon(Mark.BACK,R.string.back,!submitting,close);Text(stringResource(if(duplicates)R.string.duplicates else R.string.series),style=MaterialTheme.typography.titleLarge)}
        if(scanning){LinearProgressIndicator(progress={if(total==0)0f else count.toFloat()/total},modifier=Modifier.fillMaxWidth());Text(stringResource(R.string.count_total,count,total))}
        else {
            if(unreadable>0)Text(stringResource(R.string.analysis_unavailable,unreadable),style=MaterialTheme.typography.bodySmall)
            if(duplicates){
                if(exact.isEmpty())Text(stringResource(R.string.no_groups))
                else{
                    val currentGroups=exact.map{g->g to g.items.mapNotNull{candidate->known[candidate.id]?.takeIf{row->row.present&&row.revised==revisions[row.id]}?.copy(bytes=candidate.bytes)}}.filter{it.second.size>1}.map{(group,rows)->DuplicateGroup(group.digest,group.items.filter{item->rows.any{it.id==item.id}}) to rows}
                    val validIDs=currentGroups.flatMap{(_,items)->items.filter{it.decision!=Decision.PENDING.name}.map{it.id}}.toSet()
                    LaunchedEffect(validIDs){selected=selected.intersect(validIDs)}
                    if(currentGroups.isEmpty())Text(stringResource(R.string.no_groups))
                    else{
                    val selectedRows=currentGroups.flatMap{it.second}.filter{it.id in selected&&it.id in validIDs}
                    val extras=currentGroups.flatMap{(g,items)->items.filter{it.id!=g.suggested.id}}
                    Card(Modifier.fillMaxWidth()){
                        Column(Modifier.fillMaxWidth().padding(12.dp),horizontalAlignment=Alignment.CenterHorizontally){
                            AlignedMetricRow(listOf(0,1),{index->Text(if(index==0)currentGroups.size.toString()else queueSize(extras),style=MaterialTheme.typography.titleMedium,textAlign=androidx.compose.ui.text.style.TextAlign.Center)},{index->Text(stringResource(if(index==0)R.string.duplicate_groups else R.string.extra_copies),style=MaterialTheme.typography.labelSmall,textAlign=androidx.compose.ui.text.style.TextAlign.Center)})
                            Button({selected=currentGroups.flatMap{(group,items)->items.filter{it.id!=group.suggested.id&&it.id in validIDs}.map{it.id}}.toSet()},modifier=Modifier.fillMaxWidth(),enabled=!submitting){Text(stringResource(R.string.auto_select_extra))}
                            Text(stringResource(R.string.auto_select_explanation),style=MaterialTheme.typography.bodySmall,textAlign=androidx.compose.ui.text.style.TextAlign.Center)
                        }
                    }
                    LazyVerticalGrid(columns=GridCells.Adaptive(245.dp),modifier=Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(8.dp),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                        currentGroups.forEachIndexed{index,(group,items)->
                            item(key="group:"+group.digest,span={GridItemSpan(maxLineSpan)}){
                                Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                                    Text(stringResource(R.string.duplicate_group,index+1),modifier=Modifier.weight(1f),style=MaterialTheme.typography.titleSmall)
                                    Text(stringResource(R.string.identical_files,items.size),style=MaterialTheme.typography.labelSmall)
                                    Spacer(Modifier.width(6.dp))
                                    Surface(shape=androidx.compose.foundation.shape.RoundedCornerShape(8.dp),color=MaterialTheme.colorScheme.surfaceVariant){Text(stringResource(R.string.group_total,queueSize(items)),Modifier.padding(horizontal=5.dp,vertical=3.dp),style=MaterialTheme.typography.labelSmall)}
                                }
                            }
                            items(items,key={it.id}){row->
                                ReviewCard(row,c,row.id in selected,{checked->if(row.id in validIDs)selected=if(checked)selected+row.id else selected-row.id},{preview=row.id},recommended=row.id==group.suggested.id,selectable=row.id in validIDs)
                            }
                        }
                    }
                    SelectionFooter(selectedRows){selected=emptySet()}
                    Button({confirmedSelection=selectedRows.map{it.id}.toSet();warned=losesAllCopies(confirmedSelection);confirm=true},enabled=selectedRows.isNotEmpty()&&!submitting,modifier=Modifier.fillMaxWidth()){Text(stringResource(R.string.add_deletion_queue))}
                    }
                }
            }else if(seriesIndex>=series.size)Text(stringResource(R.string.no_groups))
            else{
                val group=series[seriesIndex];val ids=group.map{it.id}
                val state=duel
                if(state!=null){
                    if(state.step.next<group.size){
                        val a=group.first{it.id==state.step.champion};val b=group[state.step.next]
                        Text(stringResource(R.string.count_total,state.step.next,group.size-1))
                        Row(Modifier.fillMaxWidth().weight(1f),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                            listOf(a,b).forEachIndexed{index,item->Column(Modifier.weight(1f)){known[item.id]?.let{Thumbnail(it,Modifier.fillMaxWidth().weight(1f).clickable{preview=item.id})};Button({setDuel(group,state.choose(ids,if(index==0)DuelChoice.LEFT else DuelChoice.RIGHT))},modifier=Modifier.fillMaxWidth()){Text(stringResource(R.string.keep))}}}
                        }
                        Row{TextButton({setDuel(group,state.choose(ids,DuelChoice.BOTH))}){Text(stringResource(R.string.keep_both))};TextButton({setDuel(group,state.choose(ids,DuelChoice.SKIP))}){Text(stringResource(R.string.skip))};TextButton({setDuel(group,state.reverse())},enabled=state.undo.isNotEmpty()){Text(stringResource(R.string.undo))}}
                    }else{
                        Text(stringResource(R.string.review))
                        LazyColumn(Modifier.weight(1f)){items(group,key={it.id}){item->
                            Row(verticalAlignment=Alignment.CenterVertically){
                                known[item.id]?.let{Thumbnail(it,Modifier.size(80.dp).clickable{preview=item.id})}
                                Column(Modifier.weight(1f)){Text(known[item.id]?.name?:"");Text(stringResource(if(item.id in state.selected)R.string.trash else if(item.id in state.step.untouched)R.string.unsorted else R.string.keep),style=MaterialTheme.typography.bodySmall)}
                                Checkbox(item.id in state.selected,{checked->setDuel(group,state.copy(selected=if(checked)state.selected+item.id else state.selected-item.id))})
                            }
                        }}
                        OutlinedButton({setDuel(group,state.copy(selected=state.proposed(ids)))}){Text(stringResource(R.string.select_rejected))}
                        Row{TextButton({setDuel(group,state.reverse())},enabled=state.undo.isNotEmpty()){Text(stringResource(R.string.undo))};Button({confirm=true},enabled=!submitting){Text(stringResource(R.string.confirm))}}
                    }
                }
            }
        }
    }
    preview?.let{id->known[id]?.let{row->FullscreenPreview(row,c){preview=null}}}
    if(confirm)AlertDialog(onDismissRequest={confirm=false},text={Text(stringResource(if(duplicates){if(warned)R.string.no_survivor else R.string.add_deletion_queue}else R.string.duel_confirm))},confirmButton={TextButton({
        confirm=false;submitting=true
        scope.launch{
            try{
                if(duplicates){
                    val groupsToProtect=if(warned)emptyList()else exact.map{group->group.items.map{it.id}.toSet()}
                    if(c.commitAnalysis(confirmedSelection,emptySet(),revisions,groupsToProtect)){selected=emptySet();close()}
                }
                else{
                    val group=series[seriesIndex];val state=requireNotNull(duel)
                    val keep=group.map{it.id}.toSet()-state.selected-state.step.untouched
                    if(c.commitAnalysis(state.selected,keep,revisions)){
                        checkpoint.clear(key(group));seriesIndex++
                        duel=series.getOrNull(seriesIndex)?.let{checkpoint.read(key(it),it.map{item->item.id})}
                    }
                }
            }finally{submitting=false}
        }
    }){Text(stringResource(R.string.confirm))}},dismissButton={TextButton({confirm=false}){Text(stringResource(R.string.cancel))}})
}
