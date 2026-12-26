package app.auraaq

import android.app.Application
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Looper
import java.io.File
import java.time.Duration
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowMediaPlayer
import org.robolectric.shadows.util.DataSource

/** The last "Did you pray?" and what is recited when nobody answers. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class PrayerVoiceTest {
    private val c: Context get() = RuntimeEnvironment.getApplication()
    private val app get() = shadowOf(RuntimeEnvironment.getApplication())
    private val audio get() = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val notes get() = shadowOf(c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
    private val note get() = notes.getNotification(PrayerVoice.NOTE)
    private fun text() = note?.extras?.getCharSequence("android.text")?.toString()
    private val asr = "check:asr:2026-12-26"
    private val played = mutableListOf<String>()

    @Before fun setUp() {
        for (p in listOf("auraaq_voice", "auraaq_masjid", "auraaq_prayer_widget", PrayerWidget.ANSWERS_FILE)) c.getSharedPreferences(p, 0).edit().clear().commit()
        audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
        audio.mode = AudioManager.MODE_NORMAL
        MasjidQuiet.now = System::currentTimeMillis
        played.clear()
        ShadowMediaPlayer.setCreateListener { _, s -> s.setInvalidStateBehavior(ShadowMediaPlayer.InvalidStateBehavior.SILENT) }
        send(-0.01)
    }

    private fun mp3(name: String) = File(c.filesDir, "$name.mp3").apply {
        writeText("x")
        ShadowMediaPlayer.addMediaInfo(DataSource.toDataSource(path), ShadowMediaPlayer.MediaInfo(10_000, 0))
    }.path

    /** The question comes in [minutes]; its prayer began 90 minutes ago. */
    private fun send(minutes: Double, files: Boolean = true) {
        val now = System.currentTimeMillis()
        fun side(n: String) = JSONObject().put("ar", "ar-$n").put("ur", "ur-$n").put("s", n).put("f", JSONArray(if (files) listOf(mp3("$n-ar"), mp3("$n-ur")) else listOf("/none.mp3")))
        val ask = JSONArray(listOf(asr, now - 90 * 60_000L, now + (minutes * 60_000).toLong(), now + 30 * 60_000L, 77, "Did you pray Asr?"))
        PrayerVoice.set(c, JSONObject().put("asks", JSONArray(listOf(ask))).put("ayat", JSONObject().put("asr", JSONArray(listOf(side("leaving"), side("back"))))).toString())
    }

    private fun alarm() = shadowOf(c.getSystemService(Context.ALARM_SERVICE) as android.app.AlarmManager).scheduledAlarms.size

    private fun begin(): ServiceController<PrayerVoiceService>? {
        PrayerVoice.due(c)
        val i = app.nextStartedService ?: return null
        return Robolectric.buildService(PrayerVoiceService::class.java, i).create().startCommand(0, 1)
    }

    private fun pass(seconds: Long) = shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(seconds))

    @Test fun `asks, waits a minute, recites, waits a minute, recites, and the question stays`() {
        (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(77, android.app.Notification())
        val s = begin()!!
        assertEquals(null, notes.getNotification(77))
        assertEquals("Did you pray Asr?", note.extras.getString("android.title"))
        assertEquals(listOf("Prayed ✓ · ادا کی", "Missed · قضا", "Stop · بند"), note.actions.map { it.title.toString() })
        pass(58)
        assertEquals(false, text()!!.contains("leaving"))
        pass(4)
        assertEquals("ar-leaving\n\nur-leaving\nleaving", text())
        pass(20) // both recordings, ten seconds each
        assertEquals(false, text()!!.contains("back"))
        pass(62)
        assertEquals("ar-back\n\nur-back\nback", text())
        assertEquals(false, shadowOf(s.get()).isStoppedBySelf)
        pass(25)
        assertEquals(true, shadowOf(s.get()).isStoppedBySelf)
        assertEquals(2, note.actions.size)
        assertEquals(null, begin()) // once a prayer
    }

    @Test fun `an answer at any moment ends it and is kept for the app`() {
        val s = begin()!!
        pass(65)
        var heard = 0
        PrayerVoice.heard = { heard++ }
        PrayerVoiceReceiver().onReceive(c, Intent(PrayerVoice.MISSED).putExtra("what", asr))
        assertEquals(true, shadowOf(s.get()).isStoppedBySelf)
        assertEquals(null, note)
        assertEquals(1, heard)
        assertEquals(listOf("missed|$asr"), PrayerWidget.take(c))
        assertEquals(false, PrayerWidget.marked(c, asr))
        PrayerVoice.heard = null
    }

    @Test fun `answered before, on the first question or in the app, it does not ask again`() {
        c.getSharedPreferences(PrayerWidget.ANSWERS_FILE, 0).edit().putString(PrayerWidget.ANSWERS, "x[\"prayed|$asr\"]").commit()
        assertEquals(null, begin())
        assertEquals(null, note)
    }

    @Test fun `ticked in the app while it waits, it stops`() {
        val s = begin()!!
        PrayerWidget.save(c, """{"log":{"2026-12-26":{"asr":true}}}""")
        assertEquals(true, shadowOf(s.get()).isStoppedBySelf)
        assertEquals(null, note)
    }

    @Test fun `at a masjid, or after praying at one, no second question and no sound`() {
        val m = c.getSharedPreferences("auraaq_masjid", 0)
        (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(77, android.app.Notification())
        m.edit().putStringSet("inside", setOf("a")).commit()
        assertEquals(null, begin())
        assertEquals(null, note)
        assertEquals(true, notes.getNotification(77) != null) // the first question stays

        setUp()
        val now = System.currentTimeMillis()
        fun visit(from: Int, to: Int) = m.edit().remove("inside").putString("visits", """[{"name":"A","in":${now - from * 60_000L},"out":${now - to * 60_000L}}]""").commit()
        visit(80, 60)
        assertEquals(null, begin())
        setUp()
        visit(80, 78) // passing by
        assertEquals(true, begin() != null)
        setUp()
        visit(200, 120) // the prayer before
        assertEquals(true, begin() != null)
    }

    @Test fun `on a quiet phone or in a call it only shows the ayah`() {
        for (quiet in listOf(true, false)) {
            setUp()
            val s = begin()!!
            if (quiet) audio.ringerMode = AudioManager.RINGER_MODE_VIBRATE else audio.mode = AudioManager.MODE_IN_CALL
            pass(62)
            assertEquals(true, shadowOf(s.get()).isStoppedBySelf)
            assertEquals(true, text()!!.contains("ar-leaving"))
            assertEquals(2, note.actions.size)
        }
    }

    @Test fun `Stop ends it without an answer`() {
        val s = begin()!!
        PrayerVoiceReceiver().onReceive(c, Intent(PrayerVoice.STOP).putExtra("what", asr))
        assertEquals(true, shadowOf(s.get()).isStoppedBySelf)
        assertEquals(null, note)
        assertEquals(emptyList<String>(), PrayerWidget.take(c))
        assertEquals(null, begin())
    }

    @Test fun `it plans the next question, not one long past, and none when switched off`() {
        send(20.0)
        assertEquals(asr, PrayerVoice.next(c)?.what)
        assertEquals(1, alarm())
        assertEquals(null, begin())
        send(-15.0)
        assertEquals(null, PrayerVoice.next(c))
        send(20.0)
        PrayerVoice.set(c, "{}")
        assertEquals(0, alarm())
    }

    @Test fun `without recordings the ayah is shown`() {
        send(-0.01, files = false)
        assertEquals(false, PrayerVoice.ready(c))
        val s = begin()!!
        pass(62)
        assertEquals(true, shadowOf(s.get()).isStoppedBySelf)
        assertEquals(true, text()!!.contains("ar-leaving"))
        assertEquals("files", PrayerVoice.tryIt(c, "asr", "t"))
    }

    @Test fun `hear it now`() {
        assertEquals(null, PrayerVoice.tryIt(c, "asr", "Did you pray Asr?"))
        val s = Robolectric.buildService(PrayerVoiceService::class.java, app.nextStartedService).create().startCommand(0, 1)
        assertEquals(1, note.actions.size)
        pass(3)
        assertEquals(true, text()!!.contains("ar-leaving"))
        pass(60)
        assertEquals(true, shadowOf(s.get()).isStoppedBySelf)
        assertEquals(emptyList<String>(), PrayerWidget.take(c))
        audio.ringerMode = AudioManager.RINGER_MODE_SILENT
        assertEquals("quiet", PrayerVoice.tryIt(c, "asr", "t"))
    }
}
