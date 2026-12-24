package io.github.lgg.swipemymedia.ui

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
import io.github.lgg.swipemymedia.core.*
import io.github.lgg.swipemymedia.platform.LocalAnalysis
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@Composable fun AnalysisReview(c:AppController,duplicates:Boolean,close:()->Unit){
    val context=LocalContext.current
    val known=c.rows.associateBy{it.id}
    var exact by remember{mutableStateOf<List<DuplicateGroup>>(emptyList())}
    var series by remember{mutableStateOf<List<List<Candidate>>>(emptyList())}
    var scanning by remember{mutableStateOf(true)}
    var count by remember{mutableIntStateOf(0)}
    var total by remember{mutableIntStateOf(0)}
    var selected by remember{mutableStateOf<Set<String>>(emptySet())}
    var preview by remember{mutableStateOf<String?>(null)}
    var seriesIndex by remember{mutableIntStateOf(0)}
    var comparison by remember{mutableIntStateOf(1)}
    var winners by remember{mutableStateOf<Set<String>>(emptySet())}
    var confirm by remember{mutableStateOf(false)}
    LaunchedEffect(duplicates){
        val analyzer=LocalAnalysis(context,c.library)
        val rows=c.scopedMedia.mapNotNull{known[it.id]}
        if(duplicates)exact=analyzer.duplicates(rows,c.prefs.systemFavorites){a,b->withContext(Dispatchers.Main){count=a;total=b}}
        else series=analyzer.series(rows,c.prefs.systemFavorites){a,b->withContext(Dispatchers.Main){count=a;total=b}}
        scanning=false
    }
    Column(Modifier.fillMaxSize().padding(12.dp)){
        Row(verticalAlignment=Alignment.CenterVertically){SmallIcon(Mark.BACK,R.string.back,click=close);Text(stringResource(if(duplicates)R.string.duplicates else R.string.series),style=MaterialTheme.typography.titleLarge)}
        if(scanning){LinearProgressIndicator(progress={if(total==0)0f else count.toFloat()/total},modifier=Modifier.fillMaxWidth());Text(stringResource(R.string.count_total,count,total))}
        else if(duplicates){
            if(exact.isEmpty())Text(stringResource(R.string.no_groups))
            else{
                Text(bytesText(exact.sumOf{it.extraBytes?:0})?:stringResource(R.string.unknown_size))
                OutlinedButton({selected=exact.flatMap{group->group.items.filter{it.id!=group.suggested.id}.map{it.id}}.toSet()}){Text(stringResource(R.string.select_extra))}
                LazyColumn(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(12.dp)){
                    items(exact){group->
                        Card{Column(Modifier.padding(10.dp)){
                            Text(stringResource(R.string.count_total,group.items.size-1,group.items.size))
                            group.items.forEach{item->
                                Row(verticalAlignment=Alignment.CenterVertically){
                                    known[item.id]?.let{Thumbnail(it,Modifier.size(76.dp).clickable{preview=item.id})}
                                    Column(Modifier.weight(1f).padding(6.dp)){Text(known[item.id]?.name ?: "");if(item.id==group.suggested.id)Text(stringResource(R.string.suggested_keep),style=MaterialTheme.typography.bodySmall)}
                                    Checkbox(item.id in selected,{checked->selected=if(checked)selected+item.id else selected-item.id})
                                }
                            }
                        }}
                    }
                }
                Button({confirm=true},enabled=selected.isNotEmpty(),modifier=Modifier.fillMaxWidth()){Text(stringResource(R.string.mark_selected))}
            }
        }else if(series.isEmpty()||seriesIndex>=series.size) Text(stringResource(R.string.no_groups))
        else{
            val group=series[seriesIndex]
            if(comparison<group.size){
                val a=group.firstOrNull{it.id in winners}?:group[comparison-1]
                val b=group[comparison]
                Row(Modifier.fillMaxWidth().weight(1f),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                    listOf(a,b).forEach{item->Column(Modifier.weight(1f)){known[item.id]?.let{Thumbnail(it,Modifier.fillMaxWidth().weight(1f).clickable{preview=item.id})};Button({winners=winners+item.id;comparison++},modifier=Modifier.fillMaxWidth()){Text(stringResource(R.string.keep))}}}
                }
                Row{TextButton({winners=winners+a.id+b.id;comparison++}){Text(stringResource(R.string.keep_both))};TextButton({winners=winners+a.id+b.id;comparison++}){Text(stringResource(R.string.skip))};TextButton({if(comparison>1){comparison--;winners=emptySet()}}){Text(stringResource(R.string.undo))}}
            }else{
                Text(stringResource(R.string.review))
                LazyColumn(Modifier.weight(1f)){items(group){item->Row(verticalAlignment=Alignment.CenterVertically){known[item.id]?.let{Thumbnail(it,Modifier.size(80.dp).clickable{preview=item.id})};Text(known[item.id]?.name ?: "",Modifier.weight(1f));Checkbox(item.id in selected,{checked->selected=if(checked)selected+item.id else selected-item.id})}}}
                OutlinedButton({selected=group.filter{it.id !in winners}.map{it.id}.toSet()}){Text(stringResource(R.string.select_rejected))}
                Button({confirm=true}){Text(stringResource(R.string.confirm))}
            }
        }
    }
    preview?.let{id->known[id]?.let{row->AlertDialog(onDismissRequest={preview=null},text={Box(Modifier.height(350.dp)){MediaView(row,c.prefs,c.sessionAudio,{c.sessionAudio=!c.sessionAudio})}},confirmButton={TextButton({preview=null}){Text(stringResource(R.string.back))}})}}
    if(confirm)AlertDialog(onDismissRequest={confirm=false},text={Text(stringResource(R.string.mark_selected))},confirmButton={TextButton({
        confirm=false
        if(duplicates){c.commitAnalysis(selected,emptySet());selected=emptySet();close()}
        else{c.commitAnalysis(selected,series[seriesIndex].map{it.id}.toSet()-selected);seriesIndex++;comparison=1;winners=emptySet();selected=emptySet()}
    }){Text(stringResource(R.string.confirm))}},dismissButton={TextButton({confirm=false}){Text(stringResource(R.string.cancel))}})
}
