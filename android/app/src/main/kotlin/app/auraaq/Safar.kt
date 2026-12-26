package app.auraaq

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.os.Build
import com.google.android.gms.location.CurrentLocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import java.util.Calendar

/**
 * "In safar" is on: about every half hour the phone looks where it is (roughly, which costs little battery). Back in the
 * home area it asks whether the journey is over; resting far from home it asks only once a day, never at night; in a new
 * city it says that the prayer times can follow. The answer "Yes" opens Auraaq, which sets the ordinary adhan again.
 */
object Safar {
    const val LOOK = "app.auraaq.SAFAR_LOOK"
    const val NOT_YET = "app.auraaq.SAFAR_NOT_YET"
    const val OVER = "app.auraaq.SAFAR_OVER"
    const val ASK = 0x3a570
    const val MOVED = 0x3a571
    private const val CHANNEL = "safar"
    private const val EVERY = 30 * 60_000L
    private const val HOUR = 3_600_000L

    /** Metres: this near is home; further than [GONE] the journey has really begun; within [STILL] one has not moved on. */
    private const val HOME = 25_000f
    private const val GONE = 35_000f
    private const val STILL = 5_000f
    private const val ELSEWHERE = 50_000f

    internal var now: () -> Long = System::currentTimeMillis
    internal var where: (Context, (Location?) -> Unit) -> Unit = ::locate

    private fun prefs(c: Context) = c.getSharedPreferences("auraaq_safar", Context.MODE_PRIVATE)
    private fun notes(c: Context) = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    fun on(c: Context) = prefs(c).getBoolean("on", false)

    /** May it look where the phone is while Auraaq is closed? */
    fun allowed(c: Context) = (MasjidQuiet.fine(c) || c.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED) && MasjidQuiet.background(c)

    /** [home] and [placed] (where the prayer times are for now) as "lat,lng". Switching on begins a new journey. */
    fun set(c: Context, on: Boolean, home: String, placed: String) {
        val p = prefs(c)
        if (!on) {
            p.edit().clear().apply()
            notes(c).cancel(ASK)
            notes(c).cancel(MOVED)
        } else {
            val e = p.edit()
            if (!p.getBoolean("on", false)) e.clear().putLong("asked", now())
            e.putBoolean("on", true).putString("home", home).putString("placed", placed).apply()
        }
        plan(c)
    }

    /** "Yes, it is over", until Auraaq has taken note of it. */
    fun over(c: Context) {
        notes(c).cancel(ASK)
        if (on(c)) prefs(c).edit().putBoolean("over", true).apply()
    }

    fun notYet(c: Context) = notes(c).cancel(ASK)

    /** What Auraaq needs when it is opened. */
    fun state(c: Context): Map<String, Any?> = mapOf("over" to prefs(c).getBoolean("over", false), "at" to prefs(c).getString("at", null), "allowed" to allowed(c))

    fun plan(c: Context) {
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = PendingIntent.getBroadcast(c, 0, Intent(c, SafarReceiver::class.java).setAction(LOOK), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        if (on(c)) am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, now() + EVERY, pi) else am.cancel(pi)
    }

    private fun point(s: String?): Location? {
        val x = s?.split(',')?.mapNotNull { it.toDoubleOrNull() } ?: return null
        return if (x.size == 2) Location("").apply { latitude = x[0]; longitude = x[1] } else null
    }

    fun look(c: Context, done: () -> Unit) {
        if (!on(c)) return done()
        where(c) { l ->
            try {
                if (on(c)) seen(c, l)
            } finally {
                done()
            }
        }
    }

    private fun seen(c: Context, l: Location?) {
        val p = prefs(c)
        val t = now()
        val e = p.edit()
        val hour = Calendar.getInstance().apply { timeInMillis = t }.get(Calendar.HOUR_OF_DAY)
        val day = hour in 7..21
        val home = point(p.getString("home", null))
        val daily = t - p.getLong("asked", t) >= 24 * HOUR
        var ask: String? = null
        if (l == null) {
            if (daily) ask = "Is your safar finished?" // it cannot see where it is, so it only makes sure it is not forgotten
        } else {
            e.putString("at", "${l.latitude},${l.longitude}")
            val anchor = point(p.getString("anchor", null))
            val rests = anchor != null && anchor.distanceTo(l) <= STILL
            if (!rests) e.putString("anchor", "${l.latitude},${l.longitude}").putLong("since", t)
            val since = if (rests) t - p.getLong("since", t) else 0
            val far = home?.distanceTo(l)
            if (far != null && far > GONE) e.putBoolean("gone", true)
            if (far != null && far <= HOME && p.getBoolean("gone", false)) {
                ask = "Welcome back. Is your safar finished?"
            } else if (daily && since >= 6 * HOUR) {
                ask = "Is your safar finished?"
            }
            val placed = point(p.getString("placed", null))
            val told = point(p.getString("told", null))
            if (since >= EVERY - 5 * 60_000 && placed != null && placed.distanceTo(l) > ELSEWHERE && (told == null || told.distanceTo(l) > ELSEWHERE) && day) {
                e.putString("told", "${l.latitude},${l.longitude}")
                tell(c, MOVED, "You are in a new place", "Tap to set your prayer times for here.", false)
            }
        }
        if (ask != null && day) {
            e.putLong("asked", t).putBoolean("gone", false)
            tell(c, ASK, ask, "Yes brings back your usual adhan and reminders.", true)
        }
        e.apply()
    }

    private fun tell(c: Context, id: Int, title: String, text: String, question: Boolean) {
        if (Build.VERSION.SDK_INT >= 26) {
            notes(c).createNotificationChannel(NotificationChannel(CHANNEL, "In safar", NotificationManager.IMPORTANCE_DEFAULT).apply { description = "Asks whether your journey is over, and tells when you are in a new place" })
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        fun app(action: String?) = PendingIntent.getActivity(c, if (action == null) 0x570 else 0x571, Intent(c, MainActivity::class.java).setAction(action ?: Intent.ACTION_MAIN).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP), flags)
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, CHANNEL) else @Suppress("DEPRECATION") Notification.Builder(c)
        b.setSmallIcon(R.drawable.ic_stat_auraaq).setContentTitle(title).setContentText(text).setContentIntent(app(null)).setAutoCancel(true)
        if (question) {
            @Suppress("DEPRECATION")
            b.addAction(Notification.Action.Builder(0, "Yes", app(OVER)).build())
                .addAction(Notification.Action.Builder(0, "Not yet", PendingIntent.getBroadcast(c, 0, Intent(c, SafarReceiver::class.java).setAction(NOT_YET), flags)).build())
        }
        notes(c).notify(id, b.build())
    }

    @SuppressLint("MissingPermission")
    private fun locate(c: Context, done: (Location?) -> Unit) {
        if (!MasjidQuiet.fine(c) && c.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) return done(null)
        LocationServices.getFusedLocationProviderClient(c)
            .getCurrentLocation(CurrentLocationRequest.Builder().setPriority(Priority.PRIORITY_BALANCED_POWER_ACCURACY).setDurationMillis(7000).setMaxUpdateAgeMillis(10 * 60_000).build(), null)
            .addOnCompleteListener { done(if (it.isSuccessful) it.result else null) }
    }
}

class SafarReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, intent: Intent) {
        when (intent.action) {
            Safar.LOOK -> {
                Safar.plan(c) // the next one first, whatever happens to this one
                val wait = goAsync()
                Safar.look(c) { wait?.finish() }
            }
            Safar.NOT_YET -> Safar.notYet(c)
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> Safar.plan(c)
        }
    }
}
