package io.github.lgg.swipemymedia.core

/** Completion holds are based on the completed meaningful operation, not notifications. */
object IndexTiming {
    fun holdMillis(full:Boolean):Long=if(full)30_000L else 10_000L
    fun expiresAt(now:Long,full:Boolean):Long=now+holdMillis(full)
    fun visible(now:Long,deadline:Long?):Boolean=deadline!=null&&now<deadline
}
