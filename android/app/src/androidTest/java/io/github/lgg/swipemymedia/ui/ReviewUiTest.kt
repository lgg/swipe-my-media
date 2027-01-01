@file:OptIn(androidx.compose.ui.test.ExperimentalTestApi::class)
package io.github.lgg.swipemymedia.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.onNodeWithContentDescription
import io.github.lgg.swipemymedia.core.ReviewMode
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.dp
import io.github.lgg.swipemymedia.core.Preferences
import io.github.lgg.swipemymedia.core.Theme
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

class ReviewUiTest {
    @get:Rule val compose=createComposeRule()

    @Test fun progressDrawsOnlyTrackOrProportionalFillWithoutStopMarker(){
        val value=mutableFloatStateOf(0f)
        compose.setContent {
            SwipeTheme(Preferences(theme=Theme.AMOLED)){
                Column(Modifier.width(200.dp)){
                    CleanProgress(value.floatValue,Modifier.testTag("progress"))
                }
            }
        }
        val node=compose.onNodeWithTag("progress")
        node.assert(SemanticsMatcher.expectValue(SemanticsProperties.ProgressBarRangeInfo,ProgressBarRangeInfo(0f,0f..1f)))
        fun colors():Pair<androidx.compose.ui.graphics.Color,androidx.compose.ui.graphics.Color>{
            val img=node.captureToImage().toPixelMap()
            return img[img.width/4,img.height/2] to img[img.width-3,img.height/2]
        }
        val empty=colors()
        assertEquals(empty.first,empty.second)
        compose.runOnIdle{value.floatValue=.5f}
        val partial=colors()
        assertNotEquals(partial.first,empty.first)
        assertEquals(empty.second,partial.second)
        node.assert(SemanticsMatcher.expectValue(SemanticsProperties.ProgressBarRangeInfo,ProgressBarRangeInfo(.5f,0f..1f)))
        compose.runOnIdle{value.floatValue=1f}
        val full=colors()
        assertEquals(partial.first,full.first)
        assertEquals(full.first,full.second)
    }

    @Test fun compactSummaryQueueCellIsOneAccessibleAction(){
        var called=0
        compose.setContent{
            SwipeTheme(Preferences()){
                AlignedMetricRow(listOf(0,1),{index->Text(if(index==0)"0 / 0 B" else "1 / 444.3 KB",style=MaterialTheme.typography.titleMedium)},
                    {index->Text(if(index==0)"Sent to trash" else "In deletion queue")},
                    action={called++},interactive=setOf(1),compact=true)
            }
        }
        compose.onNodeWithText("In deletion queue",substring=true).assertHasClickAction().performClick()
        compose.runOnIdle{assertEquals(1,called)}
    }

    @Test fun displayMenuOffersExactlyThreeIndependentModes(){
        val mode=mutableStateOf(ReviewMode.DETAILED)
        compose.setContent{
            SwipeTheme(Preferences()){ReviewModeSelector(mode.value){mode.value=it}}
        }
        compose.onNodeWithContentDescription("Display mode: Detailed").performClick()
        compose.onNodeWithText("Detailed").assertHasClickAction()
        compose.onNodeWithText("Compact list").assertHasClickAction()
        compose.onNodeWithText("Compact grid").performClick()
        compose.runOnIdle{assertEquals(ReviewMode.GRID, mode.value)}
        compose.onNodeWithContentDescription("Display mode: Compact grid").performClick()
        compose.onNodeWithText("Compact list").performClick()
        compose.runOnIdle{assertEquals(ReviewMode.LIST, mode.value)}
    }

    @Test fun catalogDateFilterAndDisplayModeRemainIndependent(){
        val grouped=mutableStateOf(true)
        val mode=mutableStateOf(ReviewMode.DETAILED)
        val period=mutableStateOf<String?>(null)
        var selections=0
        compose.setContent{
            SwipeTheme(Preferences()){
                ReviewControls(mode.value,{mode.value=it},grouped.value,listOf("2026-01","unknown"),
                    period.value,{period.value=it},true){selections++}
            }
        }
        compose.onNodeWithText("All dates").performClick()
        compose.onNodeWithText("Unknown date").performClick()
        compose.runOnIdle{assertEquals("unknown",period.value)}
        compose.onNodeWithContentDescription("Display mode: Detailed").performClick()
        compose.onNodeWithText("Compact grid").performClick()
        compose.onNodeWithText("Unknown date").assertHasClickAction()
        compose.onNodeWithText("Select all").performClick()
        compose.runOnIdle{assertEquals("unknown",period.value);assertEquals(1,selections);grouped.value=false}
        compose.onNodeWithText("Unknown date").assertDoesNotExist()
        compose.onNodeWithText("All dates").assertDoesNotExist()
        compose.onNodeWithContentDescription("Display mode: Compact grid").assertHasClickAction()
        compose.onNodeWithText("Select all").assertHasClickAction()
    }

    @Test fun reviewReturnAndSelectionAreSeparateAccessibleActions(){
        val selected=mutableStateOf(false)
        var returned=0
        compose.setContent{
            SwipeTheme(Preferences()){
                androidx.compose.foundation.layout.Row{
                    ReviewAction(Mark.UNDO,io.github.lgg.swipemymedia.R.string.reset_item,true){returned++}
                    ReviewCheckbox(selected.value,true,"photo.jpg"){selected.value=it}
                }
            }
        }
        compose.onNodeWithContentDescription("Select photo.jpg").performClick()
        compose.runOnIdle{assertTrue(selected.value);assertEquals(0,returned)}
        compose.onNodeWithContentDescription("Reset item").performClick()
        compose.runOnIdle{assertEquals(1,returned);assertTrue(selected.value)}
    }
}
