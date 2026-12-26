package app.auraaq

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.Shader
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.tan

/**
 * The always-on screen's sky at one moment: a first light after Fajr, gold round the sun by day, orange as it goes down,
 * and black by night, with the moon on its way from sunset to Fajr.
 */
internal class DaySky(m: PrayerWidget.Companion.Moment, private val now: Long) {
    // Fajr, sunrise, Dhuhr, Asr, Maghrib, Isha
    private val t = m.times
    private val before = now < t[0] // the night that began yesterday
    private val sunset = if (before) t[4] - DAY else t[4]
    private val isha = if (before) t[5] - DAY else t[5]
    private val fajr = if (before) t[0] else m.fajr ?: (t[0] + DAY)

    /** From Fajr to sunset. */
    val day = now >= t[0] && now < t[4]

    private fun part(a: Long, b: Long) = if (b <= a) 1f else ((now - a).toFloat() / (b - a)).coerceIn(0f, 1f)

    /** 0 by night, 1 when the sun is up; between them at dawn and dusk. */
    val light = when {
        before -> 0f
        now < t[1] -> part(t[0], t[1])
        now < t[4] -> 1f
        else -> 1 - part(t[4], t[5])
    }

    /** How orange the sky is: at sunrise a little, from Asr on more and more, most at sunset. */
    val warm = when {
        before -> 0f
        now < t[1] -> .6f * part(t[0], t[1])
        now < t[2] -> .6f * (1 - part(t[1], t[1] + (t[2] - t[1]) / 2))
        now < t[3] -> .45f * part(t[2] + (t[3] - t[2]) / 2, t[3])
        now < t[4] -> .45f + .55f * part(t[3], t[4])
        else -> 1 - part(t[4], t[5])
    }

    fun ground(canvas: Canvas, w: Float, h: Float, horizon: Float) {
        if (light <= 0f && warm <= 0f) return
        val top = mix(Color.BLACK, 0xFF081024.toInt(), light)
        val blue = mix(top, 0xFF1D3358.toInt(), warm)
        val glow = mix(mix(Color.BLACK, 0xFF0B1530.toInt(), light), 0xFF8F5630.toInt(), warm * .85f)
        val low = mix(Color.BLACK, 0xFF0A1326.toInt(), light)
        val at = (horizon / h).coerceIn(.3f, .8f)
        canvas.drawRect(0f, 0f, w, h, Paint(Paint.DITHER_FLAG).apply {
            shader = LinearGradient(0f, 0f, 0f, h, intArrayOf(top, blue, glow, low, low), floatArrayOf(0f, at * .5f, at, minOf(.98f, at + .16f), 1f), Shader.TileMode.CLAMP)
        })
    }

    /** Across by day: Fajr, sunrise and sunset have their places. By night: sunset, Isha and Fajr. */
    private fun across(x: Long): Float {
        fun between(a: Long, b: Long, p: Float, q: Float) = p + (q - p) * (x - a).toFloat() / (b - a).coerceAtLeast(1)
        return (if (day) { if (x < t[1]) between(t[0], t[1], .03f, .15f) else if (x < t[2]) between(t[1], t[2], .15f, .5f) else between(t[2], t[4], .5f, .85f) }
        else if (x < isha) between(sunset, isha, .2f, .42f) else between(isha, fajr, .42f, .85f)).coerceIn(0f, 1f)
    }

    private fun rise(x: Float) = ((1 - cos(2 * PI * x)) / 2).toFloat()

    /** [say]: a name, its time, the middle, the top, and whether it is the prayer now. */
    fun curve(canvas: Canvas, w: Float, top: Float, tall: Float, m: PrayerWidget.Companion.Moment, say: (String, Long, Float, Float, Boolean) -> Unit) {
        val peak = top + 44
        val base = top + tall
        fun px(x: Float) = w * x
        fun py(x: Float) = base - (base - peak) * rise(x)
        fun way(a: Float, b: Float) = Path().apply {
            moveTo(px(a), py(a))
            var x = a
            while (x < b) { lineTo(px(x), py(x)); x += .008f }
            lineTo(px(b), py(b))
        }
        val here = across(now)
        val ox = px(here)
        val oy = py(here)
        val gold = mix(0xFFFFCB55.toInt(), 0xFFFFA24E.toInt(), warm)
        val p = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG)
        fun glow(r: Float, c: Int) {
            p.shader = RadialGradient(ox, oy, r, intArrayOf(c, fade(c, Color.alpha(c) / 255f * .35f), fade(c, 0f)), floatArrayOf(0f, .4f, 1f), Shader.TileMode.CLAMP)
            canvas.drawCircle(ox, oy, r, p)
            p.shader = null
        }

        // the light that falls from it, and what it has lit so far
        if (day) {
            glow(150f, fade(gold, .42f * (.35f + .65f * light)))
            val lit = way(0f, here).apply { lineTo(ox, base); lineTo(0f, base); close() }
            val layer = canvas.saveLayer(0f, peak - 4, ox, base, null)
            canvas.drawPath(lit, p.apply { shader = LinearGradient(0f, 0f, maxOf(1f, ox), 0f, fade(gold, .06f), fade(gold, .62f * (.4f + .6f * light)), Shader.TileMode.CLAMP) })
            canvas.drawRect(0f, peak - 4, ox, base, Paint().apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN); shader = LinearGradient(0f, peak, 0f, base, Color.BLACK, 0x08000000, Shader.TileMode.CLAMP) })
            canvas.restoreToCount(layer)
            p.shader = null
        } else {
            glow(130f, 0x59525BD0)
            for ((x, y, r) in STARS) canvas.drawCircle(w * x, top + tall * y, r, p.apply { color = 0x80C9CCE8.toInt() })
        }

        val dim = if (day) 0xFF6F7C93.toInt() else 0xFF5D6170.toInt()
        val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 2.6f; strokeJoin = Paint.Join.ROUND }
        line.shader = LinearGradient(0f, 0f, w, 0f, intArrayOf(fade(dim, 0f), dim, dim, fade(dim, 0f)), floatArrayOf(0f, .12f, .88f, 1f), Shader.TileMode.CLAMP)
        canvas.drawPath(way(0f, 1f), line)
        val from = if (day) 0f else .1f
        if (here > from) {
            val c = if (day) gold else 0xFF9AA0C8.toInt()
            line.shader = LinearGradient(px(from), 0f, px(from) + w * .16f, 0f, fade(c, 0f), c, Shader.TileMode.CLAMP)
            canvas.drawPath(way(from, here), line)
        }

        // the hours: their dots, and their names where they are clear of the line
        val dots = if (day) listOf(Triple("Sunrise", t[1], -1), Triple(m.names[1], t[2], 1), Triple(m.names[2], t[3], 2), Triple("Sunset", t[4], -1)) else listOf(Triple("Sunset", sunset, 3), Triple(m.names[4], isha, 4), Triple(m.names[0], fajr, 0))
        for ((word, at, i) in dots) {
            val x = across(at)
            canvas.drawCircle(px(x), py(x), 4.6f, p.apply { color = if (day) (if (at <= now) 0xFFFFF3D6.toInt() else 0xFFE4E8F0.toInt()) else 0xFF9A9CAC.toInt() })
            val near = abs(px(x) - ox) < 26 && abs(py(x) - oy) < 26
            when {
                x in .46f..<.54f -> say(word, at, px(x), py(x) - (if (near) 54 else 44), i == m.lit)
                x < .46f -> say(word, at, px(x) - (if (x < .3f) 16f else 40f), py(x) - (if (x < .3f) (if (near) 64f else 54f) else 40f), i == m.lit)
                else -> say(word, at, px(x) + (if (x > .75f) 18f else 46f), py(x) - (if (x > .75f) (if (near) 64f else 54f) else 34f), i == m.lit)
            }
        }

        if (day) {
            glow(26f, fade(0xFFFFE7A0.toInt(), .9f))
            canvas.drawCircle(ox, oy, 11f, p.apply { shader = RadialGradient(ox, oy, 11f, 0xFFFFF4CC.toInt(), mix(0xFFFFCF5A.toInt(), 0xFFFFA24E.toInt(), warm), Shader.TileMode.CLAMP) })
            p.shader = null
        } else {
            canvas.drawCircle(ox, oy, 12f, p.apply { color = 0xFF090A18.toInt() })
            moon(canvas, ox, oy, 10.5f)
        }
    }

    fun moon(canvas: Canvas, x: Float, y: Float, r: Float) {
        val moon = Path().apply { addCircle(x, y, r, Path.Direction.CW) }
        moon.op(Path().apply { addCircle(x + r * .5f, y - r * .4f, r * .85f, Path.Direction.CW) }, Path.Op.DIFFERENCE)
        canvas.drawPath(moon, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFEBDCB6.toInt() })
    }

    companion object {
        private const val DAY = 86_400_000L
        private val STARS = listOf(Triple(.12f, .35f, 1.1f), Triple(.08f, .75f, .9f), Triple(.7f, .05f, 1f), Triple(.9f, .22f, 1.2f), Triple(.55f, .62f, .8f), Triple(.38f, .8f, .9f), Triple(.72f, .75f, 1f))

        fun fade(c: Int, a: Float) = Color.argb((a * 255).toInt().coerceIn(0, 255), Color.red(c), Color.green(c), Color.blue(c))
        fun mix(a: Int, b: Int, x: Float): Int {
            fun one(p: Int, q: Int) = (p + (q - p) * x.coerceIn(0f, 1f)).roundToInt()
            return Color.rgb(one(Color.red(a), Color.red(b)), one(Color.green(a), Color.green(b)), one(Color.blue(a), Color.blue(b)))
        }

        /** The way to the Kaaba in degrees from north. */
        fun qibla(lat: Double, lng: Double): Int {
            val a = Math.toRadians(lat)
            val b = Math.toRadians(21.4225)
            val d = Math.toRadians(39.8262 - lng)
            return ((Math.toDegrees(atan2(sin(d), cos(a) * tan(b) - sin(a) * cos(d))) + 360) % 360).roundToInt() % 360
        }
    }
}
