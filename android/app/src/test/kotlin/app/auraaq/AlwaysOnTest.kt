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
            days.put(k, JSONObject().put("t", JSONArray(clock.map { at(it.first, it.second, i) })))
        }
        PrayerWidget.save(c, JSONObject().put("scheme", "emerald").put("days", days).toString())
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
        for (p in listOf("auraaq_always_on", "auraaq_prayer_widget", "auraaq_masjid")) c.getSharedPreferences(p, 0).edit().clear().commit()
        ShadowSettings.setCanDrawOverlays(true)
        audio.mode = AudioManager.MODE_NORMAL
        audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
        battery(80, false)
        give()
        AlwaysOn.configure(c, on = true, charging = false, night = false, clock = false)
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
        AlwaysOn.configure(c, on = true, charging = true, night = true, clock = false)
        assertEquals(false, ok())
        battery(80, true)
        assertEquals(listOf(true, false, false, false, true), listOf(at(22, 59), at(23, 0), at(2, 0), at(4, 40), at(4, 42)).map { ok(it) })
        AlwaysOn.configure(c, on = false, charging = false, night = false, clock = false)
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

    @Test fun `gives way when the phone is already in use`() {
        screen(true)
        assertEquals(true, Robolectric.buildActivity(AlwaysOnActivity::class.java, AlwaysOn.page(c, null)).create().get().isFinishing)
        assertEquals(false, open("try").get().isFinishing)
    }

    private fun shot(name: String, now: Long): AlwaysOnView {
        val v = AlwaysOnView(c)
        v.now = now
        v.clock = AlwaysOn.clock(c)
        fun px(n: Int) = View.MeasureSpec.makeMeasureSpec(n, View.MeasureSpec.EXACTLY)
        v.measure(px(1233), px(2673))
        v.layout(0, 0, 1233, 2673)
        val b = Bitmap.createBitmap(1233, 2673, Bitmap.Config.ARGB_8888)
        v.draw(Canvas(b))
        assertEquals("the edges stay black", listOf(0xFF000000.toInt(), 0xFF000000.toInt()), listOf(b.getPixel(4, 1336), b.getPixel(1228, 1336)))
        System.getenv("WIDGET_SHOTS")?.let { File(it, "$name.png").outputStream().use { o -> b.compress(Bitmap.CompressFormat.PNG, 100, o) } }
        return v
    }

    @Test fun `what it says`() {
        val v = shot("always-asr", at(15, 30, 0, 21))
        assertEquals(listOf("Asr ends in", "1:41:39"), v.lines().take(2))
        assertEquals(true, v.lines()[2].startsWith("Maghrib at 5:12"))
        c.getSharedPreferences("auraaq_masjid", 0).edit().putBoolean("enabled", true).putStringSet("inside", setOf("a")).putString("visits", JSONArray(listOf(JSONObject().put("name", "Masjid Alsalman").put("in", 1L))).toString()).commit()
        audio.ringerMode = AudioManager.RINGER_MODE_VIBRATE
        AlwaysOn.configure(c, on = true, charging = false, night = false, clock = true)
        assertEquals(true, shot("always-masjid", at(12, 10)).contentDescription.endsWith("Masjid Alsalman · on vibrate"))
        c.getSharedPreferences("auraaq_masjid", 0).edit().remove("inside").commit()
        audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
        assertEquals(true, shot("always-night", at(21, 5)).contentDescription.endsWith("Sound on"))
        c.getSharedPreferences("auraaq_prayer_widget", 0).edit().clear().commit()
        assertEquals("Open Auraaq once for new prayer times", shot("always-empty", at(12, 0)).lines().single())
    }
}
