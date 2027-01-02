package app.auraaq

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import org.json.JSONObject

/**
 * A few words of remembrance, said softly three times a day: for the phone's owner, not for the room. Never at a masjid,
 * in a call or from a phone that is quiet: then only the words are shown. The app sends the times and the words.
 */
object Dhikr {
    private const val PREFS = "auraaq_dhikr"
    private const val CHANNEL = "dhikr"
    private const val NOTE = 0x3a540
    const val DUE = "app.auraaq.DHIKR_DUE"
    private const val LATE_MS = 15 * 60_000L
    private const val SOFT = .32f
    private const val EARS = .5f

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private fun data(c: Context) = try {
        JSONObject(prefs(c).getString("data", null) ?: "{}")
    } catch (e: Exception) {
        JSONObject()
    }

    fun set(c: Context, json: String) {
        prefs(c).edit().putString("data", json).apply()
        plan(c)
    }

    /** The next one, as its time and the number of its words. */
    internal fun next(c: Context, now: Long = System.currentTimeMillis()): Pair<Long, Int>? {
        val a = data(c).optJSONArray("at") ?: return null
        val done = prefs(c).getLong("done", 0)
        return List(a.length()) { i -> a.getJSONArray(i).let { it.getLong(0) to it.getInt(1) } }.filter { it.first > now - LATE_MS && it.first > done }.minByOrNull { it.first }
    }

    fun plan(c: Context) {
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = PendingIntent.getBroadcast(c, 0, Intent(c, DhikrReceiver::class.java).setAction(DUE), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val at = next(c)?.first ?: return am.cancel(pi)
        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, maxOf(at, System.currentTimeMillis() + 1000), pi) // some minutes do not matter
    }

    fun due(c: Context, over: () -> Unit) {
        val n = next(c)
        if (n == null || n.first > System.currentTimeMillis() + 2000) {
            plan(c)
            return over()
        }
        prefs(c).edit().putLong("done", n.first).apply()
        plan(c)
        show(c, n.second)
        say(c, n.second, over)
    }

    private fun earphones(c: Context) = (c.getSystemService(Context.AUDIO_SERVICE) as AudioManager).getDevices(AudioManager.GET_DEVICES_OUTPUTS).any {
        it.type in listOf(AudioDeviceInfo.TYPE_WIRED_HEADPHONES, AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, 22 /* USB */, 26 /* BLE */)
    }

    /** Why it is not heard now, or null. */
    internal fun silenced(c: Context): String? = PrayerVoice.silenced(c) ?: if (data(c).optBoolean("ears") && !earphones(c)) "ears" else null

    /** Says words number [i]. Returns why not, or null; [over] is called in any case. */
    private fun say(c: Context, i: Int, over: () -> Unit): String? {
        val sound = word(c, i)?.optString("sound").orEmpty()
        val id = c.resources.getIdentifier(sound.ifEmpty { "-" }, "raw", c.packageName)
        val why = silenced(c) ?: if (id == 0) "refused" else null
        if (why != null) {
            over()
            return why
        }
        val ears = earphones(c)
        val p = MediaPlayer()
        val main = Handler(Looper.getMainLooper())
        var ended = false
        fun end() {
            if (ended) return
            ended = true
            main.removeCallbacksAndMessages(null)
            p.release()
            over()
        }
        try {
            // in the ears only, where there are earphones; otherwise as loud as a soft notification
            p.setAudioAttributes(AudioAttributes.Builder().setUsage(if (ears) AudioAttributes.USAGE_MEDIA else AudioAttributes.USAGE_NOTIFICATION).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
            p.setWakeMode(c, PowerManager.PARTIAL_WAKE_LOCK)
            c.resources.openRawResourceFd(id).use { p.setDataSource(it.fileDescriptor, it.startOffset, it.length) }
            val v = if (ears) EARS else SOFT
            p.setVolume(v, v)
            p.setOnCompletionListener { end() }
            p.setOnErrorListener { _, _, _ -> end(); true }
            p.prepare()
            p.start()
            main.postDelayed({ end() }, 9000) // Android gives this ten seconds
        } catch (e: Exception) {
            end()
            return "refused"
        }
        return null
    }

    private fun word(c: Context, i: Int): JSONObject? = data(c).optJSONArray("words")?.optJSONObject(i)

    private fun show(c: Context, i: Int) {
        val w = word(c, i) ?: return
        val n = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) n.createNotificationChannel(NotificationChannel(CHANNEL, "Dhikr through the day", NotificationManager.IMPORTANCE_LOW).apply {
            description = "The words, shown without a sound of their own"
            setShowBadge(false)
        })
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, CHANNEL) else Notification.Builder(c)
        b.setSmallIcon(R.drawable.ic_stat_auraaq).setContentTitle(w.optString("ar")).setContentText(w.optString("text")).setAutoCancel(true).setVisibility(Notification.VISIBILITY_PUBLIC)
        c.packageManager.getLaunchIntentForPackage(c.packageName)?.let { b.setContentIntent(PendingIntent.getActivity(c, 13, it, PendingIntent.FLAG_IMMUTABLE)) }
        if (Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(60 * 60_000L)
        n.notify(NOTE, b.build())
    }

    private var turn = 0

    /** "Hear it now": one after the other. Returns why it cannot be heard, or null. */
    fun tryIt(c: Context): String? {
        val n = data(c).optJSONArray("words")?.length() ?: 0
        return if (n == 0) "refused" else say(c, turn++ % n) {}
    }
}

class DhikrReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val c = context.applicationContext
        if (intent.action != Dhikr.DUE) return Dhikr.plan(c) // restarted, updated, or another clock
        val wait = goAsync()
        Dhikr.due(c) { wait?.finish() }
    }
}
