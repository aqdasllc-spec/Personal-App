package app.auraaq

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Test

class StepsTest {
    private val rng = java.util.Random(4)

    /** Readings 25 times a second; [up]: the push along gravity at a time in seconds. */
    private fun heard(seconds: Int, up: (Double) -> Double): List<Double> {
        val s = Steps()
        return (0 until seconds * 25).map { it / 25.0 }.filter { t ->
            val a = 9.81 + up(t) + rng.nextGaussian() * .15
            s.add((t * 1000).toLong() + 50_000, (a * .5).toFloat(), (a * .5).toFloat(), (a * .7071).toFloat())
        }
    }

    @Test fun `walking is heard within seconds, slow or quick, in the hand or in a pocket`() {
        for (rate in listOf(1.5, 1.9, 2.3)) for (force in listOf(1.8, 3.0, 5.0)) {
            val h = heard(20) { force * sin(2 * PI * rate * it) }
            assertEquals("$rate $force", true, h.isNotEmpty() && h.first() < 6)
        }
    }

    @Test fun `lying still, and bowing and prostrating, are not steps`() {
        assertEquals(emptyList<Double>(), heard(600) { 0.0 })
        // a rak'ah: ruku, up, down, up, down, up: a push each, seconds apart
        val moves = listOf(0.0, 6.0, 10.0, 17.0, 21.0, 27.0)
        fun push(t: Double, at: Double) = (t - at).let { if (it in 0.0..1.6) 4 * sin(it / 1.6 * 2 * PI) else 0.0 }
        assertEquals(emptyList<Double>(), heard(900) { t -> moves.sumOf { push(t % 40, it) } })
        // put down with a knock, three jolts at once
        assertEquals(emptyList<Double>(), heard(60) { t -> if (abs(t % 20 - 5) < .7) 6 * sin(2 * PI * 4 * t) else 0.0 })
    }
}
