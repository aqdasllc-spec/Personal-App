package app.auraaq

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * "Did you pray?" was not answered: shortly before the prayer's time is over the phone asks once more. A minute later,
 * still without an answer, it recites an ayah about leaving prayer (Arabic, then Urdu), and a minute after that one about
 * coming back. The app sends the times of the coming days, the ayat and their recordings; the rest works while it is closed.
 *
 * Whoever was at a masjid for that prayer is not asked a second time and hears nothing: the first question is enough.
 * Nor is it heard in a call, or from a phone that its owner has made quiet. Any answer ends it.
 */
object PrayerVoice {
    private const val PREFS = "auraaq_voice"
    const val NOTE = 0x3a530
    private const val CHANNEL = "prayer_voice"
    const val DUE = "app.auraaq.VOICE_DUE"
    const val PRAYED = "app.auraaq.VOICE_PRAYED"
    const val MISSED = "app.auraaq.VOICE_MISSED"
    const val STOP = "app.auraaq.VOICE_STOP"
    const val GAP_MS = 60_000L
    private const val LATE_MS = 10 * 60_000L // a phone that was off at the time asks at most this much later

    /** Told when a button was tapped, so that an open app writes the answer down at once. */
    var heard: (() -> Unit)? = null

    /** One question: [what] is "check:asr:2026-12-26", [from] to [end] the time of that prayer, [first] the first question's id. */
    class Ask(val what: String, val from: Long, val at: Long, val end: Long, val first: Int, val title: String) {
        val prayer get() = what.split(':')[1]
    }

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private fun notes(c: Context) = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun data(c: Context) = try {
        JSONObject(prefs(c).getString("data", null) ?: "{}")
    } catch (e: Exception) {
        JSONObject()
    }

    private fun asks(c: Context): List<Ask> {
        val a = data(c).optJSONArray("asks") ?: JSONArray()
        return List(a.length()) { i -> a.getJSONArray(i).let { Ask(it.getString(0), it.getLong(1), it.getLong(2), it.getLong(3), it.getInt(4), it.getString(5)) } }
    }

    fun ayah(c: Context, prayer: String, second: Boolean): JSONObject? =
        data(c).optJSONObject("ayat")?.optJSONArray(prayer)?.optJSONObject(if (second) 1 else 0)

    fun files(ayah: JSONObject?): List<File> {
        val a = ayah?.optJSONArray("f") ?: return emptyList()
        val all = List(a.length()) { File(a.getString(it)) }
        return if (all.all { it.length() > 0 }) all else emptyList() // half an ayah is not recited
    }

    fun set(c: Context, json: String) {
        prefs(c).edit().putString("data", json).apply()
        plan(c)
        check(c)
    }

    /** The question whose turn it is, or the next one. */
    internal fun next(c: Context, now: Long = System.currentTimeMillis()): Ask? {
        val done = prefs(c).getString("done", null)
        return asks(c).filter { it.what != done && it.at > now - LATE_MS && it.end > now && PrayerWidget.marked(c, it.what) == null }.minByOrNull { it.at }
    }

    fun plan(c: Context) {
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = PendingIntent.getBroadcast(c, 0, Intent(c, PrayerVoiceReceiver::class.java).setAction(DUE), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val ask = next(c) ?: return am.cancel(pi)
        val at = maxOf(ask.at, System.currentTimeMillis() + 1000)
        // only an exact alarm may start the service that waits and recites
        if (Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()) am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
        else am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
    }

    fun due(c: Context) {
        val ask = next(c)
        if (ask != null && ask.at <= System.currentTimeMillis() + 2000) {
            prefs(c).edit().putString("done", ask.what).apply()
            if (MasjidQuiet.wasThere(c, ask.from)) return plan(c)
            prefs(c).edit().putString("showing", ask.what).apply()
            notes(c).cancel(ask.first) // the first question makes room for this one
            if (!PrayerVoiceService.start(c, ask.what)) notes(c).notify(NOTE, note(c, ask, null, false)) // not allowed: at least ask
        }
        plan(c)
    }

    fun find(c: Context, what: String) = asks(c).firstOrNull { it.what == what }

    /** Answered somewhere else (the app, the widget, the first question): nothing more to say. */
    fun check(c: Context) {
        val what = prefs(c).getString("showing", null) ?: return
        if (PrayerWidget.marked(c, what) != null) over(c)
    }

    private fun over(c: Context) {
        prefs(c).edit().remove("showing").apply()
        PrayerVoiceService.end()
        notes(c).cancel(NOTE)
    }

    fun answer(c: Context, how: String, what: String?) {
        if (what != null) PrayerWidget.answer(c, how, what, find(c, what)?.first ?: 0)
        over(c)
        plan(c)
        heard?.invoke()
    }

    fun stop(c: Context) = over(c)

    /** Why it must not be heard now: "masjid", "call" or "quiet"; null when it may be. */
    fun silenced(c: Context): String? {
        val a = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        return when {
            MasjidQuiet.visiting(c) -> "masjid"
            a.mode != AudioManager.MODE_NORMAL -> "call"
            a.ringerMode != AudioManager.RINGER_MODE_NORMAL -> "quiet"
            notes(c).currentInterruptionFilter.let { it != NotificationManager.INTERRUPTION_FILTER_ALL && it != NotificationManager.INTERRUPTION_FILTER_UNKNOWN } -> "quiet"
            AdhanQuiet.why(c, false) != null -> "quiet" // a meeting or a journey
            else -> null
        }
    }

    private fun channels(c: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        notes(c).createNotificationChannel(NotificationChannel(CHANNEL, "Did you pray? The last question", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Shortly before a prayer's time is over, and the ayat recited when there is no answer"
            enableVibration(true)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        })
    }

    /** The question, or while it recites, the [ayah] in both languages. [going]: the service still has something to say. */
    fun note(c: Context, ask: Ask, ayah: JSONObject?, going: Boolean, trial: Boolean = false): Notification {
        channels(c)
        val text = if (ayah != null) ayah.getString("ar") + "\n\n" + ayah.getString("ur") + "\n" + ayah.getString("s")
        else "Its time is almost over. · اس کا وقت ختم ہونے والا ہے۔"
        val open = Intent(c, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(Uri.parse("auraaq://app/home/prayer"))
            .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, CHANNEL) else Notification.Builder(c).setPriority(Notification.PRIORITY_HIGH)
        b.setSmallIcon(R.drawable.ic_stat_auraaq).setContentTitle(ask.title).setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text)).setVisibility(Notification.VISIBILITY_PUBLIC).setCategory(Notification.CATEGORY_REMINDER)
            .setContentIntent(PendingIntent.getActivity(c, 11, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            .setOnlyAlertOnce(true).setOngoing(going)
        fun button(label: String, action: String, code: Int) {
            val pi = PendingIntent.getBroadcast(c, code, Intent(c, PrayerVoiceReceiver::class.java).setAction(action).putExtra("what", ask.what), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            @Suppress("DEPRECATION")
            b.addAction(0, label, pi)
        }
        if (!trial) {
            button("Prayed ✓ · ادا کی", PRAYED, 1)
            button("Missed · قضا", MISSED, 2)
        }
        if (going) button("Stop · بند", STOP, 3)
        if (Build.VERSION.SDK_INT >= 26 && !going) b.setTimeoutAfter(maxOf(60_000L, ask.end - System.currentTimeMillis()))
        if (Build.VERSION.SDK_INT >= 31) b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        return b.build()
    }

    /** "Hear it now" in the settings. Returns why it cannot be heard, or null. */
    fun tryIt(c: Context, prayer: String, title: String): String? {
        silenced(c)?.let { return it }
        if (files(ayah(c, prayer, false)).isEmpty() || files(ayah(c, prayer, true)).isEmpty()) return "files"
        return if (PrayerVoiceService.start(c, "try:$prayer:$title")) null else "refused"
    }

    fun ready(c: Context) = PrayerWidget.PRAYERS.all { p -> files(ayah(c, p, false)).isNotEmpty() && files(ayah(c, p, true)).isNotEmpty() }
}

/** Waits a minute, recites, waits a minute, recites. A service, because Android stops anything else that takes minutes. */
class PrayerVoiceService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private var ask: PrayerVoice.Ask? = null
    private var trial = false
    private var player: MediaPlayer? = null
    private var focus: AudioFocusRequest? = null
    private var awake: PowerManager.WakeLock? = null
    private val audio get() = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val sound = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val what = intent?.getStringExtra("what").orEmpty()
        val t = what.startsWith("try:")
        val a = if (t) what.split(':', limit = 3).let { PrayerVoice.Ask("try:${it[1]}:", 0, 0, System.currentTimeMillis() + 10 * 60_000L, 0, it[2]) } else PrayerVoice.find(this, what)
        if (a == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        quiet()
        main.removeCallbacksAndMessages(null)
        ask = a
        trial = t
        running = this
        try {
            val n = PrayerVoice.note(this, a, null, true, t)
            if (Build.VERSION.SDK_INT >= 29) startForeground(PrayerVoice.NOTE, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK) else startForeground(PrayerVoice.NOTE, n)
        } catch (e: Exception) {
            finish(keep = true)
            return START_NOT_STICKY
        }
        if (awake == null) awake = (getSystemService(Context.POWER_SERVICE) as PowerManager).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "auraaq:voice").apply { setReferenceCounted(false) }
        awake?.acquire(8 * 60_000L)
        main.postDelayed({ recite(false) }, if (t) 2000L else PrayerVoice.GAP_MS)
        return START_NOT_STICKY
    }

    private fun recite(second: Boolean) {
        val a = ask ?: return finish(keep = false)
        if (!trial && PrayerWidget.marked(this, a.what) != null) return finish(keep = false)
        val ayah = PrayerVoice.ayah(this, a.prayer, second)
        val files = PrayerVoice.files(ayah)
        // shown in any case; heard only where it may be
        if (ayah != null) (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(PrayerVoice.NOTE, PrayerVoice.note(this, a, ayah, true, trial))
        if (files.isEmpty() || PrayerVoice.silenced(this) != null || !take()) return finish(keep = true, ayah)
        play(files) {
            leaveFocus()
            if (second) finish(keep = !trial, ayah) else main.postDelayed({ recite(true) }, if (trial) 5000L else PrayerVoice.GAP_MS)
        }
    }

    private fun play(files: List<File>, done: () -> Unit) {
        player?.release()
        player = null
        if (files.isEmpty()) return done()
        val p = MediaPlayer()
        player = p
        try {
            p.setAudioAttributes(sound)
            p.setDataSource(files[0].path)
            p.setOnCompletionListener { play(files.drop(1), done) }
            p.setOnErrorListener { _, _, _ -> play(files.drop(1), done); true }
            p.setOnPreparedListener { it.start() }
            p.prepareAsync()
        } catch (e: Exception) {
            play(files.drop(1), done)
        }
    }

    /** Music and the like wait meanwhile. A call or an alarm that begins ends the recitation. */
    private fun take(): Boolean {
        val lost = AudioManager.OnAudioFocusChangeListener { if (it < 0 && it != AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK) main.post { finish(keep = true) } }
        if (Build.VERSION.SDK_INT < 26) return true
        val f = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT).setAudioAttributes(sound).setOnAudioFocusChangeListener(lost, main).build()
        focus = f
        return audio.requestAudioFocus(f) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun leaveFocus() {
        if (Build.VERSION.SDK_INT >= 26) focus?.let { audio.abandonAudioFocusRequest(it) }
        focus = null
    }

    private fun quiet() {
        player?.release()
        player = null
        leaveFocus()
    }

    /** [keep]: the question stays, to be answered later. */
    private fun finish(keep: Boolean, ayah: JSONObject? = null) {
        main.removeCallbacksAndMessages(null)
        quiet()
        val a = ask
        ask = null
        @Suppress("DEPRECATION")
        stopForeground(!(keep && !trial))
        if (keep && !trial && a != null) (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(PrayerVoice.NOTE, PrayerVoice.note(this, a, ayah, false))
        stopSelf()
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        quiet()
        awake?.let { if (it.isHeld) it.release() }
        if (running === this) running = null
        super.onDestroy()
    }

    companion object {
        private var running: PrayerVoiceService? = null

        fun start(c: Context, what: String): Boolean = try {
            val i = Intent(c, PrayerVoiceService::class.java).putExtra("what", what)
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
            true
        } catch (e: Exception) {
            false
        }

        fun end() {
            running?.finish(keep = false)
        }
    }
}

class PrayerVoiceReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val c = context.applicationContext
        when (intent.action) {
            PrayerVoice.DUE -> PrayerVoice.due(c)
            PrayerVoice.PRAYED -> PrayerVoice.answer(c, "prayed", intent.getStringExtra("what"))
            PrayerVoice.MISSED -> PrayerVoice.answer(c, "missed", intent.getStringExtra("what"))
            PrayerVoice.STOP -> PrayerVoice.stop(c)
            else -> PrayerVoice.plan(c) // restarted, updated, or another clock
        }
    }
}
