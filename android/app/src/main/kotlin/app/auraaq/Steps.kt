package app.auraaq

import kotlin.math.sqrt

/**
 * Walking, told from the phone's movement alone: several beats in a row, as regular as steps are. Bowing, sitting down or
 * taking the phone out of a pocket is movement too, but has no such beat. Android's own step counter would need a permission.
 */
class Steps {
    private var rest = 9.81f // what the sensor shows without the beats: gravity, whichever way the phone lies
    private var high = false
    private var beat = -10_000L
    private var gap = 0L
    private var run = 0

    /** One reading, [t] in milliseconds. True at each step once it is clear that its owner walks. */
    fun add(t: Long, x: Float, y: Float, z: Float): Boolean {
        val a = sqrt(x * x + y * y + z * z)
        rest += (a - rest) * .04f
        val up = a - rest
        if (high) {
            if (up < .2f) high = false
            return false
        }
        if (up < 1f || t - beat < 250) return false
        high = true
        val g = t - beat
        beat = t
        run = if (g > 1000) 1 else if (gap == 0L || (g < gap * 1.6 && g > gap * .6)) run + 1 else 2
        gap = if (g > 1000) 0 else g
        return run >= 7
    }
}
