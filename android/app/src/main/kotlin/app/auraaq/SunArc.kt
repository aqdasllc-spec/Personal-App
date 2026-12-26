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
import org.json.JSONObject
import java.util.Calendar
import kotlin.math.PI
import kotlin.math.sin

/** The card colours the app sends. */
internal class Colors(o: JSONObject?) {
    val bottom = o.color("bottom", 0xFF062519)
    val gold = o.color("gold", 0xFFE0B54A)
    val goldLight = o.color("goldLight", 0xFFF6E7A6)
    val cream = o.color("cream", 0xFFF8F1DC)
    val muted = o.color("muted", 0xFFC9D8CC)

    private fun JSONObject?.color(name: String, or: Long) = (this?.optLong(name, or) ?: or).toInt()
}

/** The small sun graph of the prayer card, as lib/features/quran/prayer/day_arc.dart draws it. */
internal object SunArc {
    private const val RISE = .18f
    private const val SET = .76f
    private val LIGHT = intArrayOf(0xFFB9793A.toInt(), 0xFFD99A4A.toInt(), 0xFFF0C06A.toInt(), 0xFFFFD983.toInt(), 0xFFFFEBA6.toInt(), 0xFFFFD983.toInt(), 0xFFF0C06A.toInt(), 0xFFD99A4A.toInt(), 0xFFB9793A.toInt())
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
        val head = 18f
        val horizon = h - 16
        // a little in from the edges, so the round ends and dots are whole
        fun px(x: Float) = 4 + (w - 8) * x
        fun py(x: Float) = height(x).let { horizon - (if (it > 0) horizon - head else 7f) * it }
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
        val split = here.coerceIn(RISE, SET)
        fill(RISE, split, .8f)
        fill(split, SET, .16f)

        val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND; strokeWidth = 1f; color = fade(k.muted, .2f) }
        canvas.drawLine(px(0f), horizon, px(1f), horizon, line)
        canvas.drawPath(path(0f, 1f), line.apply { strokeWidth = 1.6f; color = fade(k.muted, .4f) })
        canvas.drawPath(path(RISE, SET), line.apply { strokeWidth = 2f; color = Color.WHITE; shader = light(1f) })

        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        if (high >= 0) {
            val r = 13 + 5 * high
            canvas.drawCircle(ox, oy, r, Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = RadialGradient(ox, oy, r, fade(0xFFFFF3C4.toInt(), .55f + .35f * high), 0x00FFD27A, Shader.TileMode.CLAMP) })
        }
        for (i in intArrayOf(0, 2, 3, 4, 5)) {
            val x = across(times[i], times)
            canvas.drawCircle(px(x), py(x), 3f, p.apply { color = k.bottom })
            canvas.drawCircle(px(x), py(x), 1.8f, p.apply { color = k.cream })
        }
        if (high >= 0) {
            canvas.drawCircle(ox, oy, 6f, Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = RadialGradient(ox, oy, 6f, 0xFFFFFDF2.toInt(), 0xFFFFD45E.toInt(), Shader.TileMode.CLAMP) })
        } else {
            canvas.drawCircle(ox, oy, 6.6f, p.apply { color = k.bottom })
            val moon = Path().apply { addCircle(ox, oy, 5.5f, Path.Direction.CW) }
            moon.op(Path().apply { addCircle(ox + 2.75f, oy - 2.2f, 4.7f, Path.Direction.CW) }, Path.Op.DIFFERENCE)
            canvas.drawPath(moon, p.apply { color = k.cream })
        }
    }

    /** The circle to tick, 28 wide: prayed, missed or not marked. */
    fun circle(canvas: Canvas, mark: Boolean?, begun: Boolean, on: Boolean, k: Colors) {
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = if (mark == true) k.gold else if (mark == false) k.muted else k.bottom }
        canvas.drawCircle(14f, 14f, 14f, fill)
        val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
        if (mark == null) {
            ink.strokeWidth = if (on) 2.4f else 1.6f
            ink.color = if (on) k.gold else fade(k.muted, if (begun) .9f else .4f)
            canvas.drawCircle(14f, 14f, 14 - ink.strokeWidth / 2, ink)
            return
        }
        ink.strokeWidth = 2.2f
        ink.strokeCap = Paint.Cap.ROUND
        ink.strokeJoin = Paint.Join.ROUND
        ink.color = k.bottom
        canvas.drawPath(Path().apply {
            if (mark) {
                moveTo(8.4f, 14.4f); lineTo(12.2f, 18.2f); lineTo(19.8f, 10.2f)
            } else {
                moveTo(9.8f, 9.8f); lineTo(18.2f, 18.2f); moveTo(18.2f, 9.8f); lineTo(9.8f, 18.2f)
            }
        }, ink)
    }
}
