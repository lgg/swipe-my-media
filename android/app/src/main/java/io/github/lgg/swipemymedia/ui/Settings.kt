package io.github.lgg.swipemymedia.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.platform.LocalContext
import android.content.Intent
import android.net.Uri
import io.github.lgg.swipemymedia.*
import io.github.lgg.swipemymedia.core.*

private data class Setting(val id:Int,val group:Int,val item:@Composable ()->Unit)
@Composable private fun Toggle(text:Int,value:Boolean,onChange:(Boolean)->Unit){
    Row(Modifier.fillMaxWidth().padding(vertical=4.dp),verticalAlignment=Alignment.CenterVertically){
        Text(stringResource(text),modifier=Modifier.weight(1f));Switch(value,onChange,colors=SwitchDefaults.colors(checkedTrackColor=MaterialTheme.colorScheme.primary,checkedThumbColor=MaterialTheme.colorScheme.onPrimary))
    }
}
@Composable private fun NumberField(label:Int,value:Int,onChange:(Int)->Unit){
    var input by remember(value){mutableStateOf(value.toString())}
    OutlinedTextField(input,{new->input=new;new.toIntOrNull()?.takeIf{it>0}?.let(onChange)},label={Text(stringResource(label))},singleLine=true,
        keyboardOptions=androidx.compose.foundation.text.KeyboardOptions(keyboardType=androidx.compose.ui.text.input.KeyboardType.Number))
}
@Composable fun Settings(c:AppController,chooseDirectory:()->Unit,requestAccess:()->Unit,wizard:()->Unit){
    val p=c.prefs
    val context=LocalContext.current
    var category by remember{mutableIntStateOf(R.string.general)}
    var search by remember{mutableStateOf("")}
    var target by remember{mutableStateOf<Int?>(null)}
    val listState=rememberLazyListState()
    var confirmReset by remember{mutableStateOf(false)}
    var confirmSorting by remember{mutableStateOf(false)}
    val categories=listOf(R.string.general,R.string.appearance,R.string.sorting,R.string.playback,R.string.album_favorites,R.string.achievements,R.string.notifications,R.string.help_data)
    val settings=mutableListOf<Setting>()
    fun add(id:Int,group:Int,content:@Composable()->Unit){settings.add(Setting(id,group,content))}
    fun toggle(id:Int,group:Int,value:Boolean,update:(Preferences,Boolean)->Preferences){add(id,group){Toggle(id,value){next->c.settings{update(it,next)}}}}
    add(R.string.access,R.string.general){OutlinedButton(requestAccess){Text(stringResource(R.string.grant_access))}}
    add(R.string.source,R.string.general){Column{
        Choice(stringResource(R.string.source),p.rememberedSources,p.sourceVolume+":"+p.source,{it.substringAfter(':')}){value->c.settings{it.copy(sourceVolume=value.substringBefore(':'),source=value.substringAfter(':'))}}
        OutlinedButton(chooseDirectory){Text(stringResource(R.string.choose_source))}
    }}
    toggle(R.string.recursive,R.string.general,p.recursive){a,b->a.copy(recursive=b)}
    add(R.string.date_format,R.string.general){Choice(stringResource(R.string.date_format),listOf("automatic","yyyy-MM-dd","dd.MM.yyyy","MM/dd/yyyy"),p.dateFormat,{it}){c.settings{a->a.copy(dateFormat=it)}}}
    add(R.string.time_format,R.string.general){Choice(stringResource(R.string.time_format),listOf("automatic","12","24"),p.timeFormat,{it}){c.settings{a->a.copy(timeFormat=it)}}}
    add(R.string.theme,R.string.appearance){Choice(stringResource(R.string.theme),Theme.entries,p.theme,{stringResource(when(it){Theme.SYSTEM->R.string.system;Theme.LIGHT->R.string.light;Theme.AMOLED->R.string.amoled})}){c.settings{a->a.copy(theme=it)}}}
    add(R.string.accent,R.string.appearance){
        Column{Text(stringResource(R.string.accent));Row(horizontalArrangement=Arrangement.spacedBy(12.dp)){
            listOf(0xff26b96a,0xff409cff,0xffff9f0a,0xfff472b6,0xffa78bfa).forEach{color->Box(Modifier.size(38.dp).background(Color(color),androidx.compose.foundation.shape.CircleShape).border(if(p.accent==color)3.dp else 0.dp,MaterialTheme.colorScheme.onSurface,androidx.compose.foundation.shape.CircleShape).clickable{c.settings{it.copy(accent=color)}})}
        }}
    }
    toggle(R.string.bottom_nav,R.string.appearance,p.bottomNavigation){a,b->a.copy(bottomNavigation=b)}
    add(R.string.navigation,R.string.appearance){
        Column{Section.entries.forEach{section->
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                Checkbox(section in p.sections,{enabled->c.settings{a->a.copy(sections=if(enabled)(a.sections+section).distinct()else a.sections-section)}},enabled=section!=Section.HOME)
                Text(stringResource(section.label()),Modifier.weight(1f))
                if(section in p.sections && p.sections.indexOf(section)>0)TextButton({
                    c.settings{a->val s=a.sections.toMutableList();val i=s.indexOf(section);s[i]=s[i-1];s[i-1]=section;a.copy(sections=s)}
                }){Text(stringResource(R.string.up))}
            }
        }}
    }
    val directions=listOf(Direction.UP to R.string.up,Direction.DOWN to R.string.down,Direction.LEFT to R.string.left,Direction.RIGHT to R.string.right)
    directions.forEach{(direction,id)->add(id,R.string.sorting){Choice(stringResource(id),Action.entries,p.bindings.getValue(direction),{stringResource(it.label())}){action->c.settings{a->a.copy(bindings=a.bindings+(direction to action))}}}}
    add(R.string.sensitivity,R.string.sorting){Choice(stringResource(R.string.sensitivity),Sensitivity.entries,p.sensitivity,{stringResource(when(it){Sensitivity.EASY->R.string.easy;Sensitivity.STANDARD->R.string.standard;Sensitivity.STRICT->R.string.strict})}){c.settings{a->a.copy(sensitivity=it)}}}
    add(R.string.mode,R.string.sorting){Choice(stringResource(R.string.mode),Mode.entries,p.mode,{stringResource(it.label())}){c.settings{a->a.copy(mode=it)}}}
    add(R.string.batch_size,R.string.sorting){NumberField(R.string.batch_size,p.batchSize){value->c.settings{it.copy(batchSize=value)}}}
    add(R.string.asset_order,R.string.sorting){Choice(stringResource(R.string.asset_order),Order.entries,p.assetOrder,{stringResource(it.label())}){c.settings{a->a.copy(assetOrder=it)}}}
    add(R.string.catalog_order,R.string.sorting){Choice(stringResource(R.string.catalog_order),CatalogOrder.entries,p.catalogOrder,{stringResource(it.label())}){c.settings{a->a.copy(catalogOrder=it)}}}
    toggle(R.string.include_videos,R.string.sorting,p.includeVideos){a,b->a.copy(includeVideos=b)}
    toggle(R.string.include_screenshots,R.string.sorting,p.includeScreenshots){a,b->a.copy(includeScreenshots=b)}
    toggle(R.string.include_recordings,R.string.sorting,p.includeRecordings){a,b->a.copy(includeRecordings=b)}
    toggle(R.string.hide_completed,R.string.sorting,p.hideCompleted){a,b->a.copy(hideCompleted=b)}
    toggle(R.string.action_buttons,R.string.sorting,p.actionButtons){a,b->a.copy(actionButtons=b)}
    toggle(R.string.haptics,R.string.sorting,p.haptics){a,b->a.copy(haptics=b)}
    toggle(R.string.show_progress,R.string.playback,p.progress){a,b->a.copy(progress=b)}
    toggle(R.string.show_date,R.string.playback,p.creationDate){a,b->a.copy(creationDate=b)}
    toggle(R.string.show_size,R.string.playback,p.fileSize){a,b->a.copy(fileSize=b)}
    toggle(R.string.show_filename,R.string.playback,p.filename){a,b->a.copy(filename=b)}
    toggle(R.string.autoplay,R.string.playback,p.autoplay){a,b->a.copy(autoplay=b)}
    toggle(R.string.audio,R.string.playback,p.audio){a,b->a.copy(audio=b)}
    toggle(R.string.loop,R.string.playback,p.loop){a,b->a.copy(loop=b)}
    toggle(R.string.always_scrubber,R.string.playback,p.alwaysScrubber){a,b->a.copy(alwaysScrubber=b)}
    toggle(R.string.auto_advance,R.string.playback,p.autoAdvance){a,b->a.copy(autoAdvance=b)}
    toggle(R.string.quick_albums,R.string.album_favorites,p.quickAlbums){a,b->a.copy(quickAlbums=b)}
    toggle(R.string.system_favorites,R.string.album_favorites,p.systemFavorites){a,b->a.copy(systemFavorites=b)}
    toggle(R.string.favorite_counts,R.string.album_favorites,p.favoriteCounts){a,b->a.copy(favoriteCounts=b)}
    add(R.string.album_order,R.string.album_favorites){Choice(stringResource(R.string.album_order),AlbumOrder.entries,p.albumOrder,{stringResource(if(it==AlbumOrder.RECENT)R.string.recent else R.string.alphabetical)}){c.settings{a->a.copy(albumOrder=it)}}}
    toggle(R.string.achievement_display,R.string.achievements,p.achievements){a,b->a.copy(achievements=b)}
    toggle(R.string.achievement_animations,R.string.achievements,p.achievementAnimation){a,b->a.copy(achievementAnimation=b)}
    toggle(R.string.congratulations,R.string.achievements,p.congratulations){a,b->a.copy(congratulations=b)}
    val notificationPermission=androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()){}
    add(R.string.notification_enabled,R.string.notifications){Toggle(R.string.notification_enabled,p.notificationEnabled){enabled->
        c.settings{it.copy(notificationEnabled=enabled)}
        if(enabled && android.os.Build.VERSION.SDK_INT>=33)notificationPermission.launch(android.Manifest.permission.POST_NOTIFICATIONS)
    }}
    add(R.string.notification_threshold,R.string.notifications){NumberField(R.string.notification_threshold,p.notificationThreshold){v->c.settings{it.copy(notificationThreshold=v)}}}
    add(R.string.frequency,R.string.notifications){NumberField(R.string.frequency,p.notificationFrequencyDays){v->c.settings{it.copy(notificationFrequencyDays=v)}}}
    add(R.string.preferred_time,R.string.notifications){OutlinedButton({
        android.app.TimePickerDialog(context,{_,h,m->c.settings{it.copy(notificationMinute=h*60+m)}},p.notificationMinute/60,p.notificationMinute%60,true).show()
    }){Text(stringResource(R.string.preferred_time)+" "+String.format(java.util.Locale.getDefault(),"%02d:%02d",p.notificationMinute/60,p.notificationMinute%60))}}
    add(R.string.approximate,R.string.notifications){Text(stringResource(R.string.approximate),style=MaterialTheme.typography.bodySmall)}
    if(c.storyOffers>0)toggle(R.string.story_offer,R.string.achievements,p.stories){a,b->a.copy(stories=b)}
    add(R.string.wizard,R.string.help_data){OutlinedButton(wizard){Text(stringResource(R.string.wizard))}}
    add(R.string.reset_gestures,R.string.help_data){OutlinedButton({c.settings{it.copy(bindings=MediaRules.defaultBindings)}}){Text(stringResource(R.string.reset_gestures))}}
    add(R.string.reset_navigation,R.string.help_data){OutlinedButton({c.settings{it.copy(bottomNavigation=true,sections=Preferences().sections)}}){Text(stringResource(R.string.reset_navigation))}}
    add(R.string.reset_sorting,R.string.help_data){OutlinedButton({confirmSorting=true}){Text(stringResource(R.string.reset_sorting))}}
    add(R.string.reset_settings,R.string.help_data){OutlinedButton({confirmReset=true}){Text(stringResource(R.string.reset_settings))}}
    add(R.string.about,R.string.help_data){Column(horizontalAlignment=Alignment.CenterHorizontally,modifier=Modifier.fillMaxWidth()){
        Image(androidx.compose.ui.res.painterResource(R.drawable.app_icon),stringResource(R.string.app_name),Modifier.size(72.dp))
        Text(stringResource(R.string.app_name)+" 1.0.0")
        Text(stringResource(R.string.created_by));TextButton({context.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("https://github.com/lgg/swipe-my-media")))}){Text(stringResource(R.string.star))}
    }}
    Column(Modifier.fillMaxSize().padding(12.dp)){
        OutlinedTextField(search,{search=it},label={Text(stringResource(R.string.search_settings))},modifier=Modifier.fillMaxWidth(),singleLine=true)
        LazyRow(horizontalArrangement=Arrangement.spacedBy(6.dp)){items(categories){id->FilterChip(selected=category==id,onClick={category=id;search=""},label={Text(stringResource(id))})}}
        val visible=settings.filter{it.group==category}
        fun matches(row:Setting):Boolean{
            val entry=context.resources.getResourceEntryName(row.id)
            val res=context.resources.getIdentifier("keywords_"+entry,"string",context.packageName)
            val keywords=if(res!=0)context.getString(res)else ""
            val haystack=(context.getString(row.id)+" "+context.getString(row.group)+" "+keywords).lowercase(java.util.Locale.getDefault())
            return search.trim().lowercase(java.util.Locale.getDefault()).split(Regex("\\s+")).all{haystack.contains(it)}
        }
        LaunchedEffect(target,category){val index=visible.indexOfFirst{it.id==target};if(index>=0){listState.animateScrollToItem(index);kotlinx.coroutines.delay(1800);target=null}}
        LazyColumn(state=listState,verticalArrangement=Arrangement.spacedBy(8.dp)){
            if(search.isNotBlank())items(settings.filter(::matches),key={it.id}){row->
                TextButton({category=row.group;target=row.id;search=""}){Column{Text(context.getString(row.id));Text(context.getString(row.group),style=MaterialTheme.typography.bodySmall)}}
            }else items(visible,key={it.id}){row->
                Box(Modifier.fillMaxWidth().background(if(target==row.id)MaterialTheme.colorScheme.primary.copy(alpha=0.15f)else Color.Transparent)){row.item()}
            }
        }
    }
    if(confirmSorting)AlertDialog(onDismissRequest={confirmSorting=false},text={Text(stringResource(R.string.sorting_reset_prompt))},confirmButton={TextButton({confirmSorting=false;c.resetSorting(c.media.map{it.id}.toSet())}){Text(stringResource(R.string.reset))}},dismissButton={TextButton({confirmSorting=false}){Text(stringResource(R.string.cancel))}})
    if(confirmReset)AlertDialog(onDismissRequest={confirmReset=false},text={Text(stringResource(R.string.settings_reset_prompt))},confirmButton={TextButton({c.settings{Preferences(onboarded=true)};confirmReset=false}){Text(stringResource(R.string.reset))}},dismissButton={TextButton({confirmReset=false}){Text(stringResource(R.string.cancel))}})
}
@Composable fun Wizard(c:AppController,requestAccess:()->Unit,finish:()->Unit){
    var customize by remember{mutableStateOf(false)}
    var step by remember{mutableIntStateOf(0)}
    Column(Modifier.fillMaxSize().padding(24.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
        Image(androidx.compose.ui.res.painterResource(R.drawable.app_icon),stringResource(R.string.app_name),Modifier.size(100.dp))
        Text(stringResource(R.string.app_name),style=MaterialTheme.typography.headlineMedium)
        if(!customize){
            Button({requestAccess();finish()},Modifier.fillMaxWidth()){Text(stringResource(R.string.defaults))}
            OutlinedButton({customize=true},Modifier.fillMaxWidth()){Text(stringResource(R.string.customize))}
        }else{
            when(step){
                0->Choice(stringResource(R.string.theme),Theme.entries,c.prefs.theme,{stringResource(when(it){Theme.SYSTEM->R.string.system;Theme.LIGHT->R.string.light;Theme.AMOLED->R.string.amoled})}){c.settings{p->p.copy(theme=it)}}
                1->Button(requestAccess){Text(stringResource(R.string.grant_access))}
                2->Direction.entries.forEach{direction->Choice(stringResource(when(direction){Direction.UP->R.string.up;Direction.DOWN->R.string.down;Direction.LEFT->R.string.left;Direction.RIGHT->R.string.right}),Action.entries,c.prefs.bindings.getValue(direction),{stringResource(it.label())}){action->c.settings{p->p.copy(bindings=p.bindings+(direction to action))}}}
                3->{Toggle(R.string.include_videos,c.prefs.includeVideos){c.settings{p->p.copy(includeVideos=it)}};Toggle(R.string.include_screenshots,c.prefs.includeScreenshots){c.settings{p->p.copy(includeScreenshots=it)}};Toggle(R.string.include_recordings,c.prefs.includeRecordings){c.settings{p->p.copy(includeRecordings=it)}}}
                4->{Toggle(R.string.system_favorites,c.prefs.systemFavorites){c.settings{p->p.copy(systemFavorites=it)}};Toggle(R.string.quick_albums,c.prefs.quickAlbums){c.settings{p->p.copy(quickAlbums=it)}}}
                5->{Toggle(R.string.autoplay,c.prefs.autoplay){c.settings{p->p.copy(autoplay=it)}};Toggle(R.string.audio,c.prefs.audio){c.settings{p->p.copy(audio=it)}};Toggle(R.string.haptics,c.prefs.haptics){c.settings{p->p.copy(haptics=it)}}}
                6->{Toggle(R.string.achievement_display,c.prefs.achievements){c.settings{p->p.copy(achievements=it)}};Toggle(R.string.congratulations,c.prefs.congratulations){c.settings{p->p.copy(congratulations=it)}}}
            }
            Row{if(step>0)TextButton({step--}){Text(stringResource(R.string.back))};Button({if(step>=6)finish()else step++}){Text(stringResource(R.string.continue_label))}}
        }
    }
}
