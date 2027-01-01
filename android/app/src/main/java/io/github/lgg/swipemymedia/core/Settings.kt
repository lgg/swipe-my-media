package io.github.lgg.swipemymedia.core

import android.content.Context
import org.json.JSONObject

enum class MediaAccessState { NONE, LIMITED, FULL;
    companion object{
        fun from(available:Boolean,fullLibrary:Boolean)=if(fullLibrary)FULL else if(available)LIMITED else NONE
    }
}
// A permission for one media type cannot prove deletion of another type.
data class MediaPermissionSnapshot(val images:Boolean=false,val videos:Boolean=false,val selected:Boolean=false){
    val available get()=images||videos||selected
    val fullLibrary get()=images&&videos
    val state get()=MediaAccessState.from(available,fullLibrary)
    fun adequate(includeVideos:Boolean)=images&&(!includeVideos||videos)
    fun canVerifyMissing(kind:Kind?)=when(kind){
        Kind.PHOTO,Kind.SCREENSHOT->images
        Kind.VIDEO,Kind.SCREEN_RECORDING->videos
        null->false
    }
}
object NavigationOrder{
    fun committed(original:List<Section>,proposed:List<Section>,current:List<Section>,completed:Boolean):List<Section>? =
        proposed.takeIf{completed&&current==original&&proposed!=original&&proposed.size==original.size&&proposed.toSet()==original.toSet()&&proposed.distinct()==proposed}
    fun targetSlot(offset:Float,stride:Float,count:Int,current:Int):Int{
        val candidate=slot(offset,stride,count)
        if(current !in 0 until count || stride<=0 || !stride.isFinite() || !offset.isFinite())return candidate
        // Hysteresis prevents repeated ticks around a row midpoint.
        return if(candidate>current && offset/stride<current+0.58f || candidate<current && offset/stride>current-0.58f)current else candidate
    }
    fun moving(sections:List<Section>,section:Section,index:Int):List<Section>{
        val from=sections.indexOf(section)
        if(from<0 || index !in sections.indices || from==index)return sections
        return sections.toMutableList().apply{removeAt(from);add(index,section)}
    }
    fun slot(offset:Float,stride:Float,count:Int):Int{
        if(stride<=0 || count<=0 || !offset.isFinite() || !stride.isFinite())return 0
        return kotlin.math.floor((offset/stride+0.5f).coerceIn(0f,(count-1).toFloat())).toInt()
    }
}
enum class PreferenceReset { SWIPES, NAVIGATION }
enum class Theme { SYSTEM, LIGHT, AMOLED }
enum class Sensitivity { EASY, STANDARD, STRICT }
enum class CatalogOrder { OLDEST, NEWEST, FEWEST, MOST, LARGEST, SMALLEST, RANDOM }
enum class AlbumOrder { RECENT, ALPHABETICAL }
enum class ReviewMode { DETAILED, LIST, GRID }
enum class Section { HOME, DELETION_QUEUE, STATISTICS, SETTINGS, GUIDE, HISTORY, ACHIEVEMENTS }

data class Preferences(
    val theme: Theme = Theme.SYSTEM,
    val accent: Long = 0xff26b96a,
    val includeVideos: Boolean = true,
    val includeScreenshots: Boolean = true,
    val includeRecordings: Boolean = true,
    val sensitivity: Sensitivity = Sensitivity.STANDARD,
    val bindings: Map<Direction, Action> = MediaRules.defaultBindings,
    val mode: Mode = Mode.MONTH,
    val batchSize: Int = 50,
    val shuffleLimitCount:Int = 0,
    val shuffleLimitMinutes:Int = 0,
    val catalogOrder: CatalogOrder = CatalogOrder.OLDEST,
    val assetOrder: Order = Order.OLDEST,
    val grid: Boolean = true,
    val queueMode: ReviewMode = ReviewMode.DETAILED,
    val sortedMode: ReviewMode = ReviewMode.DETAILED,
    val hideCompleted: Boolean = false,
    val progress: Boolean = true,
    val creationDate: Boolean = true,
    val fileSize: Boolean = true,
    val filename: Boolean = false,
    val actionButtons: Boolean = false,
    val swipeActionLabels: Boolean = true,
    val quickAlbums: Boolean = false,
    val albumOrder: AlbumOrder = AlbumOrder.RECENT,
    val systemFavorites: Boolean = true,
    val favoriteCounts: Boolean = false,
    val autoplay: Boolean = true,
    val audio: Boolean = false,
    val loop: Boolean = true,
    val alwaysScrubber: Boolean = false,
    val autoAdvance: Boolean = false,
    val haptics: Boolean = true,
    val confirmIndividualReturns: Boolean = true,
    val achievements: Boolean = true,
    val achievementAnimation: Boolean = true,
    val congratulations: Boolean = true,
    val stories: Boolean = true,
    val bottomNavigation: Boolean = true,
    val sections: List<Section> = listOf(Section.HOME, Section.DELETION_QUEUE, Section.STATISTICS, Section.SETTINGS),
    val dateFormat: String = "automatic",
    val timeFormat: String = "automatic",
    val source: String = "DCIM/",
    val sourceVolume: String = "external_primary",
    val rememberedSources: List<String> = listOf("external_primary:DCIM/"),
    val recursive: Boolean = true,
    val notificationEnabled: Boolean = false,
    val notificationThreshold: Int = 100,
    val notificationFrequencyDays: Int = 1,
    val notificationMinute: Int = 13*60,
    val onboarded: Boolean = false
) {
    fun reset(target:PreferenceReset):Preferences=when(target){
        PreferenceReset.SWIPES->copy(bindings=MediaRules.defaultBindings)
        PreferenceReset.NAVIGATION->copy(bottomNavigation=Preferences().bottomNavigation,sections=Preferences().sections)
    }
    fun setSection(section:Section,enabled:Boolean):Preferences=when{
        enabled && section !in sections->copy(sections=sections+section)
        !enabled && section!=Section.HOME->copy(sections=sections-section)
        else->this
    }
    fun moveSection(section:Section,target:Section):Preferences{
        val from=sections.indexOf(section);val to=sections.indexOf(target)
        if(from<0||to<0||from==to)return this
        return copy(sections=NavigationOrder.moving(sections,section,to))
    }
    val eligibility get() = Eligibility(includeVideos, includeScreenshots, includeRecordings)
}
class PreferenceStore(context: Context) {
    private val store=context.getSharedPreferences("settings",Context.MODE_PRIVATE)
    fun read(): Preferences = decode(store.getString("preferences",null))
    fun write(p: Preferences) {
        require(p.batchSize > 0 && p.shuffleLimitCount>=0 && p.shuffleLimitMinutes in 0..1440 && p.notificationThreshold >= 0 && p.notificationFrequencyDays > 0 && p.notificationMinute in 0..1439)
        require(Section.HOME in p.sections && p.sections.distinct() == p.sections)
        val data=JSONObject()
        data.put("theme",p.theme.name).put("accent",p.accent)
            .put("includeVideos",p.includeVideos).put("includeScreenshots",p.includeScreenshots).put("includeRecordings",p.includeRecordings)
            .put("sensitivity",p.sensitivity.name).put("mode",p.mode.name).put("batchSize",p.batchSize).put("shuffleLimitCount",p.shuffleLimitCount).put("shuffleLimitMinutes",p.shuffleLimitMinutes)
            .put("catalogOrder",p.catalogOrder.name).put("assetOrder",p.assetOrder.name).put("grid",p.grid).put("queueMode",p.queueMode.name).put("sortedMode",p.sortedMode.name)
            .put("hideCompleted",p.hideCompleted).put("progress",p.progress).put("creationDate",p.creationDate)
            .put("fileSize",p.fileSize).put("filename",p.filename).put("actionButtons",p.actionButtons).put("swipeActionLabels",p.swipeActionLabels)
            .put("quickAlbums",p.quickAlbums).put("albumOrder",p.albumOrder.name).put("systemFavorites",p.systemFavorites)
            .put("favoriteCounts",p.favoriteCounts).put("autoplay",p.autoplay).put("audio",p.audio)
            .put("loop",p.loop).put("alwaysScrubber",p.alwaysScrubber).put("autoAdvance",p.autoAdvance)
            .put("confirmIndividualReturns",p.confirmIndividualReturns).put("haptics",p.haptics).put("achievements",p.achievements).put("achievementAnimation",p.achievementAnimation)
            .put("congratulations",p.congratulations).put("stories",p.stories).put("bottomNavigation",p.bottomNavigation)
            .put("dateFormat",p.dateFormat).put("timeFormat",p.timeFormat).put("source",p.source).put("sourceVolume",p.sourceVolume).put("rememberedSources",org.json.JSONArray(p.rememberedSources)).put("recursive",p.recursive)
            .put("notificationEnabled",p.notificationEnabled).put("notificationThreshold",p.notificationThreshold)
            .put("notificationFrequencyDays",p.notificationFrequencyDays).put("notificationMinute",p.notificationMinute)
            .put("onboarded",p.onboarded)
        data.put("bindings",JSONObject(p.bindings.mapKeys{it.key.name}.mapValues{it.value.name}))
        data.put("sections",org.json.JSONArray(p.sections.map{it.name}))
        check(store.edit().putString("preferences",data.toString()).commit())
    }
    fun reset(): Preferences = Preferences(onboarded=true).also(::write)
    private fun decode(raw: String?): Preferences {
        if(raw == null) return Preferences()
        val j=JSONObject(raw)
        val defaults=Preferences()
        fun b(key:String, default:Boolean)=j.optBoolean(key,default)
        fun <E:Enum<E>> readEnum(key:String, default:E): E =
            default.declaringJavaClass.enumConstants?.find{it.name==j.optString(key)} ?: default
        val bindingJson=j.optJSONObject("bindings")
        val bindings=Direction.entries.associateWith { direction ->
            Action.entries.find{it.name==bindingJson?.optString(direction.name)} ?: defaults.bindings.getValue(direction)
        }
        val sectionsJson=j.optJSONArray("sections")
        val sections=if(sectionsJson==null) defaults.sections else (0 until sectionsJson.length()).mapNotNull{ index ->
            Section.entries.find{it.name==sectionsJson.optString(index)}
        }.distinct().let{ if(Section.HOME in it) it else listOf(Section.HOME)+it }
        return Preferences(
            theme=readEnum("theme",defaults.theme), accent=j.optLong("accent",defaults.accent),
            includeVideos=b("includeVideos",true),includeScreenshots=b("includeScreenshots",true),includeRecordings=b("includeRecordings",true),
            sensitivity=readEnum("sensitivity",defaults.sensitivity),bindings=bindings,
            mode=readEnum("mode",defaults.mode),batchSize=j.optInt("batchSize",50).coerceAtLeast(1),shuffleLimitCount=j.optInt("shuffleLimitCount",0).coerceAtLeast(0),shuffleLimitMinutes=j.optInt("shuffleLimitMinutes",0).coerceIn(0,1440),
            catalogOrder=readEnum("catalogOrder",defaults.catalogOrder),assetOrder=readEnum("assetOrder",defaults.assetOrder),
            grid=b("grid",true),queueMode=readEnum("queueMode",defaults.queueMode),sortedMode=readEnum("sortedMode",defaults.sortedMode),hideCompleted=b("hideCompleted",false),progress=b("progress",true),
            creationDate=b("creationDate",true),fileSize=b("fileSize",true),filename=b("filename",false),
            actionButtons=b("actionButtons",false),swipeActionLabels=b("swipeActionLabels",true),quickAlbums=b("quickAlbums",false),albumOrder=readEnum("albumOrder",defaults.albumOrder),
            systemFavorites=b("systemFavorites",true),favoriteCounts=b("favoriteCounts",false),
            autoplay=b("autoplay",true),audio=b("audio",false),loop=b("loop",true),
            alwaysScrubber=b("alwaysScrubber",false),autoAdvance=b("autoAdvance",false),haptics=b("haptics",true),confirmIndividualReturns=b("confirmIndividualReturns",true),
            achievements=b("achievements",true),achievementAnimation=b("achievementAnimation",true),
            congratulations=b("congratulations",true),stories=b("stories",true),bottomNavigation=b("bottomNavigation",true),sections=sections,
            dateFormat=j.optString("dateFormat","automatic"),timeFormat=j.optString("timeFormat","automatic"),
            source=j.optString("source","DCIM/"),sourceVolume=j.optString("sourceVolume","external_primary"),rememberedSources=j.optJSONArray("rememberedSources")?.let{a->(0 until a.length()).map{a.getString(it)}}?:defaults.rememberedSources,recursive=b("recursive",true),
            notificationEnabled=b("notificationEnabled",false),notificationThreshold=j.optInt("notificationThreshold",100).coerceAtLeast(0),
            notificationFrequencyDays=j.optInt("notificationFrequencyDays",1).coerceAtLeast(1),
            notificationMinute=j.optInt("notificationMinute",780).coerceIn(0,1439),onboarded=b("onboarded",false)
        )
    }
}
