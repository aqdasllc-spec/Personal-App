package app.auraaq

import android.content.Context
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant
import java.util.Locale
import kotlin.concurrent.thread
import kotlin.math.roundToInt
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
}
