package io.github.lgg.swipemymedia.core

enum class Kind { PHOTO, VIDEO, SCREENSHOT, SCREEN_RECORDING }
enum class Decision { UNSORTED, KEPT, ALBUM, PENDING }
enum class Action { KEEP, ALBUM, SKIP, TRASH, FAVORITE, NONE }
enum class Direction { UP, DOWN, LEFT, RIGHT }
enum class Scope { ALL, SCREENSHOTS, SCREEN_RECORDINGS, VIDEOS }
enum class Order { OLDEST, NEWEST, LARGEST, SMALLEST, RANDOM }
enum class Mode { MONTH, SIZE, BATCH, ALL }

data class Media(
    val id: String,
    val created: Long?,
    val bytes: Long?,
    val kind: Kind,
    val decision: Decision = Decision.UNSORTED,
    val favorite: Boolean = false
) {
    val video get() = kind == Kind.VIDEO || kind == Kind.SCREEN_RECORDING
}

data class Eligibility(
    val videos: Boolean = true,
    val screenshots: Boolean = true,
    val recordings: Boolean = true
) {
    fun permits(media: Media): Boolean =
        (!media.video || videos) &&
            (media.kind != Kind.SCREENSHOT || screenshots) &&
            (media.kind != Kind.SCREEN_RECORDING || recordings)
}

object MediaRules {
    val defaultBindings = mapOf(
        Direction.UP to Action.ALBUM, Direction.DOWN to Action.TRASH,
        Direction.LEFT to Action.SKIP, Direction.RIGHT to Action.KEEP
    )

    fun eligible(media: Iterable<Media>, eligibility: Eligibility, scope: Scope = Scope.ALL) =
        media.filter { eligibility.permits(it) && when (scope) {
            Scope.ALL -> true
            Scope.SCREENSHOTS -> it.kind == Kind.SCREENSHOT
            Scope.SCREEN_RECORDINGS -> it.kind == Kind.SCREEN_RECORDING
            Scope.VIDEOS -> it.video
        } }

    fun ordered(media: Iterable<Media>, order: Order, seed: Long = 0): List<Media> {
        val values = media.toList()
        if (order == Order.RANDOM) return values.sortedBy { it.id }.shuffled(kotlin.random.Random(seed))
        val date = order == Order.OLDEST || order == Order.NEWEST
        val ascending = order == Order.OLDEST || order == Order.SMALLEST
        fun value(m: Media) = if (date) m.created else m.bytes
        return values.sortedWith(Comparator { a, b ->
            val x = value(a); val y = value(b)
            when {
                x == null && y == null -> a.id.compareTo(b.id)
                x == null -> 1
                y == null -> -1
                else -> (if (ascending) x.compareTo(y) else y.compareTo(x)).let {
                    if (it == 0) a.id.compareTo(b.id) else it
                }
            }
        })
    }

    fun sizeBand(bytes: Long?): String = when {
        bytes == null || bytes < 0 -> "unknown"
        bytes >= 1_000_000_000L -> "gb"
        bytes >= 100_000_000L -> "100mb"
        bytes >= 10_000_000L -> "10mb"
        else -> "small"
    }

    fun largestRemaining(media: Iterable<Media>, limit: Int): List<Media> {
        require(limit > 0)
        return ordered(media.filter { it.decision == Decision.UNSORTED && it.bytes != null }, Order.LARGEST).take(limit)
    }

    /** Existing batch membership is immutable. New IDs fill the last partial batch.
     * Removed IDs retain their slots, preventing drift between earlier batches. */
    fun extendBatches(existing: List<List<String>>, newIds: List<String>, size: Int): List<List<String>> {
        require(size > 0)
        require(existing.all { it.size <= size })
        val result = existing.map { it.toMutableList() }.toMutableList()
        val known = existing.flatten().toMutableSet()
        newIds.forEach { id ->
            if (known.add(id)) {
                if (result.isEmpty() || result.last().size == size) result.add(mutableListOf())
                result.last().add(id)
            }
        }
        return result.map { it.toList() }
    }

    /** Keep skips at the end in recorded order. IDs not present or globally
     * processed are not candidates; repeated skip moves the existing ID. */
    fun queue(snapshot: List<String>, skipped: List<String>, current: Map<String, Media>): List<String> {
        val eligible = snapshot.distinct().filter { current[it]?.decision == Decision.UNSORTED }
        val candidates = eligible.toHashSet()
        val tail = skipped.distinct().filter { it in candidates }
        val tailSet = tail.toHashSet()
        return eligible.filterNot { it in tailSet } + tail
    }

    fun skip(previous: List<String>, id: String): List<String> = previous.filterNot { it == id } + id

    data class Progress(val processed: Int, val total: Int, val complete: Boolean)
    fun progress(eligible: Collection<Media>, globalPending: Int, scanComplete: Boolean, adequateAccess: Boolean): Progress {
        val processed = eligible.count { it.decision != Decision.UNSORTED }
        return Progress(processed, eligible.size,
            scanComplete && adequateAccess && eligible.isNotEmpty() &&
                processed == eligible.size && globalPending == 0)
    }

    // The session is a stable ID snapshot: new library arrivals do not change its denominator.
    // Unknown or inaccessible entries aren't counted as processed.
    fun sessionProgress(ids:List<String>,decisions:Map<String,Decision>):Progress {
        val members=ids.distinct()
        val processed=members.count{decisions[it]?.let{d->d!=Decision.UNSORTED}==true}
        return Progress(processed,members.size,members.isNotEmpty()&&processed==members.size)
    }

    fun thresholdAlert(unsorted: Int, threshold: Int, adequateAccess: Boolean, scanComplete: Boolean,
                       enabled: Boolean, period: String, previousPeriod: String?): Boolean =
        enabled && adequateAccess && scanComplete && unsorted > threshold && period != previousPeriod
}
