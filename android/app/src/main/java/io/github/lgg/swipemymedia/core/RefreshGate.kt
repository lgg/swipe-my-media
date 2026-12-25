package io.github.lgg.swipemymedia.core

/** Main-thread state machine: collapse multiple notifications into one follow-up scan. */
class RefreshGate {
    var pending=false
        private set
    fun request(authorized:Boolean,occupied:Boolean):Boolean {
        if(!authorized){clear();return false}
        if(occupied){defer();return false}
        clear();return true
    }
    fun defer(){pending=true}
    fun clear(){pending=false}
}
