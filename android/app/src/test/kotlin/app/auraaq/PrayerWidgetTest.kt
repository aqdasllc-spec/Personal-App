package app.auraaq

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.view.View
import android.view.ViewGroup
import android.widget.Chronometer
import android.widget.FrameLayout
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File
import java.util.Calendar
import java.util.Locale

/** The home-screen widget: what it says through the day, and its ticks. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w411dp-h891dp-xxhdpi")
class PrayerWidgetTest {
    private val c: Context get() = RuntimeEnvironment.getApplication()
    private val prefs get() = c.getSharedPreferences("auraaq_prayer_widget", Context.MODE_PRIVATE)
    private val clock = listOf(5 to 11, 6 to 34, 11 to 53, 14 to 52, 17 to 12, 18 to 42)

    private fun at(h: Int, m: Int, plus: Int = 0) = Calendar.getInstance().apply {
        add(Calendar.DAY_OF_MONTH, plus); set(Calendar.HOUR_OF_DAY, h); set(Calendar.MINUTE, m); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
    }.timeInMillis
    private fun key(plus: Int = 0) = Calendar.getInstance().apply { add(Calendar.DAY_OF_MONTH, plus) }.let { String.format(Locale.US, "%04d-%02d-%02d", it.get(Calendar.YEAR), it.get(Calendar.MONTH) + 1, it.get(Calendar.DAY_OF_MONTH)) }

    private fun give(scheme: String = "midnight", log: String = "{}", times: List<Long>? = null, ramadan: Boolean = false) {
        val days = JSONObject()
        for (i in 0..1) days.put(key(i), JSONObject().put("t", JSONArray(times ?: clock.map { at(it.first, it.second, i) })).put("ask", JSONArray(listOf(1, 2, 3, 4, 5))).put("ram", ramadan).put("h", "18 Jumada al-Akhirah 1448 AH"))
        val colors = JSONObject().put("bottom", 0xFF0A1530).put("gold", 0xFFF0C060).put("goldLight", 0xFFFCE6B6).put("cream", 0xFFF3F6FF).put("muted", 0xFFBECAE6)
        PrayerWidget.save(c, JSONObject().put("scheme", scheme).put("c", colors).put("days", days).put("log", JSONObject(log)).put("qaza", 12).toString())
    }

    @Before fun setUp() {
        prefs.edit().clear().commit()
        c.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).edit().clear().commit()
    }

    private fun show(now: Long, w: Int = 360, h: Int = 190, shot: String? = null): View {
        val d = c.resources.displayMetrics.density
        val v = PrayerWidget.build(c, now, w, h).apply(c, FrameLayout(c)) as ViewGroup
        fun px(n: Int) = View.MeasureSpec.makeMeasureSpec((n * d).toInt(), View.MeasureSpec.EXACTLY)
        v.measure(px(w), px(h))
        v.layout(0, 0, v.measuredWidth, v.measuredHeight)
        val out = System.getenv("WIDGET_SHOTS")
        if (shot != null && out != null) {
            val b = Bitmap.createBitmap(v.width, v.height, Bitmap.Config.ARGB_8888)
            v.draw(Canvas(b))
            File(out, "$shot.png").outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
        return v
    }
    private fun View.said(id: Int) = findViewById<TextView>(id).text.toString()

    /** Nothing is cut off: every shown text has the room it wants, inside the widget. */
    private fun fits(v: View) {
        for (id in listOf(R.id.w_title, R.id.w_left, R.id.w_next, R.id.w_state, R.id.w_date, R.id.w_qaza, R.id.w_fajr_name, R.id.w_maghrib_name, R.id.w_maghrib_time, R.id.w_isha_time)) {
            val t = v.findViewById<TextView>(id) ?: continue
            if (t.visibility != View.VISIBLE || t.layout == null) continue
            assertEquals("${t.text} is cut short", 0, (0 until t.layout.lineCount).sumOf { t.layout.getEllipsisCount(it) })
            assertEquals("${t.text} is cut in width", true, t.layout.lineCount == t.lineCount && (id != R.id.w_left || t.layout.getLineWidth(0) <= t.width) && t.layout.getLineEnd(t.lineCount - 1) == t.text.length)
            assertEquals("${t.text} is cut in height: ${t.height} of ${t.layout.height}, widget ${v.width} x ${v.height}", true, t.height >= t.layout.height)
            var bottom = t.bottom
            var p = t.parent as View
            while (p !== v) { assertEquals("${t.text} leaves its box", true, bottom <= p.height && t.top >= 0); bottom += p.top; p = p.parent as View }
            assertEquals("${t.text} leaves the widget", true, bottom <= v.height)
        }
    }

    @Test fun `in Ramadan the next one is Iftar, and at night the end of sehri`() {
        give(ramadan = true)
        assertEquals(true, show(at(16, 0)).said(R.id.w_next).contains("Iftar"))
        show(at(16, 0)).also(::fits)
        assertEquals(true, show(at(20, 0)).said(R.id.w_next).contains("Sehri ends"))
        show(at(20, 0)).also(::fits)
        give()
        assertEquals(true, show(at(16, 0)).said(R.id.w_next).contains("Maghrib"))
    }

    @Test fun `through the day`() {
        give(log = """{"${key()}":{"dhuhr":true,"fajr":false}}""")
        val noon = show(at(12, 39), shot = "noon")
        assertEquals("Dhuhr ends in", noon.said(R.id.w_title))
        assertEquals(true, noon.said(R.id.w_next).startsWith("Asr at 2:52"))
        assertEquals(true, noon.findViewById<Chronometer>(R.id.w_left).isCountDown)
        fits(noon)
        assertEquals("Fajr ends in", show(at(5, 30), shot = "fajr").said(R.id.w_title))
        assertEquals("Until Dhuhr", show(at(9, 0), shot = "morning").said(R.id.w_title))
        val night = show(at(22, 0), shot = "night")
        assertEquals("Isha ends in", night.said(R.id.w_title))
        assertEquals(true, night.said(R.id.w_next).startsWith("Fajr at 5:11"))
        assertEquals("Isha ends in", show(at(0, 30)).said(R.id.w_title))
    }

    @Test fun `every size keeps its words`() {
        give()
        for ((w, h) in listOf(320 to 150, 280 to 180, 300 to 190, 360 to 230, 360 to 184, 284 to 184, 360 to 300, 400 to 420, 340 to 90, 340 to 66, 150 to 90, 150 to 66)) for (t in listOf(12, 18)) fits(show(at(t, 43), w, h, "s$w-$h-$t"))
        assertEquals(null, show(at(12, 39), 340, 90).findViewById<View>(R.id.w_title))
    }

    @Test @Config(sdk = [34], qualifiers = "w411dp-h891dp-xxhdpi", fontScale = 1.3f) fun `with large letters`() {
        give(scheme = "emerald")
        for ((w, h) in listOf(360 to 190, 360 to 240, 360 to 300, 400 to 330, 340 to 150, 340 to 90, 160 to 100)) fits(show(at(12, 39), w, h, "big$w-$h"))
    }

    private fun masjid(name: String?, mode: Int) {
        (c.getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager).ringerMode = mode
        val p = c.getSharedPreferences("auraaq_masjid", Context.MODE_PRIVATE).edit().clear().putBoolean("enabled", true)
        if (name != null) p.putStringSet("inside", setOf("a")).putString("visits", JSONArray(listOf(JSONObject().put("name", name).put("in", 1L).put("how", "vibrate"))).toString())
        p.commit()
    }

    @Test fun `the masjid and the phone's sound`() {
        give()
        assertEquals(View.GONE, show(at(12, 39)).findViewById<View>(R.id.w_state).visibility)
        masjid("Masjid Alsalman", android.media.AudioManager.RINGER_MODE_VIBRATE)
        val v = show(at(12, 39), shot = "masjid")
        assertEquals("Masjid Alsalman · on vibrate", v.said(R.id.w_state))
        assertEquals(true, v.findViewById<TextView>(R.id.w_state).compoundDrawablesRelative[0] != null)
        for ((w, h) in listOf(360 to 190, 360 to 230, 320 to 200, 340 to 150, 340 to 90, 170 to 90)) fits(show(at(12, 39), w, h))
        assertEquals("Masjid Alsalman", show(at(12, 39), 200, 100, "masjid-small").said(R.id.w_next))
        masjid("", android.media.AudioManager.RINGER_MODE_SILENT)
        assertEquals("The masjid · silent", show(at(12, 39)).said(R.id.w_state))
        masjid(null, android.media.AudioManager.RINGER_MODE_NORMAL)
        assertEquals("Sound on", show(at(12, 39), shot = "outside").said(R.id.w_state))
        assertEquals(true, show(at(12, 39), 200, 100).said(R.id.w_next).startsWith("Asr at"))
        c.getSharedPreferences("auraaq_masjid", Context.MODE_PRIVATE).edit().clear().commit()
    }

    @Test fun `with room it has the date, the curve and ways into the app`() {
        give(log = """{"${key()}":{"dhuhr":true}}""")
        val v = show(at(15, 30), 360, 300, "tall")
        assertEquals("18 Jumada al-Akhirah", v.said(R.id.w_date))
        assertEquals("Qaza 12", v.said(R.id.w_qaza))
        for (id in listOf(R.id.w_arc, R.id.w_links)) assertEquals(View.VISIBLE, v.findViewById<View>(id).visibility)
        assertEquals("Fajr, 5:11, its time is over, not marked", v.findViewById<View>(R.id.w_fajr).contentDescription)
        assertEquals("Dhuhr, 11:53, prayed", v.findViewById<View>(R.id.w_dhuhr).contentDescription)
        assertEquals("Asr, 2:52, not marked", v.findViewById<View>(R.id.w_asr).contentDescription)
        assertEquals("a prayer still to come cannot be ticked", false, v.findViewById<View>(R.id.w_isha).hasOnClickListeners())
        assertEquals(true, v.findViewById<View>(R.id.w_asr).hasOnClickListeners())
        assertEquals(View.GONE, show(at(15, 30)).findViewById<View>(R.id.w_links).visibility)
    }

    @Test fun `nothing to show yet, or no longer`() {
        assertEquals("Open Auraaq once to set your place", show(at(12, 39), shot = "empty").said(R.id.w_next))
        give()
        assertEquals("Open Auraaq once for new times", show(at(12, 39, 5)).said(R.id.w_next))
    }

    private fun tap(p: String) = PrayerWidget().onReceive(c, Intent("app.auraaq.PRAYER_WIDGET_MARK").setData(Uri.parse("auraaq-tick:$p:${key()}")))

    @Test fun `a tap marks a prayer, another takes it back, and the app gets both once`() {
        val now = System.currentTimeMillis()
        give(times = listOf(-5, -4, -3, -2, 1, 2).map { now + it * 60_000L }) // Maghrib and Isha still to come
        tap("asr")
        assertEquals(true, show(now).findViewById<View>(R.id.w_asr).contentDescription.endsWith("prayed"))
        assertEquals(true, show(now).findViewById<View>(R.id.w_dhuhr).contentDescription.endsWith("its time is over, not marked"))
        tap("maghrib")
        tap("dhuhr")
        tap("dhuhr")
        assertEquals(listOf("prayed|check:asr:${key()}", "prayed|check:dhuhr:${key()}", "clear|check:dhuhr:${key()}"), PrayerWidget.take(c))
        assertEquals(emptyList<String>(), PrayerWidget.take(c))
        assertEquals("still ticked until the app sends its own list", true, show(now).findViewById<View>(R.id.w_asr).contentDescription.endsWith("prayed"))
    }

    @Test fun `an answer from the notification shows here too, also before the app has read it`() {
        val now = System.currentTimeMillis()
        give(times = listOf(-5, -4, -3, -2, 1, 2).map { now + it * 60_000L })
        val a = JSONArray(listOf("missed|check:asr:${key()}")).toString()
        c.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).edit().putString("flutter.auraaq_notification_answers", "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu!$a").commit()
        assertEquals(true, show(now).findViewById<View>(R.id.w_asr).contentDescription.endsWith("missed"))
    }
}
