package app.auraaq

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.gdelataillade.alarm.alarm.AlarmReceiver
import com.gdelataillade.alarm.alarm.AlarmService
import com.gdelataillade.alarm.services.AlarmScheduler
import com.gdelataillade.alarm.services.AlarmStorage
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import kotlin.concurrent.thread
import org.json.JSONArray
import org.json.JSONObject

/**
 * The phone goes quiet at a masjid and gets its sound back on leaving.
 *
 * Android watches a small circle around each masjid (geofences), so this works with the app closed and costs little
 * battery. A circle around the whole area tells when to look up the masjids of a new place.
 * Rules: a phone that is already quiet is left alone, and sound comes back only if nobody changed it meanwhile.
 */
object MasjidQuiet {
    private const val PREFS = "auraaq_masjid"
    private const val AREA = "area"
    private const val AREA_METRES = 4000f
    private const val SEARCH_METRES = 6000
    private const val STAY_MS = 60_000 // passing by is not a visit
    private const val MAX = 90 // Android allows an app 100
    private const val CHANNEL = "masjid_quiet"
    private const val NOTE = 0x3a51d
    private const val HOLD_MS = 90 * 60_000L
    private const val VISITS = 200
    private const val FRESH_MS = 10 * 60_000L

    /** Where the phone was when the app last asked; kept in memory only. */
    private var seen: Location? = null
    const val UNDO = "app.auraaq.MASJID_RING_AGAIN"

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private fun granted(c: Context, p: String) = c.checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED
    fun fine(c: Context) = granted(c, Manifest.permission.ACCESS_FINE_LOCATION)
    fun background(c: Context) = Build.VERSION.SDK_INT < 29 || granted(c, Manifest.permission.ACCESS_BACKGROUND_LOCATION)
    private fun notes(c: Context) = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private fun audio(c: Context) = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private fun list(c: Context): List<JSONObject> = try {
        JSONArray(prefs(c).getString("list", "[]")).let { a -> List(a.length()) { a.getJSONObject(it) } }
    } catch (e: Exception) {
        emptyList()
    }

    private fun save(c: Context, l: List<JSONObject>) = prefs(c).edit().putString("list", JSONArray(l).toString()).apply()

    fun state(c: Context): Map<String, Any?> {
        val p = prefs(c)
        return mapOf(
            "enabled" to p.getBoolean("enabled", false),
            "silent" to p.getBoolean("silent", false),
            "radius" to p.getInt("radius", 100),
            "list" to JSONArray(list(c)).toString(),
            "fine" to fine(c),
            "background" to background(c),
            "policy" to notes(c).isNotificationPolicyAccessGranted,
            "quietAt" to p.getString("quietAt", null),
            "visits" to JSONArray(visits(c)).toString(),
            "here" to seen?.takeIf { System.currentTimeMillis() - it.time < FRESH_MS }?.let { listOf(it.latitude, it.longitude) },
        )
    }

    // ---- the log of visits: on this phone only ----

    private fun visits(c: Context): List<JSONObject> = try {
        JSONArray(prefs(c).getString("visits", "[]")).let { a -> List(a.length()) { a.getJSONObject(it) } }
    } catch (e: Exception) {
        emptyList()
    }

    private fun saveVisits(c: Context, l: List<JSONObject>) = prefs(c).edit().putString("visits", JSONArray(l.takeLast(VISITS)).toString()).apply()

    /** [how]: what the phone did: "vibrate", "silent", "already" quiet, or "refused". */
    private fun logArrival(c: Context, name: String, how: String) =
        saveVisits(c, closed(c) + JSONObject().put("name", name).put("in", System.currentTimeMillis() - STAY_MS).put("how", how))

    /** Every visit with an end: only one can be going on. */
    private fun closed(c: Context) = visits(c).onEach { if (!it.has("out")) it.put("out", System.currentTimeMillis()) }

    /** Forgets the visits, except one that is going on. */
    fun clearVisits(c: Context) = saveVisits(c, visits(c).filter { !it.has("out") && inside(c).isNotEmpty() })

    fun configure(c: Context, enabled: Boolean, silent: Boolean, radius: Int) {
        prefs(c).edit().putBoolean("enabled", enabled).putBoolean("silent", silent).putInt("radius", radius).apply()
        if (!enabled) {
            // nobody watches for the leaving any more
            if (inside(c).isNotEmpty()) saveVisits(c, closed(c))
            prefs(c).edit().remove("inside").apply()
            soundBack(c)
        }
        register(c)
    }

    fun setOff(c: Context, id: String, off: Boolean) {
        save(c, list(c).onEach { if (it.getString("id") == id) it.put("off", off) })
        if (off) leave(c, listOf(id))
        register(c)
    }

    fun remove(c: Context, id: String) {
        leave(c, listOf(id))
        save(c, list(c).filter { it.getString("id") != id })
        register(c)
    }

    // ---- where are the masjids ----

    @SuppressLint("MissingPermission")
    private fun here(c: Context, done: (Location?) -> Unit) {
        if (!fine(c)) return done(null)
        LocationServices.getFusedLocationProviderClient(c)
            .getCurrentLocation(Priority.PRIORITY_HIGH_ACCURACY, CancellationTokenSource().token)
            .addOnCompleteListener {
                val l = if (it.isSuccessful) it.result else null
                if (l != null) seen = l
                done(l)
            }
    }

    /** Only finds out where the phone is, for the distances on the page. */
    fun where(c: Context, done: (String?) -> Unit) = here(c) { done(if (it == null) "place" else null) }

    /** Saves the masjid the phone is at now. */
    fun addHere(c: Context, name: String, done: (String?) -> Unit) = here(c) { l ->
        if (l == null) return@here done("place")
        val o = JSONObject().put("id", "own-${System.currentTimeMillis()}").put("name", name).put("lat", l.latitude).put("lng", l.longitude).put("own", true)
        save(c, list(c) + o)
        prefs(c).edit().putString("at", "${l.latitude},${l.longitude}").apply()
        register(c)
        done(null)
    }

    /** Looks up the masjids around the phone. [done] gets null, or what went wrong: "place" or "net". */
    fun find(c: Context, done: (String?) -> Unit) = here(c) { l -> if (l == null) done("place") else findAround(c, l, done) }

    fun findAround(c: Context, l: Location, done: (String?) -> Unit) {
        val main = Handler(Looper.getMainLooper())
        thread {
            val found = try {
                MasjidSearch("Auraaq", SEARCH_METRES).around(l.latitude, l.longitude)
            } catch (e: Exception) {
                null
            }
            main.post {
                if (found == null) return@post done("net")
                val old = list(c)
                val off = old.filter { it.optBoolean("off") }.map { it.getString("id") }.toSet()
                val own = old.filter { it.optBoolean("own") }
                val fresh = found.filter { f -> own.none { metres(it, f) < 60 } }.onEach { if (it.getString("id") in off) it.put("off", true) }
                save(c, own + fresh)
                prefs(c).edit().putString("at", "${l.latitude},${l.longitude}").apply()
                register(c)
                done(null)
            }
        }
    }

    private fun metres(a: JSONObject, b: JSONObject) = metres(a.getDouble("lat"), a.getDouble("lng"), b.getDouble("lat"), b.getDouble("lng"))
    private fun metres(a: Double, b: Double, x: Double, y: Double): Float = FloatArray(1).also { Location.distanceBetween(a, b, x, y, it) }[0]

    // ---- watching ----

    private fun watcher(c: Context): PendingIntent = PendingIntent.getBroadcast(
        c, 1, Intent(c, MasjidReceiver::class.java),
        PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0),
    )

    /** Tells Android which circles to watch. Needed again after a restart, an update of the app, or a change. */
    @SuppressLint("MissingPermission")
    fun register(c: Context) {
        val client = LocationServices.getGeofencingClient(c)
        val p = prefs(c)
        client.removeGeofences(watcher(c)).addOnCompleteListener {
            if (!p.getBoolean("enabled", false) || !fine(c) || !background(c)) return@addOnCompleteListener
            val at = p.getString("at", null)?.split(",")?.mapNotNull { it.toDoubleOrNull() }?.takeIf { it.size == 2 } ?: return@addOnCompleteListener
            val r = p.getInt("radius", 100).toFloat()
            val near = list(c).filter { !it.optBoolean("off") }.sortedBy { metres(at[0], at[1], it.getDouble("lat"), it.getDouble("lng")) }.take(MAX)
            val rings = near.map {
                Geofence.Builder().setRequestId(it.getString("id")).setCircularRegion(it.getDouble("lat"), it.getDouble("lng"), r)
                    .setExpirationDuration(Geofence.NEVER_EXPIRE).setLoiteringDelay(STAY_MS)
                    .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_DWELL or Geofence.GEOFENCE_TRANSITION_EXIT).build()
            } + Geofence.Builder().setRequestId(AREA).setCircularRegion(at[0], at[1], AREA_METRES)
                .setExpirationDuration(Geofence.NEVER_EXPIRE).setTransitionTypes(Geofence.GEOFENCE_TRANSITION_EXIT).build()
            client.addGeofences(
                GeofencingRequest.Builder().addGeofences(rings)
                    // also tell at once if the phone is already inside, or left while nobody was watching
                    .setInitialTrigger(GeofencingRequest.INITIAL_TRIGGER_DWELL or GeofencingRequest.INITIAL_TRIGGER_EXIT).build(),
                watcher(c),
            )
        }
    }

    fun onWatch(c: Context, intent: Intent, finished: () -> Unit) {
        val e = GeofencingEvent.fromIntent(intent)
        if (e == null || e.hasError() || !prefs(c).getBoolean("enabled", false)) return finished()
        val ids = e.triggeringGeofences.orEmpty().map { it.requestId }
        when (e.geofenceTransition) {
            Geofence.GEOFENCE_TRANSITION_DWELL -> arrive(c, ids.filter { it != AREA }, e.triggeringLocation)
            Geofence.GEOFENCE_TRANSITION_EXIT -> {
                leave(c, ids.filter { it != AREA })
                val l = e.triggeringLocation
                if (AREA in ids && l != null) return findAround(c, l) { finished() } // somewhere new: which masjids are here?
            }
        }
        finished()
    }

    // ---- quiet and back ----

    private fun inside(c: Context) = prefs(c).getStringSet("inside", emptySet())!!.toSet()

    private fun arrive(c: Context, ids: List<String>, at: Location?) {
        if (ids.isEmpty()) return
        val p = prefs(c)
        val before = inside(c)
        p.edit().putStringSet("inside", before + ids).apply()
        if (before.isNotEmpty()) return
        // circles can overlap: the nearest one is meant
        val known = list(c).filter { it.getString("id") in ids }
        val named = (if (at == null) known.firstOrNull() else known.minByOrNull { metres(at.latitude, at.longitude, it.getDouble("lat"), it.getDouble("lng")) })?.optString("name").orEmpty()
        logArrival(c, named, goQuiet(c, named.ifBlank { "the masjid" }))
    }

    /** Returns what was done, for the log. */
    private fun goQuiet(c: Context, name: String): String {
        val p = prefs(c)
        holdAdhan(c)
        val a = audio(c)
        if (a.ringerMode != AudioManager.RINGER_MODE_NORMAL) return "already" // already quiet: nothing to change, nothing to give back
        val silent = p.getBoolean("silent", false) && notes(c).isNotificationPolicyAccessGranted
        val mode = if (silent) AudioManager.RINGER_MODE_SILENT else AudioManager.RINGER_MODE_VIBRATE
        try {
            a.ringerMode = mode
        } catch (e: SecurityException) {
            return "refused"
        }
        p.edit().putString("quietAt", name).putInt("mode", mode).apply()
        tell(c, if (silent) "Phone is silent" else "Phone is on vibrate", "At $name. Your sound comes back when you leave.")
        return if (silent) "silent" else "vibrate"
    }

    private fun leave(c: Context, ids: List<String>) {
        val before = inside(c)
        if (before.isEmpty()) return
        val now = before - ids.toSet()
        prefs(c).edit().putStringSet("inside", now).apply()
        if (now.isEmpty()) {
            saveVisits(c, closed(c))
            soundBack(c)
        }
    }

    /** Gives the sound back, unless someone changed it since. */
    fun soundBack(c: Context) {
        val p = prefs(c)
        if (p.getString("quietAt", null) != null) {
            val a = audio(c)
            try {
                if (a.ringerMode == p.getInt("mode", -1)) a.ringerMode = AudioManager.RINGER_MODE_NORMAL
            } catch (_: SecurityException) {
            }
            p.edit().remove("quietAt").remove("mode").apply()
        }
        notes(c).cancel(NOTE)
        adhanBack(c)
    }

    private fun adhanIntent(c: Context, id: Int): PendingIntent? =
        PendingIntent.getBroadcast(c, id, Intent(c, AlarmReceiver::class.java), PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)

    /** Auraaq's own adhan plays like an alarm, even on a quiet phone: not inside a masjid. Only the next 90 minutes, so
     *  that a mistake can never cost tomorrow's Fajr. Other apps' alarms are not touched. */
    private fun holdAdhan(c: Context) = try {
        val now = System.currentTimeMillis()
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        AlarmStorage(c).getSavedAlarms().filter { it.dateTime.time in now..now + HOLD_MS }.forEach { a -> adhanIntent(c, a.id)?.let { am.cancel(it) } }
        prefs(c).edit().putBoolean("held", true).apply()
    } catch (_: Exception) {
    }

    /** The app was opened inside a masjid: the alarm plugin arms its saved alarms again, and would ring a held one late. */
    fun opened(c: Context) {
        if (inside(c).isEmpty()) return
        dropPassed(c)
        Handler(Looper.getMainLooper()).postDelayed({ if (inside(c).isNotEmpty()) holdAdhan(c) }, 15_000)
    }

    private fun dropPassed(c: Context) = try {
        val now = System.currentTimeMillis()
        if (prefs(c).getBoolean("held", false)) {
            val s = AlarmStorage(c)
            s.getSavedAlarms().filter { it.dateTime.time in now - HOLD_MS..now }.forEach { a -> if (a.id !in AlarmService.ringingAlarmIds) s.unsaveAlarm(a.id) }
        }
        Unit
    } catch (_: Exception) {
    }

    private fun adhanBack(c: Context) = try {
        dropPassed(c)
        if (prefs(c).getBoolean("held", false)) {
            val now = System.currentTimeMillis()
            AlarmStorage(c).getSavedAlarms().filter { it.dateTime.time in now + 10_000..now + 2 * HOLD_MS }.forEach { AlarmScheduler.schedule(c, it) }
            prefs(c).edit().putBoolean("held", false).apply()
        }
        Unit
    } catch (_: Exception) {
    }

    private fun tell(c: Context, title: String, text: String) {
        val n = notes(c)
        if (Build.VERSION.SDK_INT >= 26) n.createNotificationChannel(NotificationChannel(CHANNEL, "Quiet at the masjid", NotificationManager.IMPORTANCE_LOW))
        val open = c.packageManager.getLaunchIntentForPackage(c.packageName)?.let { PendingIntent.getActivity(c, 2, it, PendingIntent.FLAG_IMMUTABLE) }
        val undo = PendingIntent.getBroadcast(c, 3, Intent(c, MasjidReceiver::class.java).setAction(UNDO), PendingIntent.FLAG_IMMUTABLE)
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) android.app.Notification.Builder(c, CHANNEL) else android.app.Notification.Builder(c)
        @Suppress("DEPRECATION")
        n.notify(NOTE, b.setSmallIcon(R.drawable.ic_stat_auraaq).setContentTitle(title).setContentText(text).setContentIntent(open).addAction(0, "Sound on now", undo).build())
    }
}

class MasjidReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val c = context.applicationContext
        when (intent.action) {
            MasjidQuiet.UNDO -> MasjidQuiet.soundBack(c) // still "inside", so it does not go quiet again on this visit
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> MasjidQuiet.register(c)
            else -> {
                val wait = goAsync()
                MasjidQuiet.onWatch(c, intent) { wait.finish() }
            }
        }
    }
}
