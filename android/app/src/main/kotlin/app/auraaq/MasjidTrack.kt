package app.auraaq

import android.location.Location

/**
 * What the last looks say about the phone's owner: come to rest, walking, or waiting in a car? Sixty seconds at one place
 * were the whole rule once. This tells a visit from a red light much sooner.
 */
class MasjidTrack {
    private class Fix(val t: Long, val l: Location)

    private val last = ArrayDeque<Fix>()
    private var rest: Location? = null
    private var since = 0L
    private var drove = 0L // when it last went faster than anyone walks
    private var car: Location? = null // where it stopped after that
    private var walked = false // away from the car

    fun add(now: Long, l: Location) {
        while (last.isNotEmpty() && (now - last.first().t > WINDOW_MS || now < last.first().t)) last.removeFirst()
        last.addLast(Fix(now, l))
        val from = last.first()
        val pace = if (now - from.t >= 8000) metres(from.l, l) * 1000 / (now - from.t) else 0f
        if (pace > DRIVING || l.speed > DRIVING) {
            drove = now
            car = null
            walked = false
        } else if (drove > 0 && now - drove < CAR_MS) {
            val c = car
            if (c == null) {
                if (pace < 1.6f) car = l
            } else if (metres(c, l) > l.accuracy + 20 && pace > .6f) walked = true
        }
        val r = rest
        if (r == null || metres(r, l) > maxOf(15f, l.accuracy)) {
            rest = l
            since = now
        }
    }

    /** [metres] from a masjid whose circle is [radius] wide: is this a visit? */
    fun settled(now: Long, metres: Float, radius: Int): Boolean {
        if (rest == null) return false
        val still = now - since
        if (drove > 0 && now - drove < CAR_MS && !walked) return still >= IN_CAR_MS
        return still >= if (metres <= maxOf(60f, radius * .6f)) STILL_MS else 2 * STILL_MS
    }

    private fun metres(a: Location, b: Location) = a.distanceTo(b)

    companion object {
        private const val WINDOW_MS = 30_000L
        private const val DRIVING = 4f // metres a second
        private const val CAR_MS = 240_000L
        private const val IN_CAR_MS = 100_000L // longer than a red light
        private const val STILL_MS = 20_000L
    }
}
