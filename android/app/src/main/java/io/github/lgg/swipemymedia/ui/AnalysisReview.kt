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
        val rows=c.scopedMedia.mapNotNull{known[it.id]}.filter{it.decision!=Decision.PENDING.name&&(duplicates||it.decision==Decision.UNSORTED.name)}
        revisions=rows.associate{it.id to it.revised}
        if(duplicates)exact=analyzer.duplicates(rows,c.prefs.systemFavorites){a,b->withContext(Dispatchers.Main){count=a;total=b}}
        else{
            series=analyzer.series(rows,c.prefs.systemFavorites){a,b->withContext(Dispatchers.Main){count=a;total=b}}
            if(series.isNotEmpty())duel=checkpoint.read(key(series[0]),series[0].map{it.id})
        }
        unreadable=analyzer.unreadable
        scanning=false
    }
    Column(Modifier.fillMaxSize().padding(12.dp)){
        Row(verticalAlignment=Alignment.CenterVertically){SmallIcon(Mark.BACK,R.string.back,!submitting,close);Text(stringResource(if(duplicates)R.string.duplicates else R.string.series),style=MaterialTheme.typography.titleLarge)}
        if(scanning){LinearProgressIndicator(progress={if(total==0)0f else count.toFloat()/total},modifier=Modifier.fillMaxWidth());Text(stringResource(R.string.count_total,count,total))}
        else {
            if(unreadable>0)Text(stringResource(R.string.analysis_unavailable,unreadable),style=MaterialTheme.typography.bodySmall)
            if(duplicates){
                if(exact.isEmpty())Text(stringResource(R.string.no_groups))
                else{
                    Text(stringResource(R.string.duplicate_summary,exact.size,bytesText(exact.sumOf{it.extraBytes?:0})?:stringResource(R.string.unknown_size)))
                    OutlinedButton({selected=exact.flatMap{group->group.items.filter{it.id!=group.suggested.id}.map{it.id}}.toSet()}){Text(stringResource(R.string.select_extra))}
                    LazyVerticalGrid(columns=GridCells.Adaptive(130.dp),modifier=Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(8.dp),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                        exact.forEach{group->
                            item(key="group:"+group.digest,span={GridItemSpan(maxLineSpan)}){Text(stringResource(R.string.duplicate_summary,group.items.size,bytesText(group.extraBytes)?:stringResource(R.string.unknown_size)),style=MaterialTheme.typography.titleSmall)}
                            items(group.items,key={it.id}){item->
                                Card{Column(Modifier.padding(6.dp)){
                                    Box(Modifier.fillMaxWidth().aspectRatio(1f)){
                                        known[item.id]?.let{Thumbnail(it,Modifier.fillMaxSize().clickable{preview=item.id})}
                                        Checkbox(item.id in selected,{checked->selected=if(checked)selected+item.id else selected-item.id},modifier=Modifier.align(Alignment.TopEnd))
                                    }
                                    Text(known[item.id]?.name ?: "",maxLines=1,style=MaterialTheme.typography.bodySmall)
                                    if(item.id==group.suggested.id)Text(stringResource(R.string.suggested_keep),style=MaterialTheme.typography.labelSmall)
                                }}
                            }
                        }
                    }
                    Button({confirm=true},enabled=selected.isNotEmpty()&&!submitting,modifier=Modifier.fillMaxWidth()){Text(stringResource(R.string.mark_selected))}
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
    if(confirm)AlertDialog(onDismissRequest={confirm=false},text={Text(stringResource(if(duplicates)R.string.mark_selected else R.string.duel_confirm))},confirmButton={TextButton({
        confirm=false;submitting=true
        scope.launch{
            try{
                if(duplicates){if(c.commitAnalysis(selected,emptySet(),revisions)){selected=emptySet();close()}}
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
