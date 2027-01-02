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
import android.os.SystemClock
import com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver
import com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver
import com.gdelataillade.alarm.alarm.AlarmReceiver
import com.gdelataillade.alarm.alarm.AlarmService
import com.gdelataillade.alarm.services.AlarmScheduler
import com.gdelataillade.alarm.services.AlarmStorage
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.location.CurrentLocationRequest
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofenceStatusCodes
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import kotlin.concurrent.thread
import org.json.JSONArray
import org.json.JSONObject

/**
 * The phone goes quiet at a masjid and gets its sound back on leaving: one message on arriving, one on leaving, once a prayer.
 *
 * It looks only at prayer time (the app sends these times), and as long as a visit goes on. Then MasjidWatch waits for the
 * phone to move (a sensor that costs next to nothing tells it) and looks the more often the closer a masjid is.
 *
 * Two circles: within [CLOSE] of a masjid it looks every second, within [QUIET] the phone goes quiet at once, and outside
 * [QUIET] the sound is back. [PRAYED_MS] inside are the prayer. On Friday, until Jumu'ah is over, the large circle counts
 * for both: those masjids are large, and nothing may ring in the prayer.
 *
 * A phone that lies still, as at home, is not looked for. Every few minutes there is a look in any case.
 * Once a visit is over, nothing runs until the next prayer.
 * Rules: a phone that is already quiet is left alone, and sound comes back only if nobody changed it meanwhile.
 */
object MasjidQuiet {
    private const val PREFS = "auraaq_masjid"
    const val NEAR = 500 // metres: farther masjids do not matter
    private const val SEARCH_METRES = 1500 // the open map is told the place only to about 1 km, so it is asked for more
    private const val CLOSE = 50 // metres: from here on it looks every second
    private const val QUIET = 20 // metres: this is the masjid
    private const val LARGE = 80f // metres from its point on the map a masjid may still reach
    private const val RING = 100 // metres around the circle where the watching begins
    private const val STILL = 40f // metres: less is not walking
    private const val REST_MS = 3 * 60_000L
    private const val LIST_MS = 7 * 24 * 60 * 60_000L // the map may know more by then
    private const val STAY_MS = 60_000 // passing by is not a visit
    private const val MAX = 90 // Android allows an app 100
    private const val OLD_CHANNEL = "masjid_quiet"
    private const val VISIT = "masjid_visit" // arriving and leaving: shown at once, with a short buzz and no sound
    private const val LEFT = "masjid_left"
    private const val WATCH = "masjid_watch" // everything else: silently
    const val NOTE = 0x3a51e // one place for watching and for the visit, shared with MasjidWatch
    private const val NOTE_LEFT = 0x3a51d
    private const val BACK_MS = 10 * 60_000L // back at the same masjid this soon: the same visit
    private const val PRAYED_MS = 7 * 60_000L // a visit this long was the prayer
    private const val AT_HOME = 100f
    private const val THERE_MS = 5 * 60_000L // shorter is passing by, not praying there
    private const val LOOK_MS = 150_000L // a look counts for the time since the last one, but not for longer
    private const val SPOTS = 200
    private const val NOTE_FRIDAY = 0x3a51f
    private const val NOTE_ASK = 0x3a520
    private const val STOP_MS = 110_000L // so long at one place is a stop, a red light is not
    private const val KNOWN_NO = 80f // metres around a place where the answer was no
    private const val ASK_MS = 25 * 60_000L // a question nobody answers goes away
    private const val HOLD_MS = 90 * 60_000L
    private const val VISITS = 200
    private const val FRESH_MS = 10 * 60_000L

    /** Where the phone was when the app last asked; kept in memory only. */
    private var seen: Location? = null
    const val UNDO = "app.auraaq.MASJID_RING_AGAIN"
    const val STAYED = "app.auraaq.MASJID_STAYED"
    const val PRAYED = "app.auraaq.MASJID_PRAYED"
    const val AGAIN = "app.auraaq.MASJID_WATCH_AGAIN" // used by older versions
    const val NOT_HERE = "app.auraaq.MASJID_NOT_HERE"
    const val PRAYED_THERE = "app.auraaq.MASJID_PRAYED_THERE"
    const val NOT_THERE = "app.auraaq.MASJID_NOT_THERE"
    const val YES = "app.auraaq.MASJID_YES"
    const val NO = "app.auraaq.MASJID_NO"
    const val TICK = "app.auraaq.MASJID_LOOK"
    private const val TICK_MS = 5 * 60_000L
    private const val NEAR_TICK_MS = 2 * 60_000L
    private const val LONG_MS = 3 * 60 * 60_000L // no stay is longer: the leaving was missed
    private const val LIST_AGAIN_MS = 60_000L
    private const val MOVING_MS = 90_000L // the sensor speaks once in a while, not all the time, when its owner walks
    private const val NOTES = "scheduled_notifications" // where flutter_local_notifications keeps what it has planned
    private const val RECENT_MS = 5 * 60_000L
    private const val AHEAD_S = 3 // what a look and the phone need until it is quiet
    private const val STEP_MS = 5_000L // steps come twice a second
    private const val HUSH_MS = 10_000L

    /** The time; tests set their own. */
    internal var now: () -> Long = System::currentTimeMillis
    internal var ticks: () -> Long = SystemClock::elapsedRealtime

    /** Outside for sure: also if the phone is wrong by as much as it says it may be. */
    private fun outside(metres: Float, accuracy: Float, limit: Int = QUIET) = metres - accuracy > limit

    /** How wrong a look may be: what the phone says, and more where it is unsure, as it is indoors. */
    private fun doubt(l: Location) = l.accuracy + maxOf(0f, l.accuracy - 10)

    private const val FIXED_MS = 90_000L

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
            "list" to JSONArray(list(c)).toString(),
            "fine" to fine(c),
            "background" to background(c),
            "policy" to notes(c).isNotificationPolicyAccessGranted,
            "notes" to (Build.VERSION.SDK_INT < 24 || notes(c).areNotificationsEnabled()),
            "quietAt" to p.getString("quietAt", null),
            "watch" to p.getString("watch", ""),
            "ask" to p.getBoolean("ask", true),
            "visits" to JSONArray(visits(c)).toString(),
            "home" to home(c)?.toList(),
            "here" to seen?.takeIf { this.now() - it.time < FRESH_MS }?.let { listOf(it.latitude, it.longitude) },
        )
    }

    private fun home(c: Context): DoubleArray? = prefs(c).getString("home", null)?.split(',')?.mapNotNull { it.toDoubleOrNull() }?.takeIf { it.size == 2 }?.toDoubleArray()

    /** Where its owner lives, as "lat,lng"; empty: not marked. At home a masjid next door is not a visit. */
    fun setHome(c: Context, place: String) {
        prefs(c).edit().putString("home", place.ifEmpty { null }).apply()
        val l = seen
        if (l != null && now() - l.time < FRESH_MS && atHome(c, l) && inside(c).isNotEmpty()) {
            leave(c, inside(c).toList(), say = false)
            show(c)
        }
    }

    /** At home: nearer to it than to any masjid. */
    private fun atHome(c: Context, l: Location): Boolean {
        val h = home(c) ?: return false
        val m = metres(l.latitude, l.longitude, h[0], h[1])
        return m <= AT_HOME && list(c).all { it.optBoolean("off") || metres(l.latitude, l.longitude, it.getDouble("lat"), it.getDouble("lng")) > m }
    }

    // ---- a prayer at the masjid counts as prayed ----

    /** Places in or near a masjid that its owner told of: "in" it, or not (the restaurant next door). */
    private fun spots(c: Context): List<JSONObject> = try {
        JSONArray(prefs(c).getString("spots", "[]")).let { a -> List(a.length()) { a.getJSONObject(it) } }
    } catch (e: Exception) {
        emptyList()
    }

    private fun spot(c: Context, lat: Double, lng: Double, isIn: Boolean) {
        val o = JSONObject().put("lat", lat).put("lng", lng).put("in", isIn)
        prefs(c).edit().putString("spots", JSONArray((spots(c).filter { metres(it, o) > QUIET / 2 } + o).takeLast(SPOTS)).toString()).apply()
    }

    /** Metres to each masjid: to its point on the map, or to a place in it where its owner said they pray, or sit now. */
    private fun reach(c: Context, lat: Double, lng: Double): Map<String, Float> {
        fun far(o: JSONObject) = metres(lat, lng, o.getDouble("lat"), o.getDouble("lng"))
        val mine = spots(c).filter { it.getBoolean("in") }
        val seat = three(c, "seat")
        val now = inside(c)
        return list(c).associate { m ->
            val id = m.getString("id")
            var d = far(m)
            for (o in mine) if (metres(o, m) <= LARGE) d = minOf(d, far(o))
            if (seat != null && id in now) d = minOf(d, metres(lat, lng, seat[0], seat[1]))
            id to d
        }
    }

    private fun reach(c: Context, l: Location) = reach(c, l.latitude, l.longitude)

    /** In a masjid itself (true), at a place next to it that its owner said is none (false), or unknown (null). */
    private fun inIt(c: Context, lat: Double, lng: Double): Boolean? {
        fun far(o: JSONObject) = metres(lat, lng, o.getDouble("lat"), o.getDouble("lng"))
        spots(c).minByOrNull { far(it) }?.takeIf { far(it) <= QUIET }?.let { return it.getBoolean("in") }
        return if (list(c).any { !it.optBoolean("off") && far(it) <= QUIET }) true else null
    }

    /**
     * One look during a visit. A single one is wrong by some metres, so the place is the mean of the last few; the time
     * within [QUIET] of the masjid is added up as "near", the rest as "beside", each prayer anew.
     */
    private fun count(c: Context, l: Location) {
        val all = visits(c)
        val v = all.lastOrNull()?.takeIf { !it.has("out") } ?: return
        val now = this.now()
        val w = current(c)
        val prayer = w?.let { PrayerWidget.prayerOf(c, it[0], it[1]) }
        if (v.optString("of") != (prayer?.first ?: "")) v.put("of", prayer?.first ?: "").put("near", 0).put("beside", 0)
        val n = minOf(v.optInt("n"), 11)
        val lat = if (n == 0) l.latitude else (v.getDouble("lat") * n + l.latitude) / (n + 1)
        val lng = if (n == 0) l.longitude else (v.getDouble("lng") * n + l.longitude) / (n + 1)
        val passed = if (v.has("at")) (now - v.getLong("at")).coerceIn(0, LOOK_MS) else 0
        v.put("lat", lat).put("lng", lng).put("n", n + 1).put("at", now)
        if (prayer != null && now >= prayer.third) {
            val key = if (inIt(c, lat, lng) ?: reach(c, lat, lng).any { (id, m) -> id in inside(c) && m <= QUIET }) "near" else "beside"
            v.put(key, v.optLong(key) + minOf(passed, now - prayer.third))
            // it was the prayer: the next time this place is the masjid at once, wherever its point on the map is
            if (key == "near" && v.optLong("near") >= PRAYED_MS && !v.optBoolean("kept") && v.has("slat")) {
                v.put("kept", true)
                if (inIt(c, v.getDouble("slat"), v.getDouble("slng")) != false) spot(c, v.getDouble("slat"), v.getDouble("slng"), true)
            }
        }
        // where they sit, from all looks but those on the way: to be remembered if its owner says what this place is
        if (!senses(c) || ticks() - moved >= 8000) {
            val k = v.optInt("sits")
            v.put("slat", if (k == 0) l.latitude else (v.getDouble("slat") * k + l.latitude) / (k + 1))
            v.put("slng", if (k == 0) l.longitude else (v.getDouble("slng") * k + l.longitude) / (k + 1)).put("sits", k + 1)
        }
        saveVisits(c, all)
        if (prayer != null) markPrayed(c)
    }

    /** Marks the prayer of this time as prayed once its owner has been long enough in a masjid itself; an answer is never changed. */
    fun markPrayed(c: Context) {
        val now = this.now()
        val w = windows(c, all = true).lastOrNull { it[0] <= now } ?: return
        val (what, ask) = PrayerWidget.prayerOf(c, w[0], w[1]) ?: return
        if (visits(c).none { it.optString("of") == what && it.optLong("near") >= PRAYED_MS }) return
        if (prefs(c).getString("there", null) == what) return
        val open = PrayerWidget.marked(c, what) == null
        // "marked" only when it was ticked here: a tick its owner made is theirs
        prefs(c).edit().putString("there", what).apply { if (open) putString("marked", what) }.apply()
        if (open) PrayerWidget.answer(c, "prayed", what, ask)
        PrayerWidget.answer(c, "masjid", what, 0) // for the prayer record; the app keeps it only with a prayed one
        if (!open) return
        PrayerVoice.check(c)
        PrayerVoice.plan(c)
        PrayerVoice.heard?.invoke()
    }

    /** For the widget and the always-on screen. [name]: the masjid the owner is at, null outside. */
    class Sound(val name: String?, val text: String, val icon: Int)

    /** Null while "Quiet at the masjid" is off. */
    fun sound(c: Context): Sound? {
        if (!prefs(c).getBoolean("enabled", false)) return null
        val visit = if (inside(c).isNotEmpty()) going(c) else null
        val (word, icon) = when (audio(c).ringerMode) {
            AudioManager.RINGER_MODE_NORMAL -> "Sound on" to R.drawable.state_sound
            AudioManager.RINGER_MODE_VIBRATE -> "On vibrate" to R.drawable.state_vibrate
            else -> "Silent" to R.drawable.state_silent
        }
        if (visit == null) return Sound(null, word, icon)
        val name = placed(visit.optString("name")).replaceFirstChar { it.uppercase() }
        return Sound(name, "$name · ${word.lowercase()}", icon)
    }

    private var last: String? = null

    /** Tells the widget when that has changed. */
    fun told(c: Context) {
        val now = sound(c)?.text
        if (now == last) return
        last = now
        PrayerWidget.refreshAll(c)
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
        saveVisits(c, closed(c) + JSONObject().put("name", name).put("in", this.now()).put("how", how))

    /** Every visit with an end: only one can be going on. */
    private fun closed(c: Context) = visits(c).onEach { if (!it.has("out")) it.put("out", this.now()) }

    /** Forgets the visits, except one that is going on. */
    fun clearVisits(c: Context) = saveVisits(c, visits(c).filter { !it.has("out") && inside(c).isNotEmpty() })

    fun configure(c: Context, enabled: Boolean, silent: Boolean) {
        prefs(c).edit().putBoolean("enabled", enabled).putBoolean("silent", silent).remove("radius").apply()
        if (!enabled) {
            // nobody watches for the leaving any more
            if (inside(c).isNotEmpty()) saveVisits(c, closed(c))
            prefs(c).edit().remove("inside").remove("entered").apply()
            soundBack(c)
            forgetQuestion(c)
        }
        register(c)
        told(c)
    }

    fun setOff(c: Context, id: String, off: Boolean) {
        save(c, list(c).onEach { if (it.getString("id") == id) it.put("off", off) })
        if (off) leave(c, listOf(id), say = false)
        register(c)
    }

    fun remove(c: Context, id: String) {
        leave(c, listOf(id), say = false)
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
    fun where(c: Context, done: (String?) -> Unit) = here(c) { l ->
        if (l == null) return@here done("place")
        look(c, l, wait = true)
        // somewhere else than the list is about: ask the map again, if it was ever asked
        if (prefs(c).getString("at", null) != null && stale(c, l)) findAround(c, l, done) else done(null)
    }

    private fun at(c: Context) = prefs(c).getString("at", null)?.split(",")?.mapNotNull { it.toDoubleOrNull() }?.takeIf { it.size == 2 }

    /** The list is about another place, or was made by an older app; from the internet: old. */
    private fun stale(c: Context, l: Location): Boolean {
        val at = at(c) ?: return true
        val p = prefs(c)
        if (metres(l.latitude, l.longitude, at[0], at[1]) > 700 || p.getInt("listOf", 0) != version(c)) return true
        return p.getBoolean("online", true) && this.now() - p.getLong("asked", 0) > LIST_MS
    }

    @Suppress("DEPRECATION")
    private fun version(c: Context) = try {
        c.packageManager.getPackageInfo(c.packageName, 0).versionCode
    } catch (_: Exception) {
        0
    }

    /** Saves the masjid the phone is at now. */
    fun addHere(c: Context, name: String, done: (String?) -> Unit) = here(c) { l ->
        if (l == null) return@here done("place")
        add(c, l, name)
        done(null)
    }

    private fun add(c: Context, l: Location, name: String) {
        val o = JSONObject().put("id", "own-${this.now()}").put("name", name).put("lat", l.latitude).put("lng", l.longitude).put("own", true)
        // it may be on the list already, without its name
        save(c, list(c).filter { it.optBoolean("own") || it.getString("id") in inside(c) || metres(it, o) >= 60 } + o)
        saveAsked(c, asked(c).filter { metres(it, o) > KNOWN_NO })
        forgetQuestion(c)
        look(c, l, here = true) // before the watching is planned: a visit goes on until the leaving
        register(c)
    }

    /** Masjids from a file or by their place: those its owner has already are left as they are. */
    fun addAll(c: Context, json: String) {
        val a = JSONArray(json)
        val now = this.now()
        val all = list(c).toMutableList()
        for (i in 0 until a.length()) {
            val m = a.getJSONObject(i)
            val o = JSONObject().put("id", "own-$now-$i").put("name", m.optString("name")).put("lat", m.getDouble("lat")).put("lng", m.getDouble("lng")).put("own", true)
            if (m.optBoolean("off")) o.put("off", true)
            if (all.any { it.optBoolean("own") && metres(it, o) < 30 }) continue
            all.removeAll { !it.optBoolean("own") && it.getString("id") !in inside(c) && metres(it, o) < 60 }
            all += o
        }
        save(c, all)
        register(c)
    }

    private fun carried(c: Context) = MasjidList(java.io.File(c.filesDir, "masjids"), version(c)) { c.assets.open("masjids.bin") }

    /** Once a month the list itself is fetched anew; the masjids around are then looked up again. */
    fun renew(c: Context) {
        if (!prefs(c).contains("at")) return // not used so far
        thread { if (carried(c).renew(now())) prefs(c).edit().putInt("listOf", 0).apply() }
    }

    /** Names a masjid its owner added. */
    fun rename(c: Context, id: String, name: String) =
        save(c, list(c).onEach { if (it.getString("id") == id && it.optBoolean("own")) it.put("name", name) })

    // ---- a masjid that is on no list: ask once ----

    fun setAsk(c: Context, on: Boolean) {
        prefs(c).edit().putBoolean("ask", on).apply()
        if (!on) forgetQuestion(c)
    }

    /** Places it asked about: [n] times without an answer, or "no". */
    private fun asked(c: Context): List<JSONObject> = try {
        JSONArray(prefs(c).getString("asked2", "[]")).let { a -> List(a.length()) { a.getJSONObject(it) } }
    } catch (e: Exception) {
        emptyList()
    }

    private fun saveAsked(c: Context, l: List<JSONObject>) = prefs(c).edit().putString("asked2", JSONArray(l.takeLast(200)).toString()).apply()

    private fun three(c: Context, key: String) = prefs(c).getString(key, null)?.split(",")?.mapNotNull { it.toDoubleOrNull() }?.takeIf { it.size == 3 }

    private fun forgetQuestion(c: Context) {
        prefs(c).edit().remove("question").apply()
        notes(c).cancel(NOTE_ASK)
    }

    /** Whether [wonder] waits to see that the phone stays where it is. */
    private var wondering = false

    /** At prayer time the phone has stopped at a place where no masjid is known: is it one? Once a prayer at most, never
     *  again where the answer was no, and not a third time where nobody answered. */
    internal fun wonder(c: Context, l: Location) {
        wondering = false
        val p = prefs(c)
        val now = this.now()
        val q = three(c, "question")
        if (q != null && metres(q[0], q[1], l.latitude, l.longitude) - l.accuracy > KNOWN_NO) forgetQuestion(c) // gone from there
        if (!p.getBoolean("ask", true) || inside(c).isNotEmpty() || l.accuracy > 60 || atHome(c, l)) return
        val s = three(c, "stop")
        if (l.speed >= 2 || s == null || now - s[2] > 3 * 60 * 60_000L || metres(s[0], s[1], l.latitude, l.longitude) > maxOf(STILL, l.accuracy)) {
            p.edit().putString("stop", "${l.latitude},${l.longitude},$now").apply()
            wondering = l.speed < 2
            return
        }
        val w = current(c) ?: return
        if (p.getLong("askedAt", 0) == w[0] || prayed(c, w)) return
        // beside one that is known: a large masjid, or the shop next door? Within it, or where it was switched off, no question
        val far = reach(c, l)
        val beside = list(c).filter { far[it.getString("id")]!! <= CLOSE }.minByOrNull { far[it.getString("id")]!! }
        if (beside != null && (beside.optBoolean("off") || far[beside.getString("id")]!! <= QUIET)) return
        val before = asked(c).firstOrNull { metres(l.latitude, l.longitude, it.getDouble("lat"), it.getDouble("lng")) <= KNOWN_NO }
        if (before != null && (before.optBoolean("no") || before.optInt("n") >= 2)) return
        if (now - s[2] < STOP_MS) {
            wondering = true
            return
        }
        val here = (before ?: JSONObject().put("lat", l.latitude).put("lng", l.longitude)).also { it.put("n", it.optInt("n") + 1) }
        saveAsked(c, asked(c).filter { metres(it, here) > 0 } + here)
        p.edit().putLong("askedAt", w[0]).putString("question", "${l.latitude},${l.longitude},$now").apply()
        val b = (if (beside == null) note(c, true, "Are you at a masjid?", "This place is not on the list. Tap Yes: your phone goes quiet, now and every time you come here.")
        else note(c, true, "Are you in ${placed(beside.optString("name"))}?", "You are beside it on the map. Tap Yes: your phone goes quiet, now and every time you sit here.")).setAutoCancel(true)
        for ((label, action, code) in listOf(Triple("Yes", YES, 8), Triple("No", NO, 9))) {
            val pi = PendingIntent.getBroadcast(c, code, Intent(c, MasjidReceiver::class.java).setAction(action), PendingIntent.FLAG_IMMUTABLE)
            @Suppress("DEPRECATION")
            b.addAction(0, label, pi)
        }
        if (Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(ASK_MS)
        notes(c).notify(NOTE_ASK, b.build())
    }

    /** The answer to [wonder]. The place is where it asked, not where the phone is by now. */
    fun answer(c: Context, yes: Boolean) {
        val q = three(c, "question")
        forgetQuestion(c)
        if (q == null) return
        val l = Location("asked").apply { latitude = q[0]; longitude = q[1]; accuracy = 20f; time = now() }
        val far = reach(c, l)
        val known = list(c).any { !it.optBoolean("off") && far[it.getString("id")]!! <= CLOSE }
        if (known) spot(c, l.latitude, l.longitude, yes)
        if (yes && known) {
            look(c, l, here = true)
            register(c)
        } else if (yes) add(c, l, "")
        else saveAsked(c, asked(c).onEach { if (metres(l.latitude, l.longitude, it.getDouble("lat"), it.getDouble("lng")) <= KNOWN_NO) it.put("no", true) })
    }

    /** Looks up the masjids around the phone. [done] gets null, or what went wrong: "place" or "net". */
    fun find(c: Context, done: (String?) -> Unit) = here(c) { l -> if (l == null) done("place") else findAround(c, l, done) }

    /** The list that comes with the app answers, without internet. Only where it knows nothing, the open map is asked. */
    fun findAround(c: Context, l: Location, done: (String?) -> Unit) {
        val main = Handler(Looper.getMainLooper())
        thread {
            val own = try {
                MasjidFile { carried(c).open() }.around(l.latitude, l.longitude, SEARCH_METRES)
            } catch (e: Exception) {
                null
            }
            val found = own ?: try {
                MasjidSearch("Auraaq", SEARCH_METRES).around(l.latitude, l.longitude)
            } catch (e: Exception) {
                null
            }
            main.post {
                if (found == null) return@post done("net")
                prefs(c).edit().putBoolean("online", own == null).putInt("listOf", version(c)).remove("google").apply()
                keep(c, l, found)
                look(c, l, wait = true)
                register(c)
                done(null)
            }
        }
    }

    /** The new list, with what its owner added or switched off, and with a masjid whose visit goes on. */
    internal fun keep(c: Context, l: Location, found: List<JSONObject>) {
        val old = list(c)
        val off = old.filter { it.optBoolean("off") }
        val stays = old.filter { it.optBoolean("own") || it.getString("id") in inside(c) }
        val fresh = found.filter { f -> stays.none { it.getString("id") == f.getString("id") || metres(it, f) < 60 } }
            .onEach { f -> if (off.any { it.getString("id") == f.getString("id") || metres(it, f) < 40 }) f.put("off", true) }
        // those switched off elsewhere are remembered, so that home stays home after a journey
        val away = off.filter { o -> !o.optBoolean("own") && (stays + fresh).none { it.getString("id") == o.getString("id") || metres(it, o) < 40 } }
        save(c, stays + fresh + away)
        prefs(c).edit().putString("at", "${l.latitude},${l.longitude}").putLong("asked", this.now()).apply()
    }

    private fun metres(a: JSONObject, b: JSONObject) = metres(a.getDouble("lat"), a.getDouble("lng"), b.getDouble("lat"), b.getDouble("lng"))
    private fun metres(a: Double, b: Double, x: Double, y: Double): Float = FloatArray(1).also { Location.distanceBetween(a, b, x, y, it) }[0]

    // ---- watching ----

    private fun watcher(c: Context): PendingIntent = PendingIntent.getBroadcast(
        c, 1, Intent(c, MasjidReceiver::class.java),
        PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0),
    )

    /** The times to watch, [start, end, 1 on Friday noon, when the prayer at a masjid is over], soonest first. */
    private fun windows(c: Context, all: Boolean = false): List<LongArray> = try {
        JSONArray(prefs(c).getString("windows", "[]")).let { a -> List(a.length()) { i -> a.getJSONArray(i).let { longArrayOf(it.getLong(0), it.getLong(1), it.optLong(2), it.optLong(3)) } } }
    } catch (e: Exception) {
        emptyList()
    }.filter { all || (it[1] > this.now() && it[0] != prefs(c).getLong("done", 0)) }

    /** The app's prayer times for the coming weeks. */
    fun setWindows(c: Context, json: String) {
        if (prefs(c).getString("windows", "") == json) return
        prefs(c).edit().putString("windows", json).apply()
        register(c)
    }

    /** The prayer whose time it is, if any. */
    private fun current(c: Context) = windows(c).firstOrNull()?.takeIf { it[0] <= this.now() }
    private fun watchNow(c: Context) = inside(c).isNotEmpty() || current(c) != null

    /** Its owner said that this prayer is done, wherever it was. */
    private fun ticked(c: Context, w: LongArray) = PrayerWidget.prayerOf(c, w[0], w[1])?.first?.let { PrayerWidget.marked(c, it) } == true

    /** Prayed: nothing more to look for until the next prayer. */
    private fun finish(c: Context) {
        val w = current(c) ?: return
        if (inside(c).isNotEmpty()) return
        // out for a moment, or the phone is mistaken: until the prayer at the masjid is over it may still go back
        val v = visits(c).lastOrNull()?.takeIf { prayed(c, w) }
        val over = v != null && ((w[3] > 0 && this.now() >= w[3]) || this.now() - v.getLong("out") > BACK_MS)
        if (over || (v == null && ticked(c, w))) prefs(c).edit().putLong("done", w[0]).apply()
    }

    private fun prayed(c: Context, w: LongArray): Boolean {
        val v = visits(c).lastOrNull() ?: return false
        if (!v.has("out") || v.getLong("out") < w[0]) return false
        return v.optLong("near") >= PRAYED_MS
    }

    /** Metres to the nearest masjid at the last look. */
    private var nearest: Float? = null

    /** Where the phone last settled, and since when. */
    private var still: Location? = null
    private var stillSince = 0L

    private fun placed(c: Context, l: Location) {
        seen = l
        val far = reach(c, l)
        nearest = list(c).filter { !it.optBoolean("off") }.minOfOrNull { far[it.getString("id")]!! } ?: Float.MAX_VALUE
        val s = still
        if (s == null || metres(s.latitude, s.longitude, l.latitude, l.longitude) > maxOf(STILL, l.accuracy)) {
            still = l
            stillSince = this.now()
        }
    }

    private var track = MasjidTrack()

    /** Whether the phone can say that it is being carried; tests set their own. */
    internal var senses: (Context) -> Boolean = { c -> MasjidWatch.sensor(c) != null }
    private var moved = -MOVING_MS

    fun carried() {
        moved = ticks()
    }

    /** Whether steps can be told just now; tests set their own. */
    internal var counts: () -> Boolean = { MasjidWatch.counting }
    private var stepped = -MOVING_MS

    /** A step, among several in a row. */
    fun step() {
        stepped = ticks()
        moved = stepped
    }

    /** On foot right now. The place alone never ends a visit: indoors it is wrong by 10 to 40 metres. */
    private fun walks(c: Context) = if (counts()) ticks() - stepped < STEP_MS else moving(c)

    /** So close to a masjid that the steps are listened to. */
    fun close(c: Context) = inside(c).isNotEmpty() || (current(c) != null && (nearest ?: Float.MAX_VALUE) <= CLOSE)

    private fun moving(c: Context) = !senses(c) || ticks() - moved < MOVING_MS

    /** Milliseconds between two looks of [MasjidWatch]: 0 to wait until the phone moves, null when it may stop. */
    fun pace(c: Context): Long? {
        if (!prefs(c).getBoolean("enabled", false) || !fine(c)) return null
        if (inside(c).isNotEmpty()) return if (outs > 0 || (walks(c) && (counts() || senses(c)))) 1000L else if (counts() || senses(c)) 4000L else 2000L
        if (current(c) == null) return null
        val m = nearest ?: return 3000L
        val rests = this.now() - stillSince > REST_MS
        if (m <= CLOSE + 2 * RING && !(rests && (m > CLOSE || senses(c)))) return if (m <= CLOSE) 1000L else 3000L
        if (!senses(c)) return null
        // the farther, the longer it takes to get there, even in a car
        return if (moving(c)) ((m - CLOSE) / 15 * 1000).toLong().coerceIn(if (m <= CLOSE) 1000L else 3000L, 30_000L) else 0L
    }

    /** Close to a masjid and walking there? Then [MasjidWatch] takes over. */
    internal fun approaching(c: Context, l: Location): Boolean {
        val p = prefs(c)
        val m = nearest ?: return false
        if (inside(c).isNotEmpty() || m <= CLOSE) return true
        val rest = p.getString("rest", null)?.split(",")?.mapNotNull { it.toDoubleOrNull() }?.takeIf { it.size == 2 }
        val moved = rest == null || metres(rest[0], rest[1], l.latitude, l.longitude) > maxOf(60f, l.accuracy)
        if (moved) rested(c, l)
        return moved && rest != null && m <= CLOSE + RING && l.speed < 5
    }

    private fun rested(c: Context, l: Location) = prefs(c).edit().putString("rest", "${l.latitude},${l.longitude}").apply()

    private var outs = 0

    /** Jumu'ah, until it is over: large masjids, full to the street. Only who is far away has left. */
    private fun jumuah(c: Context) = current(c)?.let { it[2] == 1L && (it[3] == 0L || this.now() < it[3]) } == true

    /** The looks of the last minutes. */
    private val recent = ArrayDeque<Pair<Long, Location>>()

    private fun mean(l: List<Location>) = Location(l.last()).apply { latitude = l.sumOf { it.latitude } / l.size; longitude = l.sumOf { it.longitude } / l.size }

    /** Inside the small circle: quiet at once. Two looks have to agree, and whoever drives by is not there. */
    private fun arriving(c: Context, l: Location) {
        val now = this.now()
        while (recent.isNotEmpty() && (now - recent.first().first > RECENT_MS || now < recent.first().first)) recent.removeFirst()
        recent.addLast(now to l)
        if (inside(c).isNotEmpty() || current(c) == null || l.accuracy > 2 * QUIET || track.riding(now)) return
        val walking = if (counts()) walks(c) else !senses(c) || ticks() - moved < 20_000
        val last = recent.takeLast(3).filter { now - it.first <= 20_000 }
        // a phone that lies still drifts on the map: there its mean place counts, else lunch next door would be a visit
        val sitting = if (counts()) recent.filter { ticks() - stepped >= now - it.first } else recent.toList()
        val at = if (walking) last else sitting.takeIf { it.isNotEmpty() && now - it.first().first >= 30_000 } ?: return
        val open = list(c).filter { !it.optBoolean("off") }.map { it.getString("id") }
        // on the way to it: one look is enough, and where they will be when the phone has become quiet is what counts
        if (walking && l.accuracy <= 20) {
            val d = reach(c, l)
            val was = recent.lastOrNull { now - it.first in 3_000..9_000 }?.let { (t, o) -> reach(c, o) to (now - t) / 1000f }
            if (was != null) {
                val soon = open.filter { id ->
                    val rate = (was.first[id]!! - d[id]!!) / was.second
                    rate > .5f && d[id]!! - minOf(rate, 1.6f) * AHEAD_S <= QUIET + 2
                }
                if (soon.isNotEmpty()) return arrive(c, soon, l)
            }
        }
        if (at.size < 2) return
        val place = mean(at.map { it.second })
        val far = reach(c, place)
        val close = if (walking) reach(c, l) else far
        // indoors the place gets vague: then a few metres more are still the masjid
        val edge = if (walking) QUIET + 2 + ((l.accuracy - 10) / 2).coerceIn(0f, 8f) else QUIET.toFloat()
        val there = open.filter { far[it]!! <= edge && close[it]!! <= edge }
        if (there.isNotEmpty()) return arrive(c, there, l)
        // on Friday a row at the far end, or outside, is the masjid too
        if (!jumuah(c) || !track.settled(now)) return
        val rows = open.filter { far[it]!! <= CLOSE }
        if (rows.isEmpty()) return
        arrive(c, rows, l)
        if (inside(c).isNotEmpty()) prefs(c).edit().putString("seat", "${place.latitude},${place.longitude},$now").apply()
    }

    /** While driving, the list is soon about another place. */
    private var refreshed = -LIST_AGAIN_MS

    private fun follow(c: Context, l: Location) {
        if (inside(c).isNotEmpty() || current(c) == null || ticks() - refreshed < LIST_AGAIN_MS || !stale(c, l)) return
        refreshed = ticks()
        findAround(c, l) {}
    }

    /** When [fix] last ran. While it does, only it may end a visit: it asks several times, everyone else only once. */
    private var fixed = -FIXED_MS
    private fun fixing() = ticks() - fixed < FIXED_MS

    /** One of the looks of [MasjidWatch]. */
    fun fix(c: Context, l: Location) {
        fixed = ticks()
        placed(c, l)
        track.add(this.now(), l)
        follow(c, l)
        look(c, l, wait = true, often = true)
        arriving(c, l)
        if (inside(c).isNotEmpty()) {
            count(c, l)
            hush(c)
        } else if ((nearest ?: Float.MAX_VALUE) <= CLOSE) wonder(c, l)
        if (pace(c) == null) rested(c, l)
    }

    private fun channels(c: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val n = notes(c)
        n.deleteNotificationChannel(OLD_CHANNEL)
        n.createNotificationChannel(NotificationChannel(WATCH, "Watching for a masjid", NotificationManager.IMPORTANCE_LOW).apply { setShowBadge(false) })
        n.createNotificationChannel(NotificationChannel(VISIT, "Arriving at and leaving a masjid", NotificationManager.IMPORTANCE_HIGH).apply {
            setSound(null, null)
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 200)
        })
        // the sound is back: a small chime says so
        n.createNotificationChannel(NotificationChannel(LEFT, "Sound is back after a masjid", NotificationManager.IMPORTANCE_HIGH).apply {
            setSound(chime(c), android.media.AudioAttributes.Builder().setUsage(android.media.AudioAttributes.USAGE_NOTIFICATION).setContentType(android.media.AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
            enableVibration(false)
        })
    }

    private fun chime(c: Context) = android.net.Uri.parse("android.resource://${c.packageName}/${c.resources.getResourceName(R.raw.sound_back).substringAfter(':')}")

    /** Three soft pulses in the hand, also on a silent phone: the sound is off now. */
    private fun feel(c: Context) = try {
        @Suppress("DEPRECATION")
        val v = c.getSystemService(Context.VIBRATOR_SERVICE) as android.os.Vibrator
        val beat = longArrayOf(500, 250, 200, 250, 200, 600) // begins after the message's own short one
        @Suppress("DEPRECATION")
        val alarm = android.media.AudioAttributes.Builder().setUsage(android.media.AudioAttributes.USAGE_ALARM).build()
        @Suppress("DEPRECATION")
        if (Build.VERSION.SDK_INT >= 26) v.vibrate(android.os.VibrationEffect.createWaveform(beat, -1), alarm) else v.vibrate(beat, -1, alarm)
    } catch (_: Exception) {
    }

    private fun note(c: Context, loud: Boolean, title: String, text: String, back: Boolean = false): android.app.Notification.Builder {
        channels(c)
        val open = c.packageManager.getLaunchIntentForPackage(c.packageName)?.let { PendingIntent.getActivity(c, 2, it, PendingIntent.FLAG_IMMUTABLE) }
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) android.app.Notification.Builder(c, if (loud && back) LEFT else if (loud) VISIT else WATCH)
        else android.app.Notification.Builder(c).setPriority(if (loud) android.app.Notification.PRIORITY_HIGH else android.app.Notification.PRIORITY_LOW)
        return b.setSmallIcon(R.drawable.ic_stat_auraaq).setContentTitle(title).setContentText(text)
            .setStyle(android.app.Notification.BigTextStyle().bigText(text)).setContentIntent(open).setOnlyAlertOnce(!loud)
    }

    private fun going(c: Context) = visits(c).lastOrNull()?.takeIf { !it.has("out") }
    private fun placed(name: String?) = if (name.isNullOrBlank()) "the masjid" else name

    /** The one note that stays: the visit while there is one, else the watching. [loud] only when something happened. */
    private fun standing(c: Context, loud: Boolean): android.app.Notification {
        val visit = going(c)
        if (inside(c).isNotEmpty() && visit != null) {
            val how = visit.optString("how")
            val quiet = prefs(c).getString("quietAt", null) != null
            val text = when {
                quiet -> "Your phone is on ${if (how == "silent") "silent" else "vibrate"}. The sound comes back by itself when you go out."
                how == "refused" -> "Your phone is still loud: it did not let Auraaq turn the sound off. Open Prayer times, Masjid to allow it."
                how == "already" -> "Your phone was already quiet, so nothing was changed."
                else -> "The sound is on, as you asked, for this visit."
            }
            val b = note(c, loud, "You are at ${placed(visit.optString("name"))}", text).setOngoing(true)
            if (quiet) {
                val back = PendingIntent.getBroadcast(c, 3, Intent(c, MasjidReceiver::class.java).setAction(UNDO), PendingIntent.FLAG_IMMUTABLE)
                @Suppress("DEPRECATION")
                b.addAction(0, "Sound on now", back)
                val no = PendingIntent.getBroadcast(c, 7, Intent(c, MasjidReceiver::class.java).setAction(NOT_HERE), PendingIntent.FLAG_IMMUTABLE)
                @Suppress("DEPRECATION")
                b.addAction(0, "I am not at a masjid", no)
            }
            // on Android 12 and later a service's note waits ten seconds; this one is wanted at once
            if (Build.VERSION.SDK_INT >= 31) b.setForegroundServiceBehavior(android.app.Notification.FOREGROUND_SERVICE_IMMEDIATE)
            return b.build()
        }
        return note(c, false, "Watching for a masjid", "It is prayer time: your phone goes quiet when you arrive.").setOngoing(true).build()
    }

    /** For [MasjidWatch], which Android lets run only with a note. */
    fun watchNote(c: Context): android.app.Notification = standing(c, loud = false)

    /** Once, when the watching of Friday begins. */
    private fun friday(c: Context) {
        val w = current(c)?.takeIf { it[2] == 1L } ?: return
        if (prefs(c).getLong("friday", 0) == w[0]) return
        prefs(c).edit().putLong("friday", w[0]).apply()
        val now = this.now()
        if (inside(c).isNotEmpty() || now - w[0] > 30 * 60_000L) return
        val until = android.text.format.DateFormat.getTimeFormat(c).format(java.util.Date(w[1]))
        val b = note(c, true, "Jumu'ah Mubarak", "Until $until your phone goes quiet when you reach a masjid.").setAutoCancel(true)
        if (Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(w[1] - now)
        notes(c).notify(NOTE_FRIDAY, b.build())
    }

    /** Brings the standing note up to date, or takes it away. */
    private fun show(c: Context, loud: Boolean = false) {
        if ((inside(c).isNotEmpty() && going(c) != null) || MasjidWatch.on) notes(c).notify(NOTE, standing(c, loud)) else notes(c).cancel(NOTE)
        told(c)
    }

    /** A look at prayer time, every few minutes until it is over and the masjid is left. */
    @SuppressLint("MissingPermission")
    fun tick(c: Context, finished: () -> Unit) {
        if (!prefs(c).getBoolean("enabled", false) || !fine(c) || !background(c)) return finished()
        if (inside(c).isNotEmpty() && going(c) == null) leave(c, inside(c).toList())
        finish(c)
        if (!watchNow(c)) {
            MasjidWatch.stop(c)
            register(c)
            return finished()
        }
        friday(c)
        if (senses(c) && current(c) != null) MasjidWatch.start(c) // from the first second
        LocationServices.getFusedLocationProviderClient(c)
            .getCurrentLocation(CurrentLocationRequest.Builder().setPriority(Priority.PRIORITY_HIGH_ACCURACY).setDurationMillis(7000).setMaxUpdateAgeMillis(30_000).build(), null)
            .addOnCompleteListener {
                val l = if (it.isSuccessful) it.result else null
                looked = ticks()
                // so long, and no place to be had: the leaving was missed. With a place, look() knows better
                if (l == null && (going(c)?.let { v -> this.now() - v.getLong("in") > LONG_MS } == true)) leave(c, inside(c).toList())
                val then = {
                    if (l != null) {
                        placed(c, l)
                        if (approaching(c, l) || (senses(c) && current(c) != null)) MasjidWatch.start(c)
                        wonder(c, l)
                    }
                    if (ringed) plan(c) else register(c)
                    finished()
                }
                if (l != null) look(c, l, wait = true)
                if (l != null && !fixing() && inside(c).isNotEmpty()) count(c, l)
                if (l != null && inside(c).isEmpty() && stale(c, l) && l.speed < 5) findAround(c, l) { then() } else then()
            }
    }

    private var looked = -TICK_MS

    /** Whether Android has its circles for this prayer. */
    private var ringed = false

    /** When to look next. */
    private fun plan(c: Context) {
        finish(c)
        val now = this.now()
        val w = windows(c).firstOrNull()
        val ms = when {
            inside(c).isNotEmpty() -> NEAR_TICK_MS
            w == null -> return
            w[0] > now -> w[0] - now + 1000
            // just switched on, or opened: now
            ticks() - looked >= TICK_MS -> 1000
            else -> minOf(if (wondering || (nearest ?: Float.MAX_VALUE) <= NEAR) NEAR_TICK_MS else TICK_MS, w[1] - now + 1000)
        }
        later(c, TICK, 6, ms, wake = true)
        if (inside(c).isNotEmpty()) MasjidWatch.start(c)
    }

    /** Tells Android which circles to watch. Needed again after a restart, an update of the app, or a change. */
    @SuppressLint("MissingPermission")
    fun register(c: Context) {
        val client = LocationServices.getGeofencingClient(c)
        val p = prefs(c)
        // a masjid that is no longer watched can never report the leaving: without this the phone would believe it is
        // still there, and take no other masjid for an arrival
        val known = list(c).filter { !it.optBoolean("off") }.map { it.getString("id") }.toSet()
        leave(c, (inside(c) - known).toList(), say = false)
        ringed = false
        client.removeGeofences(watcher(c)).addOnCompleteListener {
            if (!p.getBoolean("enabled", false) || !fine(c) || !background(c)) {
                p.edit().putString("watch", "").apply()
                MasjidWatch.stop(c)
                return@addOnCompleteListener
            }
            plan(c)
            if (!watchNow(c)) {
                p.edit().putString("watch", if (windows(c).isEmpty()) "times" else "waits").apply()
                return@addOnCompleteListener
            }
            val at = at(c) ?: return@addOnCompleteListener
            // a wider circle than the masjid's own: inside it MasjidWatch looks closely
            val r = (CLOSE + RING).toFloat()
            val near = list(c).filter { !it.optBoolean("off") }.sortedBy { metres(at[0], at[1], it.getDouble("lat"), it.getDouble("lng")) }.take(MAX)
            if (near.isEmpty()) return@addOnCompleteListener watching(c, null)
            val rings = near.map {
                Geofence.Builder().setRequestId(it.getString("id")).setCircularRegion(it.getDouble("lat"), it.getDouble("lng"), r)
                    .setExpirationDuration(Geofence.NEVER_EXPIRE).setTransitionTypes(Geofence.GEOFENCE_TRANSITION_ENTER or Geofence.GEOFENCE_TRANSITION_EXIT).build()
            }
            client.addGeofences(GeofencingRequest.Builder().addGeofences(rings).setInitialTrigger(GeofencingRequest.INITIAL_TRIGGER_EXIT).build(), watcher(c))
                .addOnCompleteListener { watching(c, if (it.isSuccessful) null else (it.exception as? ApiException)?.statusCode ?: -1) }
        }
    }

    /** Keeps whether Android is watching. If not, the next look tries again: it forgets the circles when location is switched off. */
    private fun watching(c: Context, error: Int?) {
        ringed = error == null
        val said = if (error == null) "ok" else if (error == GeofenceStatusCodes.GEOFENCE_NOT_AVAILABLE) "location" else "error"
        prefs(c).edit().putString("watch", said).apply()
    }

    private fun later(c: Context, action: String, code: Int, ms: Long, wake: Boolean) {
        val pi = PendingIntent.getBroadcast(c, code, Intent(c, MasjidReceiver::class.java).setAction(action), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val at = SystemClock.elapsedRealtime() + ms
        when {
            !wake -> am.set(AlarmManager.ELAPSED_REALTIME, at, pi)
            Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms() -> am.setExactAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, pi)
            else -> am.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, pi)
        }
    }

    /** The place is known now: arrive or leave without waiting for Android to notice. [wait]: only after a minute there
     *  (it may be passing by). [here]: its owner says so, at any time of the day. */
    private fun look(c: Context, l: Location, wait: Boolean = false, here: Boolean = false, often: Boolean = false) {
        val p = prefs(c)
        if (!p.getBoolean("enabled", false)) return
        // the close watching sees more than one look does
        if (!often && !here && fixing()) return
        val far = reach(c, l)
        val limit = if (jumuah(c)) CLOSE else QUIET
        // out of the circle by a little, with a phone that lies still, is the GPS and not its owner
        val gone = inside(c).filter {
            val m = far[it] ?: Float.MAX_VALUE
            outside(m, if (often) doubt(l) else l.accuracy, limit) && (!often || walks(c) || l.speed > 4 || outside(m, l.accuracy, limit + 40))
        }
        // one stray reading indoors must not bring the sound back in the prayer
        outs = if (gone.isEmpty()) 0 else outs + 1
        val fresh = often && going(c)?.let { this.now() - it.getLong("in") < 90_000 } == true // still on the way to their row
        if (!often || outs >= if (jumuah(c) || fresh) 5 else if (counts() || senses(c)) 3 else 4) {
            leave(c, gone)
            outs = 0
        }
        if (often || l.accuracy > CLOSE || !(here || watchNow(c))) return // too vague to say, or not around prayer
        val there = list(c).filter { !it.optBoolean("off") && far[it.getString("id")]!! <= QUIET }.map { it.getString("id") }
        if (wait) enter(c, there) else arrive(c, there, l, here)
    }

    // The minute of staying is counted here as well: Android's own count starts again each time it is told what to watch.
    private fun entered(c: Context): JSONObject = try {
        JSONObject(prefs(c).getString("entered", "{}")!!)
    } catch (e: Exception) {
        JSONObject()
    }

    private fun enter(c: Context, ids: List<String>) {
        val all = entered(c)
        val new = ids.filter { !all.has(it) && it !in inside(c) }
        if (new.isEmpty()) return
        new.forEach { all.put(it, this.now()) }
        prefs(c).edit().putString("entered", all.toString()).apply()
        later(c, STAYED, 5, STAY_MS + 2000L, wake = true)
    }

    /** A minute after entering a circle: still there? Only a place that is clearly outside says no. */
    @SuppressLint("MissingPermission")
    fun stayed(c: Context, finished: () -> Unit) {
        if (fixing()) return finished() // MasjidWatch sees it itself
        if (entered(c).length() == 0 || !prefs(c).getBoolean("enabled", false) || !fine(c)) return finished()
        LocationServices.getFusedLocationProviderClient(c)
            .getCurrentLocation(CurrentLocationRequest.Builder().setPriority(Priority.PRIORITY_HIGH_ACCURACY).setDurationMillis(7000).setMaxUpdateAgeMillis(20_000).build(), null)
            .addOnCompleteListener {
                val l = if (it.isSuccessful) it.result else null
                val all = entered(c)
                val now = this.now()
                val due = all.keys().asSequence().toList().filter { id -> now - all.getLong(id) >= STAY_MS - 1000 }
                due.forEach { id -> all.remove(id) }
                prefs(c).edit().putString("entered", all.toString()).apply()
                if (all.length() > 0) later(c, STAYED, 5, STAY_MS.toLong(), wake = true)
                val far = l?.let { reach(c, it) }
                arrive(c, list(c).filter { m ->
                    m.getString("id") in due && !m.optBoolean("off") && (far == null || !outside(far[m.getString("id")]!!, l.accuracy))
                }.map { m -> m.getString("id") }, l)
                finished()
            }
    }

    fun onWatch(c: Context, intent: Intent, finished: () -> Unit) {
        val e = GeofencingEvent.fromIntent(intent)
        if (e == null || !prefs(c).getBoolean("enabled", false)) return finished()
        if (e.hasError()) {
            watching(c, e.errorCode)
            return finished()
        }
        val ids = e.triggeringGeofences.orEmpty().map { it.requestId }
        val l = e.triggeringLocation
        when (e.geofenceTransition) {
            Geofence.GEOFENCE_TRANSITION_ENTER -> if (current(c) != null && l != null) {
                placed(c, l)
                if (approaching(c, l) || (l.speed < 5 && this.now() - stillSince < REST_MS)) MasjidWatch.start(c)
            }
            Geofence.GEOFENCE_TRANSITION_EXIT -> {
                val still = if (l == null) emptySet() else reach(c, l).filter { !outside(it.value, l.accuracy) }.keys
                if (!fixing()) leave(c, ids.filter { it !in still }) // else MasjidWatch makes sure first
            }
        }
        finished()
    }

    // ---- quiet and back ----

    /** At a masjid now, as far as the phone knows. */
    fun visiting(c: Context) = inside(c).isNotEmpty()

    /** At a masjid now, or for a while since [from]: a prayer whose time began then was very likely prayed there. */
    fun wasThere(c: Context, from: Long): Boolean = visiting(c) || visits(c).any {
        val out = it.optLong("out", 0)
        out > from && out - maxOf(from, it.getLong("in")) >= THERE_MS
    }

    private fun inside(c: Context) = prefs(c).getStringSet("inside", emptySet())!!.toSet()

    private fun arrive(c: Context, ids: List<String>, at: Location?, here: Boolean = false) {
        if (ids.isEmpty()) return
        if (!here && at != null && inside(c).isEmpty() && (atHome(c, at) || (spots(c).isNotEmpty() && inIt(c, at.latitude, at.longitude) == false))) return
        val p = prefs(c)
        val all = list(c)
        val now = this.now()
        if (inside(c).isNotEmpty()) {
            // was the leaving of the last one missed?
            val old = going(c)
            val far = at != null && reach(c, at).filter { it.key in inside(c) }.all { outside(it.value, at.accuracy) }
            val long = old != null && now - old.getLong("in") > LONG_MS && (ids.none { it in inside(c) } || (p.getString("quietAt", null) == null && !p.getBoolean("undone", false)))
            if (old == null || far || long) leave(c, inside(c).toList(), say = false)
        }
        // the prayer is over: another masjid on the way home is not a visit, the same one is only if it is soon
        val w = current(c)
        val last = visits(c).lastOrNull()
        val before = inside(c)
        val names = all.filter { it.getString("id") in ids }.map { it.optString("name") }
        if (!here && before.isEmpty() && w != null && prayed(c, w) && last!!.optString("name") !in names) return
        val waiting = entered(c).also { e -> ids.forEach { e.remove(it) } }
        p.edit().putStringSet("inside", before + ids).putString("entered", waiting.toString()).apply { if (before.isEmpty()) remove("seat") }.apply()
        if (before.isNotEmpty()) return // circles can overlap: one visit, one message, and the sound stays as its owner set it
        // circles can overlap: the nearest one is meant
        val known = all.filter { it.getString("id") in ids }
        val named = (if (at == null) known.firstOrNull() else known.minByOrNull { metres(at.latitude, at.longitude, it.getDouble("lat"), it.getDouble("lng")) })?.optString("name").orEmpty()
        notes(c).cancel(NOTE_LEFT)
        forgetQuestion(c)
        val log = visits(c)
        val latest = log.lastOrNull()
        if (latest != null && latest.has("out") && latest.optString("name") == named && now - latest.getLong("out") < BACK_MS) {
            // out for a moment, or the phone was mistaken: the same visit goes on, without another message
            latest.remove("out")
            saveVisits(c, log)
            if (!p.getBoolean("undone", false)) goQuiet(c, named)
            return show(c)
        }
        p.edit().remove("undone").apply()
        logArrival(c, named, goQuiet(c, named))
        // one message a prayer
        val prayer = w?.get(0) ?: now
        val first = p.getLong("saidIn", 0) != prayer
        p.edit().putLong("saidIn", prayer).apply()
        notes(c).cancel(NOTE_FRIDAY)
        show(c, loud = first)
        if (first && p.getString("quietAt", null) != null) feel(c)
        markPrayed(c)
    }

    /** "I am not at a masjid": the sound comes back, and that masjid (next to home or work) is switched off. */
    fun notHere(c: Context) {
        val ids = inside(c)
        val left = going(c)
        ids.forEach { setOff(c, it, true) }
        if (left != null) saveVisits(c, visits(c).dropLast(1))
        // what was marked for this visit is open again
        val what = prefs(c).getString("marked", null)
        val w = windows(c, all = true).lastOrNull { it[0] <= now() }
        if (what != null && w != null && PrayerWidget.prayerOf(c, w[0], w[1])?.first == what && PrayerWidget.marked(c, what) == true) {
            PrayerWidget.answer(c, "clear", what, 0)
            PrayerVoice.heard?.invoke()
        } else {
            prefs(c).getString("there", null)?.let { PrayerWidget.answer(c, "elsewhere", it, 0) }
        }
        prefs(c).edit().remove("marked").remove("there").apply()
    }

    /** Returns what was done, for the log. */
    private fun goQuiet(c: Context, name: String): String {
        val p = prefs(c)
        hush(c, atOnce = true)
        val a = audio(c)
        if (a.ringerMode != AudioManager.RINGER_MODE_NORMAL) return "already" // already quiet: nothing to change, nothing to give back
        val silent = p.getBoolean("silent", false) && notes(c).isNotificationPolicyAccessGranted
        val mode = if (silent) AudioManager.RINGER_MODE_SILENT else AudioManager.RINGER_MODE_VIBRATE
        try {
            a.ringerMode = mode
        } catch (e: SecurityException) {
            return "refused"
        }
        if (a.ringerMode == AudioManager.RINGER_MODE_NORMAL) return "refused" // some phones just ignore it
        p.edit().putString("quietAt", placed(name)).putInt("mode", mode).apply()
        return if (silent) "silent" else "vibrate"
    }

    /** "Try it now": quiet for five seconds. [done] gets null, "already" quiet, or "refused". */
    fun tryIt(c: Context, done: (String?) -> Unit) {
        val a = audio(c)
        if (a.ringerMode != AudioManager.RINGER_MODE_NORMAL) return done("already")
        val mode = if (prefs(c).getBoolean("silent", false) && notes(c).isNotificationPolicyAccessGranted) AudioManager.RINGER_MODE_SILENT else AudioManager.RINGER_MODE_VIBRATE
        try {
            a.ringerMode = mode
        } catch (e: SecurityException) {
            return done("refused")
        }
        val now = a.ringerMode
        if (now == AudioManager.RINGER_MODE_NORMAL) return done("refused")
        Handler(Looper.getMainLooper()).postDelayed({
            try {
                if (a.ringerMode == now && prefs(c).getString("quietAt", null) == null) a.ringerMode = AudioManager.RINGER_MODE_NORMAL
            } catch (_: SecurityException) {
            }
            done(null)
        }, 5000)
    }

    /** "Sound on now": for the rest of this visit. */
    fun undo(c: Context) {
        prefs(c).edit().putBoolean("undone", true).apply()
        soundBack(c)
    }

    /** [say]: tell that the sound is back. Not when its owner did it in the app, or is at the next masjid already. */
    private fun leave(c: Context, ids: List<String>, say: Boolean = true) {
        val waiting = entered(c)
        if (ids.any { waiting.has(it) }) {
            ids.forEach { waiting.remove(it) }
            prefs(c).edit().putString("entered", waiting.toString()).apply()
        }
        val before = inside(c)
        if (before.isEmpty() || ids.none { it in before }) return
        val now = before - ids.toSet()
        prefs(c).edit().putStringSet("inside", now).apply()
        if (now.isEmpty()) {
            val visit = going(c)
            val wasQuiet = prefs(c).getString("quietAt", null) != null
            saveVisits(c, closed(c))
            soundBack(c)
            markPrayed(c)
            if (say && visit != null) sayLeft(c, visit, wasQuiet)
        }
    }

    private fun sayLeft(c: Context, visit: JSONObject, wasQuiet: Boolean) {
        val loudNow = audio(c).ringerMode == AudioManager.RINGER_MODE_NORMAL
        val now = windows(c, all = true).lastOrNull { it[0] <= this.now() }?.let { w ->
            PrayerWidget.prayerOf(c, w[0], w[1])?.first?.takeIf { it == prefs(c).getString("marked", null) }?.let { if (w[2] == 1L) "Jumu'ah" else it.split(':')[1].replaceFirstChar { x -> x.uppercase() } }
        }
        val doubt = doubtful(c, visit)
        val text = when {
            wasQuiet && loudNow -> "Your phone's sound is back to normal. " + if (doubt) "Did you pray there?" else (now?.let { "$it is marked as prayed. May Allah accept it." } ?: "")
            !loudNow -> "Your phone is still quiet, as you had set it yourself."
            else -> return // it was loud all the time: nothing to tell
        }
        // one message a prayer: the rest is written over it silently
        val p = prefs(c)
        val again = p.getLong("saidOut", 0) == p.getLong("saidIn", 0)
        p.edit().putLong("saidOut", p.getLong("saidIn", 0)).apply()
        val b = note(c, !again, "You have left ${placed(visit.optString("name"))}", text, back = wasQuiet && loudNow).setAutoCancel(true)
        if (doubt) for ((label, action, code) in listOf(Triple("Yes, prayed", PRAYED_THERE, 11), Triple("No", NOT_THERE, 12))) {
            val i = Intent(c, MasjidReceiver::class.java).setAction(action).putExtra("in", visit.getLong("in"))
            @Suppress("DEPRECATION")
            b.addAction(0, label, PendingIntent.getBroadcast(c, code, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        }
        if (Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(60 * 60_000L)
        notes(c).notify(NOTE_LEFT, b.build())
    }

    /** Some minutes beside a masjid, but not in it as far as the phone can tell: only its owner knows. */
    private fun doubtful(c: Context, v: JSONObject): Boolean {
        val what = v.optString("of")
        return what.isNotEmpty() && v.optLong("near") + v.optLong("beside") >= PRAYED_MS && PrayerWidget.marked(c, what) == null &&
            v.has("slat") && inIt(c, v.getDouble("slat"), v.getDouble("slng")) != false
    }

    /** The answer to "Did you pray there?" at the visit that began at [begun]; the place is remembered. */
    fun prayedThere(c: Context, begun: Long, yes: Boolean) {
        notes(c).cancel(NOTE_LEFT)
        val all = visits(c)
        val v = all.lastOrNull { it.getLong("in") == begun } ?: return
        val what = v.optString("of")
        if (!v.has("slat") || what.isEmpty()) return
        spot(c, v.getDouble("slat"), v.getDouble("slng"), yes)
        if (!yes) return saveVisits(c, all - v) // no visit to a masjid
        saveVisits(c, all.onEach { if (it === v) it.put("near", LONG_MS) })
        val ask = windows(c, all = true).firstNotNullOfOrNull { w -> PrayerWidget.prayerOf(c, w[0], w[1])?.takeIf { it.first == what } }?.second ?: 0
        prefs(c).edit().putString("there", what).putString("marked", what).apply()
        PrayerWidget.answer(c, "prayed", what, ask)
        PrayerWidget.answer(c, "masjid", what, 0)
        PrayerVoice.check(c)
        PrayerVoice.plan(c)
        PrayerVoice.heard?.invoke()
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
        show(c)
        adhanBack(c)
    }

    private fun adhanIntent(c: Context, id: Int): PendingIntent? =
        PendingIntent.getBroadcast(c, id, Intent(c, AlarmReceiver::class.java), PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)

    /** Auraaq's own adhan plays like an alarm, even on a quiet phone: not inside a masjid. Only the next 90 minutes, so
     *  that a mistake can never cost tomorrow's Fajr. Other apps' alarms are not touched. */
    private fun holdAdhan(c: Context) = try {
        val now = this.now()
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        AlarmStorage(c).getSavedAlarms().filter { it.dateTime.time in now..now + HOLD_MS }.forEach { a -> adhanIntent(c, a.id)?.let { am.cancel(it) } }
        prefs(c).edit().putBoolean("held", true).apply()
    } catch (_: Exception) {
    }

    private var hushed = -HUSH_MS

    /**
     * Inside a masjid nothing of Auraaq's rings: what is ringing stops, and what would ring soon waits. Again and again
     * during a visit, as the app may have set its alarms anew meanwhile, and Jumu'ah is longer than one look ahead.
     */
    fun hush(c: Context, atOnce: Boolean = false) {
        if (inside(c).isEmpty() || (!atOnce && ticks() - hushed < HUSH_MS) || prefs(c).getBoolean("undone", false)) return
        hushed = ticks()
        holdAdhan(c)
        holdNotes(c)
        try {
            for (id in AlarmService.ringingAlarmIds.toList()) AlarmReceiver().onReceive(c, Intent(c, AlarmReceiver::class.java).setAction(AlarmReceiver.ACTION_ALARM_STOP).putExtra("id", id))
        } catch (_: Exception) {
        }
    }

    // The phone's own alarm sound as a reminder is a notification, and loud on a quiet phone as well.
    private fun loudNotes(c: Context) = JSONArray(c.getSharedPreferences(NOTES, Context.MODE_PRIVATE).getString(NOTES, null) ?: "[]").let { a -> List(a.length()) { a.getJSONObject(it) } }
    private fun due(n: JSONObject): Long {
        if (n.optString("channelId") != "prayer_alarm") return 0
        val f = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", java.util.Locale.US).apply { timeZone = java.util.TimeZone.getTimeZone(n.optString("timeZoneName", "UTC")) }
        return f.parse(n.getString("scheduledDateTime"))!!.time
    }

    private fun holdNotes(c: Context) = try {
        val now = this.now()
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val soon = loudNotes(c).filter { due(it) in now..now + HOLD_MS }
        for (n in soon) PendingIntent.getBroadcast(c, n.getInt("id"), Intent(c, ScheduledNotificationReceiver::class.java), PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)?.let { am.cancel(it) }
        if (soon.isNotEmpty()) prefs(c).edit().putBoolean("heldNotes", true).apply()
        Unit
    } catch (_: Exception) {
    }

    private fun notesBack(c: Context) = try {
        if (prefs(c).getBoolean("heldNotes", false)) {
            prefs(c).edit().remove("heldNotes").apply()
            // those whose time has passed would come at once
            val left = loudNotes(c).filter { n -> due(n).let { it == 0L || it > this.now() + 10_000 } }
            c.getSharedPreferences(NOTES, Context.MODE_PRIVATE).edit().putString(NOTES, JSONArray(left).toString()).commit()
            ScheduledNotificationBootReceiver().onReceive(c, Intent(Intent.ACTION_BOOT_COMPLETED))
        }
        Unit
    } catch (_: Exception) {
    }

    /** The app was opened inside a masjid: the alarm plugin arms its saved alarms again, and would ring a held one late. */
    fun opened(c: Context) {
        if (inside(c).isEmpty()) return
        dropPassed(c)
        Handler(Looper.getMainLooper()).postDelayed({ hush(c, atOnce = true) }, 15_000)
    }

    private fun dropPassed(c: Context) = try {
        val now = this.now()
        if (prefs(c).getBoolean("held", false)) {
            val s = AlarmStorage(c)
            s.getSavedAlarms().filter { it.dateTime.time in now - HOLD_MS..now }.forEach { a -> if (a.id !in AlarmService.ringingAlarmIds) s.unsaveAlarm(a.id) }
        }
        Unit
    } catch (_: Exception) {
    }

    private fun adhanBack(c: Context) = try {
        notesBack(c)
        dropPassed(c)
        if (prefs(c).getBoolean("held", false)) {
            val now = this.now()
            AlarmStorage(c).getSavedAlarms().filter { it.dateTime.time in now + 10_000..now + 2 * HOLD_MS }.forEach { AlarmScheduler.schedule(c, it) }
            prefs(c).edit().putBoolean("held", false).apply()
        }
        Unit
    } catch (_: Exception) {
    }
}

class MasjidReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val c = context.applicationContext
        when (intent.action) {
            MasjidQuiet.NOT_HERE -> MasjidQuiet.notHere(c)
            MasjidQuiet.PRAYED_THERE -> MasjidQuiet.prayedThere(c, intent.getLongExtra("in", 0), true)
            MasjidQuiet.NOT_THERE -> MasjidQuiet.prayedThere(c, intent.getLongExtra("in", 0), false)
            MasjidQuiet.YES -> MasjidQuiet.answer(c, true)
            MasjidQuiet.NO -> MasjidQuiet.answer(c, false)
            MasjidQuiet.UNDO -> MasjidQuiet.undo(c) // still "inside", so it does not go quiet again on this visit
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED, MasjidQuiet.AGAIN -> MasjidQuiet.register(c)
            MasjidQuiet.PRAYED -> MasjidQuiet.markPrayed(c)
            MasjidQuiet.TICK -> {
                val wait = goAsync()
                MasjidQuiet.tick(c) { wait.finish() }
            }
            MasjidQuiet.STAYED -> {
                val wait = goAsync()
                MasjidQuiet.stayed(c) { wait.finish() }
            }
            else -> {
                val wait = goAsync()
                MasjidQuiet.onWatch(c, intent) { wait.finish() }
            }
        }
    }
}
