package io.github.lgg.swipemymedia.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import org.junit.Test
import org.junit.Assert.assertTrue

class ThemeContrastTest {
    @Test fun accentTextReadableOnLightAndDarkBackgrounds(){
        val colors=listOf(0xff26b96a,0xff409cff,0xffff9f0a,0xfff472b6,0xffa78bfa)
        for(value in colors){
            val color=Color(value)
            val darkContrast=(color.luminance()+0.05f)/0.05f
            val lightContrast=(Color(0xfffafafa).luminance()+0.05f)/(readableAccent(color).luminance()+0.05f)
            assertTrue(darkContrast>=4.5f)
            assertTrue(lightContrast>=4.5f)
        }
    }
}
