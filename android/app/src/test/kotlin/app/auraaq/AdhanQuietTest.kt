package app.auraaq

import android.Manifest
import android.app.AlarmManager
import android.app.Application
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import com.gdelataillade.alarm.alarm.AlarmReceiver
import com.gdelataillade.alarm.models.AlarmSettings
import com.gdelataillade.alarm.models.NotificationSettings
import com.gdelataillade.alarm.models.VolumeSettings
import com.gdelataillade.alarm.services.AlarmScheduler
import com.gdelataillade.alarm.services.AlarmStorage
import java.util.Date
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

/** The adhan in a meeting, on a journey, during a call, on a quiet phone; and that nothing else ever costs one. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class AdhanQuietTest {
    private val c: Context get() = RuntimeEnvironment.getApplication()
    private val audio get() = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val nm get() = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private val am get() = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
    private val note get() = shadowOf(nm).getNotification(AdhanQuiet.NOTE)
    private val text get() = note?.extras?.getString("android.text")
    private val base = System.currentTimeMillis() + 3_600_000L
    private var clock = base

    private fun armed(id: Int) = PendingIntent.getBroadcast(c, id, Intent(c, AlarmReceiver::class.java), PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)
        ?.let { p -> shadowOf(am).scheduledAlarms.any { it.operation == p } } ?: false
    private fun looks() = shadowOf(am).scheduledAlarms.filter { it.operation != null && shadowOf(it.operation).savedIntent.action == AdhanQuiet.DUE }.map { it.triggerAtTime }

    /** Asr (11) at [base], its iqamah (12) a quarter of an hour later, Fajr (13) after ten hours. */
    @Before fun setUp() {
        c.getSharedPreferences("auraaq_adhan_quiet", 0).edit().clear().commit()
        c.getSharedPreferences("auraaq_masjid", 0).edit().clear().commit()
        nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALL)
        audio.mode = AudioManager.MODE_NORMAL
        audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
        clock = base - 60_000
        AdhanQuiet.now = { clock }
        val s = AlarmStorage(c)
        s.getSavedAlarms().forEach { s.unsaveAlarm(it.id) }
        for ((id, at) in listOf(11 to base, 12 to base + 900_000, 13 to base + 36_000_000)) {
            val a = AlarmSettings(id, Date(at), null, VolumeSettings(null, null, emptyList(), false), NotificationSettings("Salat $id", ""), false, true, false, true)
            s.saveAlarm(a)
            AlarmScheduler.schedule(c, a)
        }
        AdhanQuiet.plan(c, "[[13,${base + 36_000_000},true],[11,$base,false],[12,${base + 900_000},false]]")
    }

    @After fun end() { AdhanQuiet.now = System::currentTimeMillis }

    private fun set(until: Long = 0, follow: Boolean = true, calendar: Boolean = false, fajr: Boolean = true) = AdhanQuiet.configure(c, until, follow, calendar, fajr)
    private fun look(at: Long = base) { clock = at - 10_000; AdhanQuiet.due(c) }

    @Test fun `an ordinary day, every adhan sounds`() {
        assertEquals(listOf(true, true, true), listOf(11, 12, 13).map { armed(it) })
        assertEquals(listOf(base - 10_000), looks())
        look()
        assertEquals(null, note)
        assertEquals(true, armed(11))
        assertEquals("then the next one", listOf(base + 890_000), looks())
        look(base + 900_000)
        assertEquals(listOf(base + 35_990_000), looks())
        look(base + 36_000_000)
        assertEquals(true, armed(13))
        assertEquals(emptyList<Long>(), looks())
    }

    @Test fun `a meeting of an hour`() {
        set(until = base + 300_000)
        look()
        assertEquals("Salat 11", note.extras.getString("android.title"))
        assertEquals("You asked for a quiet adhan, so the adhan only vibrates.", text)
        assertEquals(null, nm.getNotificationChannel(AdhanQuiet.CHANNEL).sound)
        assertEquals(true, nm.getNotificationChannel(AdhanQuiet.CHANNEL).shouldVibrate())
        assertEquals(false, armed(11))
        assertEquals("not rung late when the app is opened", listOf(12, 13), AlarmStorage(c).getSavedAlarms().map { it.id }.sorted())
        // the meeting is over
        look(base + 900_000)
        assertEquals(true, armed(12))
    }

    @Test fun `on a journey, and the button that ends it`() {
        set(until = AdhanQuiet.ALWAYS)
        look()
        look(base + 900_000)
        assertEquals(listOf(false, false), listOf(armed(11), armed(12)))
        assertEquals("Adhan with sound again", note.actions.single().title)
        look(base + 36_000_000)
        assertEquals("Fajr sounds all the same", true, armed(13))
        set(until = AdhanQuiet.ALWAYS, fajr = false)
        assertEquals("You asked for a quiet adhan", AdhanQuiet.why(c, true))
        AdhanQuietReceiver().onReceive(c, Intent(AdhanQuiet.SOUND))
        assertEquals(0L, AdhanQuiet.until(c))
        assertEquals(null, note)
    }

    @Test fun `a quiet phone, but not at Fajr`() {
        audio.ringerMode = AudioManager.RINGER_MODE_VIBRATE
        assertEquals("Your phone is quiet", AdhanQuiet.why(c, false))
        assertEquals(null, AdhanQuiet.why(c, true))
        look()
        assertEquals(false, armed(11))
        assertEquals("nothing to turn off", null, note.actions)
        set(follow = false)
        assertEquals(null, AdhanQuiet.why(c, false))
        set()
        audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
        nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_PRIORITY)
        assertEquals("Your phone is quiet", AdhanQuiet.why(c, false))
    }

    @Test fun `a call, also at Fajr`() {
        audio.mode = AudioManager.MODE_IN_COMMUNICATION
        assertEquals("You are on a call or in an online meeting", AdhanQuiet.why(c, true))
    }

    class Calendar : android.content.ContentProvider() {
        override fun onCreate() = true
        override fun query(u: android.net.Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?): android.database.Cursor {
            asked = "$u $s"
            return android.database.MatrixCursor(p).apply { repeat(events) { addRow(arrayOf(1L)) } }
        }
        override fun getType(u: android.net.Uri): String? = null
        override fun insert(u: android.net.Uri, v: android.content.ContentValues?): android.net.Uri? = null
        override fun delete(u: android.net.Uri, s: String?, a: Array<String>?) = 0
        override fun update(u: android.net.Uri, v: android.content.ContentValues?, s: String?, a: Array<String>?) = 0
        companion object { var events = 1; var asked = "" }
    }

    @Test fun `the calendar, only when allowed`() {
        Robolectric.setupContentProvider(Calendar::class.java, "com.android.calendar")
        set(calendar = true)
        assertEquals(null, AdhanQuiet.why(c, false))
        shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Manifest.permission.READ_CALENDAR)
        assertEquals("Your calendar has something now", AdhanQuiet.why(c, false))
        assertEquals(true, Calendar.asked.startsWith("content://com.android.calendar/instances/when/$clock/${clock + 60_000} allDay=0"))
        Calendar.events = 0
        assertEquals(null, AdhanQuiet.why(c, false))
    }

    @Test fun `a look that comes late leaves the adhan alone, and so does a masjid`() {
        set(until = AdhanQuiet.ALWAYS)
        clock = base + 1000
        AdhanQuiet.due(c)
        assertEquals(null, note)
        assertEquals(listOf(base + 890_000), looks())
        c.getSharedPreferences("auraaq_masjid", 0).edit().putStringSet("inside", setOf("a")).commit()
        look(base + 900_000)
        assertEquals(null, note)
    }
}
