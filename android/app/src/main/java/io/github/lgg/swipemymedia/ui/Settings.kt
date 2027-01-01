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
import androidx.compose.ui.unit.sp
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.FilterQuality
import androidx.activity.compose.BackHandler
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.platform.LocalContext
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.gestures.ScrollableState
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.zIndex
import androidx.compose.ui.draw.shadow
import kotlinx.coroutines.delay
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.text.style.TextDecoration
import android.content.Intent
import android.net.Uri
import io.github.lgg.swipemymedia.*
import io.github.lgg.swipemymedia.R
import io.github.lgg.swipemymedia.core.*

private data class Setting(val id:Int,val group:Int,val item:@Composable ()->Unit)
@Composable private fun Toggle(text:Int,value:Boolean,helper:Int?=null,onChange:(Boolean)->Unit){
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp).toggleable(value=value,role=Role.Switch,onValueChange=onChange).padding(vertical=4.dp),
        verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
        Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(2.dp)){
            Text(stringResource(text),style=MaterialTheme.typography.bodyLarge.copy(lineHeight=19.sp))
            helper?.let{Text(stringResource(it),style=MaterialTheme.typography.bodySmall.copy(lineHeight=14.sp))}
        }
        Switch(value,null,colors=SwitchDefaults.colors(checkedTrackColor=MaterialTheme.colorScheme.primary,checkedThumbColor=MaterialTheme.colorScheme.onPrimary))
    }
}
@Composable private fun SettingsHeading(id:Int){
    Text(stringResource(id),style=MaterialTheme.typography.titleMedium,modifier=Modifier.fillMaxWidth().padding(top=12.dp,bottom=4.dp).semantics{heading()},textAlign=TextAlign.Center)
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
    var category by rememberSaveable{mutableIntStateOf(R.string.general)}
    var search by rememberSaveable{mutableStateOf("")}
    var target by rememberSaveable{mutableStateOf<Int?>(null)}
    var scrollRequest by rememberSaveable{mutableIntStateOf(0)}
    var handledScroll by rememberSaveable{mutableIntStateOf(0)}
    fun changeSearch(value:String){search=value;target=null;scrollRequest++}
    val listState=rememberLazyListState()
    val focusManager=LocalFocusManager.current
    val keyboard=LocalSoftwareKeyboardController.current
    var searchFocused by remember{mutableStateOf(false)}
    var searchBounds by remember{mutableStateOf(Rect.Zero)}
    var parentOrigin by remember{mutableStateOf(Offset.Zero)}
    var viewport by remember{mutableStateOf(Rect.Zero)}
    fun dismissSearch(){
        if(searchFocused){focusManager.clearFocus();keyboard?.hide()}
    }
    var confirmReset by remember{mutableStateOf(false)}
    var confirmSorting by remember{mutableStateOf(false)}
    var resetTarget by remember{mutableStateOf<PreferenceReset?>(null)}
    val categories=listOf(R.string.general,R.string.appearance,R.string.sorting,R.string.playback,R.string.album_favorites,R.string.achievements,R.string.notifications,R.string.about)
    val settings=mutableListOf<Setting>()
    fun add(id:Int,group:Int,content:@Composable () -> Unit){settings.add(Setting(id,group,content))}
    fun toggle(id:Int,group:Int,value:Boolean,update:(Preferences,Boolean)->Preferences){add(id,group){Toggle(id,value){next->c.settings{update(it,next)}}}}
    add(R.string.access,R.string.general){MediaAccessControls(c,requestAccess)}
    add(R.string.source,R.string.general){Column{
        Choice(stringResource(R.string.source),p.rememberedSources,p.sourceVolume+":"+p.source,{it.substringAfter(':')}){value->c.settings{it.copy(sourceVolume=value.substringBefore(':'),source=value.substringAfter(':'))}}
        OutlinedButton(chooseDirectory){Text(stringResource(R.string.choose_source))}
    }}
    toggle(R.string.recursive,R.string.general,p.recursive){a,b->a.copy(recursive=b)}
    add(R.string.date_format,R.string.general){FormatChoice(c,true)}
    add(R.string.time_format,R.string.general){FormatChoice(c,false)}
    add(R.string.language,R.string.general){LockedLanguage(showHeading=false)}
    add(R.string.theme,R.string.appearance){Choice(stringResource(R.string.theme),Theme.entries,p.theme,{stringResource(when(it){Theme.SYSTEM->R.string.system;Theme.LIGHT->R.string.light;Theme.AMOLED->R.string.amoled})}){c.settings{a->a.copy(theme=it)}}}
    add(R.string.accent,R.string.appearance){
        Column{Text(stringResource(R.string.accent));AccentPalette(c)}
    }
    toggle(R.string.bottom_nav,R.string.appearance,p.bottomNavigation){a,b->a.copy(bottomNavigation=b)}
    add(R.string.navigation,R.string.appearance){NavigationChoices(c,listState,viewport)}
    val directions=listOf(Direction.UP to R.string.up,Direction.DOWN to R.string.down,Direction.LEFT to R.string.left,Direction.RIGHT to R.string.right)
    directions.forEach{(direction,id)->add(id,R.string.sorting){Choice(stringResource(id),Action.entries,p.bindings.getValue(direction),{stringResource(it.label())}){action->c.settings{a->a.copy(bindings=a.bindings+(direction to action))}}}}
    add(R.string.sensitivity,R.string.sorting){Choice(stringResource(R.string.sensitivity),Sensitivity.entries,p.sensitivity,{stringResource(when(it){Sensitivity.EASY->R.string.easy;Sensitivity.STANDARD->R.string.standard;Sensitivity.STRICT->R.string.strict})}){c.settings{a->a.copy(sensitivity=it)}}}
    add(R.string.mode,R.string.sorting){Choice(stringResource(R.string.mode),Mode.entries,p.mode,{stringResource(it.label())}){c.settings{a->a.copy(mode=it)}}}
    add(R.string.batch_size,R.string.sorting){Column(verticalArrangement=Arrangement.spacedBy(2.dp)){NumberField(R.string.batch_size,p.batchSize){value->c.settings{it.copy(batchSize=value)}};Text(stringResource(R.string.batch_helper),style=MaterialTheme.typography.bodySmall)}}
    add(R.string.shuffle_count,R.string.sorting){NumberField(R.string.shuffle_count,p.shuffleLimitCount,min=0){v->c.settings{it.copy(shuffleLimitCount=v)}}}
    add(R.string.shuffle_minutes,R.string.sorting){Column{NumberField(R.string.shuffle_minutes,p.shuffleLimitMinutes,min=0,max=1440){v->c.settings{it.copy(shuffleLimitMinutes=v)}};Text(stringResource(R.string.shuffle_helper),style=MaterialTheme.typography.bodySmall)}}
    add(R.string.asset_order,R.string.sorting){Choice(stringResource(R.string.asset_order),Order.entries,p.assetOrder,{stringResource(it.label())}){c.settings{a->a.copy(assetOrder=it)}}}
    add(R.string.catalog_order,R.string.sorting){Choice(stringResource(R.string.catalog_order),CatalogOrder.entries,p.catalogOrder,{stringResource(it.label())}){c.settings{a->a.copy(catalogOrder=it)}}}
    toggle(R.string.include_videos,R.string.sorting,p.includeVideos){a,b->a.copy(includeVideos=b)}
    toggle(R.string.include_screenshots,R.string.sorting,p.includeScreenshots){a,b->a.copy(includeScreenshots=b)}
    toggle(R.string.include_recordings,R.string.sorting,p.includeRecordings){a,b->a.copy(includeRecordings=b)}
    toggle(R.string.hide_completed,R.string.sorting,p.hideCompleted){a,b->a.copy(hideCompleted=b)}
    toggle(R.string.action_buttons,R.string.sorting,p.actionButtons){a,b->a.copy(actionButtons=b)}
    toggle(R.string.swipe_action_labels,R.string.sorting,p.swipeActionLabels){a,b->a.copy(swipeActionLabels=b)}
    add(R.string.haptics,R.string.sorting){Toggle(R.string.haptics,p.haptics,R.string.haptics_helper){v->c.settings{it.copy(haptics=v)}}}
    toggle(R.string.confirm_individual_returns,R.string.sorting,p.confirmIndividualReturns){a,b->a.copy(confirmIndividualReturns=b)}
    toggle(R.string.show_progress,R.string.playback,p.progress){a,b->a.copy(progress=b)}
    toggle(R.string.show_date,R.string.playback,p.creationDate){a,b->a.copy(creationDate=b)}
    toggle(R.string.show_size,R.string.playback,p.fileSize){a,b->a.copy(fileSize=b)}
    toggle(R.string.show_filename,R.string.playback,p.filename){a,b->a.copy(filename=b)}
    toggle(R.string.autoplay,R.string.playback,p.autoplay){a,b->a.copy(autoplay=b)}
    toggle(R.string.audio,R.string.playback,p.audio){a,b->a.copy(audio=b)}
    toggle(R.string.loop,R.string.playback,p.loop){a,b->a.copy(loop=b)}
    add(R.string.always_scrubber,R.string.playback){Toggle(R.string.always_scrubber,p.alwaysScrubber,R.string.scrubber_explanation){value->c.settings{it.copy(alwaysScrubber=value)}}}
    add(R.string.auto_advance,R.string.playback){Toggle(R.string.auto_advance,p.autoAdvance,R.string.auto_advance_explanation){value->c.settings{it.copy(autoAdvance=value)}}}
    add(R.string.quick_albums,R.string.album_favorites){Toggle(R.string.quick_albums,p.quickAlbums,R.string.quick_albums_helper){v->c.settings{it.copy(quickAlbums=v)}}}
    toggle(R.string.system_favorites,R.string.album_favorites,p.systemFavorites){a,b->a.copy(systemFavorites=b)}
    add(R.string.favorite_counts,R.string.album_favorites){Toggle(R.string.favorite_counts,p.favoriteCounts,R.string.favorite_counts_helper){v->c.settings{it.copy(favoriteCounts=v)}}}
    add(R.string.album_order,R.string.album_favorites){Choice(stringResource(R.string.album_order),AlbumOrder.entries,p.albumOrder,{stringResource(if(it==AlbumOrder.RECENT)R.string.recent else R.string.alphabetical)}){c.settings{a->a.copy(albumOrder=it)}}}
    toggle(R.string.achievement_display,R.string.achievements,p.achievements){a,b->a.copy(achievements=b)}
    toggle(R.string.achievement_animations,R.string.achievements,p.achievementAnimation){a,b->a.copy(achievementAnimation=b)}
    toggle(R.string.congratulations,R.string.achievements,p.congratulations){a,b->a.copy(congratulations=b)}
    val notificationPermission=androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()){}
    add(R.string.notification_intro,R.string.notifications){Text(stringResource(R.string.notification_intro),style=MaterialTheme.typography.bodySmall)}
    add(R.string.notification_enabled,R.string.notifications){Toggle(R.string.notification_enabled,p.notificationEnabled){enabled->
        c.settings{it.copy(notificationEnabled=enabled)}
        if(enabled && android.os.Build.VERSION.SDK_INT>=33)notificationPermission.launch(android.Manifest.permission.POST_NOTIFICATIONS)
    }}
    add(R.string.notification_threshold,R.string.notifications){NumberField(R.string.notification_threshold,p.notificationThreshold,min=0){v->c.settings{it.copy(notificationThreshold=v)}}}
    add(R.string.frequency,R.string.notifications){NumberField(R.string.frequency,p.notificationFrequencyDays,max=365){v->c.settings{it.copy(notificationFrequencyDays=v)}}}
    add(R.string.preferred_time,R.string.notifications){ReminderTime(c)}
    add(R.string.approximate,R.string.notifications){Text(stringResource(R.string.approximate),style=MaterialTheme.typography.bodySmall)}
    if(c.storyOffers>0)toggle(R.string.story_offer,R.string.achievements,p.stories){a,b->a.copy(stories=b)}
    add(R.string.wizard,R.string.general){OutlinedButton(wizard){Text(stringResource(R.string.wizard))}}
    add(R.string.reset_gestures,R.string.general){OutlinedButton({resetTarget=PreferenceReset.SWIPES}){Text(stringResource(R.string.reset_gestures))}}
    add(R.string.reset_navigation,R.string.general){OutlinedButton({resetTarget=PreferenceReset.NAVIGATION}){Text(stringResource(R.string.reset_navigation))}}
    add(R.string.reset_sorting,R.string.general){OutlinedButton({confirmSorting=true}){Text(stringResource(R.string.reset_sorting))}}
    add(R.string.reset_settings,R.string.general){OutlinedButton({confirmReset=true}){Text(stringResource(R.string.reset_settings))}}
    add(R.string.about,R.string.about){Column(horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(16.dp),modifier=Modifier.fillMaxWidth().padding(vertical=12.dp)){
        Column(horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(2.dp)){
            // Decode full canonical bitmap without density pre-scaling or modifying its black margins.
            val logo=remember(context.resources){android.graphics.BitmapFactory.decodeResource(context.resources,R.drawable.app_icon,android.graphics.BitmapFactory.Options().apply{inScaled=false}).asImageBitmap()}
            Image(logo,stringResource(R.string.app_name),Modifier.size(96.dp),filterQuality=FilterQuality.High)
            Text(stringResource(R.string.app_name),style=MaterialTheme.typography.titleMedium.copy(fontSize=22.sp,lineHeight=25.sp))
            Text(stringResource(R.string.version_label,io.github.lgg.swipemymedia.BuildConfig.VERSION_NAME),style=MaterialTheme.typography.bodySmall)
        }
        val aboutButtonWidth=(190*maxOf(1f,LocalDensity.current.fontScale)).dp
        Button({context.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("https://t.me/f_contact_bot")))},Modifier.width(aboutButtonWidth).heightIn(min=48.dp)){AppIcon(Mark.FEEDBACK,"",Modifier.size(20.dp));Spacer(Modifier.width(8.dp));Text(stringResource(R.string.send_feedback),fontSize=16.sp)}
        OutlinedButton({context.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("https://github.com/lgg/swipe-my-media")))},Modifier.width(aboutButtonWidth).heightIn(min=48.dp)){AppIcon(Mark.STAR,"",Modifier.size(20.dp));Spacer(Modifier.width(8.dp));Text(stringResource(R.string.star),fontSize=16.sp)}
        Row(verticalAlignment=Alignment.CenterVertically){Text(stringResource(R.string.created_by_prefix)+" ");Text("lgg",modifier=Modifier.clickable(role=Role.Button){context.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("https://github.com/lgg")))}.padding(vertical=8.dp),textDecoration=TextDecoration.Underline,color=MaterialTheme.colorScheme.primary)}
    }}
    val order=listOf(R.string.language,R.string.access,R.string.source,R.string.recursive,R.string.date_format,R.string.time_format,R.string.wizard,R.string.reset_gestures,R.string.reset_navigation,R.string.reset_sorting,R.string.reset_settings,R.string.theme,R.string.accent,R.string.bottom_nav,R.string.navigation,R.string.up,R.string.down,R.string.left,R.string.right,R.string.sensitivity,R.string.include_videos,R.string.include_screenshots,R.string.include_recordings,R.string.hide_completed,R.string.mode,R.string.batch_size,R.string.asset_order,R.string.catalog_order,R.string.shuffle_count,R.string.shuffle_minutes,R.string.action_buttons,R.string.swipe_action_labels,R.string.haptics,R.string.confirm_individual_returns,R.string.show_progress,R.string.show_date,R.string.show_size,R.string.show_filename,R.string.autoplay,R.string.audio,R.string.loop,R.string.always_scrubber,R.string.auto_advance,R.string.album_order,R.string.quick_albums,R.string.system_favorites,R.string.favorite_counts,R.string.achievement_display,R.string.achievement_animations,R.string.congratulations,R.string.story_offer,R.string.notification_intro,R.string.notification_enabled,R.string.notification_threshold,R.string.frequency,R.string.preferred_time,R.string.approximate,R.string.about)
    val headings=mapOf(R.string.language to R.string.language,R.string.access to R.string.app_permissions,R.string.notification_intro to R.string.heading_background_checks,R.string.source to R.string.heading_media_library,R.string.date_format to R.string.heading_date_time,R.string.wizard to R.string.heading_setup,R.string.reset_gestures to R.string.heading_reset,R.string.theme to R.string.heading_theme_accent,R.string.bottom_nav to R.string.heading_navigation,R.string.up to R.string.heading_swipe_gestures,R.string.include_videos to R.string.heading_included_media,R.string.hide_completed to R.string.heading_catalog_org,R.string.asset_order to R.string.heading_sort_order,R.string.shuffle_count to R.string.heading_shuffle,R.string.action_buttons to R.string.heading_feedback,R.string.show_progress to R.string.heading_media_info,R.string.autoplay to R.string.heading_video,R.string.auto_advance to R.string.heading_after_playback,R.string.album_order to R.string.heading_albums,R.string.system_favorites to R.string.heading_favorites,R.string.achievement_display to R.string.heading_display,R.string.congratulations to R.string.heading_celebrations,R.string.notification_enabled to R.string.heading_reminders,R.string.notification_threshold to R.string.heading_conditions,R.string.frequency to R.string.heading_schedule)
    val sectionBySetting=mapOf(R.string.language to R.string.language,R.string.access to R.string.app_permissions,R.string.source to R.string.heading_media_library,R.string.recursive to R.string.heading_media_library,R.string.date_format to R.string.heading_date_time,R.string.time_format to R.string.heading_date_time,R.string.wizard to R.string.heading_setup,R.string.reset_gestures to R.string.heading_reset,R.string.reset_navigation to R.string.heading_reset,R.string.reset_sorting to R.string.heading_reset,R.string.reset_settings to R.string.heading_reset,R.string.theme to R.string.heading_theme_accent,R.string.accent to R.string.heading_theme_accent,R.string.bottom_nav to R.string.heading_navigation,R.string.navigation to R.string.heading_navigation,R.string.up to R.string.heading_swipe_gestures,R.string.down to R.string.heading_swipe_gestures,R.string.left to R.string.heading_swipe_gestures,R.string.right to R.string.heading_swipe_gestures,R.string.sensitivity to R.string.heading_swipe_gestures,R.string.include_videos to R.string.heading_included_media,R.string.include_screenshots to R.string.heading_included_media,R.string.include_recordings to R.string.heading_included_media,R.string.mode to R.string.heading_catalog_org,R.string.batch_size to R.string.heading_catalog_org,R.string.hide_completed to R.string.heading_catalog_org,R.string.asset_order to R.string.heading_sort_order,R.string.catalog_order to R.string.heading_sort_order,R.string.shuffle_count to R.string.heading_shuffle,R.string.shuffle_minutes to R.string.heading_shuffle,R.string.action_buttons to R.string.heading_feedback,R.string.swipe_action_labels to R.string.heading_feedback,R.string.haptics to R.string.heading_feedback,R.string.confirm_individual_returns to R.string.heading_feedback,R.string.show_progress to R.string.heading_media_info,R.string.show_date to R.string.heading_media_info,R.string.show_size to R.string.heading_media_info,R.string.show_filename to R.string.heading_media_info,R.string.autoplay to R.string.heading_video,R.string.audio to R.string.heading_video,R.string.loop to R.string.heading_video,R.string.always_scrubber to R.string.heading_video,R.string.auto_advance to R.string.heading_after_playback,R.string.album_order to R.string.heading_albums,R.string.quick_albums to R.string.heading_albums,R.string.system_favorites to R.string.heading_favorites,R.string.favorite_counts to R.string.heading_favorites,R.string.achievement_display to R.string.heading_display,R.string.achievement_animations to R.string.heading_display,R.string.congratulations to R.string.heading_celebrations,R.string.story_offer to R.string.heading_celebrations,R.string.notification_intro to R.string.heading_background_checks,R.string.notification_enabled to R.string.heading_reminders,R.string.notification_threshold to R.string.heading_conditions,R.string.frequency to R.string.heading_schedule,R.string.preferred_time to R.string.heading_schedule,R.string.approximate to R.string.heading_schedule)
    settings.sortBy{order.indexOf(it.id).let{n->if(n<0)Int.MAX_VALUE else n}}
    LaunchedEffect(c.settingsSwipeTarget){if(c.settingsSwipeTarget){category=R.string.sorting;search="";target=R.string.up;scrollRequest++;c.settingsSwipeTarget=false}}
    Column(Modifier.fillMaxSize().padding(horizontal=16.dp)
        .onGloballyPositioned{parentOrigin=it.positionInRoot()}
        .pointerInput(Unit){
            awaitEachGesture{
                val down=awaitFirstDown(requireUnconsumed=false,pass=PointerEventPass.Initial)
                // Observe rather than consume: other controls and drag handles retain their gestures.
                if(searchFocused && !searchBounds.contains(parentOrigin+down.position)){
                    focusManager.clearFocus();keyboard?.hide()
                }
            }
        }){
        OutlinedTextField(search,{changeSearch(it)},placeholder={Text(stringResource(R.string.search_settings))},
            modifier=Modifier.fillMaxWidth().onGloballyPositioned{searchBounds=it.boundsInRoot()}.onFocusChanged{searchFocused=it.isFocused},
            singleLine=true,shape=RoundedCornerShape(12.dp),
            colors=OutlinedTextFieldDefaults.colors(
                focusedContainerColor=MaterialTheme.colorScheme.surfaceVariant.copy(alpha=0.38f),
                unfocusedContainerColor=MaterialTheme.colorScheme.surfaceVariant.copy(alpha=0.38f)),
            leadingIcon={AppIcon(Mark.SEARCH,stringResource(R.string.search_settings),color=MaterialTheme.colorScheme.onSurfaceVariant)},
            trailingIcon={if(search.isNotEmpty())IconButton({changeSearch("")}){AppIcon(Mark.CLOSE,stringResource(R.string.clear_search))}},
            keyboardOptions=KeyboardOptions(imeAction=ImeAction.Search),
            keyboardActions=KeyboardActions(onSearch={dismissSearch()}))
        Spacer(Modifier.height(8.dp))
        LazyRow(horizontalArrangement=Arrangement.spacedBy(6.dp)){items(categories){id->FilterChip(selected=category==id,onClick={dismissSearch();category=id;changeSearch("")},label={Text(stringResource(id))})}}
        val visible=settings.filter{it.group==category}
        fun title(row:Setting)=context.getString(if(row.id==R.string.access)R.string.app_permissions else row.id)
        fun matches(row:Setting):Boolean{
            val entry=context.resources.getResourceEntryName(row.id)
            val res=context.resources.getIdentifier("keywords_"+entry,"string",context.packageName)
            val helper=when(row.id){
                R.string.haptics->R.string.haptics_helper
                R.string.always_scrubber->R.string.scrubber_explanation
                R.string.auto_advance->R.string.auto_advance_explanation
                R.string.quick_albums->R.string.quick_albums_helper
                R.string.favorite_counts->R.string.favorite_counts_helper
                R.string.batch_size->R.string.batch_helper
                R.string.shuffle_minutes->R.string.shuffle_helper
                else->null
            }
            val keywords=(if(res!=0)context.getString(res)else "")+" "+(helper?.let{context.getString(it)}?:"")
            fun normal(value:String)=java.text.Normalizer.normalize(value,java.text.Normalizer.Form.NFD).replace(Regex("\\p{M}+"),"").lowercase(java.util.Locale.getDefault())
            val haystack=normal(title(row)+" "+context.getString(row.id)+" "+context.getString(row.group)+" "+(sectionBySetting[row.id]?.let{context.getString(it)}?:"")+" "+keywords)
            return normal(search.trim()).split(Regex("\\s+")).all{haystack.contains(it)}
        }
        LaunchedEffect(scrollRequest){
            val id=target
            if(handledScroll!=scrollRequest){
                val index=visible.indexOfFirst{it.id==id}
                if(index>=0)listState.animateScrollToItem(index) else listState.scrollToItem(0)
                handledScroll=scrollRequest
            }
            if(id!=null){delay(1800);if(target==id)target=null}
        }
        LazyColumn(state=listState,modifier=Modifier.fillMaxSize().onGloballyPositioned{viewport=it.boundsInRoot()},verticalArrangement=Arrangement.spacedBy(8.dp)){
            if(search.isNotBlank()){
                val results=settings.filter(::matches)
                if(results.isEmpty())item{Text(stringResource(R.string.no_settings_results),color=MaterialTheme.colorScheme.onSurfaceVariant,modifier=Modifier.padding(8.dp))}
                items(results,key={it.id}){row->
                    TextButton({dismissSearch();category=row.group;target=row.id;search="";scrollRequest++}){Column{Text(title(row));Text(context.getString(row.group),style=MaterialTheme.typography.bodySmall)}}
                }
            }else items(visible,key={it.id}){row->
                Column{headings[row.id]?.let{SettingsHeading(it)};Box(Modifier.fillMaxWidth().background(if(target==row.id)MaterialTheme.colorScheme.primary.copy(alpha=0.15f)else Color.Transparent)){row.item()}}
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
@OptIn(ExperimentalLayoutApi::class)
@Composable fun Wizard(c:AppController,requestAccess:()->Unit,chooseDirectory:()->Unit,finish:()->Unit,close:()->Unit={}){
    var customize by androidx.compose.runtime.saveable.rememberSaveable{mutableStateOf(false)}
    var step by androidx.compose.runtime.saveable.rememberSaveable{mutableIntStateOf(0)}
    val p=c.prefs
    fun back(){if(customize){if(step>0)step-- else customize=false}else if(p.onboarded)close()}
    BackHandler(enabled=customize||p.onboarded){back()}
    val notificationPermission=androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()){}
    Column(Modifier.fillMaxSize().padding(horizontal=16.dp,vertical=16.dp),horizontalAlignment=Alignment.CenterHorizontally){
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
                if(p.onboarded)TextButton({back()}){Text(stringResource(R.string.back))}
            }
        }else{
            val labels=listOf(R.string.appearance,R.string.access,R.string.wizard_swipes,R.string.wizard_catalogs,R.string.album_favorites,R.string.playback,R.string.achievements,R.string.notifications)
            val descriptions=listOf(R.string.wizard_appearance_description,R.string.wizard_access_description,R.string.wizard_swipes_description,R.string.wizard_catalogs_description,R.string.wizard_albums_description,R.string.wizard_playback_description,R.string.wizard_achievements_description,R.string.wizard_notifications_description)
            CleanProgress((step+1)/labels.size.toFloat(),Modifier.padding(vertical=10.dp))
            val scroll=key(step){rememberScrollState()}
            var viewport by remember{mutableStateOf(Rect.Zero)}
            Column(Modifier.weight(1f).fillMaxWidth().onGloballyPositioned{viewport=it.boundsInRoot()}.verticalScroll(scroll),verticalArrangement=Arrangement.spacedBy(8.dp)){
                Text(stringResource(labels[step]),style=MaterialTheme.typography.titleLarge,modifier=Modifier.semantics{heading()})
                Text(stringResource(descriptions[step]),style=MaterialTheme.typography.bodyMedium,modifier=Modifier.padding(bottom=8.dp))
                when(step){
                    0->{
                        LockedLanguage()
                        Choice(stringResource(R.string.theme),Theme.entries,p.theme,{stringResource(when(it){Theme.SYSTEM->R.string.system;Theme.LIGHT->R.string.light;Theme.AMOLED->R.string.amoled})}){c.settings{a->a.copy(theme=it)}}
                        Text(stringResource(R.string.accent));AccentPalette(c)
                        FormatChoice(c,true);FormatChoice(c,false)
                        Toggle(R.string.bottom_nav,p.bottomNavigation){c.settings{a->a.copy(bottomNavigation=it)}}
                        NavigationChoices(c,scroll,viewport)
                    }
                    1->{MediaAccessControls(c,requestAccess);Text(stringResource(R.string.wizard_source,p.source));OutlinedButton(chooseDirectory){Text(stringResource(R.string.choose_source))};Toggle(R.string.recursive,p.recursive){c.settings{a->a.copy(recursive=it)}}}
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
                        Toggle(R.string.loop,p.loop){c.settings{a->a.copy(loop=it)}};Toggle(R.string.always_scrubber,p.alwaysScrubber,R.string.scrubber_explanation){c.settings{a->a.copy(alwaysScrubber=it)}}
                        Toggle(R.string.auto_advance,p.autoAdvance,R.string.auto_advance_explanation){c.settings{a->a.copy(autoAdvance=it)}}
                        Toggle(R.string.haptics,p.haptics){c.settings{a->a.copy(haptics=it)}}
                    }
                    6->{Toggle(R.string.achievement_display,p.achievements){c.settings{a->a.copy(achievements=it)}};Toggle(R.string.achievement_animations,p.achievementAnimation){c.settings{a->a.copy(achievementAnimation=it)}};Toggle(R.string.congratulations,p.congratulations){c.settings{a->a.copy(congratulations=it)}};if(c.storyOffers>0)Toggle(R.string.story_offer,p.stories){c.settings{a->a.copy(stories=it)}}}
                    7->{Toggle(R.string.notification_enabled,p.notificationEnabled){enabled->c.settings{a->a.copy(notificationEnabled=enabled)};if(enabled&&android.os.Build.VERSION.SDK_INT>=33)notificationPermission.launch(android.Manifest.permission.POST_NOTIFICATIONS)};NumberField(R.string.notification_threshold,p.notificationThreshold,min=0){v->c.settings{it.copy(notificationThreshold=v)}};NumberField(R.string.frequency,p.notificationFrequencyDays,max=365){v->c.settings{it.copy(notificationFrequencyDays=v)}};ReminderTime(c);Text(stringResource(R.string.approximate),style=MaterialTheme.typography.bodySmall)}
                }
            }
            Spacer(Modifier.height(8.dp))
            FlowRow(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween,verticalArrangement=Arrangement.spacedBy(4.dp)){
                TextButton({back()}){Text(stringResource(R.string.back))}
                TextButton({if(step==7)finish()else step++}){Text(stringResource(R.string.skip))}
                Button({if(step==7)finish()else step++}){Text(stringResource(if(step==7)R.string.finish_setup else R.string.continue_label))}
            }
        }
    }
}

@Composable private fun LockedLanguage(showHeading:Boolean=true){
    Column(verticalArrangement=Arrangement.spacedBy(4.dp)){
        if(showHeading)Text(stringResource(R.string.language),style=MaterialTheme.typography.bodyMedium)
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

@Composable private fun MediaAccessControls(c:AppController,requestAccess:()->Unit){
    val context=LocalContext.current
    Column(Modifier.fillMaxWidth(),verticalArrangement=Arrangement.spacedBy(8.dp)){
        if(c.mediaAccessState==MediaAccessState.FULL){
            Row(Modifier.heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
                AppIcon(Mark.CHECK_CIRCLE,stringResource(R.string.access_full),color=if(MaterialTheme.colorScheme.background==Color.Black)Color(0xff26b96a) else readableAccent(Color(0xff26b96a)))
                Text(stringResource(R.string.access_full),style=MaterialTheme.typography.bodyLarge)
            }
        }else{
            Text(stringResource(if(c.mediaAccessState==MediaAccessState.LIMITED)R.string.access_limited else R.string.access_denied),
                color=MaterialTheme.colorScheme.onSurfaceVariant)
            Button(requestAccess,Modifier.fillMaxWidth().heightIn(min=48.dp)){Text(stringResource(R.string.grant_access))}
        }
        OutlinedButton({context.startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,Uri.parse("package:"+context.packageName)))},
            Modifier.fillMaxWidth().heightIn(min=48.dp)){Text(stringResource(R.string.open_app_permissions))}
    }
}

@Composable private fun NavigationChoices(c:AppController,scroll:ScrollableState,viewport:Rect){
    val sections=c.prefs.sections
    val view=LocalView.current
    val density=LocalDensity.current
    val rowHeight=(52*maxOf(1f,density.fontScale)).dp
    val stride=with(density){(rowHeight.roundToPx()+6.dp.roundToPx()).toFloat()}
    val rowHeightPx=with(density){rowHeight.toPx()}
    val edge=with(density){48.dp.toPx()}
    val viewportState by rememberUpdatedState(viewport)
    val up=stringResource(R.string.move_up);val down=stringResource(R.string.move_down)
    val reorder=stringResource(R.string.reorder)
    var original by remember{mutableStateOf<List<Section>>(emptyList())}
    var draft by remember{mutableStateOf<List<Section>>(emptyList())}
    var dragged by remember{mutableStateOf<Section?>(null)}
    var settling by remember{mutableStateOf(false)}
    var fingerY by remember{mutableFloatStateOf(0f)}
    var grabY by remember{mutableFloatStateOf(0f)}
    var listTop by remember{mutableFloatStateOf(0f)}
    var settleOffset by remember{mutableFloatStateOf(0f)}
    var generation by remember{mutableIntStateOf(0)}
    val source=original.ifEmpty{sections}
    val destination=draft.ifEmpty{source}
    fun tick(){
        if(c.prefs.haptics && android.provider.Settings.System.getInt(view.context.contentResolver,android.provider.Settings.System.HAPTIC_FEEDBACK_ENABLED,1)!=0){
            view.performHapticFeedback(android.view.HapticFeedbackConstants.CLOCK_TICK)
        }
    }
    fun move(section:Section,offset:Int):Boolean{
        if(dragged!=null || settling)return false
        val current=c.prefs.sections
        val index=current.indexOf(section)
        val target=current.getOrNull(index+offset)
        if(index<0||target==null)return false
        c.settings{it.moveSection(section,target)}
        return true
    }
    fun boundedOffset(section:Section):Float=(fingerY-listTop-grabY).coerceIn(0f,maxOf(0,original.size-1)*stride)-original.indexOf(section)*stride
    fun updateTarget(){
        val section=dragged?:return
        if(settling)return
        val from=draft.indexOf(section)
        if(from<0 || draft.isEmpty())return
        val target=NavigationOrder.targetSlot(fingerY-listTop-grabY,stride,draft.size,from)
        if(from!=target){
            draft=NavigationOrder.moving(draft,section,target)
            tick()
        }
    }
    fun finish(save:Boolean){
        val section=dragged?:return
        if(settling)return
        settleOffset=boundedOffset(section)
        settling=true
        val expected=original
        NavigationOrder.committed(expected,draft,c.prefs.sections,save)?.let{order->
            c.settings{if(it.sections==expected)it.copy(sections=order)else it}
        }
        val actual=c.prefs.sections
        if(actual.toSet()!=expected.toSet()){
            original=emptyList();draft=emptyList();dragged=null;settling=false;generation++
        }else draft=actual
    }
    LaunchedEffect(settling){
        if(!settling)return@LaunchedEffect
        val section=dragged?:return@LaunchedEffect
        val end=(draft.indexOf(section)-original.indexOf(section))*stride
        animate(initialValue=settleOffset,targetValue=end,animationSpec=tween(200)){value,_->settleOffset=value}
        original=emptyList();draft=emptyList();dragged=null;settling=false;generation++
    }
    LaunchedEffect(dragged,settling){
        if(dragged==null || settling)return@LaunchedEffect
        while(dragged!=null && !settling){
            val bounds=viewportState
            val effectiveEdge=minOf(edge,bounds.height/3f)
            val speed=when{
                bounds.height<=0f->0f
                fingerY<bounds.top+effectiveEdge->-minOf(edge/4f,(bounds.top+effectiveEdge-fingerY)/4f)
                fingerY>bounds.bottom-effectiveEdge->minOf(edge/4f,(fingerY-bounds.bottom+effectiveEdge)/4f)
                else->0f
            }
            if(speed!=0f)scroll.scrollBy(speed)
            delay(16)
        }
    }
    Column(verticalArrangement=Arrangement.spacedBy(6.dp)){
        Text(stringResource(R.string.navigation_enabled),style=MaterialTheme.typography.titleSmall)
        key(generation){
            Column(Modifier.onGloballyPositioned{
                listTop=it.positionInRoot().y
                if(dragged!=null&&!settling)updateTarget()
            },verticalArrangement=Arrangement.spacedBy(6.dp)){
                source.forEach{section->key(section){
                    val index=source.indexOf(section)
                    val active=dragged==section
                    val offset=(destination.indexOf(section)-index)*stride
                    val animated by animateFloatAsState(offset,animationSpec=tween(180),label="navigation slot")
                    val liftColor=if(active)MaterialTheme.colorScheme.surfaceContainerHigh else Color.Transparent
                    Row(Modifier.fillMaxWidth().height(rowHeight)
                        .zIndex(if(active)2f else 0f)
                        .graphicsLayer{
                            translationY=if(active){if(settling)settleOffset else boundedOffset(section)}else animated
                        }
                        .shadow(if(active)5.dp else 0.dp,RoundedCornerShape(10.dp))
                        .background(liftColor,RoundedCornerShape(10.dp))
                        .padding(horizontal=6.dp)
                        .semantics{customActions=buildList{
                            if(index>0)add(CustomAccessibilityAction(up){move(section,-1)})
                            if(index<source.lastIndex)add(CustomAccessibilityAction(down){move(section,1)})
                        }},verticalAlignment=Alignment.CenterVertically){
                        Box(Modifier.width(48.dp).fillMaxHeight().pointerInput(section,stride,generation){
                            detectVerticalDragGestures(
                                onDragStart={start->
                                    if(!settling&&dragged==null){
                                        original=c.prefs.sections;draft=original
                                        val from=original.indexOf(section)
                                        if(from>=0){
                                            grabY=start.y.coerceIn(0f,rowHeightPx)
                                            fingerY=listTop+from*stride+grabY
                                            dragged=section;tick()
                                        }
                                    }
                                },
                                onDragEnd={if(dragged==section)finish(true)},
                                onDragCancel={if(dragged==section)finish(false)}
                            ){change,amount->
                                if(dragged==section&&!settling){
                                    change.consume();fingerY+=amount;updateTarget()
                                }
                            }
                        },contentAlignment=Alignment.Center){AppIcon(Mark.REORDER,reorder)}
                        Checkbox(true,{enabled->if(dragged==null&&!settling)c.settings{it.setSection(section,enabled)}},enabled=section!=Section.HOME&&dragged==null&&!settling)
                        Text(stringResource(section.label()),Modifier.weight(1f))
                    }
                }}
            }
        }
        val disabled=Section.entries.filter{it !in sections}
        if(disabled.isNotEmpty()){
            Text(stringResource(R.string.navigation_disabled),style=MaterialTheme.typography.titleSmall,modifier=Modifier.padding(top=8.dp))
            disabled.forEach{section->Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                Checkbox(false,{enabled->if(dragged==null&&!settling)c.settings{it.setSection(section,enabled)}},enabled=dragged==null&&!settling)
                Text(stringResource(section.label()),Modifier.weight(1f))
            }}
        }
    }
}
