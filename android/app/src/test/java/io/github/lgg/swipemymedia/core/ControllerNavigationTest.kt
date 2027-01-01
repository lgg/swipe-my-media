package io.github.lgg.swipemymedia.core

import android.app.Application
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.ViewModelStore
import androidx.test.core.app.ApplicationProvider
import io.github.lgg.swipemymedia.AppController
import org.junit.Test
import org.junit.Assert.*
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[34])
class ControllerNavigationTest {
    @Test fun actualControllerBackPathsRetainOriginAndHomeFilter(){
        val store=ViewModelStore()
        val handle=SavedStateHandle()
        val controller=ViewModelProvider(store,object:ViewModelProvider.Factory{
            @Suppress("UNCHECKED_CAST")
            override fun <T:ViewModel> create(modelClass:Class<T>):T =
                AppController(ApplicationProvider.getApplicationContext<Application>(),handle) as T
        })[AppController::class.java]
        try{
            controller.selectScope(Scope.SCREENSHOTS)
            val root=controller.navigation.current
            controller.navigate(Section.DELETION_QUEUE)
            val queue=controller.navigation.current
            controller.navigate(Section.GUIDE)
            val guide=controller.navigation.current
            controller.openSwipeSettings()
            val settings=controller.navigation.current
            assertTrue(controller.settingsSwipeTarget)
            controller.openSetup()
            assertEquals(Destination.SETUP,controller.navigation.current.destination)
            controller.back()
            assertEquals(settings,controller.navigation.current)
            controller.back()
            assertEquals(guide,controller.navigation.current)
            controller.back()
            assertEquals(queue,controller.navigation.current)
            controller.back()
            assertEquals(root,controller.navigation.current)
            assertFalse(controller.navigation.canBack)
            controller.openAnalysis(true)
            assertEquals(Destination.DUPLICATES,controller.navigation.current.destination)
            controller.back()
            controller.openAnalysis(false)
            assertEquals(Destination.SERIES,controller.navigation.current.destination)
            controller.back()
            val catalog=Catalog("ns/month/unknown","unknown_date",emptyList())
            controller.openReview(catalog)
            assertEquals(catalog,controller.reviewSorted)
            controller.back()
            assertNull(controller.reviewSorted)
            assertEquals(root,controller.navigation.current)
            controller.navigate(Section.SETTINGS)
            controller.navigate(Section.HOME)
            controller.selectScope(Scope.VIDEOS)
            controller.back()
            controller.back()
            assertEquals(Scope.SCREENSHOTS,controller.scope)
        }finally{store.clear()}
    }
}
