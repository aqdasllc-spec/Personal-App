package app.auraaq

import android.Manifest
import android.app.Application
import android.content.Context
import android.location.Location
import android.media.AudioManager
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

/** When the phone goes quiet and when it gets its sound back. Masjid "a" is at 31.52, 74.36; "b" 1.1 km north. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class MasjidQuietTest {
    private val c: Context get() = RuntimeEnvironment.getApplication()
    private val audio get() = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val prefs get() = c.getSharedPreferences("auraaq_masjid", Context.MODE_PRIVATE)
    private fun visits() = JSONArray(MasjidQuiet.state(c)["visits"] as String)

    private fun call(name: String, vararg args: Any?) {
        MasjidQuiet::class.java.declaredMethods.first { it.name == name && it.parameterCount == args.size + 1 }.apply { isAccessible = true }.invoke(MasjidQuiet, c, *args)
    }
    private fun at(lat: Double, acc: Float = 15f) = Location("test").apply { latitude = lat; longitude = 74.36; accuracy = acc; time = System.currentTimeMillis() }
    private fun look(lat: Double, acc: Float = 15f) = call("look", at(lat, acc), false, false, false)

    @Before fun setUp() {
        shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_BACKGROUND_LOCATION)
        val list = JSONArray(listOf(JSONObject("""{"id":"a","name":"A","lat":31.52,"lng":74.36}"""), JSONObject("""{"id":"b","name":"B","lat":31.53,"lng":74.36}""")))
        prefs.edit().clear().putBoolean("enabled", true).putInt("radius", 100).putString("list", list.toString()).commit()
        audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
        window(-10, 50)
        put("fixed", -90_000L)
        put("outs", 0)
        put("nearest", null)
        put("still", null)
        put("stillSince", 0L)
        put("track", MasjidTrack())
        put("seat", null)
        put("moved", -90_000L)
        put("refreshed", -60_000L)
        MasjidQuiet.now = System::currentTimeMillis
        MasjidQuiet.ticks = android.os.SystemClock::elapsedRealtime
        MasjidQuiet.senses = { false }
        walk = null
    }

    private fun put(field: String, v: Any?) = MasjidQuiet::class.java.getDeclaredField(field).apply { isAccessible = true }.set(MasjidQuiet, v)
    /** Seconds since the test began; null while the real clock runs. */
    private var walk: Double? = null
    private fun byHand(): Long {
        val begin = System.currentTimeMillis()
        walk = 0.0
        MasjidQuiet.now = { begin + (walk!! * 1000).toLong() }
        MasjidQuiet.ticks = { 1_000_000L + (walk!! * 1000).toLong() }
        put("fixed", 0L)
        put("moved", 0L)
        put("refreshed", Long.MAX_VALUE / 2)
        return begin
    }
    private fun settle(lat: Double) {
        byHand()
        repeat(6) { MasjidQuiet.fix(c, at(lat)); walk = walk!! + 5 }
    }
    private fun rested(minutes: Int) = put("stillSince", System.currentTimeMillis() - minutes * 60_000L)
    /** The visit that is over took [minutes], and ended [ago] minutes ago. */
    private fun visited(minutes: Int, ago: Int) = visits().let { a ->
        val out = System.currentTimeMillis() - ago * 60_000L
        a.getJSONObject(a.length() - 1).put("in", out - minutes * 60_000L).put("out", out).put("near", minutes * 60_000L)
        prefs.edit().putString("visits", a.toString()).commit()
    }

    private val notes get() = shadowOf(c.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager)
    private fun title(n: android.app.Notification?) = n?.extras?.getString("android.title")
    private val visitNote get() = notes.getNotification(0x3a51e)
    private val leftNote get() = notes.getNotification(0x3a51d)

    @Test fun `one message on arriving and one on leaving`() {
        look(31.5202)
        assertEquals("You are at A", title(visitNote))
        assertEquals("masjid_visit", visitNote.channelId)
        val felt = shadowOf(c.getSystemService(Context.VIBRATOR_SERVICE) as android.os.Vibrator)
        assertEquals("felt in the hand", true, felt.isVibrating)
        look(31.5202)
        look(31.525)
        assertEquals(null, visitNote)
        assertEquals("You have left A", title(leftNote))
        assertEquals("masjid_left", leftNote.channelId)
        val chime = (c.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager).getNotificationChannel("masjid_left").sound
        assertEquals("raw/sound_back", chime.path!!.trim('/'))
    }

    @Test fun `out for a moment is the same visit, without another loud message`() {
        look(31.5202)
        look(31.525)
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals("masjid_watch", visitNote.channelId)
        assertEquals(null, leftNote)
        assertEquals(1, visits().length())
        look(31.525)
        assertEquals("masjid_watch", leftNote.channelId)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `sound on now also holds after a moment outside`() {
        look(31.5202)
        MasjidQuiet.undo(c)
        look(31.525)
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `while the phone watches closely, a single look elsewhere does not end the visit`() {
        window(-10, 50)
        look(31.5202)
        MasjidQuiet.fix(c, at(31.5202))
        look(31.5225)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals(null, leftNote)
    }

    /** Asr began at the start of the window. */
    private fun asr(from: Long) {
        val w = System.currentTimeMillis() + from * 60_000
        val day = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date(w))
        what = "check:asr:$day"
        val t = JSONArray(listOf(w - 9 * 3600_000, w - 8 * 3600_000, w - 3 * 3600_000, w, w + 3 * 3600_000, w + 4 * 3600_000))
        c.getSharedPreferences("auraaq_prayer_widget", 0).edit().clear().commit()
        PrayerWidget.save(c, JSONObject().put("days", JSONObject().put(day, JSONObject().put("t", t).put("ask", JSONArray(listOf(1, 2, 3, 4, 5))))).toString())
        prefs.edit().remove("marked").remove("there").putString("windows", "[[$w,${w + 3600_000}]]").commit()
    }
    private var what = ""
    private var asrFor = false

    @Test fun `a prayer at the masjid counts as prayed, passing by does not`() {
        asr(-10)
        look(31.5202)
        MasjidQuiet.markPrayed(c)
        assertEquals("only just come", null, PrayerWidget.marked(c, what))
        val inside = visits().also { it.getJSONObject(0).put("in", System.currentTimeMillis() - 11 * 60_000).put("of", what).put("near", 11 * 60_000L) }
        prefs.edit().putString("visits", inside.toString()).commit()
        MasjidQuiet.markPrayed(c)
        assertEquals(true, PrayerWidget.marked(c, what))
        assertEquals(listOf("prayed|$what", "masjid|$what"), PrayerWidget.take(c))
        // its owner corrects it: that stays
        PrayerWidget.answer(c, "clear", what, 0)
        MasjidQuiet.markPrayed(c)
        assertEquals(null, PrayerWidget.marked(c, what))
    }

    @Test fun `ticked by its owner at the masjid, only the place is noted, and I am not at a masjid leaves the tick`() {
        asr(-10)
        PrayerWidget.answer(c, "prayed", what, 0)
        look(31.5202)
        prefs.edit().putString("visits", visits().also { it.getJSONObject(0).put("in", System.currentTimeMillis() - 11 * 60_000).put("of", what).put("near", 11 * 60_000L) }.toString()).commit()
        MasjidQuiet.markPrayed(c)
        MasjidQuiet.notHere(c)
        assertEquals(listOf("prayed|$what", "masjid|$what", "elsewhere|$what"), PrayerWidget.take(c))
        assertEquals(true, PrayerWidget.marked(c, what))
    }

    /** [minutes] of looks, one in 15 seconds, at [lat]. */
    private fun sit(lat: Double, minutes: Double) = repeat((minutes * 4).toInt()) { walk = walk!! + 15; MasjidQuiet.fix(c, at(lat)) }

    @Test fun `ten minutes within twenty metres are the prayer, then it stops looking once the masjid is left`() {
        asr(-5)
        settle(31.52005)
        sit(31.52005, 8.0)
        assertEquals("not yet ten", null, PrayerWidget.marked(c, what))
        sit(31.52005, 2.5)
        assertEquals(true, PrayerWidget.marked(c, what))
        repeat(4) { walk = walk!! + 5; MasjidQuiet.fix(c, at(31.525)) }
        assertEquals("You have left A", title(leftNote))
        assertEquals(true, leftNote.extras.getString("android.text")!!.contains("Asr is marked as prayed"))
        assertEquals(0, leftNote.actions?.size ?: 0)
        walk = walk!! + 11 * 60
        call("finish")
        assertEquals(null, MasjidQuiet.pace(c))
    }

    @Test fun `time in the masjid before the adhan is not the prayer`() {
        asr(8)
        settle(31.52005)
        sit(31.52005, 15.0)
        assertEquals(null, PrayerWidget.marked(c, what))
        sit(31.52005, 6.0)
        assertEquals(true, PrayerWidget.marked(c, what))
    }

    @Test fun `lunch next to the masjid is not a prayer, and after one no the phone stays loud there`() {
        asr(-5)
        settle(31.5204) // 44 m
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        sit(31.5204, 25.0)
        assertEquals(null, PrayerWidget.marked(c, what))
        repeat(4) { walk = walk!! + 5; MasjidQuiet.fix(c, at(31.525)) }
        assertEquals(true, leftNote.extras.getString("android.text")!!.contains("Did you pray there?"))
        assertEquals(listOf("Yes, prayed", "No"), leftNote.actions.map { it.title.toString() })
        MasjidQuiet.prayedThere(c, visits().getJSONObject(0).getLong("in"), false)
        assertEquals(null, PrayerWidget.marked(c, what))
        assertEquals(0, visits().length())
        call("finish")
        assertEquals("the masjid is still looked for", 0L, prefs.getLong("done", 0))
        sit(31.5204, 5.0)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        sit(31.52005, 2.0) // the masjid itself
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
    }

    @Test fun `a large masjid - after one yes it counts by itself where I sit`() {
        asr(-5)
        settle(31.5204)
        sit(31.5204, 12.0)
        repeat(4) { walk = walk!! + 5; MasjidQuiet.fix(c, at(31.525)) }
        MasjidQuiet.prayedThere(c, visits().getJSONObject(0).getLong("in"), true)
        assertEquals(true, PrayerWidget.marked(c, what))
        assertEquals(listOf("prayed|$what", "masjid|$what"), PrayerWidget.take(c))
        val spots = prefs.getString("spots", "")!!
        asr(-5)
        prefs.edit().putString("spots", spots).putString("visits", "[]").commit()
        put("track", MasjidTrack())
        settle(31.52045)
        sit(31.52045, 10.5)
        assertEquals(true, PrayerWidget.marked(c, what))
    }

    @Test fun `a prayer that its owner ticked is not looked for any more`() {
        asr(-5)
        assertEquals(true, MasjidQuiet.pace(c) != null)
        PrayerWidget.answer(c, "prayed", what, 0)
        call("finish")
        assertEquals(null, MasjidQuiet.pace(c))
    }

    @Test fun `I am not at a masjid opens the prayer again, and an answer Missed is never changed`() {
        asr(-10)
        look(31.5202)
        prefs.edit().putString("visits", visits().also { it.getJSONObject(0).put("in", System.currentTimeMillis() - 11 * 60_000).put("of", what).put("near", 11 * 60_000L) }.toString()).commit()
        MasjidQuiet.markPrayed(c)
        assertEquals(true, PrayerWidget.marked(c, what))
        MasjidQuiet.notHere(c)
        assertEquals(null, PrayerWidget.marked(c, what))
        PrayerWidget.answer(c, "missed", what, 0)
        prefs.edit().putString("visits", JSONArray(listOf(JSONObject().put("name", "A").put("in", System.currentTimeMillis() - 9 * 60_000).put("out", System.currentTimeMillis() - 60_000))).toString()).commit()
        MasjidQuiet.markPrayed(c)
        assertEquals(false, PrayerWidget.marked(c, what))
    }

    @Test fun `at home next to a masjid the phone keeps its sound, at that masjid it goes quiet`() {
        MasjidQuiet.setHome(c, "31.5206,74.36") // 67 m from A
        look(31.52055)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        look(31.5201)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals(listOf(31.5206, 74.36), MasjidQuiet.state(c)["home"])
        MasjidQuiet.setHome(c, "")
        assertEquals(null, MasjidQuiet.state(c)["home"])
    }

    @Test fun `Friday is announced once`() {
        val now = System.currentTimeMillis()
        prefs.edit().putString("windows", "[[${now - 60_000},${now + 3 * 3600_000},1]]").commit()
        call("friday")
        assertEquals("Jumu'ah Mubarak", title(notes.getNotification(0x3a51f)))
        assertEquals("masjid_visit", notes.getNotification(0x3a51f).channelId)
        notes.getNotification(0x3a51f).let { (c.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager).cancelAll() }
        call("friday")
        assertEquals(null, notes.getNotification(0x3a51f))
    }

    @Test fun `one message each way a prayer, also when the phone thinks it goes in and out`() {
        look(31.5202)
        look(31.525)
        visited(3, 11) // too short for the prayer, and too long ago to be the same visit
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals("masjid_watch", visitNote.channelId)
        look(31.525)
        assertEquals("masjid_watch", leftNote.channelId)
        visited(3, 90)
        window(-1, 59) // the next prayer
        look(31.5202)
        assertEquals("masjid_visit", visitNote.channelId)
        look(31.525)
        assertEquals("masjid_left", leftNote.channelId)
    }

    @Test fun `after the prayer no other masjid counts, and soon nothing is watched until the next one`() {
        window(-40, 20)
        look(31.5202)
        look(31.525)
        visited(20, 2)
        look(31.53) // another one on the way home
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        MasjidQuiet.fix(c, at(31.5305))
        assertEquals(5000L, MasjidQuiet.pace(c))
        visited(20, 11)
        call("finish")
        assertEquals(null, MasjidQuiet.pace(c))
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        window(-1, 59)
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
    }

    @Test fun `I am not at a masjid gives the sound back and switches that one off`() {
        look(31.5202)
        MasjidQuiet.notHere(c)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals(0, visits().length())
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `a new area brings its own masjids, but yours and those switched off are remembered`() {
        MasjidQuiet.setOff(c, "b", true)
        prefs.edit().putString("list", JSONArray(prefs.getString("list", "")).put(JSONObject("""{"id":"own-1","name":"Mine","lat":31.6,"lng":74.36,"own":true}""")).toString()).commit()
        fun m(id: String, lat: Double) = JSONObject().put("id", id).put("name", id).put("lat", lat).put("lng", 74.36)
        fun names() = JSONArray(MasjidQuiet.state(c)["list"] as String).let { a -> List(a.length()) { a.getJSONObject(it) } }.associate { it.getString("id") to it.optBoolean("off") }
        MasjidQuiet.keep(c, at(31.7), listOf(m("n", 31.7)))
        assertEquals(mapOf("own-1" to false, "n" to false, "b" to true), names())
        MasjidQuiet.keep(c, at(31.53), listOf(m("other-b", 31.5301))) // the same one, from another map
        assertEquals(mapOf("own-1" to false, "other-b" to true), names())
    }

    @Test fun `a bank from family - each masjid once, and my own stay as they are`() {
        MasjidQuiet.addAll(c, """[{"name":"One","lat":31.6,"lng":74.3},{"name":"Two","lat":31.7,"lng":74.3}]""")
        MasjidQuiet.addAll(c, """[{"name":"Other name","lat":31.60001,"lng":74.3},{"name":"Three","lat":31.8,"lng":74.3}]""")
        val own = JSONArray(MasjidQuiet.state(c)["list"] as String).let { a -> List(a.length()) { a.getJSONObject(it) } }.filter { it.optBoolean("own") }
        assertEquals(true, own.map { it.getString("name") }.containsAll(listOf("One", "Two", "Three")))
        assertEquals(false, own.any { it.getString("name") == "Other name" })
        assertEquals(own.size, own.map { it.getString("id") }.toSet().size)
    }

    @Test fun `the list is fetched once a month, checked, and an app update brings its own`() {
        val dir = java.io.File(c.cacheDir, "list-test").also { it.deleteRecursively() }
        fun zip(s: String) = java.io.ByteArrayOutputStream().also { o -> java.util.zip.GZIPOutputStream(o).use { it.write(s.toByteArray()) } }.toByteArray()
        fun MasjidList.text() = java.util.zip.GZIPInputStream(open()).bufferedReader().readText()
        val old = zip("1\t2\told\n")
        val new = zip("1\t2\tnew\n")
        val day = MasjidList.DAY_MS
        val t = 1000 * day
        try {
            MasjidList.least = 1
            val l = MasjidList(dir, 39) { old.inputStream() }
            assertEquals("1\t2\told\n", l.text())
            assertEquals(false, l.renew(t) { zip("not a masjid") })
            assertEquals(false, l.renew(t + 1) { new }) // tried today
            assertEquals(false, l.renew(t + 2 * day) { throw java.io.IOException() })
            assertEquals("1\t2\told\n", l.text())
            assertEquals(true, l.renew(t + 4 * day) { new })
            assertEquals("1\t2\tnew\n", l.text())
            assertEquals(false, l.renew(t + 20 * day) { new })
            assertEquals("1\t2\told\n", MasjidList(dir, 40) { old.inputStream() }.text())
            assertEquals(true, MasjidList(dir, 40) { old.inputStream() }.renew(t + 21 * day) { new })
        } finally {
            MasjidList.least = 50_000
        }
        assertEquals(true, MasjidList.good(java.io.File("src/main/assets/masjids.bin").readBytes()))
        assertEquals(false, MasjidList.good(java.io.File("src/main/assets/masjids.bin").readBytes().copyOf(9999)))
    }

    private val file = MasjidFile { java.io.File("src/main/assets/masjids.bin").inputStream() }

    @Test fun `the list in the app knows masjids with and without a name, nearest first`() {
        val l = file.around(24.7136, 46.6753, 500)!!
        val d = l.map { m -> FloatArray(1).also { Location.distanceBetween(24.7136, 46.6753, m.getDouble("lat"), m.getDouble("lng"), it) }[0] }
        assertEquals(true, l.size in 3..15)
        assertEquals(d.sorted(), d)
        assertEquals(true, d.all { it < 505 })
        assertEquals(true, l.any { it.getString("name").contains("مسجد") } && l.any { it.getString("name").isEmpty() })
        assertEquals(l.size, l.map { it.getString("id") }.toSet().size)
    }

    @Test fun `none here is not the same as a country the list does not cover`() {
        fun f(s: String) = MasjidFile { java.io.ByteArrayInputStream(java.io.ByteArrayOutputStream().also { o -> java.util.zip.GZIPOutputStream(o).use { it.write(s.toByteArray()) } }.toByteArray()) }
        val one = f("2470000\t4670000\tمسجد النور\n")
        assertEquals(listOf("مسجد النور"), one.around(24.7001, 46.7, 500)!!.map { it.getString("name") })
        assertEquals(0, one.around(24.75, 46.7, 500)!!.size)
        assertEquals(null, one.around(51.5, 0.0, 500))
        assertEquals(null, file.around(51.5, 0.0, 1500))
    }

    private fun window(from: Long, to: Long) = System.currentTimeMillis().let { prefs.edit().putString("windows", "[[${it + from * 60_000},${it + to * 60_000}]]").commit() }

    @Test fun `between prayers a masjid is passed over, and the leaving still counts`() {
        window(30, 90)
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        window(-10, 50)
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        window(30, 90) // the hour is over during the visit
        look(31.525)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `looks closely only near a masjid and while moving, slower inside, and not at all between prayers`() {
        MasjidQuiet.fix(c, at(31.515)) // 555 m
        assertEquals(null, MasjidQuiet.pace(c))
        MasjidQuiet.fix(c, at(31.518)) // 222 m
        assertEquals(5000L, MasjidQuiet.pace(c))
        rested(4) // sitting at home
        assertEquals(null, MasjidQuiet.pace(c))
        look(31.5202)
        assertEquals(15_000L, MasjidQuiet.pace(c))
        MasjidQuiet.fix(c, at(31.5225)) // gone? look closely
        assertEquals(5000L, MasjidQuiet.pace(c))
        repeat(3) { MasjidQuiet.fix(c, at(31.5225)) }
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        window(30, 90)
        assertEquals(null, MasjidQuiet.pace(c))
        prefs.edit().putStringSet("inside", setOf("a")).commit()
        assertEquals(15_000L, MasjidQuiet.pace(c))
    }

    @Test fun `at home near a masjid it stays asleep, walking there wakes it`() {
        fun near(lat: Double): Boolean { call("placed", at(lat)); return MasjidQuiet.approaching(c, at(lat)) }
        assertEquals(false, near(31.5185)) // 167 m: home
        assertEquals(false, near(31.5186))
        assertEquals(true, near(31.5193))
        assertEquals(true, near(31.5202))
        assertEquals(false, near(31.51))
    }

    @Test fun `walking past for more than a minute is not a visit`() {
        prefs.edit().putString("entered", JSONObject().put("a", System.currentTimeMillis() - 70_000L).toString()).commit()
        MasjidQuiet.fix(c, at(31.5195))
        MasjidQuiet.fix(c, at(31.5202))
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        put("track", MasjidTrack())
        settle(31.5202)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
    }

    @Test fun `a minute inside the circle makes it quiet, passing by does not, one stray reading does not end it`() {
        window(-10, 50)
        prefs.edit().putString("at", "31.52,74.36").commit()
        fun entered(secondsAgo: Int) = prefs.edit().putString("entered", JSONObject().put("a", System.currentTimeMillis() - secondsAgo * 1000L).toString()).commit()
        MasjidQuiet.fix(c, at(31.5202))
        MasjidQuiet.fix(c, at(31.5225))
        assertEquals("{}", prefs.getString("entered", ""))
        entered(30)
        MasjidQuiet.fix(c, at(31.5202))
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        entered(61)
        settle(31.5202)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        MasjidQuiet.fix(c, at(31.5225))
        MasjidQuiet.fix(c, at(31.5202))
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        repeat(4) { MasjidQuiet.fix(c, at(31.5225)) }
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `100 m means 100 m, at 150 m the sound is back, at the edge or on a vague reading it is not`() {
        look(31.5202)
        repeat(6) { MasjidQuiet.fix(c, at(31.52103)) } // 115 m
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        repeat(6) { MasjidQuiet.fix(c, at(31.52135, 60f)) } // 150 m, but perhaps 90
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        repeat(4) { MasjidQuiet.fix(c, at(31.52135)) }
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals("You have left A", title(leftNote))
    }

    private val question get() = notes.getNotification(0x3a520)
    /** Two looks at one place, [minutes] apart. */
    private fun stopped(lat: Double, minutes: Int = 3) {
        MasjidQuiet.wonder(c, at(lat))
        prefs.edit().putString("stop", "$lat,74.36,${System.currentTimeMillis() - minutes * 60_000L}").commit()
        MasjidQuiet.wonder(c, at(lat))
    }

    @Test fun `at an unknown place it asks, and yes makes it quiet and keeps the masjid`() {
        MasjidQuiet.wonder(c, at(31.525))
        assertEquals(null, question) // only stopped a moment ago
        stopped(31.525)
        assertEquals("Are you at a masjid?", title(question))
        assertEquals(listOf("Yes", "No"), question.actions.map { it.title.toString() })
        MasjidQuiet.answer(c, true)
        assertEquals(null, question)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals("You are at the masjid", title(visitNote))
        look(31.528)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        visited(3, 90)
        window(-1, 59) // the next prayer: known now
        look(31.525)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        val own = JSONArray(MasjidQuiet.state(c)["list"] as String).let { a -> List(a.length()) { a.getJSONObject(it) } }.single { it.optBoolean("own") }
        MasjidQuiet.rename(c, own.getString("id"), "Mine")
        assertEquals(true, (MasjidQuiet.state(c)["list"] as String).contains("Mine"))
    }

    @Test fun `no is remembered, and one question a prayer is enough`() {
        stopped(31.525)
        MasjidQuiet.answer(c, false)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        stopped(31.5275) // elsewhere, the same prayer
        assertEquals(null, question)
        window(-1, 59)
        stopped(31.525)
        assertEquals(null, question)
        stopped(31.5275)
        assertEquals("Are you at a masjid?", title(question))
        MasjidQuiet.wonder(c, at(31.60)) // gone: the question goes too
        assertEquals(null, question)
    }

    @Test fun `not a third time without an answer`() {
        for (i in 1L..3L) {
            window(-i, 59)
            stopped(31.525)
            assertEquals(i <= 2, question != null)
            (c.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager).cancelAll()
        }
    }

    @Test fun `no question at a known masjid, one switched off, between prayers, driving, or when it may not ask`() {
        stopped(31.5202)
        assertEquals(null, question)
        MasjidQuiet.setOff(c, "a", true)
        stopped(31.5202)
        assertEquals(null, question)
        prefs.edit().putString("stop", "31.525,74.36,${System.currentTimeMillis() - 180_000}").commit()
        MasjidQuiet.wonder(c, at(31.525).apply { speed = 12f })
        assertEquals(null, question)
        MasjidQuiet.setAsk(c, false)
        stopped(31.525)
        assertEquals(null, question)
        MasjidQuiet.setAsk(c, true)
        window(60, 120)
        stopped(31.525)
        assertEquals(null, question)
    }

    @Test fun `I am at one now counts at any time`() {
        window(30, 90)
        call("look", at(31.5202), false, true, false)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
    }

    @Test fun `a look every few minutes waits a minute before the phone goes quiet`() {
        window(-10, 50)
        call("look", at(31.5202), true, false, false)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals(true, JSONObject(prefs.getString("entered", "{}")!!).has("a"))
    }

    @Test fun `quiet on arriving, sound on leaving`() {
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        look(31.525)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals("vibrate", visits().getJSONObject(0).getString("how"))
        assertEquals(true, visits().getJSONObject(0).has("out"))
    }

    @Test fun `a vague place or one outside the circle changes nothing`() {
        look(31.5202, 400f)
        look(31.5215)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals(0, visits().length())
    }

    @Test fun `a leaving that was missed does not block the next masjid, nor the same one later`() {
        prefs.edit().putStringSet("inside", setOf("a")).putString("visits", """[{"name":"A","in":${System.currentTimeMillis() - 5 * 3600_000L},"how":"vibrate"}]""").commit()
        call("arrive", listOf("b"), null, false)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        look(31.525)
        prefs.edit().putStringSet("inside", setOf("a")).commit() // left over, with no visit going on
        call("arrive", listOf("a"), null, false)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals(3, visits().length())
    }

    @Test fun `removing a masjid while inside gives the sound back`() {
        look(31.5202)
        MasjidQuiet.remove(c, "a")
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals(emptySet<String>(), prefs.getStringSet("inside", null))
    }

    @Test fun `Sound on now holds for the visit, not for the next one`() {
        look(31.5202)
        MasjidQuiet.undo(c)
        look(31.5202)
        call("arrive", listOf("b"), null, false) // an overlapping circle
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        look(31.56)
        look(31.53)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
    }

    @Test fun `a phone that was already quiet is left alone`() {
        audio.ringerMode = AudioManager.RINGER_MODE_SILENT
        look(31.5202)
        look(31.56)
        assertEquals(AudioManager.RINGER_MODE_SILENT, audio.ringerMode)
        assertEquals("already", visits().getJSONObject(0).getString("how"))
    }

    @Test fun `switched off, or that masjid switched off, nothing happens`() {
        MasjidQuiet.setOff(c, "a", true)
        look(31.5202)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        prefs.edit().putBoolean("enabled", false).commit()
        look(31.53)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    // ---- a whole visit, second by second ----

    private class Way(val quiet: Double?, val back: Double?, val door: Double, val out: Double, val up: Double)

    /** A phone carried along [path] (metres east and north of the masjid, indoors, being carried), with a GPS that drifts and is
     *  worse indoors. Returns when the phone went quiet and when the sound came back. */
    private fun go(rng: java.util.Random, end: Double, begins: Double, path: (Double) -> List<Double>): Pair<Double?, Double?> {
        setUp()
        val begin = byHand()
        MasjidQuiet.senses = { true }
        prefs.edit().putString("at", "31.52,74.36").putInt("listOf", 0).putString("windows", "[[${begin - (begins * 1000).toLong()},${begin + 7200_000},0,${begin - (begins * 1000).toLong() + 25 * 60_000}]]").commit()
        if (asrFor) asr(-1)
        val e = doubleArrayOf(0.0, 0.0)
        var quiet: Double? = null
        var t = rng.nextDouble() * 12
        var spoke = -99.0
        while (t < end) {
            walk = t
            val (x, y, indoors, carried) = path(t)
            if (carried == 1.0 && t - spoke > 12) { // the sensor speaks some seconds after the first steps, then now and then
                spoke = t
                MasjidQuiet.carried()
            }
            val acc = if (indoors == 1.0) 12 + rng.nextDouble() * 16 else 4 + rng.nextDouble() * 8
            for (i in 0..1) e[i] = .8 * e[i] + .6 * rng.nextGaussian() * acc * .66
            val l = Location("test").apply {
                latitude = 31.52 + (y + e[1]) / 111_000
                longitude = 74.36 + (x + e[0]) / (111_320 * Math.cos(Math.toRadians(31.52)))
                accuracy = acc.toFloat()
                time = MasjidQuiet.now()
            }
            MasjidQuiet.fix(c, l)
            val loud = audio.ringerMode == AudioManager.RINGER_MODE_NORMAL
            if (quiet == null && !loud) quiet = t
            if (quiet != null && loud) return quiet to t
            t += (MasjidQuiet.pace(c) ?: 5000L).let { if (it == 0L) 5.0 else it / 1000.0 }
        }
        return quiet to null
    }

    private operator fun <T> List<T>.component4() = this[3]

    private fun visit(rng: java.util.Random): Way {
        val from = rng.nextDouble() * 6.28
        val to = rng.nextDouble() * 6.28
        val start = 200 + rng.nextDouble() * 250
        val stay = 1260 + rng.nextDouble() * 600
        val r = rng.nextDouble() * 18
        val off = listOf(rng.nextGaussian() * 14, rng.nextGaussian() * 14) // the point on the map is not exact either
        val there = (start - r) / 1.3
        val (q, b) = go(rng, there + stay + 500, 300.0) { t ->
            val d = if (t < there) start - 1.3 * t else if (t < there + stay) r else r + 1.3 * (t - there - stay)
            val a = if (t < there + stay) from else to
            listOf(off[0] + d * Math.cos(a), off[1] + d * Math.sin(a), if (d < 25) 1.0 else 0.0, if (t < there || t > there + stay) 1.0 else 0.0)
        }
        return Way(q, b, (start - 25) / 1.3, there + stay + (25 - r) / 1.3, there + stay)
    }

    @Test fun `sixty walks to the masjid and back, quiet and loud again within seconds, never loud in the prayer`() {
        val rng = java.util.Random(7)
        val all = List(60) { visit(rng) }
        val quiet = all.map { it.quiet!! - it.door }.sorted()
        val back = all.map { it.back!! - it.out }.sorted()
        println("VISITS quiet median ${quiet[30].toInt()} s, 9 of 10 ${quiet[53].toInt()} s; back median ${back[30].toInt()} s, 9 of 10 ${back[53].toInt()} s")
        assertEquals(emptyList<Double>(), all.filter { it.back!! < it.up }.map { it.back })
        assertEquals(true, quiet[30] < 45 && quiet[53] < 110)
        assertEquals(true, back[30] < 45 && back[53] < 75)
    }

    @Test fun `with a drifting GPS - prayers in the masjid count, lunches next door do not`() {
        val rng = java.util.Random(11)
        fun marks(metres: Double, pin: Double, times: Int) = (1..times).count {
            asrFor = true
            val a = rng.nextDouble() * 6.28
            val o = listOf(rng.nextGaussian() * pin, rng.nextGaussian() * pin)
            go(rng, 1500.0, 60.0) { t -> val d = maxOf(metres, 260 - 1.3 * t); listOf(o[0] + d * Math.cos(a), o[1] + d * Math.sin(a), 1.0, if (d > metres) 1.0 else 0.0) }
            PrayerWidget.marked(c, what) == true
        }.also { asrFor = false }
        val inside = marks(6.0, 5.0, 40)
        val lunch = marks(45.0, 0.0, 40)
        val close = marks(32.0, 0.0, 40)
        println("NEAR inside $inside of 40, 32 m $close, 45 m $lunch")
        assertEquals(true, inside >= 34)
        assertEquals(true, lunch == 0 && close <= 4)
    }

    @Test fun `a red light, driving past and walking past at some distance are not visits`() {
        val rng = java.util.Random(3)
        fun car(waits: Int) = (1..40).count { go(rng, 300.0, 300.0) { t -> listOf(if (t < 30) 300 - 10 * t else if (t < 30 + waits) 0.0 else -10 * (t - 30 - waits), 55.0, 0.0, 1.0) }.first != null }
        val past = (1..40).count { go(rng, 460.0, 300.0) { t -> listOf(300 - 1.3 * t, 60.0, 0.0, 1.0) }.first != null }
        println("PAST red light ${car(40)} of 40, driving ${car(0)}, walking $past")
        assertEquals(0, car(40))
        assertEquals(0, car(0))
        assertEquals(true, past <= 4)
    }

    @Test fun `before the prayer is over, moving about inside does not bring the sound back`() {
        val rng = java.util.Random(5)
        repeat(20) {
            val (q, b) = go(rng, 1200.0, 60.0) { t -> listOf(if (t < 150) 200 - 1.3 * t else if (t < 800) 5.0 else minOf(60.0, 5 + 1.3 * (t - 800)), 0.0, 1.0, if (t < 150 || t in 800.0..850.0) 1.0 else 0.0) }
            assertEquals(true, q != null)
            assertEquals(null, b)
        }
    }

    @Test fun `a phone that lies still is not looked for, a walk wakes it, and farther away it looks less often`() {
        byHand()
        MasjidQuiet.senses = { true }
        put("moved", -90_000L)
        MasjidQuiet.fix(c, at(31.518))
        assertEquals(5000L, MasjidQuiet.pace(c))
        walk = 200.0
        assertEquals(0L, MasjidQuiet.pace(c))
        MasjidQuiet.carried()
        assertEquals(true, MasjidQuiet.pace(c)!! in 5000L..10_000L)
        MasjidQuiet.fix(c, at(31.51))
        assertEquals(30_000L, MasjidQuiet.pace(c))
        window(30, 90)
        assertEquals(null, MasjidQuiet.pace(c))
    }
}
