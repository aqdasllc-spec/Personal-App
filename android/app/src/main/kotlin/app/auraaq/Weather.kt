package app.auraaq

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant
import java.util.Locale
import kotlin.concurrent.thread
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin
import org.json.JSONArray
import org.json.JSONObject

/**
 * The weather for the always-on screen, from MET Norway (free for any app, CC BY 4.0). It is told the place only to one
 * decimal, about 10 km. The next day's hours are kept, so the page also has them without internet.
 */
internal object Weather {
    private const val HOUR = 3_600_000L
    private const val RETRY = 15 * 60_000L

    /** [rain]: when rain is expected within twelve hours, if it is dry now. */
    class Now(val degrees: Int, val kind: String, val dark: Boolean, val rain: Long?) {
        val words get() = when (kind) {
            "clear" -> "Clear"
            "partly" -> "Partly cloudy"
            "cloud" -> "Cloudy"
            "rain" -> "Rain"
            "snow" -> "Snow"
            "storm" -> "Thunderstorm"
            else -> "Fog"
        }
    }

    private fun prefs(c: Context) = c.getSharedPreferences("auraaq_weather", Context.MODE_PRIVATE)
    private fun place(c: Context) = PrayerWidget.place(c)?.let { String.format(Locale.US, "lat=%.1f&lon=%.1f", it.first, it.second) }

    internal fun kind(code: String) = code.substringBefore('_').let {
        when {
            "thunder" in it -> "storm"
            "snow" in it || "sleet" in it -> "snow"
            "rain" in it -> "rain"
            it == "clearsky" -> "clear"
            it == "fair" || it == "partlycloudy" -> "partly"
            it == "fog" -> "fog"
            else -> "cloud"
        }
    }

    /** The hour of [now] from what is kept; null if that is of another place or too old. */
    fun at(c: Context, now: Long): Now? = try {
        val p = prefs(c)
        if (p.getString("place", null) != place(c)) null else {
            val all = JSONArray(p.getString("hours", "[]")).let { a -> List(a.length()) { a.getJSONArray(it) } }
            val i = all.indexOfLast { it.getLong(0) <= now }
            if (i < 0 || now - all[i].getLong(0) >= HOUR) null else {
                val kind = kind(all[i].getString(2))
                fun wet(k: String) = k == "rain" || k == "storm"
                Now(all[i].getDouble(1).roundToInt(), kind, all[i].getString(2).endsWith("_night"),
                    if (wet(kind)) null else all.drop(i + 1).firstOrNull { wet(kind(it.getString(2))) && it.getLong(0) - now < 12 * HOUR }?.getLong(0))
            }
        }
    } catch (e: Exception) {
        null
    }

    /** From MET Norway's answer: [time, degrees, what] for each of the next hours. */
    internal fun read(json: String): JSONArray {
        val out = JSONArray()
        val a = JSONObject(json).getJSONObject("properties").getJSONArray("timeseries")
        for (i in 0 until minOf(a.length(), 30)) {
            val data = a.getJSONObject(i).getJSONObject("data")
            val code = data.optJSONObject("next_1_hours")?.optJSONObject("summary")?.optString("symbol_code") ?: continue
            out.put(JSONArray().put(Instant.parse(a.getJSONObject(i).getString("time")).toEpochMilli()).put(data.getJSONObject("instant").getJSONObject("details").getDouble("air_temperature")).put(code))
        }
        return out
    }

    internal var net: (String) -> String = ::fetch
    @Volatile private var busy = false

    /** Asks at most once an hour; after a failure again in a quarter of an hour. */
    fun refresh(c: Context, now: Long = System.currentTimeMillis(), get: (String) -> String = net) {
        if (busy || !due(c, now)) return
        val where = place(c) ?: return
        busy = true
        prefs(c).edit().putLong("asked", now).apply()
        thread {
            try {
                val hours = read(get("https://api.met.no/weatherapi/locationforecast/2.0/compact?$where"))
                if (hours.length() > 0) prefs(c).edit().putString("hours", hours.toString()).putString("place", where).putLong("got", now).apply()
            } catch (e: Exception) { // no internet: the hours already kept
            } finally {
                busy = false
            }
        }
    }

    internal fun due(c: Context, now: Long): Boolean {
        val p = prefs(c)
        val got = now - p.getLong("got", 0)
        if (now - p.getLong("asked", 0) in 0 until RETRY) return false
        return got !in 0 until HOUR || p.getString("place", null) != place(c)
    }

    private fun fetch(url: String): String {
        val http = URL(url).openConnection() as HttpURLConnection
        try {
            http.connectTimeout = 7000
            http.readTimeout = 10000
            http.setRequestProperty("User-Agent", "Auraaq (Android app)")
            if (http.responseCode !in 200..203) throw IllegalStateException("${http.responseCode}")
            return http.inputStream.bufferedReader().use { it.readText() }
        } finally {
            http.disconnect()
        }
    }

    // ---- the picture, in a square of 24 ----
    private val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeCap = Paint.Cap.ROUND; strokeWidth = 1.7f }

    fun draw(canvas: Canvas, w: Now, gold: Int, cream: Int) {
        val o = Path()
        fun sun(x: Float, y: Float, r: Float) {
            ink.color = gold
            ink.style = Paint.Style.FILL
            canvas.drawCircle(x, y, r, ink)
            ink.style = Paint.Style.STROKE
            for (i in 0 until 8) {
                val a = i * Math.PI / 4
                fun p(d: Float) = floatArrayOf(x + (cos(a) * d).toFloat(), y + (sin(a) * d).toFloat())
                val (x1, y1) = p(r + 2.4f)
                val (x2, y2) = p(r + 4.4f)
                canvas.drawLine(x1, y1, x2, y2, ink)
            }
        }
        fun moon(x: Float, y: Float, r: Float) {
            ink.color = cream
            ink.style = Paint.Style.FILL
            o.reset()
            o.addCircle(x, y, r, Path.Direction.CW)
            o.op(Path().apply { addCircle(x + r * .5f, y - r * .35f, r * .85f, Path.Direction.CW) }, Path.Op.DIFFERENCE)
            canvas.drawPath(o, ink)
        }
        fun light(x: Float, y: Float, r: Float) = if (w.dark) moon(x, y, r * 1.45f) else sun(x, y, r)
        fun cloud(dy: Float) {
            o.reset()
            o.addCircle(7.4f, 14.4f + dy, 4.3f, Path.Direction.CW)
            o.op(Path().apply { addCircle(12.6f, 11.4f + dy, 5.4f, Path.Direction.CW) }, Path.Op.UNION)
            o.op(Path().apply { addCircle(17.8f, 14.9f + dy, 3.8f, Path.Direction.CW) }, Path.Op.UNION)
            o.op(Path().apply { addRect(RectF(7.4f, 13f + dy, 17.8f, 18.7f + dy), Path.Direction.CW) }, Path.Op.UNION)
            ink.color = 0xFF000000.toInt() // a dark edge between the sun and the cloud
            ink.style = Paint.Style.FILL_AND_STROKE
            canvas.drawPath(o, ink)
            ink.color = cream
            ink.style = Paint.Style.FILL
            canvas.drawPath(o, ink)
        }
        fun lines(vararg x: Float) {
            ink.color = gold
            ink.style = Paint.Style.STROKE
            for (a in x) canvas.drawLine(a, 18.2f, a - 1.4f, 21.8f, ink)
        }
        when (w.kind) {
            "clear" -> light(12f, 12f, 5f)
            "partly" -> { if (w.dark) moon(16.8f, 7.4f, 6.4f) else sun(16f, 8.5f, 3.6f); cloud(1.5f) }
            "cloud" -> cloud(-1f)
            "rain" -> { cloud(-3.5f); lines(8.5f, 13f, 17.5f) }
            "snow" -> { cloud(-3.5f); ink.color = gold; for (x in listOf(7.5f, 12.5f, 17.5f)) canvas.drawCircle(x, 20f, 1.3f, ink) }
            "storm" -> {
                cloud(-3.5f)
                ink.color = gold
                ink.style = Paint.Style.FILL
                o.reset()
                o.moveTo(13.5f, 14f); o.lineTo(9.5f, 19.4f); o.lineTo(12.2f, 19.4f); o.lineTo(11f, 23.6f); o.lineTo(15.6f, 17.6f); o.lineTo(12.8f, 17.6f); o.close()
                canvas.drawPath(o, ink)
            }
            else -> {
                ink.color = cream
                ink.style = Paint.Style.STROKE
                for ((i, y) in listOf(7f, 11f, 15f, 19f).withIndex()) canvas.drawLine(if (i % 2 == 0) 4f else 6f, y, if (i % 2 == 0) 18f else 20f, y, ink)
            }
        }
    }
}
