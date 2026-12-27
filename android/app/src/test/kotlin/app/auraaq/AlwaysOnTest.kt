package app.auraaq

import android.app.Application
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.media.AudioManager
import android.os.BatteryManager
import android.os.Looper
import android.os.PowerManager
import android.view.View
import android.view.WindowManager
import java.io.File
import java.time.Duration
import java.util.Calendar
import java.util.Locale
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowSettings

/** The always-on screen: when it comes, when it goes, and what it says. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h891dp-xxhdpi")
class AlwaysOnTest {
    private val c: Context get() = RuntimeEnvironment.getApplication()
    private val app get() = shadowOf(RuntimeEnvironment.getApplication())
    private val audio get() = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val clock = listOf(5 to 11, 6 to 34, 11 to 53, 14 to 52, 17 to 12, 18 to 42)

    private fun at(h: Int, m: Int, plus: Int = 0, s: Int = 0) = Calendar.getInstance().apply {
        add(Calendar.DAY_OF_MONTH, plus); set(Calendar.HOUR_OF_DAY, h); set(Calendar.MINUTE, m); set(Calendar.SECOND, s); set(Calendar.MILLISECOND, 0)
    }.timeInMillis

    private fun give() {
        val days = JSONObject()
        for (i in 0..1) {
            val k = Calendar.getInstance().apply { add(Calendar.DAY_OF_MONTH, i) }.let { String.format(Locale.US, "%04d-%02d-%02d", it.get(Calendar.YEAR), it.get(Calendar.MONTH) + 1, it.get(Calendar.DAY_OF_MONTH)) }
            days.put(k, JSONObject().put("h", "16 Rajab 1448 AH").put("t", JSONArray(clock.map { at(it.first, it.second, i) })))
        }
        PrayerWidget.save(c, JSONObject().put("scheme", "emerald").put("at", JSONArray(listOf(51.5, -0.1))).put("days", days).toString())
    }

    private fun battery(level: Int, plugged: Boolean) = c.sendStickyBroadcast(Intent(Intent.ACTION_BATTERY_CHANGED).putExtra(BatteryManager.EXTRA_LEVEL, level).putExtra(BatteryManager.EXTRA_SCALE, 100).putExtra(BatteryManager.EXTRA_PLUGGED, if (plugged) 1 else 0))
    private fun screen(on: Boolean) = shadowOf(c.getSystemService(Context.POWER_SERVICE) as PowerManager).turnScreenOn(on)
    private fun locked(secure: Boolean, now: Boolean) = shadowOf(c.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).run { setIsDeviceSecure(secure); setKeyguardLocked(now) }
    private fun pass(ms: Long) = shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(ms))
    private fun next(): Intent? {
        var i = app.nextStartedActivity
        while (i != null && i.component?.className != AlwaysOnActivity::class.java.name) i = app.nextStartedActivity
        return i
    }

    @Before fun setUp() {
        Weather.net = { throw java.io.IOException() } // tests never ask the internet
        for (p in listOf("auraaq_always_on", "auraaq_prayer_widget", "auraaq_masjid", "auraaq_weather")) c.getSharedPreferences(p, 0).edit().clear().commit()
        ShadowSettings.setCanDrawOverlays(true)
        audio.mode = AudioManager.MODE_NORMAL
        audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
        battery(80, false)
        give()
        AlwaysOn.configure(c, on = true, charging = false, night = false, weather = false)
        screen(false)
        locked(secure = true, now = true)
        while (app.nextStartedActivity != null) Unit
    }

    @After fun end() { AlwaysOnActivity.shown?.finish() }

    private fun service() = Robolectric.buildService(AlwaysOnService::class.java).create().startCommand(0, 1).get()

    @Test fun `comes when the screen goes off, but never before the phone has locked`() {
        locked(secure = true, now = false)
        val s = service()
        s.off()
        pass(5000)
        assertEquals(null, next())
        locked(secure = true, now = true)
        pass(1100)
        assertEquals(null, next()!!.getStringExtra("what"))
        // taken up again within the moment
        s.off()
        screen(true)
        pass(3000)
        assertEquals(null, next())
        // a phone without a lock
        screen(false)
        locked(secure = false, now = false)
        s.off()
        pass(1100)
        assertEquals(true, next() != null)
    }

    @Test fun `when it stays away`() {
        fun ok(now: Long = at(12, 0)) = AlwaysOn.wanted(c, now)
        assertEquals(true, ok())
        battery(15, false); assertEquals(false, ok())
        battery(15, true); assertEquals(true, ok())
        battery(80, false)
        audio.mode = AudioManager.MODE_IN_CALL; assertEquals(false, ok())
        audio.mode = AudioManager.MODE_NORMAL
        ShadowSettings.setCanDrawOverlays(false); assertEquals(false, ok())
        ShadowSettings.setCanDrawOverlays(true)
        AlwaysOn.configure(c, on = true, charging = true, night = true, weather = false)
        assertEquals(false, ok())
        battery(80, true)
        assertEquals(listOf(true, false, false, false, true), listOf(at(22, 59), at(23, 0), at(2, 0), at(4, 40), at(4, 42)).map { ok(it) })
        AlwaysOn.configure(c, on = false, charging = false, night = false, weather = false)
        assertEquals(false, ok())
    }

    private fun open(what: String? = null) = Robolectric.buildActivity(AlwaysOnActivity::class.java, AlwaysOn.page(c, what)).setup()

    @Test fun `stays lit over the lock screen, the power button then shows the lock screen, once`() {
        val s = service()
        val a = open()
        assertEquals(a.get(), AlwaysOnActivity.shown)
        assertEquals(true, a.get().window.attributes.flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON != 0)
        assertEquals(true, a.get().window.attributes.screenBrightness in .01f..0.3f)
        s.off()
        assertEquals(true, a.get().isFinishing)
        assertEquals("unlock", next()!!.getStringExtra("what"))
        val u = open("unlock")
        assertEquals(null, AlwaysOnActivity.shown)
        assertEquals(View.INVISIBLE, u.get().findViewById<android.view.ViewGroup>(android.R.id.content).getChildAt(0).visibility)
        pass(600)
        assertEquals(true, u.get().isFinishing)
        // the lock screen goes dark again: the page comes back
        s.off()
        pass(1100)
        assertEquals(true, next() != null)
    }

    @Test fun `a finger on the sign opens the lock screen, an unlocked phone sends the page away`() {
        service()
        shadowOf(c.packageManager).setSystemFeature(android.content.pm.PackageManager.FEATURE_FINGERPRINT, true)
        shadowOf(c.getSystemService(android.hardware.fingerprint.FingerprintManager::class.java)).setDefaultFingerprints(1)
        val a = open().get()
        val v = a.findViewById<android.view.ViewGroup>(android.R.id.content).getChildAt(0) as AlwaysOnView
        assertEquals(true, v.finger)
        v.draw(android.graphics.Canvas(android.graphics.Bitmap.createBitmap(v.width, v.height, android.graphics.Bitmap.Config.ARGB_8888)))
        fun down(y: Float) = v.dispatchTouchEvent(android.view.MotionEvent.obtain(0, 0, android.view.MotionEvent.ACTION_DOWN, v.width / 2f, y, 0))
        down(v.height * .3f)
        pass(500)
        assertEquals(false, a.isFinishing)
        down(v.height * .86f)
        pass(400)
        assertEquals(true, a.isFinishing)
        // where the phone reads the finger by itself
        val b = open().get()
        c.sendBroadcast(Intent(Intent.ACTION_USER_PRESENT))
        pass(100)
        assertEquals(true, b.isFinishing)
        // no finger is known to the phone: no sign
        shadowOf(c.getSystemService(android.hardware.fingerprint.FingerprintManager::class.java)).setDefaultFingerprints(0)
        assertEquals(false, (open().get().findViewById<android.view.ViewGroup>(android.R.id.content).getChildAt(0) as AlwaysOnView).finger)
    }

    @Test fun `stands still`() {
        val v = AlwaysOnView(c)
        var was = v.nudge(0)
        for (m in 1L..20_000L) {
            val n = v.nudge(m)
            assertEquals(true, n.first in -3..3 && n.second in -3..3)
            assertEquals(true, kotlin.math.abs(n.first - was.first) + kotlin.math.abs(n.second - was.second) <= 2)
            was = n
        }
        assertEquals(1, (100L..119L).map { v.nudge(it) }.map { it.first }.distinct().size)
    }

    @Test fun `rests when it is no longer wanted, and does not light the phone for that`() {
        val s = service()
        val a = open()
        battery(10, false)
        pass(16_000)
        assertEquals(true, a.get().resting)
        assertEquals(0, a.get().window.attributes.flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        s.off()
        pass(3000)
        assertEquals(true, a.get().isFinishing)
        assertEquals(null, next())
    }

    @Test fun `stays though Android lights the screen before the page begins, gives way when the phone is unlocked`() {
        screen(true)
        val a = open()
        pass(5000)
        assertEquals(false, a.get().isFinishing)
        assertEquals("shown", AlwaysOn.state(c)["last"])
        a.get().finish()
        locked(secure = true, now = false)
        assertEquals(true, Robolectric.buildActivity(AlwaysOnActivity::class.java, AlwaysOn.page(c, null)).create().get().isFinishing)
        assertEquals("used", AlwaysOn.state(c)["last"])
        assertEquals(false, open("try").get().isFinishing)
    }

    @Test fun `says why it did not come`() {
        val s = service()
        fun last(ms: Long = 1100): Any? { s.off(); pass(ms); return AlwaysOn.state(c)["last"] }
        assertEquals("refused", last()) // sent for, and the page never began
        battery(10, false)
        assertEquals("battery", last())
        AlwaysOn.configure(c, on = true, charging = true, night = false, weather = false)
        assertEquals("unplugged", last())
        AlwaysOn.configure(c, on = true, charging = false, night = false, weather = false)
        battery(80, false)
        locked(secure = true, now = false)
        assertEquals("unlocked", last(42_000))
    }

    private fun shot(name: String, now: Long, tall: Int = 2673): AlwaysOnView {
        val v = AlwaysOnView(c)
        v.now = now
        v.finger = true
        fun px(n: Int) = View.MeasureSpec.makeMeasureSpec(n, View.MeasureSpec.EXACTLY)
        v.measure(px(1233), px(tall))
        v.layout(0, 0, 1233, tall)
        val b = Bitmap.createBitmap(1233, tall, Bitmap.Config.ARGB_8888)
        v.draw(Canvas(b))
        // no letter is cut off at an edge; by night (after Isha, before Fajr) they are black, but for a breath of moonlight
        val hour = Calendar.getInstance().apply { timeInMillis = now }.let { it.get(Calendar.HOUR_OF_DAY) * 60 + it.get(Calendar.MINUTE) }
        val night = hour < 5 * 60 + 11 || hour >= 18 * 60 + 42
        fun quiet(x: Int, y: Int) = b.getPixel(x, y).let { maxOf(android.graphics.Color.red(it), android.graphics.Color.green(it), android.graphics.Color.blue(it)) < (if (night) 0x20 else 0x9C) }
        assertEquals("nothing at the edges", true, (0 until 1233).all { quiet(it, 6) && quiet(it, tall - 7) } && (0 until tall).all { quiet(4, it) && quiet(1228, it) })
        System.getenv("WIDGET_SHOTS")?.let { File(it, "$name.png").outputStream().use { o -> b.compress(Bitmap.CompressFormat.PNG, 100, o) } }
        return v
    }

    private fun sky(now: Long, vararg codes: String, first: Double = 24.4) = codes.withIndex().joinToString(",", """{"properties":{"timeseries":[""", "]}}") { (i, x) ->
        """{"time":"${java.time.Instant.ofEpochMilli(now / 3_600_000 * 3_600_000 + i * 3_600_000L)}","data":{"instant":{"details":{"air_temperature":${first - i}}},"next_1_hours":{"summary":{"symbol_code":"$x"}}}}"""
    }

    private fun ask(now: Long, answer: (String) -> String): Int {
        var n = 0
        val done = java.util.concurrent.CountDownLatch(1)
        Weather.refresh(c, now) { n++; try { answer(it) } finally { done.countDown() } }
        if (done.await(300, java.util.concurrent.TimeUnit.MILLISECONDS)) Thread.sleep(80)
        return n
    }

    @Test fun `the weather`() {
        val now = at(12, 10)
        assertEquals(null, Weather.at(c, now))
        // no internet: again in a quarter of an hour
        assertEquals(1, ask(now) { throw java.io.IOException() })
        assertEquals(0, ask(now + 60_000) { "" })
        var url = ""
        assertEquals(1, ask(now + 16 * 60_000) { url = it; sky(now, "clearsky_day", "cloudy", "lightrain") })
        assertEquals(true, url.endsWith("?lat=51.5&lon=-0.1"))
        val w = Weather.at(c, now)!!
        assertEquals(listOf<Any?>(24, "Clear", false, true), listOf(w.degrees, w.words, w.dark, w.rain != null))
        assertEquals("Rain", Weather.at(c, now + 2 * 3_600_000)!!.words)
        assertEquals("nothing old is shown", null, Weather.at(c, now + 4 * 3_600_000))
        // once an hour is enough
        assertEquals(0, ask(now + 40 * 60_000) { "" })
        assertEquals(1, ask(now + 80 * 60_000) { "<html>" })
        assertEquals("a wrong answer changes nothing", "Clear", Weather.at(c, now)!!.words)
        assertEquals(listOf("storm", "snow", "partly", "fog", "cloud", "rain"), listOf("heavyrainandthunder", "lightsleetshowers_day", "fair_night", "fog", "cloudy", "rainshowers_night").map { Weather.kind(it) })
    }

    @Test fun `every sky, and the battery only when it is low or charging`() {
        AlwaysOn.configure(c, on = false, charging = false, night = false, weather = true)
        val now = at(15, 30, 0, 21)
        for ((i, x) in listOf("clearsky_day", "partlycloudy_day", "cloudy", "rain", "snow", "rainandthunder", "fog", "clearsky_night", "fair_night").withIndex()) {
            assertEquals(1, ask(now + i * 7_200_000L) { sky(now, x) })
            val v = shot("sky-$x", now)
            assertEquals(true, v.contentDescription.contains("24°C"))
        }
        assertEquals(false, shot("sky-low", now).contentDescription.contains("80%")) // nothing to say of it
        battery(12, false)
        val v = shot("always-short", now, 1700)
        assertEquals(true, v.contentDescription.contains("Battery 12%") && v.contentDescription.contains("16 Rajab 1448 AH"))
    }

    @Test fun `what it says`() {
        val v = shot("always-asr", at(15, 30, 0, 21))
        assertEquals(listOf("Maghrib in", "1 hr 42 min"), v.lines().take(2))
        assertEquals(true, v.lines()[2].startsWith("5:12"))
        assertEquals(listOf("01", "41", "39"), v.count(at(17, 12), v.now))
        assertEquals(listOf("01", "00", "00"), v.count(at(17, 12), at(16, 12)))
        assertEquals(listOf("00", "59", "59"), v.count(at(17, 12), at(16, 12, 0, 1)))
        battery(20, false)
        assertEquals(listOf("01", "42"), shot("always-low", at(15, 30, 0, 21)).let { it.count(at(17, 12), it.now) })
        battery(80, false)
        assertEquals(listOf("Dhuhr in", "53 min"), shot("always-morning", at(11, 0)).lines().take(2))
        assertEquals("1 min", shot("always-last", at(17, 11, 0, 30)).lines()[1])
        c.getSharedPreferences("auraaq_masjid", 0).edit().putBoolean("enabled", true).putStringSet("inside", setOf("a")).putString("visits", JSONArray(listOf(JSONObject().put("name", "Masjid Alsalman").put("in", 1L))).toString()).commit()
        audio.ringerMode = AudioManager.RINGER_MODE_VIBRATE
        AlwaysOn.configure(c, on = false, charging = false, night = false, weather = true)
        ask(at(12, 10)) { sky(at(12, 10), "partlycloudy_day", "cloudy", "cloudy", "rain") }
        assertEquals(true, shot("always-masjid", at(12, 10)).contentDescription.contains("Masjid Alsalman · on vibrate"))
        c.getSharedPreferences("auraaq_masjid", 0).edit().remove("inside").commit()
        audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
        shot("always-dawn", at(6, 30)); shot("always-dusk", at(17, 0)); shot("always-late", at(3, 10))
        assertEquals(true, !shot("always-night", at(21, 5)).contentDescription.contains("Sound on"))
        c.getSharedPreferences("auraaq_prayer_widget", 0).edit().clear().commit()
        assertEquals("Open Auraaq once for new prayer times", shot("always-empty", at(12, 0)).lines().single())
    }
}
