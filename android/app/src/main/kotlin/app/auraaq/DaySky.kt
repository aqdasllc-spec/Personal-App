package app.auraaq

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Shader
import kotlin.math.PI
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * The way of the light on the always-on screen: the sun from Fajr to sunset, gold and orange when it is low, and the moon
 * from sunset to Fajr.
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

    /** Across by day: sunrise and Dhuhr have their places. By night: as the hours go. */
    private fun across(x: Long): Float {
        fun between(a: Long, b: Long, p: Float, q: Float) = p + (q - p) * (x - a).toFloat() / (b - a).coerceAtLeast(1)
        return (if (!day) between(sunset, fajr, 0f, 1f) else if (x < t[1]) between(t[0], t[1], 0f, .1f) else if (x < t[2]) between(t[1], t[2], .1f, .5f) else between(t[2], t[4], .5f, 1f)).coerceIn(0f, 1f)
    }

    /** One thin line: what is past of it is lit, small dots are the prayers, and light falls from the sun or the moon
     *  below it. [breath] 0 to 1: how wide the glow is just now. No words. */
    fun curve(canvas: Canvas, left: Float, right: Float, top: Float, tall: Float, dim: Int, breath: Float = .5f) {
        fun px(x: Float) = left + (right - left) * x
        fun py(x: Float) = top + tall * (1 - sin(PI * x).toFloat())
        fun way(a: Float, b: Float) = Path().apply {
            moveTo(px(a), py(a))
            var x = a
            while (x < b) { lineTo(px(x), py(x)); x += .008f }
            lineTo(px(b), py(b))
        }
        val here = across(now)
        val ox = px(here)
        val oy = py(here)
        val lit = if (day) mix(0xFFF5B83D.toInt(), 0xFFFF9E4E.toInt(), warm) else 0xFF8E92E0.toInt()
        val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND }
        // the light under the curve: strongest below the sun, gone at the ground
        val glow = if (day) mix(0xFFF5A83D.toInt(), 0xFFFF7A45.toInt(), warm) else 0xFF7C80F0.toInt()
        val soft = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG)
        val ground = top + tall
        canvas.save()
        canvas.clipPath(way(0f, 1f).apply { close() })
        soft.shader = LinearGradient(0f, top, 0f, ground, fade(glow, if (day) .10f + .10f * light else .13f), fade(glow, 0f), Shader.TileMode.CLAMP)
        canvas.drawRect(left, top, right, ground, soft)
        soft.shader = RadialGradient(ox, oy, tall * (1.35f + .15f * breath), intArrayOf(fade(glow, if (day) .30f + .28f * light else .42f), fade(glow, .12f), fade(glow, 0f)), floatArrayOf(0f, .5f, 1f), Shader.TileMode.CLAMP)
        canvas.drawRect(left, top, right, ground, soft)
        canvas.restore()
        // the ground itself, a hair of light
        soft.shader = LinearGradient(left, 0f, right, 0f, intArrayOf(fade(dim, 0f), fade(dim, .30f), fade(dim, 0f)), null, Shader.TileMode.CLAMP)
        canvas.drawRect(left, ground, right, ground + .8f, soft)
        canvas.drawPath(way(here, 1f), line.apply { color = fade(dim, .36f); strokeWidth = 1.6f })
        if (here > 0) canvas.drawPath(way(0f, here), line.apply { color = lit; strokeWidth = 2.1f })
        val p = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG)
        for (at in if (day) listOf(t[0], t[2], t[3], t[4]) else listOf(sunset, isha, fajr)) canvas.drawCircle(px(across(at)), py(across(at)), 2.3f, p.apply { color = dim })
        val wide = 34f + 8f * breath
        p.shader = RadialGradient(ox, oy, wide, fade(glow, if (day) .25f + .3f * light else .42f), fade(glow, 0f), Shader.TileMode.CLAMP)
        canvas.drawCircle(ox, oy, wide, p)
        p.shader = null
        if (day) canvas.drawCircle(ox, oy, 7f, p.apply { color = mix(0xFFFFE3A3.toInt(), 0xFFFFC98A.toInt(), warm) })
        else {
            canvas.drawCircle(ox, oy, 10f, p.apply { color = Color.BLACK })
            moon(canvas, ox, oy, 8f)
        }
    }

    fun moon(canvas: Canvas, x: Float, y: Float, r: Float) {
        val moon = Path().apply { addCircle(x, y, r, Path.Direction.CW) }
        moon.op(Path().apply { addCircle(x + r * .5f, y - r * .4f, r * .85f, Path.Direction.CW) }, Path.Op.DIFFERENCE)
        canvas.drawPath(moon, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFEBDCB6.toInt() })
    }

    companion object {
        private const val DAY = 86_400_000L

        fun fade(c: Int, a: Float) = Color.argb((a * 255).toInt().coerceIn(0, 255), Color.red(c), Color.green(c), Color.blue(c))
        fun mix(a: Int, b: Int, x: Float): Int {
            fun one(p: Int, q: Int) = (p + (q - p) * x.coerceIn(0f, 1f)).roundToInt()
            return Color.rgb(one(Color.red(a), Color.red(b)), one(Color.green(a), Color.green(b)), one(Color.blue(a), Color.blue(b)))
        }
    }
}
