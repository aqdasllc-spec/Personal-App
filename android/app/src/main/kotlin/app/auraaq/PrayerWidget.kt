package app.auraaq

import android.app.AlarmManager
import android.app.Application
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.text.format.DateFormat
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.Date
import java.util.Locale

/**
 * The home-screen widget, like the prayer card on Auraaq's Home: the time left, the sun on its way and today's five
 * prayers to tick. The app sends the coming weeks' times, the marks and its colours; the widget works out the rest, so it
 * goes on while the app is closed. A tick made here waits in [TICKED] until the app writes it into the prayer log.
 */
class PrayerWidget : AppWidgetProvider() {
    companion object {
        private const val PREFS = "auraaq_prayer_widget"
        private const val DATA = "data"
        private const val TICKED = "ticked"
        private const val ACTION_TICK = "app.auraaq.PRAYER_WIDGET_TICK"
        private const val ACTION_MARK = "app.auraaq.PRAYER_WIDGET_MARK"

        /** Where the notification buttons' answers wait for the app (lib/features/planner/data/notification_answers.dart). */
        const val ANSWERS_FILE = "FlutterSharedPreferences"
        const val ANSWERS = "flutter.auraaq_notification_answers"

        val PRAYERS = listOf("fajr", "dhuhr", "asr", "maghrib", "isha")
        private val BOX = intArrayOf(R.id.w_fajr, R.id.w_dhuhr, R.id.w_asr, R.id.w_maghrib, R.id.w_isha)
        private val MARK = intArrayOf(R.id.w_fajr_mark, R.id.w_dhuhr_mark, R.id.w_asr_mark, R.id.w_maghrib_mark, R.id.w_isha_mark)
        private val NAME = intArrayOf(R.id.w_fajr_name, R.id.w_dhuhr_name, R.id.w_asr_name, R.id.w_maghrib_name, R.id.w_isha_name)
        private val TIME = intArrayOf(R.id.w_fajr_time, R.id.w_dhuhr_time, R.id.w_asr_time, R.id.w_maghrib_time, R.id.w_isha_time)

        private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        fun save(c: Context, data: String) {
            prefs(c).edit().putString(DATA, data).apply()
            refreshAll(c)
            PrayerVoice.check(c)
        }

        fun refreshAll(c: Context) {
            val mgr = AppWidgetManager.getInstance(c) ?: return
            val ids = mgr.getAppWidgetIds(ComponentName(c, PrayerWidget::class.java))
            if (ids.isNotEmpty()) render(c, mgr, ids)
        }

        private fun data(c: Context) = try {
            JSONObject(prefs(c).getString(DATA, null) ?: "{}")
        } catch (e: Exception) {
            JSONObject()
        }

        private fun ticked(c: Context) = try {
            JSONArray(prefs(c).getString(TICKED, "[]"))
        } catch (e: Exception) {
            JSONArray()
        }

        /** The ticks made here since the last time, as "prayed|check:asr:2026-12-26"; the app writes them down now. */
        @Synchronized fun take(c: Context): List<String> {
            val all = ticked(c)
            if (all.length() == 0) return emptyList()
            val d = data(c)
            val out = (0 until all.length()).map { all.getString(it) }
            // kept as marks too: the app's own list comes a moment later
            d.put("log", marks(d, out))
            prefs(c).edit().putString(DATA, d.toString()).putString(TICKED, "[]").apply()
            return out
        }

        /** The marks the app knows of with [answers] on top: {"2026-12-26": {"asr": true}}. */
        private fun marks(d: JSONObject, answers: List<String>): JSONObject {
            val log = d.optJSONObject("log") ?: JSONObject()
            for (a in answers) {
                val (how, what) = a.split('|', limit = 2).takeIf { it.size == 2 } ?: continue
                val p = what.split(':')
                if (p.size != 3 || p[0] != "check") continue
                val day = log.optJSONObject(p[2]) ?: JSONObject().also { log.put(p[2], it) }
                when (how) {
                    "prayed" -> day.put(p[1], true)
                    "missed" -> day.put(p[1], false)
                    "clear" -> day.remove(p[1])
                }
            }
            return log
        }

        private fun known(c: Context, d: JSONObject): JSONObject {
            val t = ticked(c)
            return marks(d, notified(c) + (0 until t.length()).map { t.getString(it) })
        }

        /** Answers from the notification buttons that the app has not read yet. */
        private fun notified(c: Context): List<String> = try {
            val raw = c.getSharedPreferences(ANSWERS_FILE, Context.MODE_PRIVATE).getString(ANSWERS, null).orEmpty()
            val a = JSONArray(raw.substring(raw.indexOf('['))) // the plugin puts a mark before the list
            (0 until a.length()).map { a.getString(it) }
        } catch (e: Exception) {
            emptyList()
        }

        /** A circle was tapped: prayed, or no longer marked. */
        @Synchronized internal fun mark(c: Context, prayer: String, day: String) {
            val d = data(c)
            val today = day(d, day) ?: return
            val i = PRAYERS.indexOf(prayer)
            if (i < 0 || today.at(i) > System.currentTimeMillis()) return
            val was = known(c, d).optJSONObject(day)?.let { if (it.has(prayer)) it.getBoolean(prayer) else null }
            val how = if (was == true) "clear" else "prayed"
            prefs(c).edit().putString(TICKED, ticked(c).put("$how|check:$prayer:$day").toString()).apply()
            if (how == "prayed") hush(c, today.ask.optInt(i))
            refreshAll(c)
            PrayerVoice.check(c)
        }

        /** Whether the prayer of "check:asr:2026-12-26" is marked prayed or missed, here or in the app; null when it is open. */
        fun marked(c: Context, what: String): Boolean? {
            val p = what.split(':')
            if (p.size != 3) return null
            return known(c, data(c)).optJSONObject(p[2])?.let { if (it.has(p[1])) it.getBoolean(p[1]) else null }
        }

        /** An answer to PrayerVoice's question: kept like a tick, until the app writes it down. */
        @Synchronized fun answer(c: Context, how: String, what: String, ask: Int) {
            prefs(c).edit().putString(TICKED, ticked(c).put("$how|$what").toString()).apply()
            hush(c, ask)
            refreshAll(c)
        }

        /** The prayer whose adhan is between [from] and [to], as "check:asr:2026-12-26", its question's id and its adhan. */
        internal fun prayerOf(c: Context, from: Long, to: Long): Triple<String, Int, Long>? {
            val today = day(data(c), key(from)) ?: return null
            val i = PRAYERS.indices.firstOrNull { today.at(it) in from..to } ?: return null
            return Triple("check:${PRAYERS[i]}:${today.key}", today.ask.optInt(i), today.at(i))
        }

        /** "Did you pray?" need not come any more for a prayer that is ticked, and goes if it is there. */
        private fun hush(c: Context, id: Int) {
            if (id == 0) return
            try {
                val ask = Intent(c, com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver::class.java)
                PendingIntent.getBroadcast(c, id, ask, PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)?.let {
                    (c.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(it)
                }
                (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(id)
            } catch (e: Exception) {
            }
        }

        private class Day(val key: String, val times: JSONArray, val ask: JSONArray, val friday: Boolean, val ramadan: Boolean) {
            val sunrise get() = times.getLong(1)
            fun at(i: Int) = times.getLong(if (i == 0) 0 else i + 1)
            /** As the next one: in Ramadan, Maghrib is iftar and Fajr ends sehri. */
            fun next(i: Int) = if (ramadan && i == 3) "Iftar" else if (ramadan && i == 0) "Sehri ends" else name(i)
            fun name(i: Int) = if (i == 1 && friday) "Jumu'ah" else PRAYERS[i].replaceFirstChar { it.uppercase() }
        }

        private fun day(d: JSONObject, key: String): Day? {
            val o = d.optJSONObject("days")?.optJSONObject(key) ?: return null
            return Day(key, o.getJSONArray("t"), o.optJSONArray("ask") ?: JSONArray(), o.optBoolean("fri"), o.optBoolean("ram"))
        }

        private fun key(now: Long, plus: Int = 0) = Calendar.getInstance().run {
            timeInMillis = now
            add(Calendar.DAY_OF_MONTH, plus)
            String.format(Locale.US, "%04d-%02d-%02d", get(Calendar.YEAR), get(Calendar.MONTH) + 1, get(Calendar.DAY_OF_MONTH))
        }

        private fun render(c: Context, mgr: AppWidgetManager, ids: IntArray) {
            val now = System.currentTimeMillis()
            for (id in ids) {
                val o: Bundle = mgr.getAppWidgetOptions(id) ?: Bundle()
                val upright = c.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE
                val w = o.getInt(if (upright) AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH)
                val h = o.getInt(if (upright) AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
                mgr.updateAppWidget(id, build(c, now, if (w > 0) w else 320, if (h > 0) h else 190))
            }
            wake(c, now)
        }

        /** What [now] is: the prayer whose time it is and when it ends. [times]: Fajr, sunrise, Dhuhr, Asr, Maghrib, Isha. */
        internal class Moment(val title: String, val nextName: String, val nextAt: Long?, val lit: Int, val times: LongArray, val marks: List<Boolean?> = emptyList(), val fajr: Long? = null, val names: List<String> = emptyList())

        private fun moment(today: Day, tomorrow: Day?, now: Long): Moment {
            // the prayer whose time it is, and the next one; between sunrise and Dhuhr there is none
            val begun = PRAYERS.indices.lastOrNull { today.at(it) <= now }
            val current = if (begun == 0 && today.sunrise <= now) null else begun ?: 4
            val fajrEnds = begun == 0 && current != null
            val nextAt = when {
                fajrEnds -> today.sunrise
                begun == 4 -> tomorrow?.at(0)
                else -> today.at((begun ?: -1) + 1)
            }
            val next = if (begun == 4) 0 else (begun ?: -1) + 1
            val nextName = if (fajrEnds) "Sunrise" else (if (begun == 4) tomorrow else today)?.next(next).orEmpty()
            return Moment(if (current == null) "Until $nextName" else "${today.name(current)} ends in", nextName, nextAt, current ?: next, LongArray(6) { today.times.getLong(it) })
        }

        /** The same for the always-on screen; null when the app has not sent today's times. */
        internal fun moment(c: Context, now: Long): Moment? {
            val d = data(c)
            val tomorrow = day(d, key(now, 1))
            val today = day(d, key(now)) ?: return null
            val m = moment(today, tomorrow, now)
            val log = known(c, d).optJSONObject(key(now))
            return Moment(m.title, m.nextName, m.nextAt, m.lit, m.times, PRAYERS.map { if (log?.has(it) == true) log.getBoolean(it) else null }, tomorrow?.at(0), PRAYERS.indices.map { today.name(it) })
        }

        /** The Islamic date of [now], as the app has it (moved to the owner's moon sighting). */
        internal fun islamic(c: Context, now: Long): String? = data(c).optJSONObject("days")?.optJSONObject(key(now))?.optString("h")?.ifEmpty { null }

        /** Where the prayer times are for, to about 10 km. */
        internal fun place(c: Context): Pair<Double, Double>? = data(c).optJSONArray("at")?.takeIf { it.length() == 2 }?.let { it.getDouble(0) to it.getDouble(1) }

        /** The widget at [now] for a place of [w] x [h] dp. */
        internal fun build(c: Context, now: Long, w: Int, h: Int): RemoteViews {
            val d = data(c)
            val today = day(d, key(now))
            val tomorrow = day(d, key(now, 1))
            val letters = c.resources.configuration.fontScale.coerceAtLeast(1f)
            val small = w < 230
            // what each look needs in height: some fixed, some growing with the phone's letters
            val roomy = h >= 116 + 72 * letters
            val row = !small && h < 95 + 53 * letters && today != null
            // the new look needs room beside the countdown and for the curve under it
            val big = today != null && w >= 40 + 240 * letters && h >= 131 + 52 * letters
            val v = RemoteViews(c.packageName, if (big) R.layout.prayer_widget_big else if (small) R.layout.prayer_widget_small else if (row) R.layout.prayer_widget_row else R.layout.prayer_widget)
            val k = Colors(d.optJSONObject("c"))
            v.setInt(R.id.w_root, "setBackgroundResource", R.drawable.prayer_widget_night)
            fun opens(id: Int, page: String) {
                val open = Intent(c, MainActivity::class.java).apply {
                    action = Intent.ACTION_VIEW
                    data = Uri.parse("auraaq://app/home/$page")
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                }
                v.setOnClickPendingIntent(id, PendingIntent.getActivity(c, 0, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            }
            opens(R.id.w_root, "prayer")

            if (today == null) {
                // never set up, or not opened for weeks
                v.setTextViewText(R.id.w_title, "Prayer times")
                v.setTextViewText(R.id.w_next, if (d.has("days")) "Open Auraaq once for new times" else "Open Auraaq once to set your place")
                v.setViewVisibility(R.id.w_left, View.GONE)
                if (!small && !row) v.setViewVisibility(R.id.w_state, View.GONE)
                if (!small) for (id in intArrayOf(R.id.w_ticks, R.id.w_line, R.id.w_arc)) v.setViewVisibility(id, View.GONE)
                return v
            }

            val m = moment(today, tomorrow, now)
            val lit = m.lit
            val nextAt = m.nextAt
            val nextName = m.nextName

            val tight = MasjidQuiet.sound(c) != null && h < 116 + 90 * letters
            if (!row) {
                v.setTextViewText(R.id.w_title, m.title)
                v.setTextColor(R.id.w_title, if (big) k.muted else k.cream)
                v.setTextColor(R.id.w_left, k.cream)
                v.setTextColor(R.id.w_next, if (big) k.goldLight else k.muted)
                if (nextAt == null) {
                    v.setViewVisibility(R.id.w_left, View.GONE)
                    v.setTextViewText(R.id.w_next, "Open Auraaq once for new times")
                } else {
                    v.setViewVisibility(R.id.w_left, View.VISIBLE)
                    v.setTextViewTextSize(R.id.w_left, TypedValue.COMPLEX_UNIT_DIP, if (big) 36f else if (small) 24f else if (!roomy) 24f else if (tight) 25f else 34f)
                    v.setChronometer(R.id.w_left, SystemClock.elapsedRealtime() + (nextAt - now), null, true)
                    v.setChronometerCountDown(R.id.w_left, true)
                    v.setTextViewText(R.id.w_next, "$nextName at ${DateFormat.getTimeFormat(c).format(Date(nextAt))}")
                }
            }
            // where the owner is and what the phone's sound does (only with "Quiet at the masjid" on)
            val state = MasjidQuiet.sound(c)
            if (small) {
                val there = state?.name
                if (there != null) v.setTextViewText(R.id.w_next, there)
                v.setInt(R.id.w_next, "setMaxLines", if (there != null) 1 else 2)
                v.setTextViewCompoundDrawablesRelative(R.id.w_next, if (there != null) state.icon else 0, 0, 0, 0)
                v.setViewVisibility(R.id.w_next, if (h < 40 + 38 * letters) View.GONE else View.VISIBLE)
                return v
            }

            val scale = c.resources.displayMetrics.density.coerceIn(1f, 3f)
            if (big) {
                // what is left beside the countdown, in letters of 13
                val room = ((w - 42 - maxOf(130f, 108 * letters)) / (6f * letters)).toInt()
                if (state != null) {
                    v.setTextViewText(R.id.w_state, if (state.name != null && state.text.length + 3 > room) state.name else state.text)
                    v.setTextColor(R.id.w_state, if (state.name != null) k.goldLight else k.soft)
                    v.setTextViewCompoundDrawablesRelative(R.id.w_state, state.icon, 0, 0, 0)
                }
                v.setViewVisibility(R.id.w_state, if (state != null) View.VISIBLE else View.GONE)
                // "18 Rajab · 21°"
                val weather = if (AlwaysOn.enabled(c) && AlwaysOn.weather(c)) Weather.at(c, now) else null
                val date = listOfNotNull(islamic(c, now)?.split(' ')?.dropLast(2)?.joinToString(" ")?.ifEmpty { null }, weather?.let { "${it.degrees}°" }).joinToString(" · ")
                v.setTextViewText(R.id.w_date, date)
                v.setViewVisibility(R.id.w_date, if (date.isEmpty() || date.length > room * .85f) View.GONE else View.VISIBLE)
                val taken = 20 + maxOf(45 + 19 * letters, 10 + (if (state != null) 51 else 34) * letters) + 44 + 33 * letters
                val links = h - taken >= 44 + 40
                v.setViewVisibility(R.id.w_links, if (links) View.VISIBLE else View.GONE)
                opens(R.id.w_quran, "quran")
                opens(R.id.w_qibla, "prayer/qibla")
                opens(R.id.w_qaza, "prayer/qaza")
                val owed = d.optInt("qaza")
                v.setTextViewText(R.id.w_qaza, if (owed > 0) "Qaza $owed" else "Qaza")
                val high = (h - taken - if (links) 44 else 0).coerceAtMost(110f)
                val wide = w - 32f
                v.setViewVisibility(R.id.w_arc, if (high < 26) View.INVISIBLE else View.VISIBLE)
                if (high >= 26) v.setImageViewBitmap(R.id.w_arc, Bitmap.createBitmap((wide * scale).toInt(), (high * scale).toInt(), Bitmap.Config.ARGB_8888).also {
                    SunArc.draw(Canvas(it).apply { scale(scale, scale) }, wide, high, m.times, now, k)
                })
            } else if (!row) {
                v.setViewVisibility(R.id.w_next, if (roomy) View.VISIBLE else View.GONE)
                v.setViewVisibility(R.id.w_state, if (roomy && state != null) View.VISIBLE else View.GONE)
                if (state != null) {
                    v.setTextViewText(R.id.w_state, state.text)
                    v.setTextColor(R.id.w_state, k.goldLight)
                    v.setTextViewCompoundDrawablesRelative(R.id.w_state, state.icon, 0, 0, 0)
                }
                v.setViewVisibility(R.id.w_line, if (roomy && !tight) View.VISIBLE else View.GONE)
                v.setViewVisibility(R.id.w_arc, if (w < 300 || letters > 1.4f) View.GONE else View.VISIBLE)
                v.setImageViewBitmap(R.id.w_arc, Bitmap.createBitmap((132 * scale).toInt(), (66 * scale).toInt(), Bitmap.Config.ARGB_8888).also {
                    val times = m.times
                    SunArc.draw(Canvas(it).apply { scale(scale, scale) }, 132f, 66f, times, now, k)
                })
            }
            val log = known(c, d).optJSONObject(today.key)
            val full = DateFormat.is24HourFormat(c)
            // as large as the phone's letters, as long as "Maghrib" fits in a fifth of the width
            val letter = minOf(13 * letters, (w - if (row) 16 else 32) / 5f / 4.3f)
            for (i in PRAYERS.indices) {
                val p = PRAYERS[i]
                v.setTextViewTextSize(NAME[i], TypedValue.COMPLEX_UNIT_DIP, letter)
                v.setTextViewTextSize(TIME[i], TypedValue.COMPLEX_UNIT_DIP, letter)
                val at = today.at(i)
                val has = at <= now
                val mark = if (log != null && log.has(p)) log.getBoolean(p) else null
                val on = i == lit
                val over = i < 4 && (if (i == 0) today.sunrise else today.at(i + 1)) <= now
                // after midnight it is still last night's Isha
                val from = if (has) at else at - 86_400_000L
                val spent = if (on && nextAt != null && !over && (has || (i == 4 && now < today.at(0)))) (now - from).toFloat() / (nextAt - from) else null
                v.setTextViewText(NAME[i], if (on) bold(today.name(i)) else today.name(i))
                val clock = Calendar.getInstance().apply { timeInMillis = at }
                val hour = clock.get(if (full) Calendar.HOUR_OF_DAY else Calendar.HOUR).let { if (!full && it == 0) 12 else it }
                val time = String.format(Locale.US, "%d:%02d", hour, clock.get(Calendar.MINUTE))
                v.setTextViewText(TIME[i], if (on) bold(time) else time)
                v.setViewVisibility(TIME[i], if (row && h < 45 + 34 * letters) View.GONE else View.VISIBLE)
                v.setTextColor(NAME[i], if (on) k.goldLight else k.cream)
                v.setTextColor(TIME[i], if (on) k.goldLight else k.muted)
                v.setInt(BOX[i], "setBackgroundResource", if (on && !big) R.drawable.prayer_widget_lit else 0)
                v.setImageViewBitmap(MARK[i], Bitmap.createBitmap((40 * scale).toInt(), (40 * scale).toInt(), Bitmap.Config.ARGB_8888).also {
                    SunArc.circle(Canvas(it).apply { scale(scale * .8f, scale * .8f); translate(5f, 5f) }, i, mark, over, on, spent, k)
                })
                v.setContentDescription(BOX[i], "${today.name(i)}, $time, ${if (!has) "its time has not come yet" else if (mark == true) "prayed" else if (mark == false) "missed" else if (over) "its time is over, not marked" else "not marked"}")
                if (has) {
                    val tap = Intent(c, PrayerWidget::class.java).setAction(ACTION_MARK).setData(Uri.parse("auraaq-tick:$p:${today.key}"))
                    v.setOnClickPendingIntent(BOX[i], PendingIntent.getBroadcast(c, 0, tap, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
                }
            }
            return v
        }

        private fun bold(s: String) = android.text.SpannableString(s).apply { setSpan(android.text.style.StyleSpan(android.graphics.Typeface.BOLD), 0, s.length, 0) }

        /** Drawn again when the next time comes (to the second), and else every quarter of an hour for the sun. */
        private fun wake(c: Context, now: Long) {
            val d = data(c)
            if (AlwaysOn.enabled(c) && AlwaysOn.weather(c)) Weather.refresh(c) // no more often than once an hour
            val coming = listOfNotNull(day(d, key(now)), day(d, key(now, 1))).flatMap { x -> (0 until 6).map { x.times.getLong(it) } }.filter { it > now }.minOrNull()
            val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val pi = PendingIntent.getBroadcast(c, 0, Intent(c, PrayerWidget::class.java).setAction(ACTION_TICK), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            val soon = now + 15 * 60_000L
            if (coming == null || coming > soon + 60_000) {
                am.set(AlarmManager.RTC, soon, pi)
                return
            }
            try {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC, coming + 500, pi)
            } catch (e: SecurityException) {
                am.setWindow(AlarmManager.RTC, coming + 500, 60_000, pi)
            }
        }
    }

    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) = render(context, mgr, ids)

    override fun onAppWidgetOptionsChanged(context: Context, mgr: AppWidgetManager, id: Int, options: Bundle?) = render(context, mgr, intArrayOf(id))

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_TICK, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> refreshAll(context)
            ACTION_MARK -> intent.data?.schemeSpecificPart?.split(':')?.takeIf { it.size == 2 }?.let { mark(context, it[0], it[1]) }
        }
    }
}

/** Keeps the widget in step with the buttons of "Did you pray?", which are answered without opening the app. */
class AuraaqApp : Application() {
    private val heard = SharedPreferences.OnSharedPreferenceChangeListener { _, key -> 
        if (key == PrayerWidget.ANSWERS) {
            PrayerWidget.refreshAll(this)
            PrayerVoice.check(this)
        }
    }

    /** The widget says whether the phone is quiet: also when its owner changes that. */
    private val ringer = object : android.content.BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) = MasjidQuiet.told(c.applicationContext)
    }

    override fun onCreate() {
        super.onCreate()
        registerReceiver(ringer, android.content.IntentFilter(android.media.AudioManager.RINGER_MODE_CHANGED_ACTION))
        getSharedPreferences(PrayerWidget.ANSWERS_FILE, MODE_PRIVATE).registerOnSharedPreferenceChangeListener(heard)
    }
}
