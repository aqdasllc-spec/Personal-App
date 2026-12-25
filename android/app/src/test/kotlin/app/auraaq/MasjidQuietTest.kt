package app.auraaq

import android.Manifest
import android.app.Application
import android.content.Context
import android.location.Location
import android.media.AudioManager
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** When the phone goes quiet and when it gets its sound back. Masjid "a" is at 31.52, 74.36; "b" 1.1 km north. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class MasjidQuietTest {
    private val c: Context get() = RuntimeEnvironment.getApplication()
    private val audio get() = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val prefs get() = c.getSharedPreferences("auraaq_masjid", Context.MODE_PRIVATE)
    private fun visits() = JSONArray(MasjidQuiet.state(c)["visits"] as String)

    private fun call(name: String, vararg args: Any?) {
        MasjidQuiet::class.java.declaredMethods.first { it.name == name && it.parameterCount == args.size + 1 }.apply { isAccessible = true }.invoke(MasjidQuiet, c, *args)
    }
    private fun at(lat: Double, acc: Float = 15f) = Location("test").apply { latitude = lat; longitude = 74.36; accuracy = acc; time = System.currentTimeMillis() }
    private fun look(lat: Double, acc: Float = 15f) = call("look", at(lat, acc), false, false, false)

    @Before fun setUp() {
        shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_BACKGROUND_LOCATION)
        val list = JSONArray(listOf(JSONObject("""{"id":"a","name":"A","lat":31.52,"lng":74.36}"""), JSONObject("""{"id":"b","name":"B","lat":31.53,"lng":74.36}""")))
        prefs.edit().clear().putBoolean("enabled", true).putInt("radius", 100).putString("list", list.toString()).commit()
        audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
        MasjidQuiet::class.java.getDeclaredField("fixed").apply { isAccessible = true }.setLong(MasjidQuiet, -90_000L)
        MasjidQuiet::class.java.getDeclaredField("outs").apply { isAccessible = true }.setInt(MasjidQuiet, 0)
    }

    private val notes get() = shadowOf(c.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager)
    private fun title(n: android.app.Notification?) = n?.extras?.getString("android.title")
    private val visitNote get() = notes.getNotification(0x3a51e)
    private val leftNote get() = notes.getNotification(0x3a51d)

    @Test fun `one message on arriving and one on leaving`() {
        look(31.5202)
        assertEquals("You are at A", title(visitNote))
        assertEquals("masjid_visit", visitNote.channelId)
        look(31.5202)
        look(31.525)
        assertEquals(null, visitNote)
        assertEquals("You have left A", title(leftNote))
        assertEquals("masjid_visit", leftNote.channelId)
    }

    @Test fun `out for a moment is the same visit, without another loud message`() {
        look(31.5202)
        look(31.525)
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals("masjid_watch", visitNote.channelId)
        assertEquals(null, leftNote)
        assertEquals(1, visits().length())
        look(31.525)
        assertEquals("masjid_watch", leftNote.channelId)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `sound on now also holds after a moment outside`() {
        look(31.5202)
        MasjidQuiet.undo(c)
        look(31.525)
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `while the phone watches closely, a single look elsewhere does not end the visit`() {
        window(-10, 50)
        look(31.5202)
        MasjidQuiet.fix(c, at(31.5202))
        look(31.5225)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals(null, leftNote)
    }

    @Test fun `Friday is announced once`() {
        val now = System.currentTimeMillis()
        prefs.edit().putString("windows", "[[${now - 60_000},${now + 3 * 3600_000},1]]").commit()
        val first = MasjidQuiet.watchNote(c)
        assertEquals("Jumu'ah Mubarak", title(first))
        assertEquals("masjid_visit", first.channelId)
        assertEquals("masjid_watch", MasjidQuiet.watchNote(c).channelId)
    }

    private fun window(from: Long, to: Long) = System.currentTimeMillis().let { prefs.edit().putString("windows", "[[${it + from * 60_000},${it + to * 60_000}]]").commit() }

    @Test fun `between prayers a masjid is passed over, and the leaving still counts`() {
        window(30, 90)
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        window(-10, 50)
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        window(30, 90) // the hour is over during the visit
        look(31.525)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `the nearer a masjid the more often it looks, slower inside, and not at all between prayers`() {
        window(-10, 50)
        prefs.edit().putString("at", "31.52,74.36").commit()
        MasjidQuiet.fix(c, at(31.50))
        assertEquals(60_000L, MasjidQuiet.pace(c))
        MasjidQuiet.fix(c, at(31.515)) // 555 m
        assertEquals(20_000L, MasjidQuiet.pace(c))
        MasjidQuiet.fix(c, at(31.518)) // 222 m
        assertEquals(5000L, MasjidQuiet.pace(c))
        look(31.5202)
        assertEquals(15_000L, MasjidQuiet.pace(c))
        MasjidQuiet.fix(c, at(31.5225)) // gone? look closely
        assertEquals(5000L, MasjidQuiet.pace(c))
        repeat(3) { MasjidQuiet.fix(c, at(31.5225)) }
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        window(30, 90)
        assertEquals(null, MasjidQuiet.pace(c))
        prefs.edit().putStringSet("inside", setOf("a")).commit()
        assertEquals(30_000L, MasjidQuiet.pace(c))
    }

    @Test fun `a minute inside the circle makes it quiet, passing by does not, one stray reading does not end it`() {
        window(-10, 50)
        prefs.edit().putString("at", "31.52,74.36").commit()
        fun entered(secondsAgo: Int) = prefs.edit().putString("entered", JSONObject().put("a", System.currentTimeMillis() - secondsAgo * 1000L).toString()).commit()
        MasjidQuiet.fix(c, at(31.5202))
        MasjidQuiet.fix(c, at(31.5225))
        assertEquals("{}", prefs.getString("entered", ""))
        entered(30)
        MasjidQuiet.fix(c, at(31.5202))
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        entered(61)
        MasjidQuiet.fix(c, at(31.5202))
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        MasjidQuiet.fix(c, at(31.5225))
        MasjidQuiet.fix(c, at(31.5202))
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        repeat(4) { MasjidQuiet.fix(c, at(31.5225)) }
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `I am at one now counts at any time`() {
        window(30, 90)
        call("look", at(31.5202), false, true, false)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
    }

    @Test fun `a look every few minutes waits a minute before the phone goes quiet`() {
        window(-10, 50)
        call("look", at(31.5202), true, false, false)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals(true, JSONObject(prefs.getString("entered", "{}")!!).has("a"))
    }

    @Test fun `quiet on arriving, sound on leaving`() {
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        look(31.525)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals("vibrate", visits().getJSONObject(0).getString("how"))
        assertEquals(true, visits().getJSONObject(0).has("out"))
    }

    @Test fun `a vague place or one outside the circle changes nothing`() {
        look(31.5202, 400f)
        look(31.5215)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals(0, visits().length())
    }

    @Test fun `a leaving that was missed does not block the next masjid, nor the same one later`() {
        prefs.edit().putStringSet("inside", setOf("a")).putString("visits", """[{"name":"A","in":${System.currentTimeMillis() - 5 * 3600_000L},"how":"vibrate"}]""").commit()
        call("arrive", listOf("b"), null)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        look(31.525)
        prefs.edit().putStringSet("inside", setOf("a")).commit() // left over, with no visit going on
        call("arrive", listOf("a"), null)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals(3, visits().length())
    }

    @Test fun `removing a masjid while inside gives the sound back`() {
        look(31.5202)
        MasjidQuiet.remove(c, "a")
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals(emptySet<String>(), prefs.getStringSet("inside", null))
    }

    @Test fun `Sound on now holds for the visit, not for the next one`() {
        look(31.5202)
        MasjidQuiet.undo(c)
        look(31.5202)
        call("arrive", listOf("b"), null) // an overlapping circle
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        look(31.56)
        look(31.53)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
    }

    @Test fun `a phone that was already quiet is left alone`() {
        audio.ringerMode = AudioManager.RINGER_MODE_SILENT
        look(31.5202)
        look(31.56)
        assertEquals(AudioManager.RINGER_MODE_SILENT, audio.ringerMode)
        assertEquals("already", visits().getJSONObject(0).getString("how"))
    }

    @Test fun `switched off, or that masjid switched off, nothing happens`() {
        MasjidQuiet.setOff(c, "a", true)
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        prefs.edit().putBoolean("enabled", false).commit()
        look(31.53)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }
}
