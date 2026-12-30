package io.github.lgg.swipemymedia.core

/** MediaStore's documented 2,000-URI maximum applies only on API 36+ when targeting 36+. */
object TrashRequests {
    fun limit(deviceSdk:Int,targetSdk:Int):Int=if(deviceSdk>=36&&targetSdk>=36)2000 else Int.MAX_VALUE
}
