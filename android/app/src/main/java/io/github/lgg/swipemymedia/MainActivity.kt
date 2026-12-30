package io.github.lgg.swipemymedia

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.runtime.*
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Modifier
import io.github.lgg.swipemymedia.ui.*
import io.github.lgg.swipemymedia.core.MediaPermissionSnapshot

class MainActivity: ComponentActivity() {
    private val controller:AppController by viewModels()
    private var access by mutableStateOf(false)
    private fun mediaPermissions():Array<String> = when {
        Build.VERSION.SDK_INT>=34 -> arrayOf(Manifest.permission.READ_MEDIA_IMAGES,Manifest.permission.READ_MEDIA_VIDEO,Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED)
        Build.VERSION.SDK_INT>=33 -> arrayOf(Manifest.permission.READ_MEDIA_IMAGES,Manifest.permission.READ_MEDIA_VIDEO)
        else -> arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
    }
    private fun granted(permission:String)=checkSelfPermission(permission)==PackageManager.PERMISSION_GRANTED
    private fun permissionSnapshot():MediaPermissionSnapshot=if(Build.VERSION.SDK_INT>=33)
        MediaPermissionSnapshot(granted(Manifest.permission.READ_MEDIA_IMAGES),granted(Manifest.permission.READ_MEDIA_VIDEO),
            Build.VERSION.SDK_INT>=34&&granted(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED))
        else granted(Manifest.permission.READ_EXTERNAL_STORAGE).let{MediaPermissionSnapshot(it,it)}
    private fun refreshAccess():Boolean {
        val snapshot=permissionSnapshot()
        access=snapshot.available
        return controller.setAccess(snapshot)
    }
    private fun openAppSettings(){
        startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,android.net.Uri.parse("package:"+packageName)))
    }
    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            LaunchedEffect(controller.prefs.includeVideos){refreshAccess()}
            val permissions=rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()){
                val changed=refreshAccess()
                if(access&&!changed){controller.observe();controller.refresh()}
            }
            val operations=rememberLauncherForActivityResult(ActivityResultContracts.StartIntentSenderForResult()){
                controller.nativeResult(it.resultCode==Activity.RESULT_OK)
            }
            val native:(PendingIntent)->Unit={operations.launch(IntentSenderRequest.Builder(it.intentSender).build())}
            val directory=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()){uri->
                if(uri!=null){
                    try{
                        require(uri.authority=="com.android.externalstorage.documents")
                        val id=android.provider.DocumentsContract.getTreeDocumentId(uri)
                        val selectedVolume=id.substringBefore(':')
                        val volume=if(selectedVolume=="primary")"external_primary" else android.provider.MediaStore.getExternalVolumeNames(this).firstOrNull{it.equals(selectedVolume,true)}?:error("Volume not indexed")
                        val path=id.substringAfter(':',"").trim('/')
                        // Scope the MediaStore source to a selected indexed directory; root is not a source.
                        if(path.isNotBlank())controller.settings{it.copy(source="$path/",sourceVolume=volume,rememberedSources=(it.rememberedSources+"$volume:$path/").distinct())}
                        else controller.problem=R.string.error_access
                    }catch(_:Exception){controller.problem=R.string.error_access}
                }
            }
            val requestAccess:()->Unit={
                if(!permissionSnapshot().fullLibrary){
                    val asked=getSharedPreferences("permission_prompts",MODE_PRIVATE)
                    val selected=Build.VERSION.SDK_INT>=34 &&
                        checkSelfPermission(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED)==PackageManager.PERMISSION_GRANTED
                    val missing=mediaPermissions().filter{it!=Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED && checkSelfPermission(it)!=PackageManager.PERMISSION_GRANTED}
                    if(!selected && missing.isNotEmpty() && missing.all{asked.getBoolean("asked:"+it,false)} &&
                        missing.none{shouldShowRequestPermissionRationale(it)}){
                        openAppSettings()
                    }else{
                        asked.edit().apply{missing.forEach{putBoolean("asked:"+it,true)}}.apply()
                        permissions.launch(mediaPermissions())
                    }
                }
            }
            val systemDark=androidx.compose.foundation.isSystemInDarkTheme()
            val dark=when(controller.prefs.theme){
                io.github.lgg.swipemymedia.core.Theme.SYSTEM->systemDark
                io.github.lgg.swipemymedia.core.Theme.AMOLED->true
                io.github.lgg.swipemymedia.core.Theme.LIGHT->false
            }
            SideEffect {
                val barColor=if(dark)android.graphics.Color.BLACK else android.graphics.Color.rgb(250,250,250)
                window.decorView.setBackgroundColor(barColor)
                @Suppress("DEPRECATION")
                window.navigationBarColor=barColor
                @Suppress("DEPRECATION")
                window.statusBarColor=barColor
                window.isNavigationBarContrastEnforced=false
                androidx.core.view.WindowCompat.getInsetsController(window,window.decorView).apply{
                    isAppearanceLightNavigationBars=!dark
                    isAppearanceLightStatusBars=!dark
                }
            }
            SwipeTheme(controller.prefs) {
                Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)){SwipeApp(controller,access,requestAccess,native,{directory.launch(null)})}
            }
        }
        refreshAccess()
    }
    override fun onResume(){
        super.onResume()
        refreshAccess()
        if(access)controller.onForeground()
    }
}
