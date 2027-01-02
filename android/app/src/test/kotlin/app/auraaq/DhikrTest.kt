package app.auraaq

import android.app.AlarmManager
import android.app.Application
import android.app.NotificationManager
import android.content.Context
import android.media.AudioManager
import android.os.Looper
import java.time.Duration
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
import org.robolectric.shadows.ShadowMediaPlayer

/** The soft words of remembrance through the day. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class DhikrTest {
    private val c: Context get() = RuntimeEnvironment.getApplication()
    private val audio get() = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val alarms get() = shadowOf(c.getSystemService(Context.ALARM_SERVICE) as AlarmManager)
    private val notes get() = shadowOf(c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
    private val played = mutableListOf<ShadowMediaPlayer>()
    private var over = 0

    @Before fun setUp() {
        for (p in listOf("auraaq_dhikr", "auraaq_masjid")) c.getSharedPreferences(p, 0).edit().clear().commit()
        audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
        audio.mode = AudioManager.MODE_NORMAL
        MasjidQuiet.now = System::currentTimeMillis
        ShadowMediaPlayer.setMediaInfoProvider { ShadowMediaPlayer.MediaInfo(3000, 0) }
        ShadowMediaPlayer.setCreateListener { _, s -> played.add(s) }
    }

    private fun plan(vararg at: Long, ears: Boolean = false) = Dhikr.set(c, JSONObject().put("ears", ears)
        .put("at", JSONArray(at.mapIndexed { i, m -> JSONArray(listOf(System.currentTimeMillis() + m * 60_000, i % 2)) }))
        .put("words", JSONArray(listOf("dhikr_subhanallah", "dhikr_tahlil").map { JSONObject().put("ar", "ar-$it").put("text", "text").put("sound", it) })).toString())

    private fun due() = Dhikr.due(c) { over++ }
    private fun title() = notes.allNotifications.lastOrNull()?.extras?.getCharSequence("android.title")?.toString()

    @Test fun `said softly once at its time, shown in writing, and the next one is set`() {
        plan(0, 120)
        due()
        assertEquals(1, played.size)
        assertEquals(true, played[0].leftVolume < .5f)
        assertEquals("ar-dhikr_subhanallah", title())
        assertEquals(0, over)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(10))
        assertEquals(1, over)
        due() // not again
        assertEquals(1, played.size)
        assertEquals(true, alarms.peekNextScheduledAlarm()!!.triggerAtMs > System.currentTimeMillis() + 100 * 60_000)
    }

    @Test fun `only in writing at a masjid, in a call, from a quiet phone, and without the earphones that were asked for`() {
        fun quietly(why: String) {
            plan(0)
            assertEquals(why, Dhikr.silenced(c))
            due()
            assertEquals(0, played.size)
            assertEquals("ar-dhikr_subhanallah", title())
            c.getSharedPreferences("auraaq_dhikr", 0).edit().clear().commit()
        }
        audio.ringerMode = AudioManager.RINGER_MODE_VIBRATE
        quietly("quiet")
        audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
        audio.mode = AudioManager.MODE_IN_CALL
        quietly("call")
        audio.mode = AudioManager.MODE_NORMAL
        plan(0, ears = true)
        assertEquals("ears", Dhikr.silenced(c))
        due()
        assertEquals(0, played.size)
    }

    @Test fun `one that is long past is left out, and switched off nothing is set`() {
        plan(-40, 60)
        due()
        assertEquals(0, played.size)
        assertEquals(1, over)
        Dhikr.set(c, "{}")
        assertEquals(null, alarms.peekNextScheduledAlarm())
        assertEquals("refused", Dhikr.tryIt(c))
    }
}
