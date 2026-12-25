package io.github.lgg.swipemymedia.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.lazy.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.platform.LocalContext
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.text.style.TextDecoration
import android.content.Intent
import android.net.Uri
import io.github.lgg.swipemymedia.*
import io.github.lgg.swipemymedia.R
import io.github.lgg.swipemymedia.core.*

private data class Setting(val id:Int,val group:Int,val item:@Composable ()->Unit)
@Composable private fun Toggle(text:Int,value:Boolean,onChange:(Boolean)->Unit){
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp).toggleable(value=value,role=Role.Switch,onValueChange=onChange).padding(vertical=4.dp),verticalAlignment=Alignment.CenterVertically){
        Text(stringResource(text),modifier=Modifier.weight(1f));Switch(value,null,colors=SwitchDefaults.colors(checkedTrackColor=MaterialTheme.colorScheme.primary,checkedThumbColor=MaterialTheme.colorScheme.onPrimary))
    }
}
@Composable private fun AccentPalette(c:AppController){
    val colors=listOf(0xff26b96a to R.string.accent_emerald,0xff409cff to R.string.accent_blue,0xffff9f0a to R.string.accent_orange,0xfff472b6 to R.string.accent_pink,0xffa78bfa to R.string.accent_purple)
    Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(4.dp)){
        colors.forEach{(color,label)->
            val name=stringResource(label)
            Box(Modifier.size(48.dp).selectable(selected=c.prefs.accent==color,role=Role.RadioButton,onClick={c.settings{it.copy(accent=color)}})
                .semantics{contentDescription=name},contentAlignment=Alignment.Center){
                Box(Modifier.size(38.dp).background(Color(color),androidx.compose.foundation.shape.CircleShape).border(if(c.prefs.accent==color)3.dp else 0.dp,MaterialTheme.colorScheme.onSurface,androidx.compose.foundation.shape.CircleShape))
            }
        }
    }
}
@Composable private fun NumberField(label:Int,value:Int,min:Int=1,max:Int=Int.MAX_VALUE,onChange:(Int)->Unit){
    var input by remember(value){mutableStateOf(value.toString())}
    OutlinedTextField(input,{new->input=new;new.toIntOrNull()?.takeIf{it in min..max}?.let(onChange)},label={Text(stringResource(label))},singleLine=true,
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
    var resetTarget by remember{mutableStateOf<PreferenceReset?>(null)}
    val categories=listOf(R.string.general,R.string.appearance,R.string.sorting,R.string.playback,R.string.album_favorites,R.string.achievements,R.string.notifications,R.string.help_data)
    val settings=mutableListOf<Setting>()
    fun add(id:Int,group:Int,content:@Composable () -> Unit){settings.add(Setting(id,group,content))}
    fun toggle(id:Int,group:Int,value:Boolean,update:(Preferences,Boolean)->Preferences){add(id,group){Toggle(id,value){next->c.settings{update(it,next)}}}}
    add(R.string.access,R.string.general){Column{OutlinedButton(requestAccess){Text(stringResource(R.string.grant_access))};OutlinedButton({context.startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,Uri.parse("package:"+context.packageName)))}){Text(stringResource(R.string.app_permissions))}}}
    add(R.string.source,R.string.general){Column{
        Choice(stringResource(R.string.source),p.rememberedSources,p.sourceVolume+":"+p.source,{it.substringAfter(':')}){value->c.settings{it.copy(sourceVolume=value.substringBefore(':'),source=value.substringAfter(':'))}}
        OutlinedButton(chooseDirectory){Text(stringResource(R.string.choose_source))}
    }}
    toggle(R.string.recursive,R.string.general,p.recursive){a,b->a.copy(recursive=b)}
    add(R.string.date_format,R.string.general){FormatChoice(c,true)}
    add(R.string.time_format,R.string.general){FormatChoice(c,false)}
    add(R.string.language,R.string.general){LockedLanguage()}
    add(R.string.theme,R.string.appearance){Choice(stringResource(R.string.theme),Theme.entries,p.theme,{stringResource(when(it){Theme.SYSTEM->R.string.system;Theme.LIGHT->R.string.light;Theme.AMOLED->R.string.amoled})}){c.settings{a->a.copy(theme=it)}}}
    add(R.string.accent,R.string.appearance){
        Column{Text(stringResource(R.string.accent));AccentPalette(c)}
    }
    toggle(R.string.bottom_nav,R.string.appearance,p.bottomNavigation){a,b->a.copy(bottomNavigation=b)}
    add(R.string.navigation,R.string.appearance){NavigationChoices(c)}
    val directions=listOf(Direction.UP to R.string.up,Direction.DOWN to R.string.down,Direction.LEFT to R.string.left,Direction.RIGHT to R.string.right)
    directions.forEach{(direction,id)->add(id,R.string.sorting){Choice(stringResource(id),Action.entries,p.bindings.getValue(direction),{stringResource(it.label())}){action->c.settings{a->a.copy(bindings=a.bindings+(direction to action))}}}}
    add(R.string.sensitivity,R.string.sorting){Choice(stringResource(R.string.sensitivity),Sensitivity.entries,p.sensitivity,{stringResource(when(it){Sensitivity.EASY->R.string.easy;Sensitivity.STANDARD->R.string.standard;Sensitivity.STRICT->R.string.strict})}){c.settings{a->a.copy(sensitivity=it)}}}
    add(R.string.mode,R.string.sorting){Choice(stringResource(R.string.mode),Mode.entries,p.mode,{stringResource(it.label())}){c.settings{a->a.copy(mode=it)}}}
    add(R.string.batch_size,R.string.sorting){NumberField(R.string.batch_size,p.batchSize){value->c.settings{it.copy(batchSize=value)}}}
    add(R.string.shuffle_count,R.string.sorting){NumberField(R.string.shuffle_count,p.shuffleLimitCount,min=0){v->c.settings{it.copy(shuffleLimitCount=v)}}}
    add(R.string.shuffle_minutes,R.string.sorting){NumberField(R.string.shuffle_minutes,p.shuffleLimitMinutes,min=0,max=1440){v->c.settings{it.copy(shuffleLimitMinutes=v)}}}
    add(R.string.asset_order,R.string.sorting){Choice(stringResource(R.string.asset_order),Order.entries,p.assetOrder,{stringResource(it.label())}){c.settings{a->a.copy(assetOrder=it)}}}
    add(R.string.catalog_order,R.string.sorting){Choice(stringResource(R.string.catalog_order),CatalogOrder.entries,p.catalogOrder,{stringResource(it.label())}){c.settings{a->a.copy(catalogOrder=it)}}}
    toggle(R.string.include_videos,R.string.sorting,p.includeVideos){a,b->a.copy(includeVideos=b)}
    toggle(R.string.include_screenshots,R.string.sorting,p.includeScreenshots){a,b->a.copy(includeScreenshots=b)}
    toggle(R.string.include_recordings,R.string.sorting,p.includeRecordings){a,b->a.copy(includeRecordings=b)}
    toggle(R.string.hide_completed,R.string.sorting,p.hideCompleted){a,b->a.copy(hideCompleted=b)}
    toggle(R.string.action_buttons,R.string.sorting,p.actionButtons){a,b->a.copy(actionButtons=b)}
    toggle(R.string.swipe_action_labels,R.string.sorting,p.swipeActionLabels){a,b->a.copy(swipeActionLabels=b)}
    toggle(R.string.haptics,R.string.sorting,p.haptics){a,b->a.copy(haptics=b)}
    toggle(R.string.show_progress,R.string.playback,p.progress){a,b->a.copy(progress=b)}
    toggle(R.string.show_date,R.string.playback,p.creationDate){a,b->a.copy(creationDate=b)}
    toggle(R.string.show_size,R.string.playback,p.fileSize){a,b->a.copy(fileSize=b)}
    toggle(R.string.show_filename,R.string.playback,p.filename){a,b->a.copy(filename=b)}
    toggle(R.string.autoplay,R.string.playback,p.autoplay){a,b->a.copy(autoplay=b)}
    toggle(R.string.audio,R.string.playback,p.audio){a,b->a.copy(audio=b)}
    toggle(R.string.loop,R.string.playback,p.loop){a,b->a.copy(loop=b)}
    add(R.string.always_scrubber,R.string.playback){Column{
        Toggle(R.string.always_scrubber,p.alwaysScrubber){value->c.settings{it.copy(alwaysScrubber=value)}}
        Text(stringResource(R.string.scrubber_explanation),style=MaterialTheme.typography.bodySmall)
    }}
    add(R.string.auto_advance,R.string.playback){Column{
        Toggle(R.string.auto_advance,p.autoAdvance){value->c.settings{it.copy(autoAdvance=value)}}
        Text(stringResource(R.string.auto_advance_explanation),style=MaterialTheme.typography.bodySmall)
    }}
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
    add(R.string.notification_threshold,R.string.notifications){NumberField(R.string.notification_threshold,p.notificationThreshold,min=0){v->c.settings{it.copy(notificationThreshold=v)}}}
    add(R.string.frequency,R.string.notifications){NumberField(R.string.frequency,p.notificationFrequencyDays,max=365){v->c.settings{it.copy(notificationFrequencyDays=v)}}}
    add(R.string.preferred_time,R.string.notifications){ReminderTime(c)}
    add(R.string.approximate,R.string.notifications){Text(stringResource(R.string.approximate),style=MaterialTheme.typography.bodySmall)}
    if(c.storyOffers>0)toggle(R.string.story_offer,R.string.achievements,p.stories){a,b->a.copy(stories=b)}
    add(R.string.wizard,R.string.help_data){OutlinedButton(wizard){Text(stringResource(R.string.wizard))}}
    add(R.string.reset_gestures,R.string.help_data){OutlinedButton({resetTarget=PreferenceReset.SWIPES}){Text(stringResource(R.string.reset_gestures))}}
    add(R.string.reset_navigation,R.string.help_data){OutlinedButton({resetTarget=PreferenceReset.NAVIGATION}){Text(stringResource(R.string.reset_navigation))}}
    add(R.string.reset_sorting,R.string.help_data){OutlinedButton({confirmSorting=true}){Text(stringResource(R.string.reset_sorting))}}
    add(R.string.reset_settings,R.string.help_data){OutlinedButton({confirmReset=true}){Text(stringResource(R.string.reset_settings))}}
    add(R.string.about,R.string.help_data){Column(horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(16.dp),modifier=Modifier.fillMaxWidth().padding(vertical=12.dp)){
        Image(androidx.compose.ui.res.painterResource(R.drawable.app_icon),stringResource(R.string.app_name),Modifier.size(72.dp))
        Text(stringResource(R.string.app_name)+" "+io.github.lgg.swipemymedia.BuildConfig.VERSION_NAME,style=MaterialTheme.typography.titleMedium)
        Button({context.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("https://t.me/f_contact_bot")))}){Text(stringResource(R.string.send_feedback))}
        Row(verticalAlignment=Alignment.CenterVertically){Text(stringResource(R.string.created_by_prefix)+" ");Text("lgg",modifier=Modifier.clickable(role=Role.Button){context.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("https://github.com/lgg")))}.padding(vertical=12.dp),textDecoration=TextDecoration.Underline,color=MaterialTheme.colorScheme.primary)}
        OutlinedButton({context.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("https://github.com/lgg/swipe-my-media")))}){Text(stringResource(R.string.star))}
    }}
    Column(Modifier.fillMaxSize().padding(12.dp)){
        OutlinedTextField(search,{search=it},label={Text(stringResource(R.string.search_settings))},modifier=Modifier.fillMaxWidth(),singleLine=true)
        LazyRow(horizontalArrangement=Arrangement.spacedBy(6.dp)){items(categories){id->FilterChip(selected=category==id,onClick={category=id;search=""},label={Text(stringResource(id))})}}
        val visible=settings.filter{it.group==category}
        fun matches(row:Setting):Boolean{
            val entry=context.resources.getResourceEntryName(row.id)
            val res=context.resources.getIdentifier("keywords_"+entry,"string",context.packageName)
            val keywords=if(res!=0)context.getString(res)else ""
            fun normal(value:String)=java.text.Normalizer.normalize(value,java.text.Normalizer.Form.NFD).replace(Regex("\\p{M}+"),"").lowercase(java.util.Locale.getDefault())
            val haystack=normal(context.getString(row.id)+" "+context.getString(row.group)+" "+keywords)
            return normal(search.trim()).split(Regex("\\s+")).all{haystack.contains(it)}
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
    resetTarget?.let{target->
        AlertDialog(onDismissRequest={resetTarget=null},
            title={Text(stringResource(if(target==PreferenceReset.SWIPES)R.string.reset_gestures else R.string.reset_navigation))},
            text={Text(stringResource(if(target==PreferenceReset.SWIPES)R.string.reset_gestures_prompt else R.string.reset_navigation_prompt))},
            confirmButton={TextButton({c.settings{it.reset(target)};resetTarget=null}){Text(stringResource(R.string.reset))}},
            dismissButton={TextButton({resetTarget=null}){Text(stringResource(R.string.cancel))}})
    }
    if(confirmSorting)AlertDialog(onDismissRequest={confirmSorting=false},text={Text(stringResource(R.string.sorting_reset_prompt))},confirmButton={TextButton({confirmSorting=false;c.resetSorting(c.media.map{it.id}.toSet())}){Text(stringResource(R.string.reset))}},dismissButton={TextButton({confirmSorting=false}){Text(stringResource(R.string.cancel))}})
    if(confirmReset)AlertDialog(onDismissRequest={confirmReset=false},text={Text(stringResource(R.string.settings_reset_prompt))},confirmButton={TextButton({c.settings{Preferences(onboarded=true)};confirmReset=false}){Text(stringResource(R.string.reset))}},dismissButton={TextButton({confirmReset=false}){Text(stringResource(R.string.cancel))}})
}
@Composable fun Wizard(c:AppController,requestAccess:()->Unit,chooseDirectory:()->Unit,finish:()->Unit){
    var customize by androidx.compose.runtime.saveable.rememberSaveable{mutableStateOf(false)}
    var step by androidx.compose.runtime.saveable.rememberSaveable{mutableIntStateOf(0)}
    val p=c.prefs
    val notificationPermission=androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()){}
    Column(Modifier.fillMaxSize().padding(24.dp),horizontalAlignment=Alignment.CenterHorizontally){
        if(!customize){
            Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()),
                horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                Image(androidx.compose.ui.res.painterResource(R.drawable.app_icon),stringResource(R.string.app_name),Modifier.size(100.dp))
                Text(stringResource(R.string.app_name),style=MaterialTheme.typography.headlineMedium,textAlign=TextAlign.Center)
                Text(stringResource(R.string.welcome_description),textAlign=TextAlign.Center,modifier=Modifier.padding(top=10.dp,bottom=28.dp))
                if(!p.onboarded)Button({requestAccess();finish()},Modifier.fillMaxWidth()){Text(stringResource(R.string.defaults))}
                else Button(finish,Modifier.fillMaxWidth()){Text(stringResource(R.string.keep_settings))}
                Text(stringResource(if(p.onboarded)R.string.welcome_keep else R.string.welcome_defaults),style=MaterialTheme.typography.bodySmall,textAlign=TextAlign.Center,modifier=Modifier.padding(bottom=18.dp))
                OutlinedButton({customize=true},Modifier.fillMaxWidth()){Text(stringResource(R.string.customize))}
                Text(stringResource(R.string.welcome_customize),style=MaterialTheme.typography.bodySmall,textAlign=TextAlign.Center)
            }
        }else{
            val labels=listOf(R.string.appearance,R.string.access,R.string.wizard_swipes,R.string.wizard_catalogs,R.string.album_favorites,R.string.playback,R.string.achievements,R.string.notifications)
            val descriptions=listOf(R.string.wizard_appearance_description,R.string.wizard_access_description,R.string.wizard_swipes_description,R.string.wizard_catalogs_description,R.string.wizard_albums_description,R.string.wizard_playback_description,R.string.wizard_achievements_description,R.string.wizard_notifications_description)
            LinearProgressIndicator(progress={(step+1)/labels.size.toFloat()},modifier=Modifier.fillMaxWidth().padding(vertical=10.dp))
            val scroll=key(step){rememberScrollState()}
            Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(scroll),verticalArrangement=Arrangement.spacedBy(8.dp)){
                Text(stringResource(labels[step]),style=MaterialTheme.typography.titleLarge,modifier=Modifier.semantics{heading()})
                Text(stringResource(descriptions[step]),style=MaterialTheme.typography.bodyMedium,modifier=Modifier.padding(bottom=8.dp))
                when(step){
                    0->{
                        LockedLanguage()
                        Choice(stringResource(R.string.theme),Theme.entries,p.theme,{stringResource(when(it){Theme.SYSTEM->R.string.system;Theme.LIGHT->R.string.light;Theme.AMOLED->R.string.amoled})}){c.settings{a->a.copy(theme=it)}}
                        Text(stringResource(R.string.accent));AccentPalette(c)
                        FormatChoice(c,true);FormatChoice(c,false)
                        Toggle(R.string.bottom_nav,p.bottomNavigation){c.settings{a->a.copy(bottomNavigation=it)}}
                        NavigationChoices(c)
                    }
                    1->{Button(requestAccess){Text(stringResource(R.string.grant_access))};Text(stringResource(R.string.wizard_source,p.source));OutlinedButton(chooseDirectory){Text(stringResource(R.string.choose_source))};Toggle(R.string.recursive,p.recursive){c.settings{a->a.copy(recursive=it)}}}
                    2->{Direction.entries.forEach{direction->Choice(stringResource(when(direction){Direction.UP->R.string.up;Direction.DOWN->R.string.down;Direction.LEFT->R.string.left;Direction.RIGHT->R.string.right}),Action.entries,p.bindings.getValue(direction),{stringResource(it.label())}){action->c.settings{a->a.copy(bindings=a.bindings+(direction to action))}}};Choice(stringResource(R.string.sensitivity),Sensitivity.entries,p.sensitivity,{stringResource(when(it){Sensitivity.EASY->R.string.easy;Sensitivity.STANDARD->R.string.standard;Sensitivity.STRICT->R.string.strict})}){v->c.settings{it.copy(sensitivity=v)}}
                        Toggle(R.string.swipe_action_labels,p.swipeActionLabels){c.settings{a->a.copy(swipeActionLabels=it)}}
                        Toggle(R.string.action_buttons,p.actionButtons){c.settings{a->a.copy(actionButtons=it)}}
                        Text(stringResource(R.string.wizard_demo),style=MaterialTheme.typography.bodyMedium);PracticeCard(c)}
                    3->{
                        Choice(stringResource(R.string.mode),Mode.entries,p.mode,{stringResource(it.label())}){c.settings{a->a.copy(mode=it)}}
                        if(p.mode==Mode.BATCH)NumberField(R.string.batch_size,p.batchSize){value->c.settings{it.copy(batchSize=value)}}
                        Choice(stringResource(R.string.asset_order),Order.entries,p.assetOrder,{stringResource(it.label())}){c.settings{a->a.copy(assetOrder=it)}}
                        Choice(stringResource(R.string.catalog_order),CatalogOrder.entries,p.catalogOrder,{stringResource(it.label())}){c.settings{a->a.copy(catalogOrder=it)}}
                        Toggle(R.string.include_videos,p.includeVideos){c.settings{a->a.copy(includeVideos=it)}}
                        Toggle(R.string.include_screenshots,p.includeScreenshots){c.settings{a->a.copy(includeScreenshots=it)}}
                        Toggle(R.string.include_recordings,p.includeRecordings){c.settings{a->a.copy(includeRecordings=it)}}
                        Choice(stringResource(R.string.catalog_layout),listOf(true,false),p.grid,{stringResource(if(it)R.string.grid else R.string.list)}){v->c.settings{it.copy(grid=v)}}
                        Toggle(R.string.hide_completed,p.hideCompleted){c.settings{a->a.copy(hideCompleted=it)}}
                        NumberField(R.string.shuffle_count,p.shuffleLimitCount,min=0){v->c.settings{it.copy(shuffleLimitCount=v)}}
                        NumberField(R.string.shuffle_minutes,p.shuffleLimitMinutes,min=0,max=1440){v->c.settings{it.copy(shuffleLimitMinutes=v)}}
                    }
                    4->{Toggle(R.string.system_favorites,p.systemFavorites){c.settings{a->a.copy(systemFavorites=it)}};Toggle(R.string.favorite_counts,p.favoriteCounts){c.settings{a->a.copy(favoriteCounts=it)}};Toggle(R.string.quick_albums,p.quickAlbums){c.settings{a->a.copy(quickAlbums=it)}};Choice(stringResource(R.string.album_order),AlbumOrder.entries,p.albumOrder,{stringResource(if(it==AlbumOrder.RECENT)R.string.recent else R.string.alphabetical)}){v->c.settings{it.copy(albumOrder=v)}}}
                    5->{
                        Toggle(R.string.show_progress,p.progress){c.settings{a->a.copy(progress=it)}}
                        Toggle(R.string.show_date,p.creationDate){c.settings{a->a.copy(creationDate=it)}}
                        Toggle(R.string.show_size,p.fileSize){c.settings{a->a.copy(fileSize=it)}}
                        Toggle(R.string.show_filename,p.filename){c.settings{a->a.copy(filename=it)}}
                        Toggle(R.string.autoplay,p.autoplay){c.settings{a->a.copy(autoplay=it)}};Toggle(R.string.audio,p.audio){c.settings{a->a.copy(audio=it)}}
                        Toggle(R.string.loop,p.loop){c.settings{a->a.copy(loop=it)}};Toggle(R.string.always_scrubber,p.alwaysScrubber){c.settings{a->a.copy(alwaysScrubber=it)}}
                        Text(stringResource(R.string.scrubber_explanation),style=MaterialTheme.typography.bodySmall)
                        Toggle(R.string.auto_advance,p.autoAdvance){c.settings{a->a.copy(autoAdvance=it)}}
                        Text(stringResource(R.string.auto_advance_explanation),style=MaterialTheme.typography.bodySmall)
                        Toggle(R.string.haptics,p.haptics){c.settings{a->a.copy(haptics=it)}}
                    }
                    6->{Toggle(R.string.achievement_display,p.achievements){c.settings{a->a.copy(achievements=it)}};Toggle(R.string.achievement_animations,p.achievementAnimation){c.settings{a->a.copy(achievementAnimation=it)}};Toggle(R.string.congratulations,p.congratulations){c.settings{a->a.copy(congratulations=it)}};if(c.storyOffers>0)Toggle(R.string.story_offer,p.stories){c.settings{a->a.copy(stories=it)}}}
                    7->{Toggle(R.string.notification_enabled,p.notificationEnabled){enabled->c.settings{a->a.copy(notificationEnabled=enabled)};if(enabled&&android.os.Build.VERSION.SDK_INT>=33)notificationPermission.launch(android.Manifest.permission.POST_NOTIFICATIONS)};NumberField(R.string.notification_threshold,p.notificationThreshold,min=0){v->c.settings{it.copy(notificationThreshold=v)}};NumberField(R.string.frequency,p.notificationFrequencyDays,max=365){v->c.settings{it.copy(notificationFrequencyDays=v)}};ReminderTime(c);Text(stringResource(R.string.approximate),style=MaterialTheme.typography.bodySmall)}
                }
            }
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween){
                TextButton({if(step>0)step-- else customize=false}){Text(stringResource(R.string.back))}
                TextButton({if(step==7)finish()else step++}){Text(stringResource(R.string.skip))}
                Button({if(step==7)finish()else step++}){Text(stringResource(if(step==7)R.string.finish_setup else R.string.continue_label))}
            }
        }
    }
}

@Composable private fun LockedLanguage(){
    Column(verticalArrangement=Arrangement.spacedBy(4.dp)){
        Text(stringResource(R.string.language),style=MaterialTheme.typography.bodyMedium)
        val locked=stringResource(R.string.language_locked)
        OutlinedButton(onClick={},enabled=false,modifier=Modifier.semantics{contentDescription=locked},
            colors=ButtonDefaults.outlinedButtonColors(disabledContentColor=MaterialTheme.colorScheme.onSurfaceVariant)){
            Text(stringResource(R.string.language_english))
        }
    }
}
@Composable private fun FormatChoice(c:AppController,date:Boolean){
    val p=c.prefs
    val values=if(date)listOf("automatic","yyyy-MM-dd","dd.MM.yyyy","MM/dd/yyyy","dd/MM/yyyy","yyyy/MM/dd")else listOf("automatic","12","24")
    Column{
        Choice(stringResource(if(date)R.string.date_format else R.string.time_format),values,if(date)p.dateFormat else p.timeFormat,
            {when(it){"automatic"->stringResource(R.string.automatic);"12"->stringResource(R.string.time_12);"24"->stringResource(R.string.time_24);else->it}}){v->
            c.settings{if(date)it.copy(dateFormat=v)else it.copy(timeFormat=v)}
        }
        Text(dateTimeText(System.currentTimeMillis(),p),style=MaterialTheme.typography.bodySmall)
    }
}
@Composable private fun ReminderTime(c:AppController){
    val context=LocalContext.current;val p=c.prefs
    val use24=when(p.timeFormat){"24"->true;"12"->false;else->android.text.format.DateFormat.is24HourFormat(context)}
    val format=java.text.SimpleDateFormat(if(use24)"HH:mm" else "h:mm a",java.util.Locale.getDefault())
    val time=java.util.Calendar.getInstance().apply{set(java.util.Calendar.HOUR_OF_DAY,p.notificationMinute/60);set(java.util.Calendar.MINUTE,p.notificationMinute%60)}
    OutlinedButton({
        android.app.TimePickerDialog(context,{_,h,m->c.settings{it.copy(notificationMinute=h*60+m)}},p.notificationMinute/60,p.notificationMinute%60,use24).show()
    }){Text(stringResource(R.string.preferred_time)+" · "+format.format(time.time))}
}

@Composable private fun NavigationChoices(c:AppController){
    val sections=c.prefs.sections
    val up=stringResource(R.string.move_up);val down=stringResource(R.string.move_down)
    val reorder=stringResource(R.string.reorder)
    fun move(section:Section,offset:Int):Boolean{
        val current=c.prefs.sections
        val index=current.indexOf(section)
        val target=current.getOrNull(index+offset)
        if(index<0||target==null)return false
        c.settings{it.moveSection(section,target)}
        return true
    }
    Column(verticalArrangement=Arrangement.spacedBy(4.dp)){
        Text(stringResource(R.string.navigation_enabled),style=MaterialTheme.typography.titleSmall)
        sections.forEach{section->key(section){
            var height by remember{mutableIntStateOf(1)}
            var distance by remember{mutableFloatStateOf(0f)}
            val index=sections.indexOf(section)
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp).onSizeChanged{height=it.height.coerceAtLeast(1)}
                .semantics{customActions=buildList{
                    if(index>0)add(CustomAccessibilityAction(up){move(section,-1)})
                    if(index<sections.lastIndex)add(CustomAccessibilityAction(down){move(section,1)})
                }},verticalAlignment=Alignment.CenterVertically){
                Box(Modifier.size(48.dp).pointerInput(section){
                    detectVerticalDragGestures(onDragStart={distance=0f},onDragEnd={distance=0f},onDragCancel={distance=0f}){change,amount->
                        change.consume();distance+=amount
                        while(distance>=height){if(!move(section,1)){distance=0f;break};distance-=height}
                        while(distance<=-height){if(!move(section,-1)){distance=0f;break};distance+=height}
                    }
                },contentAlignment=Alignment.Center){AppIcon(Mark.REORDER,reorder)}
                Checkbox(true,{enabled->c.settings{it.setSection(section,enabled)}},enabled=section!=Section.HOME)
                Text(stringResource(section.label()),Modifier.weight(1f))
            }
        }}
        val disabled=Section.entries.filter{it !in sections}
        if(disabled.isNotEmpty()){
            Text(stringResource(R.string.navigation_disabled),style=MaterialTheme.typography.titleSmall,modifier=Modifier.padding(top=8.dp))
            disabled.forEach{section->Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                Checkbox(false,{enabled->c.settings{it.setSection(section,enabled)}})
                Text(stringResource(section.label()),Modifier.weight(1f))
            }}
        }
    }
}
