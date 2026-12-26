package app.auraaq

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.os.Build
import android.provider.CalendarContract
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.text.format.DateFormat
import com.gdelataillade.alarm.alarm.AlarmReceiver
import com.gdelataillade.alarm.services.AlarmStorage
import java.util.Date
import org.json.JSONArray

/**
 * The adhan where it must not sound: in a meeting, on a journey, during a call. A few seconds before each adhan the phone
 * looks whether it may sound; if not, it vibrates with a message instead. If this look is missed, the adhan sounds as set.
 */
object AdhanQuiet {
    const val DUE = "app.auraaq.ADHAN_QUIET_DUE"
    const val SOUND = "app.auraaq.ADHAN_QUIET_SOUND"
    const val CHANNEL = "adhan_quiet"
    const val NOTE = 0x3a560
    private const val EARLY = 10_000L
    const val ALWAYS = Long.MAX_VALUE

    internal var now: () -> Long = System::currentTimeMillis
    private fun prefs(c: Context) = c.getSharedPreferences("auraaq_adhan_quiet", Context.MODE_PRIVATE)
    private fun notes(c: Context) = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    fun mayReadCalendar(c: Context) = c.checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED

    /** Chosen by hand: until when, [ALWAYS] until it is turned off, 0 when not. */
    fun until(c: Context): Long = prefs(c).getLong("until", 0).takeIf { it > now() } ?: 0

    fun state(c: Context): Map<String, Any?> = mapOf(
        "until" to until(c), "follow" to prefs(c).getBoolean("follow", true), "calendar" to prefs(c).getBoolean("calendar", false),
        "mayCalendar" to mayReadCalendar(c), "fajr" to prefs(c).getBoolean("fajr", true),
    )

    fun configure(c: Context, until: Long, follow: Boolean, calendar: Boolean, fajr: Boolean) {
        prefs(c).edit().putBoolean("follow", follow).putBoolean("calendar", calendar).putBoolean("fajr", fajr).apply()
        set(c, until)
    }

    fun set(c: Context, until: Long) {
        prefs(c).edit().putLong("until", until).commit()
        if (Build.VERSION.SDK_INT >= 24) try {
            TileService.requestListeningState(c, ComponentName(c, QuietTile::class.java))
        } catch (e: Exception) { // no quick settings on this phone
        }
    }

    /** Why the adhan must not sound now, for its owner to read; null when it may. */
    fun why(c: Context, fajr: Boolean): String? {
        val a = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (a.mode != AudioManager.MODE_NORMAL) return "You are on a call or in an online meeting"
        // phones are quiet at night: that must not cost anyone their Fajr
        if (fajr && prefs(c).getBoolean("fajr", true)) return null
        if (until(c) > 0) return "You asked for a quiet adhan"
        if (prefs(c).getBoolean("calendar", false) && busy(c)) return "Your calendar has something now"
        if (!prefs(c).getBoolean("follow", true)) return null
        val dnd = notes(c).currentInterruptionFilter.let { it != NotificationManager.INTERRUPTION_FILTER_ALL && it != NotificationManager.INTERRUPTION_FILTER_UNKNOWN }
        return if (dnd || a.ringerMode != AudioManager.RINGER_MODE_NORMAL) "Your phone is quiet" else null
    }

    /** An event of now that is not for the whole day, not marked free and not declined. */
    private fun busy(c: Context): Boolean {
        if (!mayReadCalendar(c)) return false
        val t = now()
        val at = CalendarContract.Instances.CONTENT_URI.buildUpon().also { ContentUris.appendId(it, t); ContentUris.appendId(it, t + 60_000) }.build()
        return try {
            c.contentResolver.query(
                at, arrayOf(CalendarContract.Instances.EVENT_ID),
                "${CalendarContract.Instances.ALL_DAY}=0 AND ${CalendarContract.Instances.AVAILABILITY}!=${CalendarContract.Events.AVAILABILITY_FREE}" +
                    " AND ${CalendarContract.Instances.SELF_ATTENDEE_STATUS}!=${CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED}" +
                    " AND (${CalendarContract.Instances.STATUS} IS NULL OR ${CalendarContract.Instances.STATUS}!=${CalendarContract.Events.STATUS_CANCELED})",
                null, null,
            )?.use { it.count > 0 } ?: false
        } catch (e: Exception) {
            false
        }
    }

    // ---- the look before each adhan ----
    private class Adhan(val id: Int, val at: Long, val fajr: Boolean)

    private fun coming(c: Context): List<Adhan> = try {
        JSONArray(prefs(c).getString("list", "[]")).let { a -> List(a.length()) { a.getJSONArray(it) } }.map { Adhan(it.getInt(0), it.getLong(1), it.getBoolean(2)) }.sortedBy { it.at }
    } catch (e: Exception) {
        emptyList()
    }

    /** From the app: [id, time, whether it is Fajr] of every reminder that will sound. */
    fun plan(c: Context, json: String) {
        prefs(c).edit().putString("list", json).apply()
        plan(c)
    }

    private fun alarm(c: Context) = PendingIntent.getBroadcast(c, 0, Intent(c, AdhanQuietReceiver::class.java).setAction(DUE), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    fun plan(c: Context, after: Long = now()) {
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val next = coming(c).firstOrNull { it.at - EARLY > after } ?: return am.cancel(alarm(c))
        try {
            am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.at - EARLY, alarm(c))
        } catch (e: SecurityException) { // exact alarms were taken away: then the adhan itself is not exact either
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.at - EARLY, alarm(c))
        }
    }

    fun due(c: Context) {
        val t = now()
        // not one that sounds already, and not while a masjid holds them back anyway
        val soon = coming(c).filter { it.at in t + 500..t + EARLY + 5_000 }
        if (!MasjidQuiet.visiting(c)) for (x in soon) {
            val why = why(c, x.fajr) ?: continue
            val saved = AlarmStorage(c).getSavedAlarms().firstOrNull { it.id == x.id && it.dateTime.time == x.at } ?: continue
            PendingIntent.getBroadcast(c, x.id, Intent(c, AlarmReceiver::class.java), PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)
                ?.let { (c.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(it) }
            AlarmStorage(c).unsaveAlarm(x.id) // or it would ring late when the app is opened
            say(c, saved.notificationSettings.title, "$why, so the adhan only vibrates.")
        }
        plan(c, maxOf(t, (soon.maxOfOrNull { it.at } ?: t) - EARLY))
    }

    private fun say(c: Context, title: String, text: String) {
        val nm = notes(c)
        val b = if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Quiet adhan", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "Vibrates instead of the adhan, in a meeting or on a journey"
                setSound(null, null)
                enableVibration(true)
                vibrationPattern = BUZZ
            })
            Notification.Builder(c, CHANNEL).setTimeoutAfter(60 * 60_000L)
        } else @Suppress("DEPRECATION") Notification.Builder(c).setPriority(Notification.PRIORITY_HIGH).setVibrate(BUZZ)
        val open = c.packageManager.getLaunchIntentForPackage(c.packageName)?.let { PendingIntent.getActivity(c, 2, it, PendingIntent.FLAG_IMMUTABLE) }
        b.setSmallIcon(R.drawable.ic_stat_auraaq).setContentTitle(title).setContentText(text).setStyle(Notification.BigTextStyle().bigText(text)).setContentIntent(open).setAutoCancel(true)
        if (until(c) > 0) {
            val on = PendingIntent.getBroadcast(c, 1, Intent(c, AdhanQuietReceiver::class.java).setAction(SOUND), PendingIntent.FLAG_IMMUTABLE)
            @Suppress("DEPRECATION")
            b.addAction(0, "Adhan with sound again", on)
        }
        nm.notify(NOTE, b.build())
    }

    fun soundAgain(c: Context) {
        set(c, 0)
        notes(c).cancel(NOTE)
    }

    private val BUZZ = longArrayOf(0, 500, 250, 500, 250, 800)
}

class AdhanQuietReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val c = context.applicationContext
        when (intent.action) {
            AdhanQuiet.DUE -> AdhanQuiet.due(c)
            AdhanQuiet.SOUND -> AdhanQuiet.soundAgain(c)
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> AdhanQuiet.plan(c)
        }
    }
}

/** In the phone's quick settings: one tap before a meeting, and the adhan only vibrates for an hour. */
class QuietTile : TileService() {
    override fun onStartListening() = show()

    override fun onClick() {
        AdhanQuiet.set(this, if (AdhanQuiet.until(this) > 0) 0 else AdhanQuiet.now() + 3_600_000L)
        show()
    }

    private fun show() {
        val until = AdhanQuiet.until(this)
        val t = qsTile ?: return
        t.state = if (until > 0) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        t.label = "Quiet adhan"
        val words = if (until == 0L) "Off" else if (until == AdhanQuiet.ALWAYS) "On" else "Until ${DateFormat.getTimeFormat(this).format(Date(until))}"
        if (Build.VERSION.SDK_INT >= 29) t.subtitle = words
        t.contentDescription = "Quiet adhan, $words"
        t.updateTile()
    }
}
