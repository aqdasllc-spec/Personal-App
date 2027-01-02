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
        prefs.edit().clear().putBoolean("enabled", true).putString("list", list.toString()).commit()
        audio.ringerMode = AudioManager.RINGER_MODE_NORMAL
        window(-10, 50)
        put("fixed", -90_000L)
        put("outs", 0)
        put("nearest", null)
        put("still", null)
        put("stillSince", 0L)
        put("track", MasjidTrack())
        put("moved", -90_000L)
        put("refreshed", -60_000L)
        MasjidQuiet.now = System::currentTimeMillis
        MasjidQuiet.ticks = android.os.SystemClock::elapsedRealtime
        MasjidQuiet.senses = { false }
        MasjidQuiet.counts = { false }
        put("stepped", -90_000L)
        put("hushed", -90_000L)
        (MasjidQuiet::class.java.getDeclaredField("recent").apply { isAccessible = true }.get(MasjidQuiet) as ArrayDeque<*>).clear()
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
        put("stepped", 0L)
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
        look(31.5201)
        assertEquals("You are at A", title(visitNote))
        assertEquals("masjid_visit", visitNote.channelId)
        val felt = shadowOf(c.getSystemService(Context.VIBRATOR_SERVICE) as android.os.Vibrator)
        assertEquals("felt in the hand", true, felt.isVibrating)
        look(31.5201)
        look(31.525)
        assertEquals(null, visitNote)
        assertEquals("You have left A", title(leftNote))
        assertEquals("masjid_left", leftNote.channelId)
        val chime = (c.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager).getNotificationChannel("masjid_left").sound
        assertEquals("raw/sound_back", chime.path!!.trim('/'))
    }

    @Test fun `out for a moment is the same visit, without another loud message`() {
        look(31.5201)
        look(31.525)
        look(31.5201)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals("masjid_watch", visitNote.channelId)
        assertEquals(null, leftNote)
        assertEquals(1, visits().length())
        look(31.525)
        assertEquals("masjid_watch", leftNote.channelId)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `sound on now also holds after a moment outside`() {
        look(31.5201)
        MasjidQuiet.undo(c)
        look(31.525)
        look(31.5201)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `while the phone watches closely, a single look elsewhere does not end the visit`() {
        window(-10, 50)
        look(31.5201)
        MasjidQuiet.fix(c, at(31.5201))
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
        look(31.5201)
        MasjidQuiet.markPrayed(c)
        assertEquals("only just come", null, PrayerWidget.marked(c, what))
        val inside = visits().also { it.getJSONObject(0).put("in", System.currentTimeMillis() - 8 * 60_000).put("of", what).put("near", 8 * 60_000L) }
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
        look(31.5201)
        prefs.edit().putString("visits", visits().also { it.getJSONObject(0).put("in", System.currentTimeMillis() - 8 * 60_000).put("of", what).put("near", 8 * 60_000L) }.toString()).commit()
        MasjidQuiet.markPrayed(c)
        MasjidQuiet.notHere(c)
        assertEquals(listOf("prayed|$what", "masjid|$what", "elsewhere|$what"), PrayerWidget.take(c))
        assertEquals(true, PrayerWidget.marked(c, what))
    }

    /** [minutes] of looks, one in 15 seconds, at [lat]. */
    private fun sit(lat: Double, minutes: Double) = repeat((minutes * 4).toInt()) { walk = walk!! + 15; MasjidQuiet.fix(c, at(lat)) }

    @Test fun `seven minutes within twenty metres are the prayer, then it stops looking once the masjid is left`() {
        asr(-5)
        settle(31.52005)
        sit(31.52005, 5.5)
        assertEquals("not yet seven", null, PrayerWidget.marked(c, what))
        sit(31.52005, 1.5)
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
        sit(31.52005, 12.0)
        assertEquals(null, PrayerWidget.marked(c, what))
        sit(31.52005, 4.0)
        assertEquals(true, PrayerWidget.marked(c, what))
    }

    @Test fun `lunch next to the masjid - the phone stays loud, asks once, and after one no never again`() {
        asr(-5)
        settle(31.5204) // 44 m
        sit(31.5204, 2.5)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals("Are you in A?", title(question))
        MasjidQuiet.answer(c, false)
        sit(31.5204, 25.0)
        assertEquals(null, PrayerWidget.marked(c, what))
        assertEquals(0, visits().length())
        prefs.edit().remove("askedAt").commit() // the next prayer
        sit(31.5204, 4.0)
        assertEquals(null, question)
        sit(31.52005, 2.0) // the masjid itself
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
    }

    @Test fun `a large masjid - after one yes it goes quiet and counts by itself where I sit`() {
        asr(-5)
        settle(31.5204)
        sit(31.5204, 2.5)
        assertEquals("Are you in A?", title(question))
        MasjidQuiet.answer(c, true)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals("You are at A", title(visitNote))
        assertEquals("no second masjid", 2, JSONArray(MasjidQuiet.state(c)["list"] as String).length())
        sit(31.5204, 7.5)
        assertEquals(true, PrayerWidget.marked(c, what))
        call("leave", listOf("a"), false)
        val spots = prefs.getString("spots", "")!!
        asr(-5)
        prefs.edit().putString("spots", spots).putString("visits", "[]").commit()
        put("track", MasjidTrack())
        settle(31.52045)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        sit(31.52045, 7.5)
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
        look(31.5201)
        prefs.edit().putString("visits", visits().also { it.getJSONObject(0).put("in", System.currentTimeMillis() - 8 * 60_000).put("of", what).put("near", 8 * 60_000L) }.toString()).commit()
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
        look(31.5201)
        look(31.525)
        visited(3, 11) // too short for the prayer, and too long ago to be the same visit
        look(31.5201)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals("masjid_watch", visitNote.channelId)
        look(31.525)
        assertEquals("masjid_watch", leftNote.channelId)
        visited(3, 90)
        window(-1, 59) // the next prayer
        look(31.5201)
        assertEquals("masjid_visit", visitNote.channelId)
        look(31.525)
        assertEquals("masjid_left", leftNote.channelId)
    }

    @Test fun `after the prayer no other masjid counts, and soon nothing is watched until the next one`() {
        window(-40, 20)
        look(31.5201)
        look(31.525)
        visited(20, 2)
        look(31.53) // another one on the way home
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        MasjidQuiet.fix(c, at(31.5305))
        assertEquals(3000L, MasjidQuiet.pace(c))
        visited(20, 11)
        call("finish")
        assertEquals(null, MasjidQuiet.pace(c))
        look(31.5201)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        put("fixed", -90_000L)
        window(-1, 59)
        look(31.5201)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
    }

    @Test fun `I am not at a masjid gives the sound back and switches that one off`() {
        look(31.5201)
        MasjidQuiet.notHere(c)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals(0, visits().length())
        look(31.5201)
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
        look(31.5201)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        window(-10, 50)
        look(31.5201)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        window(30, 90) // the hour is over during the visit
        look(31.525)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `looks every second from fifty metres on, less often farther away and inside, and not at all between prayers`() {
        MasjidQuiet.fix(c, at(31.515)) // 555 m
        assertEquals(null, MasjidQuiet.pace(c))
        MasjidQuiet.fix(c, at(31.518)) // 222 m
        assertEquals(3000L, MasjidQuiet.pace(c))
        MasjidQuiet.fix(c, at(31.5204)) // 44 m
        assertEquals(1000L, MasjidQuiet.pace(c))
        MasjidQuiet.fix(c, at(31.518))
        rested(4) // sitting at home
        assertEquals(null, MasjidQuiet.pace(c))
        put("fixed", -90_000L)
        look(31.5201)
        assertEquals(2000L, MasjidQuiet.pace(c))
        MasjidQuiet.fix(c, at(31.5206)) // gone? look closely
        assertEquals(1000L, MasjidQuiet.pace(c))
        repeat(4) { MasjidQuiet.fix(c, at(31.5206)) }
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        window(30, 90)
        assertEquals(null, MasjidQuiet.pace(c))
        prefs.edit().putStringSet("inside", setOf("a")).commit()
        assertEquals(2000L, MasjidQuiet.pace(c))
    }

    @Test fun `at home near a masjid it stays asleep, walking there wakes it`() {
        fun near(lat: Double): Boolean { call("placed", at(lat)); return MasjidQuiet.approaching(c, at(lat)) }
        assertEquals(false, near(31.5188)) // 133 m: home
        assertEquals(false, near(31.5189))
        assertEquals(true, near(31.5195))
        assertEquals(true, near(31.5201))
        assertEquals(false, near(31.51))
    }

    /** On foot from [from] to [to], a look a second, [acc] metres right. */
    private fun go(from: Double, to: Double, seconds: Int, acc: Float = 8f) = repeat(seconds) { i ->
        walk = walk!! + 1
        MasjidQuiet.step()
        MasjidQuiet.fix(c, at(from + (to - from) * (i + 1) / seconds, acc))
    }

    @Test fun `quiet the moment the twenty metres are reached, and loud again once they are left`() {
        byHand()
        MasjidQuiet.senses = { true }
        MasjidQuiet.counts = { true }
        go(31.5210, 31.52025, 60) // to 28 m
        assertEquals("not yet", AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        go(31.52025, 31.52012, 11) // to 13 m
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        sit(31.52012, 2.0)
        go(31.52012, 31.52032, 17) // to 36 m
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `without steps no distance the GPS dreams up brings the sound back, with steps it does`() {
        byHand()
        MasjidQuiet.senses = { true }
        MasjidQuiet.counts = { true }
        go(31.5204, 31.5200, 34)
        sit(31.5200, 1.0)
        for (metres in listOf(30, 45, 55, 40, 50)) repeat(10) { walk = walk!! + 4; MasjidQuiet.fix(c, at(31.52 + metres / 111_000.0, 12f)) }
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        go(31.52, 31.52, 20) // to the tap and back
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        go(31.52, 31.5205, 42)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `driven away without a step, the sound comes back too`() {
        byHand()
        MasjidQuiet.senses = { true }
        MasjidQuiet.counts = { true }
        go(31.5204, 31.5200, 34)
        sit(31.5200, 1.0)
        repeat(5) { walk = walk!! + 4; MasjidQuiet.fix(c, at(31.5210 + it * .0004)) }
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    /** Friday: watched since an hour ago, the prayer is over in [over] minutes. */
    private fun jumuah(over: Int) = System.currentTimeMillis().let { prefs.edit().putString("windows", "[[${it - 3600_000},${it + 7200_000},1,${it + over * 60_000L}]]").commit() }

    @Test fun `at Jumu'ah a row in the street counts, and until it is over only who is far away has left`() {
        jumuah(40)
        settle(31.5204) // 44 m
        sit(31.5204, 1.0)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        assertEquals(null, question)
        repeat(20) { walk = walk!! + 2; MasjidQuiet.fix(c, at(31.52075)) } // moved up by 39 m
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        walk = walk!! + 41 * 60 // it is over
        repeat(5) { walk = walk!! + 2; MasjidQuiet.fix(c, at(31.5208)) }
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    private fun planned(vararg n: Triple<Int, String, Long>) {
        val f = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", java.util.Locale.US).apply { timeZone = java.util.TimeZone.getTimeZone("UTC") }
        val a = JSONArray(n.map { (id, channel, at) -> JSONObject().put("id", id).put("channelId", channel).put("timeZoneName", "UTC").put("scheduledDateTime", f.format(java.util.Date(at))) })
        c.getSharedPreferences("scheduled_notifications", 0).edit().putString("scheduled_notifications", a.toString()).commit()
        for ((id, _, at) in n) (c.getSystemService(Context.ALARM_SERVICE) as android.app.AlarmManager).setExact(android.app.AlarmManager.RTC_WAKEUP, at, android.app.PendingIntent.getBroadcast(c, id,
            android.content.Intent(c, com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver::class.java), android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT))
    }
    @Suppress("DEPRECATION")
    private fun armed() = shadowOf(c.getSystemService(Context.ALARM_SERVICE) as android.app.AlarmManager).scheduledAlarms.mapNotNull { a -> a.operation?.let { shadowOf(it) } }
        .filter { it.savedIntent.component?.className?.endsWith("ScheduledNotificationReceiver") == true }.map { it.requestCode }.sorted()

    @Test fun `inside, a reminder with the alarm sound is held, also one set anew, and the passed one never comes late`() {
        val now = System.currentTimeMillis()
        planned(Triple(71, "prayer_alarm", now + 600_000), Triple(72, "prayer_times", now + 600_000), Triple(73, "prayer_alarm", now + 5 * 3600_000L))
        look(31.5201)
        assertEquals(listOf(72, 73), armed())
        planned(Triple(74, "prayer_alarm", now + 300_000)) // the app has planned again
        MasjidQuiet.hush(c, atOnce = true)
        assertEquals(listOf(72, 73), armed())
        MasjidQuiet.now = { now + 900_000 }
        look(31.525)
        assertEquals(false, c.getSharedPreferences("scheduled_notifications", 0).getString("scheduled_notifications", "")!!.contains(":74"))
    }

    @Test fun `walking past on the other side of the street is not a visit`() {
        byHand()
        MasjidQuiet.counts = { true }
        go(31.5208, 31.52028, 50)
        go(31.52028, 31.5208, 50)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `one stray look inside is not enough, some more are, and one outside does not end it`() {
        byHand()
        MasjidQuiet.fix(c, at(31.5206))
        walk = walk!! + 15
        MasjidQuiet.fix(c, at(31.5201))
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        repeat(2) { walk = walk!! + 1; MasjidQuiet.fix(c, at(31.5201)) }
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        MasjidQuiet.fix(c, at(31.5225))
        MasjidQuiet.fix(c, at(31.5201))
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        repeat(5) { MasjidQuiet.fix(c, at(31.5225)) }
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
    }

    @Test fun `twenty metres mean twenty metres, and a vague reading ends nothing`() {
        look(31.5201)
        repeat(6) { MasjidQuiet.fix(c, at(31.5203)) } // 33 m, but perhaps 18
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        repeat(6) { MasjidQuiet.fix(c, at(31.5206, 60f)) } // 67 m, but perhaps 7
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        repeat(5) { MasjidQuiet.fix(c, at(31.5204)) } // 44 m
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
        stopped(31.5201)
        assertEquals(null, question)
        MasjidQuiet.setOff(c, "a", true)
        stopped(31.5201)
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
        call("look", at(31.5201), false, true, false)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
    }

    @Test fun `a look every few minutes waits a minute before the phone goes quiet`() {
        window(-10, 50)
        call("look", at(31.5201), true, false, false)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals(true, JSONObject(prefs.getString("entered", "{}")!!).has("a"))
    }

    @Test fun `quiet on arriving, sound on leaving`() {
        look(31.5201)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
        look(31.525)
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals("vibrate", visits().getJSONObject(0).getString("how"))
        assertEquals(true, visits().getJSONObject(0).has("out"))
    }

    @Test fun `a vague place or one outside the circle changes nothing`() {
        look(31.5201, 400f)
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
        look(31.5201)
        MasjidQuiet.remove(c, "a")
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        assertEquals(emptySet<String>(), prefs.getStringSet("inside", null))
    }

    @Test fun `Sound on now holds for the visit, not for the next one`() {
        look(31.5201)
        MasjidQuiet.undo(c)
        look(31.5201)
        call("arrive", listOf("b"), null, false) // an overlapping circle
        assertEquals(AudioManager.RINGER_MODE_NORMAL, audio.ringerMode)
        look(31.56)
        look(31.53)
        assertEquals(AudioManager.RINGER_MODE_VIBRATE, audio.ringerMode)
    }

    @Test fun `a phone that was already quiet is left alone`() {
        audio.ringerMode = AudioManager.RINGER_MODE_SILENT
        look(31.5201)
        look(31.56)
        assertEquals(AudioManager.RINGER_MODE_SILENT, audio.ringerMode)
        assertEquals("already", visits().getJSONObject(0).getString("how"))
    }

    @Test fun `switched off, or that masjid switched off, nothing happens`() {
        MasjidQuiet.setOff(c, "a", true)
        look(31.5201)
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
        MasjidQuiet.counts = { true }
        prefs.edit().putString("at", "31.52,74.36").putInt("listOf", 0).putString("windows", "[[${begin - (begins * 1000).toLong()},${begin + 7200_000},0,${begin - (begins * 1000).toLong() + 25 * 60_000}]]").commit()
        if (asrFor) asr(-1)
        known?.let { (e, n) -> prefs.edit().putString("spots", JSONArray(listOf(JSONObject().put("lat", 31.52 + n / 111_000).put("lng", 74.36 + e / (111_320 * Math.cos(Math.toRadians(31.52)))).put("in", true))).toString()).commit() }
        nights?.let { prefs.edit().putString("windows", "[[${begin - 60_000},${begin + 3540_000},0,${begin + it * 1000L}]]").commit() }
        overAt?.let { prefs.edit().putString("windows", "[[${begin - 60_000},${begin + 7200_000},1,${begin + it * 1000L}]]").commit() }
        val e = doubleArrayOf(0.0, 0.0)
        var quiet: Double? = null
        var t = rng.nextDouble() * 12
        var spoke = -99.0
        var since = -1.0
        var before = t
        while (t < end) {
            walk = t
            val (x, y, indoors, carried) = path(t)
            if (carried == 1.0 && t - spoke > 12) { // the sensor speaks some seconds after the first steps, then now and then
                spoke = t
                MasjidQuiet.carried()
            }
            if (carried != 1.0) since = -1.0 else if (since < 0) since = t
            if (since >= 0 && t - since > 5) MasjidQuiet.step()
            val acc = if (indoors == 1.0) 12 + rng.nextDouble() * 16 else 4 + rng.nextDouble() * 8
            for (i in 0..1) { val k = Math.exp(-(t - before) / 22); e[i] = k * e[i] + Math.sqrt(1 - k * k) * rng.nextGaussian() }
            before = t
            val l = Location("test").apply {
                latitude = 31.52 + (y + e[1] * acc * .66) / 111_000
                longitude = 74.36 + (x + e[0] * acc * .66) / (111_320 * Math.cos(Math.toRadians(31.52)))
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

    /** Where the phone has learned that they pray, in metres from the masjid's point on the map. */
    private var known: Pair<Double, Double>? = null

    /** Friday: seconds from the start until the prayer is over. */
    private var overAt: Int? = null

    /** A night of Ramadan: the phone looks for an hour, the prayer goes on for longer. */
    private var nights: Int? = null

    @Test fun `Isha with taraweeh goes on long after the hour, and the phone stays quiet until one leaves`() {
        val rng = java.util.Random(21)
        nights = 4800
        val all = List(20) { visit(rng, long = 5400.0 + rng.nextDouble() * 1800) }
        nights = null
        val back = all.map { (it.back ?: 9999.0) - it.out }.sorted()
        println("TARAWEEH never quiet ${all.count { it.quiet == null }}, loud in the prayer ${all.count { it.back != null && it.back < it.up }} of 20; back median ${back[10].toInt()} s, 19 of 20 ${back[18].toInt()} s")
        assertEquals(0, all.count { it.quiet == null })
        assertEquals(0, all.count { it.back != null && it.back < it.up })
        assertEquals(true, back[18] < 60)
    }

    @Test fun `a whole Jumu'ah, wherever one sits and moves up, stays quiet until one walks out after it`() {
        val rng = java.util.Random(9)
        val all = List(40) {
            val r = rng.nextDouble() * 35 // a large masjid, or a row in the street
            val a = rng.nextDouble() * 6.28
            val up = 900 + rng.nextDouble() * 1500 // moves up to another row
            overAt = 3300
            go(rng, 4000.0, 60.0) { t ->
                val d = if (t < 150) maxOf(r, 230 - 1.3 * t) else if (t < 3500) r else r + 1.3 * (t - 3500)
                val row = (t - up).coerceIn(0.0, 10.0) * if (r > 12) -1.0 else 1.0
                listOf((d + row) * Math.cos(a), (d + row) * Math.sin(a), if (d < 40) 1.0 else 0.0, if (t < 150 || t in up..up + 10 || t > 3500) 1.0 else 0.0)
            }
        }
        overAt = null
        val late = all.map { (it.first ?: 9999.0) }.sorted()
        println("FRIDAY quiet after 9 of 10 ${late[36].toInt()} s from 200 m away, never ${all.count { it.first == null }}; loud in the prayer ${all.count { it.second != null && it.second!! < 3300 }}, back after leaving ${all.count { it.second != null }} of 40")
        assertEquals(0, all.count { it.first == null })
        assertEquals(0, all.count { it.second != null && it.second!! < 3300 })
        assertEquals(40, all.count { it.second != null })
    }

    private operator fun <T> List<T>.component4() = this[3]

    private fun visit(rng: java.util.Random, regular: Boolean = false, long: Double? = null): Way {
        val from = rng.nextDouble() * 6.28
        val to = rng.nextDouble() * 6.28
        val start = 200 + rng.nextDouble() * 250
        val stay = long ?: (1260 + rng.nextDouble() * 600)
        val r = rng.nextDouble() * 14
        val off = listOf(rng.nextGaussian() * 6, rng.nextGaussian() * 6) // the point on the map is not exact either
        val there = (start - r) / 1.3
        known = if (regular) off[0] + r * Math.cos(from) + rng.nextGaussian() * 5 to off[1] + r * Math.sin(from) + rng.nextGaussian() * 5 else null
        val (q, b) = go(rng, there + stay + 500, 300.0) { t ->
            val d = if (t < there) start - 1.3 * t else if (t < there + stay) r else r + 1.3 * (t - there - stay)
            val a = if (t < there + stay) from else to
            listOf(off[0] + d * Math.cos(a), off[1] + d * Math.sin(a), if (d < 25) 1.0 else 0.0, if (t < there || t > there + stay) 1.0 else 0.0)
        }
        known = null
        return Way(q, b, (start - 20) / 1.3, there + stay + (20 - r) / 1.3, there + stay)
    }

    @Test fun `where they prayed is the masjid from then on`() {
        byHand()
        asr(-1)
        settle(31.52012)
        sit(31.52012, 8.0)
        assertEquals(true, PrayerWidget.marked(c, what))
        assertEquals(true, JSONArray(prefs.getString("spots", "[]")).let { it.length() == 1 && it.getJSONObject(0).getBoolean("in") })
    }

    @Test fun `two hundred walks to the masjid and back, quiet and loud again within seconds, never loud in the prayer`() {
        val rng = java.util.Random(7)
        val all = List(200) { visit(rng) }
        val quiet = all.map { (it.quiet ?: 9999.0) - it.door }.sorted()
        val back = all.filter { it.quiet != null }.map { (it.back ?: 9999.0) - it.out }.sorted()
        println("VISITS quiet median ${quiet[100].toInt()} s, before or at 20 m ${quiet.count { it <= 0 }}, within 2 s ${quiet.count { it <= 2 }}, 8 of 10 ${quiet[160].toInt()} s, earliest ${quiet[0].toInt()} s, 1 of 20 ${quiet[10].toInt()} s, 9 of 10 ${quiet[180].toInt()} s, never ${all.count { it.quiet == null }}; back median ${back[back.size / 2].toInt()} s, 9 of 10 ${back[back.size * 9 / 10].toInt()} s; loud in the prayer ${all.count { it.back != null && it.back < it.up }}")
        assertEquals(true, all.count { it.back != null && it.back < it.up } <= 1)
        assertEquals(true, quiet[100] < 12 && quiet[160] < 12 && quiet[180] < 25)
        val mine = List(100) { visit(rng, regular = true) }
        val soon = mine.map { (it.quiet ?: 9999.0) - it.door }.sorted()
        val home = mine.map { (it.back ?: 9999.0) - it.out }.sorted()
        println("REGULAR quiet median ${soon[50].toInt()} s, by 20 m ${soon.count { it <= 0 }}, 9 of 10 ${soon[90].toInt()} s, 19 of 20 ${soon[95].toInt()} s; back median ${home[50].toInt()} s, 9 of 10 ${home[90].toInt()} s; loud in the prayer ${mine.count { it.back != null && it.back < it.up }}")
        assertEquals(true, soon[90] < 10)
        assertEquals(true, back[back.size / 2] < 25 && back[back.size * 9 / 10] < 45)
    }

    @Test fun `with a drifting GPS - prayers in the masjid count, lunches next door do not`() {
        val rng = java.util.Random(11)
        var hushed = 0
        fun marks(metres: Double, pin: Double, times: Int) = (1..times).count {
            asrFor = true
            val a = rng.nextDouble() * 6.28
            val o = listOf(rng.nextGaussian() * pin, rng.nextGaussian() * pin)
            val (q, _) = go(rng, 1500.0, 60.0) { t -> val d = maxOf(metres, 260 - 1.3 * t); listOf(o[0] + d * Math.cos(a), o[1] + d * Math.sin(a), 1.0, if (d > metres) 1.0 else 0.0) }
            if (q != null) hushed++
            PrayerWidget.marked(c, what) == true
        }.also { asrFor = false }
        val inside = marks(6.0, 5.0, 40)
        hushed = 0
        val lunch = marks(45.0, 0.0, 40)
        val quiet45 = hushed
        val close = marks(32.0, 0.0, 40)
        println("NEAR inside $inside of 40, 32 m $close, 45 m $lunch; quiet at 45 m $quiet45, at 32 m ${hushed - quiet45}")
        assertEquals(true, inside >= 34)
        assertEquals(true, lunch == 0 && close <= 4)
    }

    @Test fun `a red light, driving past and walking past at some distance are not visits`() {
        val rng = java.util.Random(3)
        fun car(waits: Int) = (1..40).count { go(rng, 300.0, 300.0) { t -> listOf(if (t < 30) 300 - 10 * t else if (t < 30 + waits) 0.0 else -10 * (t - 30 - waits), 55.0, 0.0, 1.0) }.first != null }
        val past = (1..40).count { go(rng, 460.0, 300.0) { t -> listOf(300 - 1.3 * t, 60.0, 0.0, 1.0) }.first != null }
        val beside = (1..40).count { go(rng, 460.0, 300.0) { t -> listOf(300 - 1.3 * t, 32.0, 0.0, 1.0) }.first != null }
        println("PAST at 32 m $beside; red light ${car(40)} of 40, driving ${car(0)}, walking $past")
        assertEquals(0, car(40))
        assertEquals(0, car(0))
        assertEquals(true, past <= 4)
    }

    @Test fun `before the prayer is over, moving about inside does not bring the sound back`() {
        val rng = java.util.Random(5)
        var loud = 0
        repeat(60) {
            val (q, b) = go(rng, 1200.0, 60.0) { t -> listOf(if (t < 150) 200 - 1.3 * t else if (t < 800) 5.0 else minOf(14.0, 5 + 1.3 * (t - 800)), 0.0, 1.0, if (t < 150 || t in 800.0..850.0) 1.0 else 0.0) }
            assertEquals(true, q != null)
            if (b != null) loud++
        }
        println("INSIDE loud $loud of 60")
        assertEquals(true, loud <= 1)
    }

    @Test fun `a phone that lies still is not looked for, a walk wakes it, and farther away it looks less often`() {
        byHand()
        MasjidQuiet.senses = { true }
        put("moved", -90_000L)
        MasjidQuiet.fix(c, at(31.518))
        assertEquals(3000L, MasjidQuiet.pace(c))
        walk = 200.0
        assertEquals(0L, MasjidQuiet.pace(c))
        MasjidQuiet.carried()
        assertEquals(true, MasjidQuiet.pace(c)!! in 3000L..12_000L)
        MasjidQuiet.fix(c, at(31.51))
        assertEquals(30_000L, MasjidQuiet.pace(c))
        window(30, 90)
        assertEquals(null, MasjidQuiet.pace(c))
    }
}
