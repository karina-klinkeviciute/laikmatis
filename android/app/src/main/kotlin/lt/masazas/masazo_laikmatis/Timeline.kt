package lt.masazas.masazo_laikmatis

/** Monotonic clock only: changing the phone's wall clock cannot change a massage. */
class Timeline {
    var phase = "idle"
    var id = "m30_i1"
    var duration = 1_800_000L
    var interval = 60_000L
    var deadline = 0L
    var pausedRemaining = duration
    var announced = 0L

    fun start(preset: String, now: Long) {
        require(preset in PRESETS)
        id = preset
        duration = presetMinutes(preset) * 60_000L
        interval = presetInterval(preset) * 60_000L
        deadline = now + duration
        pausedRemaining = duration
        announced = 0
        phase = "running"
    }
    fun remaining(now: Long): Long = when (phase) {
        "running" -> (deadline - now).coerceIn(0, duration)
        "finished" -> 0
        else -> pausedRemaining
    }
    fun pause(now: Long) {
        if (phase != "running") return
        pausedRemaining = remaining(now)
        phase = if (pausedRemaining == 0L) "finished" else "paused"
    }
    fun resume(now: Long) {
        if (phase != "paused") return
        deadline = now + pausedRemaining
        phase = "running"
    }
    fun stop() { phase = "idle"; pausedRemaining = duration; announced = 0 }
    /** Returns only the latest due boundary: no burst of stale announcements after a delay. */
    fun tick(now: Long): Long? {
        if (phase != "running") return null
        val left = remaining(now)
        if (left == 0L) { phase = "finished"; return 0 }
        val boundary = (duration - left) / interval
        if (boundary <= announced) return null
        announced = boundary
        return left
    }
    companion object { val PRESETS = listOf(1, 5).flatMap { interval -> listOf(30, 45, 60, 90).map { "m${it}_i$interval" } }.toSet() }
}

fun minutePhrase(minutes: Long): String {
    val noun = when {
        minutes % 100 in 11..19 || minutes % 10 == 0L -> "minučių"
        minutes % 10 == 1L -> "minutė"
        else -> "minutės"
    }
    return "Liko $minutes $noun"
}

fun presetLabel(id: String): String {
    return "${presetMinutes(id)} minučių, " + if (presetInterval(id) == 1) "pranešimai kas minutę" else "pranešimai kas 5 minutes"
}

fun canonicalPreset(id: String): String = when (id) {
    "left_one" -> "m30_i1"; "left_two" -> "m30_i5"
    "right_one" -> "m60_i1"; "right_two" -> "m60_i5"
    else -> id
}
fun presetMinutes(id: String): Int = canonicalPreset(id).substringAfter("m").substringBefore("_").toInt()
fun presetInterval(id: String): Int = canonicalPreset(id).substringAfter("_i").toInt()
