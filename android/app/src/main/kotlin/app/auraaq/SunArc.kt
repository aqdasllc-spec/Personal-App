package app.auraaq

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import org.json.JSONObject
import java.util.Calendar
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/** The card colours the app sends. */
internal class Colors(o: JSONObject?) {
    val bottom = o.color("bottom", 0xFF0A1122)
    val gold = o.color("gold", 0xFFF5B83D)
    val goldLight = o.color("goldLight", 0xFFFFD983)
    val cream = o.color("cream", 0xFFFFFFFF)
    val muted = o.color("muted", 0xFF9DAAC1)
    val soft = 0xFFD5DCEA.toInt()
    val dusk = 0xFFEE8A5A.toInt()

    /** The rings: prayed, and missed or over (Night.prayed and Night.missed in the app). */
    val prayed = 0xFF86D9B0.toInt()
    val missed = 0xFFF09C8E.toInt()

    private fun JSONObject?.color(name: String, or: Long) = (this?.optLong(name, or) ?: or).toInt()
}

/** The small sun graph of the prayer card, as lib/features/quran/prayer/day_arc.dart draws it. */
internal object SunArc {
    private const val RISE = .18f
    private const val SET = .76f
    private val LIGHT = longArrayOf(0xFF6E7C95, 0xFFE9A860, 0xFFFFD27A, 0xFFFFE08F, 0xFFFFE9A8, 0xFFFFDC86, 0xFFF7B463, 0xFFEE8A5A, 0xFF6E7C95).map { it.toInt() }.toIntArray()
    private val STOPS = floatArrayOf(.08f, RISE, .27f, .37f, .47f, .57f, .67f, SET, .9f)

    private fun fade(c: Int, a: Float) = Color.argb((a * 255).toInt().coerceIn(0, 255), Color.red(c), Color.green(c), Color.blue(c))

    /** How far across [t] is. [times]: Fajr, sunrise, Dhuhr, Asr, Maghrib, Isha. */
    internal fun across(t: Long, times: LongArray): Float {
        val start = Calendar.getInstance().apply { timeInMillis = times[2]; set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0) }.timeInMillis
        val marks = listOf(start to 0f, times[0] to .08f, times[1] to RISE, times[4] to SET, times[5] to .9f, start + 86_400_000L to 1f)
        for (i in 1 until marks.size) {
            val (a, x) = marks[i - 1]
            val (b, y) = marks[i]
            if (t <= b && b > a) return (x + (y - x) * (t - a) / (b - a)).coerceIn(0f, 1f)
        }
        return 1f
    }

    private fun height(x: Float): Float = when {
        x < RISE -> -sin(PI / 2 * (RISE - x) / RISE).toFloat()
        x > SET -> -sin(PI / 2 * (x - SET) / (1 - SET)).toFloat()
        else -> sin(PI * (x - RISE) / (SET - RISE)).toFloat()
    }

    fun draw(canvas: Canvas, w: Float, h: Float, times: LongArray, now: Long, k: Colors) {
        // as in the app; larger where there is more room
        val u = (h / 95f).coerceIn(.62f, .9f)
        val head = if (h < 60) 8f else 17 * u
        val dip = (h * .14f).coerceIn(4.5f, 16f)
        // at night the moon hangs under the line and needs its room
        val night = now < times[1] || now > times[4]
        val horizon = h - dip - (if (night) 11 else 5) * u
        // a little in from the edges, so the glow and the round ends are whole
        fun px(x: Float) = 4 + (w - 8) * x
        fun py(x: Float) = height(x).let { horizon - (if (it > 0) horizon - head else dip) * it }
        fun path(a: Float, b: Float) = Path().apply {
            moveTo(px(a), py(a))
            var x = a
            while (x < b) {
                lineTo(px(x), py(x))
                x += .006f
            }
            lineTo(px(b), py(b))
        }
        fun light(alpha: Float) = LinearGradient(px(0f), 0f, px(1f), 0f, IntArray(LIGHT.size) { fade(LIGHT[it], alpha) }, STOPS, Shader.TileMode.CLAMP)
        fun glow(x: Float, y: Float, wanted: Float, color: Int, alpha: Float) {
            // round, never cut off by the edge of a low picture
            val r = maxOf(minOf(wanted, y, h - y), 9 * u)
            canvas.drawCircle(x, y, r, Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = RadialGradient(x, y, r, fade(color, alpha), fade(color, 0f), Shader.TileMode.CLAMP) })
        }

        val here = across(now, times)
        val high = height(here)
        val ox = px(here)
        val oy = py(here)
        val hill = path(RISE, SET).apply { close() }
        fun fill(from: Float, to: Float, alpha: Float) {
            if (to <= from) return
            canvas.save()
            canvas.clipRect(px(from), 0f, px(to), horizon)
            val layer = canvas.saveLayer(0f, 0f, w, h, null)
            canvas.drawPath(hill, Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = light(alpha) })
            canvas.drawRect(0f, 0f, w, h, Paint().apply {
                xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN)
                shader = LinearGradient(0f, head, 0f, horizon, Color.BLACK, 0x1A000000, Shader.TileMode.CLAMP)
            })
            canvas.restoreToCount(layer)
            canvas.restore()
        }
        // the light so far, and faintly what is still to come
        val split = here.coerceIn(RISE, SET)
        fill(RISE, split, if (high >= 0) .62f else .24f)
        fill(split, SET, .12f)

        val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND; strokeWidth = 1f; color = fade(k.muted, .28f) }
        canvas.drawLine(px(0f), horizon, px(1f), horizon, line)
        canvas.drawPath(path(0f, 1f), line.apply { strokeWidth = 3 * u; color = Color.WHITE; shader = light(1f) })

        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        for (i in 0..5) {
            val x = across(times[i], times)
            val c = when (i) { 0, 5 -> k.muted; 1, 2 -> k.goldLight; 3 -> 0xFFF7B463.toInt(); else -> k.dusk }
            if (i in 1..4) glow(px(x), py(x), 11 * u, c, .4f)
            canvas.drawCircle(px(x), py(x), 4.4f * u, p.apply { color = c })
        }
        if (high >= 0) {
            glow(ox, oy, (24 + 12 * high) * u, 0xFFFFE7A0.toInt(), .55f + .35f * high)
            val r = 9.5f * u
            canvas.drawCircle(ox, oy, r, Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = RadialGradient(ox, oy, r, 0xFFFFF6D0.toInt(), 0xFFFFCB52.toInt(), Shader.TileMode.CLAMP) })
        } else {
            glow(ox, oy, 22 * u, 0xFF8FA6FF.toInt(), .45f)
            canvas.drawCircle(ox, oy, 11 * u, p.apply { color = k.bottom })
            moon(canvas, ox, oy, 9.5f * u, .53f, .42f, .84f, 0xFFFFF1CF.toInt())
        }
    }

    private fun moon(canvas: Canvas, x: Float, y: Float, r: Float, dx: Float, dy: Float, bite: Float, color: Int) {
        val m = Path().apply { addCircle(x, y, r, Path.Direction.CW) }
        m.op(Path().apply { addCircle(x + r * dx, y - r * dy, r * bite, Path.Direction.CW) }, Path.Op.DIFFERENCE)
        canvas.drawPath(m, Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color })
    }

    /**
     * The circle of prayer [i] (0 Fajr .. 4 Isha), 40 wide and its light 5 more on every side, as PrayerDot in lib/features/quran/prayer/night.dart: green
     * = prayed; red = missed, or [over] and not ticked; gold with how much has gone ([spent]) = now ([lit]
     * without it: the next); grey = still to come.
     */
    fun circle(canvas: Canvas, i: Int, mark: Boolean?, over: Boolean, lit: Boolean, spent: Float?, k: Colors) {
        val said = if (mark == true) k.prayed else if (mark == false || over) k.missed else null
        val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND; strokeWidth = if (lit && said == null) 2.8f else if (said != null) 1.9f else 1.7f }
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        canvas.drawCircle(20f, 20f, 18.4f, p.apply { color = fade(0xFF14213A.toInt(), if (lit) .35f else 1f) })
        // a soft light in the ring's colour, strongest at the ring and gone a little way outside it
        (said ?: if (lit) k.gold else null)?.let {
            canvas.drawCircle(20f, 20f, 25f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = RadialGradient(20f, 20f, 25f, intArrayOf(fade(it, .04f), fade(it, .12f), fade(it, if (said == null) .42f else .34f), fade(it, 0f)), floatArrayOf(0f, .45f, .735f, 1f), Shader.TileMode.CLAMP)
            })
        }
        canvas.drawCircle(20f, 20f, 18.4f, ring.apply { color = said?.let { fade(it, .62f) } ?: if (lit) fade(k.gold, .3f) else 0xFF465672.toInt() })
        if (lit && said == null && spent != null) canvas.drawArc(RectF(1.6f, 1.6f, 38.4f, 38.4f), -90f, 360 * spent.coerceIn(0f, 1f), false, ring.apply { color = k.gold })
        val color = when (i) { 1, 2 -> k.gold; 3 -> k.dusk; else -> k.soft }
        val ray = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND; strokeWidth = 1.8f; this.color = color }
        fun rays(x: Float, y: Float, from: Float, to: Float, n: Int, a: Double, b: Double) {
            for (j in 0 until n) {
                val t = a + (b - a) * j / (n - 1)
                val dx = cos(t).toFloat()
                val dy = sin(t).toFloat()
                canvas.drawLine(x + dx * from, y + dy * from, x + dx * to, y + dy * to, ray)
            }
        }
        p.color = color
        when (i) {
            1 -> { canvas.drawCircle(20f, 20f, 5f, p); rays(20f, 20f, 8f, 10.5f, 9, 0.0, 2 * PI) }
            4 -> {
                moon(canvas, 18.5f, 21.5f, 8f, .5f, .38f, .86f, k.soft)
                canvas.drawCircle(26.5f, 15f, 1.4f, p)
                canvas.drawCircle(28.5f, 20.5f, 1f, p)
            }
            else -> { // half a sun on the horizon; at Fajr and Maghrib with the moon
                canvas.drawArc(RectF(14.5f, 19.5f, 25.5f, 30.5f), 180f, 180f, true, p)
                canvas.drawLine(10f, 28f, 30f, 28f, ray)
                if (i == 2) rays(20f, 25f, 8f, 10.5f, 5, PI * 1.08, PI * 1.92)
                else {
                    rays(20f, 25f, 8f, 10f, 2, PI * 1.12, PI * 1.88)
                    moon(canvas, 20f, 13f, 4f, .5f, .38f, .86f, k.soft)
                }
            }
        }
    }
}
