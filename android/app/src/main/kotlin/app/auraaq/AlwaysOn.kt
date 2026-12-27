package app.auraaq

import android.app.Activity
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import kotlin.math.sin
import kotlin.math.PI
import android.os.SystemClock
import android.graphics.RadialGradient
import android.graphics.Shader
import android.graphics.LinearGradient
import android.content.pm.PackageManager
import android.hardware.fingerprint.FingerprintManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioManager
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.text.format.DateFormat
import android.view.GestureDetector
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ln

/**
 * Auraaq's own always-on screen. Phones do not let apps draw on their Always On Display, so when the screen goes off and
 * the phone has locked, a black, dim page comes over the lock screen: the time, both dates, the sun on its way, how long
 * the prayer lasts and the next one. The masjid, coming rain and the battery only when there is something to say.
 * Nothing on it opens the phone; tapping twice shows the lock screen.
 */
object AlwaysOn {
    const val CHANNEL = "always_on"
    const val LOW = 15 // percent: below it only while charging

    private fun prefs(c: Context) = c.getSharedPreferences("auraaq_always_on", Context.MODE_PRIVATE)
    fun enabled(c: Context) = prefs(c).getBoolean("on", false)
    fun weather(c: Context) = prefs(c).getBoolean("weather", true)

    /** Android lets an app open a page by itself only with "Appear on top". */
    fun allowed(c: Context) = Settings.canDrawOverlays(c)

    fun state(c: Context): Map<String, Any?> = mapOf(
        "enabled" to enabled(c), "allowed" to allowed(c), "charging" to prefs(c).getBoolean("charging", false),
        "night" to prefs(c).getBoolean("night", true), "weather" to weather(c),
        "last" to prefs(c).getString("last", null), "lastAt" to prefs(c).getLong("lastAt", 0L),
    )

    /** What became of it the last time the screen went off, for the settings page: "shown", or why it did not come. */
    internal fun note(c: Context, what: String) = prefs(c).edit().putString("last", what).putLong("lastAt", System.currentTimeMillis()).apply()

    fun configure(c: Context, on: Boolean, charging: Boolean, night: Boolean, weather: Boolean) {
        if (on && !enabled(c)) prefs(c).edit().remove("last").remove("lastAt").commit()
        prefs(c).edit().putBoolean("on", on).putBoolean("charging", charging).putBoolean("night", night).putBoolean("weather", weather).commit()
        start(c)
        if (on && weather) Weather.refresh(c)
    }

    /** Starts or stops waiting for the screen to go off. */
    fun start(c: Context) {
        val i = Intent(c, AlwaysOnService::class.java)
        try {
            if (!enabled(c) || !allowed(c)) c.stopService(i)
            else if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
        } catch (e: Exception) { // not allowed to start just now: when the app is opened
        }
    }

    /** Whether the page may be on at [now]. */
    fun wanted(c: Context, now: Long = System.currentTimeMillis()): Boolean = refusal(c, now) == null

    /** Why the page may not be on at [now], or null. */
    internal fun refusal(c: Context, now: Long = System.currentTimeMillis()): String? {
        if (!enabled(c) || !allowed(c)) return "off"
        val b = c.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val plugged = (b?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0
        val full = b?.let { it.getIntExtra(BatteryManager.EXTRA_LEVEL, 100) * 100 / it.getIntExtra(BatteryManager.EXTRA_SCALE, 100).coerceAtLeast(1) } ?: 100
        if (!plugged && prefs(c).getBoolean("charging", false)) return "unplugged"
        if (!plugged && full <= LOW) return "battery"
        val mode = (c.getSystemService(Context.AUDIO_SERVICE) as AudioManager).mode
        if (mode == AudioManager.MODE_IN_CALL || mode == AudioManager.MODE_IN_COMMUNICATION || mode == AudioManager.MODE_RINGTONE) return "call"
        return if (prefs(c).getBoolean("night", true) && night(c, now)) "night" else null
    }

    /** From 11 PM until half an hour before Fajr. */
    internal fun night(c: Context, now: Long): Boolean {
        val hour = Calendar.getInstance().apply { timeInMillis = now }.get(Calendar.HOUR_OF_DAY)
        if (hour >= 23) return true
        val fajr = PrayerWidget.moment(c, now)?.times?.get(0) ?: return hour < 5
        return now < fajr - 30 * 60_000L
    }

    fun page(c: Context, what: String?): Intent = Intent(c, AlwaysOnActivity::class.java).putExtra("what", what)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION or Intent.FLAG_ACTIVITY_NO_USER_ACTION)
}

/** Waits for the screen to go off; Android tells this only to a running program. */
class AlwaysOnService : Service() {
    private val hand = Handler(Looper.getMainLooper())
    private var awake: PowerManager.WakeLock? = null
    private var tries = 0
    private val screen = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            if (i.action == Intent.ACTION_SCREEN_OFF) return off()
            rest()
            // unlocked by the finger while the page was there: it gives way to the phone
            AlwaysOnActivity.shown?.let { if (!it.trial) it.finish() }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        registerReceiver(screen, IntentFilter(Intent.ACTION_SCREEN_OFF).apply { addAction(Intent.ACTION_USER_PRESENT) })
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        val b = if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(AlwaysOn.CHANNEL, "Always-on screen", NotificationManager.IMPORTANCE_MIN).apply { setShowBadge(false) })
            Notification.Builder(this, AlwaysOn.CHANNEL)
        } else @Suppress("DEPRECATION") Notification.Builder(this).setPriority(Notification.PRIORITY_MIN)
        val n = b.setSmallIcon(R.drawable.ic_stat_auraaq).setContentTitle("Always-on screen is ready").setOngoing(true).setShowWhen(false).build()
        try {
            if (Build.VERSION.SDK_INT >= 34) startForeground(NOTE, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE) else startForeground(NOTE, n)
        } catch (e: Exception) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!AlwaysOn.enabled(this) || !AlwaysOn.allowed(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    internal fun off() {
        rest()
        val page = AlwaysOnActivity.shown
        if (page != null && !page.trial) {
            val resting = page.resting
            page.finish()
            // the power button on the always-on page means "I want my phone": show the lock screen
            if (!resting) go("unlock")
            return
        }
        AlwaysOn.refusal(this)?.let { return AlwaysOn.note(this, it) }
        AlwaysOn.note(this, "waiting")
        tries = 0
        awake = (getSystemService(POWER_SERVICE) as PowerManager).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "auraaq:always-on").apply {
            setReferenceCounted(false)
            acquire(45_000)
        }
        hand.postDelayed(look, 1000)
    }

    /** Only once the phone has locked: lighting the screen before that would keep it unlocked. */
    private val look = object : Runnable {
        override fun run() {
            val pm = getSystemService(POWER_SERVICE) as PowerManager
            val kg = getSystemService(KEYGUARD_SERVICE) as KeyguardManager
            val no = if (pm.isInteractive) "used" else AlwaysOn.refusal(this@AlwaysOnService)
            if (no != null) {
                AlwaysOn.note(this@AlwaysOnService, no)
                return rest()
            }
            if (kg.isDeviceSecure && !kg.isKeyguardLocked) {
                if (++tries < 40) hand.postDelayed(this, 1000) else {
                    AlwaysOn.note(this@AlwaysOnService, "unlocked")
                    rest()
                }
                return
            }
            AlwaysOn.note(this@AlwaysOnService, "refused") // until the page itself says that it is there
            go(null)
            rest()
        }
    }

    private fun go(what: String?) {
        try {
            startActivity(AlwaysOn.page(this, what))
        } catch (e: Exception) {
        }
    }

    private fun rest() {
        hand.removeCallbacks(look)
        awake?.let { if (it.isHeld) it.release() }
        awake = null
    }

    override fun onDestroy() {
        rest()
        try {
            unregisterReceiver(screen)
        } catch (e: Exception) {
        }
        AlwaysOnActivity.shown?.finish()
        super.onDestroy()
    }

    companion object {
        const val NOTE = 0x3a540
    }
}

/** After a restart or an update of the app. */
class AlwaysOnReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (AlwaysOn.enabled(context)) AlwaysOn.start(context.applicationContext)
    }
}

class AlwaysOnActivity : Activity(), SensorEventListener {
    companion object {
        internal var shown: AlwaysOnActivity? = null

        /** How bright the page is in a room of [lux]: hardly in the dark, readable outside. */
        internal fun light(lux: Float) = (.015f + .035f * ln(1 + lux / 8)).coerceIn(.015f, .3f)
    }

    internal var trial = false
    internal var resting = false
    private var started = false
    private var bright = 0f
    private val hand = Handler(Looper.getMainLooper())
    private var near: PowerManager.WakeLock? = null
    private lateinit var face: AlwaysOnView

    private var checked = -60_000L

    private val tick = object : Runnable {
        override fun run() {
            val now = System.currentTimeMillis()
            face.turn(now)
            hand.postDelayed(this, if (resting) 15_000L else if (face.seconds) 1000 - now % 1000 else minOf(15_000L, 60_000 - now % 60_000))
            val up = SystemClock.uptimeMillis()
            if (up - checked < 14_500) return
            checked = up
            if (!trial && !resting && !AlwaysOn.wanted(this@AlwaysOnActivity, now)) {
                // night, low battery or unplugged: let the screen go off by itself
                resting = true
                face.visibility = View.INVISIBLE
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
            if (!resting && AlwaysOn.weather(this@AlwaysOnActivity)) Weather.refresh(applicationContext)
        }
    }

    @Suppress("DEPRECATION")
    override fun onCreate(saved: Bundle?) {
        super.onCreate(saved)
        val what = intent.getStringExtra("what")
        trial = what == "try"
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        face = AlwaysOnView(this)
        if (what == "unlock") {
            // only lights the screen, then gives way to the lock screen
            face.visibility = View.INVISIBLE
            setContentView(face)
            hand.postDelayed({ finish() }, 500)
            return
        }
        // Unlocked again meanwhile? That the screen is on says nothing: Android may light it for this page before the page
        // itself begins (KeyguardController, "handleTurnScreenOn").
        val kg = getSystemService(KEYGUARD_SERVICE) as KeyguardManager
        if (!trial && kg.isDeviceSecure && !kg.isKeyguardLocked) {
            AlwaysOn.note(this, "used")
            return finish()
        }
        shown = this
        if (!trial) AlwaysOn.note(this, "shown")
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (Build.VERSION.SDK_INT >= 28) window.attributes = window.attributes.apply { layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES }
        dim(10f)
        setContentView(face)
        if (Build.VERSION.SDK_INT >= 30) {
            window.setDecorFitsSystemWindows(false)
            window.insetsController?.let {
                it.hide(WindowInsets.Type.systemBars())
                it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        } else face.systemUiVisibility = View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_LAYOUT_STABLE
        val touch = GestureDetector(this, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDown(e: MotionEvent) = true
            override fun onSingleTapUp(e: MotionEvent): Boolean {
                face.hintUntil = System.currentTimeMillis() + 3000
                face.invalidate()
                face.postInvalidateDelayed(3050)
                return true
            }
            override fun onDoubleTap(e: MotionEvent): Boolean { finish(); return true }
            override fun onFling(a: MotionEvent?, b: MotionEvent, vx: Float, vy: Float): Boolean {
                if (-vy > 900 * resources.displayMetrics.density && -vy > abs(vx)) finish()
                return true
            }
        })
        face.finger = scans()
        face.setOnTouchListener { _, e -> if (e.actionMasked == MotionEvent.ACTION_DOWN && face.onFinger(e.x, e.y)) scan() else touch.onTouchEvent(e) }
    }

    /** Whether the phone opens with a finger. */
    @Suppress("DEPRECATION")
    private fun scans() = try {
        (getSystemService(KEYGUARD_SERVICE) as KeyguardManager).isDeviceSecure && packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT) &&
            getSystemService(FingerprintManager::class.java)?.hasEnrolledFingerprints() == true
    } catch (e: Exception) {
        false
    }

    /**
     * A finger on the sign. Only the phone itself can read it: where it already does so under this page, it unlocks in
     * this moment (ACTION_USER_PRESENT); else the page gives way to the lock screen, whose sensor is then ready.
     */
    private fun scan(): Boolean {
        face.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        hand.postDelayed({ finish() }, 350)
        return true
    }

    /** Another colour of light in the room, another brightness; small changes are left alone. */
    private fun dim(lux: Float) {
        val b = light(lux)
        if (bright > 0 && abs(b - bright) < bright * .3f) return
        bright = b
        window.attributes = window.attributes.apply { screenBrightness = b }
    }

    override fun onSensorChanged(e: SensorEvent) {
        dim(e.values[0])
        pocket(e.values[0] < 4)
    }

    /**
     * In a pocket or face down the screen goes dark. Only where it is dark too: many phones guess what is near without a
     * real sensor, and would black out the page on a table.
     */
    private fun pocket(dark: Boolean) = near?.let { if (dark && started) { if (!it.isHeld) it.acquire(24 * 3_600_000L) } else if (it.isHeld) it.release() }
    override fun onAccuracyChanged(s: Sensor?, a: Int) {}

    override fun onStart() {
        super.onStart()
        started = true
        if (shown !== this) return
        hand.post(tick)
        val sm = getSystemService(SENSOR_SERVICE) as SensorManager
        val eye = sm.getDefaultSensor(Sensor.TYPE_LIGHT)
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        if (near == null && !trial && pm.isWakeLockLevelSupported(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK)) {
            near = pm.newWakeLock(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK, "auraaq:pocket").apply { setReferenceCounted(false) }
        }
        if (eye != null) sm.registerListener(this, eye, 2_000_000) else pocket(true)
    }

    override fun onStop() {
        super.onStop()
        started = false
        hand.removeCallbacks(tick)
        (getSystemService(SENSOR_SERVICE) as SensorManager).unregisterListener(this)
        near?.let { if (it.isHeld) it.release() }
        // a call or an alarm came over it. (Lighting the screen can also stop and start a page for a moment.)
        if (shown === this) hand.postDelayed({ if (!started && (getSystemService(POWER_SERVICE) as PowerManager).isInteractive) finish() }, 2000)
    }

    override fun finish() {
        if (shown === this) shown = null
        super.finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }

    override fun onDestroy() {
        hand.removeCallbacksAndMessages(null)
        near?.let { if (it.isHeld) it.release() }
        if (shown === this) shown = null
        super.onDestroy()
    }
}

/** What the page shows. It moves a little every minute, so nothing burns into the screen. */
class AlwaysOnView(c: Context) : View(c) {
    var now = System.currentTimeMillis()
    var hintUntil = 0L

    /** Seconds are shown while there is battery enough for them. */
    var seconds = true
        private set
    private var turned = 0L

    /** The next moment: digits that change roll over. */
    fun turn(to: Long) {
        now = to
        turned = if (still) 0 else SystemClock.uptimeMillis()
        invalidate()
    }

    /** Its owner wants no movement on this phone. */
    private val still = Settings.Global.getFloat(c.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f

    private fun font(name: String) = try {
        Typeface.createFromAsset(context.assets, "flutter_assets/assets/fonts/$name.ttf")
    } catch (e: Exception) {
        Typeface.create("sans-serif-light", Typeface.NORMAL)
    }
    private val regular = font("Outfit-Regular")
    private val medium = font("Outfit-Medium")
    private val bold = font("Outfit-SemiBold")
    private val fine = font("Federo-Regular")
    private val ink = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply { textAlign = Paint.Align.CENTER }

    // read from the phone's store at most every few seconds, not for every picture
    private var known: PrayerWidget.Companion.Moment? = null
    private var knownAt = 0L

    private fun moment(): PrayerWidget.Companion.Moment? {
        val old = known
        if (now < knownAt || now - knownAt > 14_000 || (old?.nextAt != null && now >= old.nextAt)) {
            known = PrayerWidget.moment(context, now)
            knownAt = now
        }
        return known
    }

    /** What is said of the coming prayer: its name, how long until then, and its time. */
    internal fun lines(): List<String> {
        val m = moment() ?: return listOf("Open Auraaq once for new prayer times")
        val at = m.nextAt ?: return listOf("Open Auraaq once for new times")
        val min = ((at - now + 59_999) / 60_000).coerceAtLeast(1)
        return listOf("${m.nextName} in", if (min < 60) "$min min" else "${min / 60} hr" + if (min % 60 > 0) " ${min % 60} min" else "", time(at))
    }

    /** The countdown as it is written: hours, minutes and, while there is battery enough, seconds. */
    internal fun count(at: Long, now: Long): List<String> {
        val left = ((at - now + 999) / 1000).coerceAtLeast(0)
        val s = if (seconds) left else (left + 59) / 60 * 60
        return listOf(s / 3600, s / 60 % 60, s % 60).map { "%02d".format(Locale.US, it) }.take(if (seconds) 3 else 2)
    }

    /** Gold; warmer in the last hour, and like embers in the last ten minutes. By night it is like the moon. */
    private fun heat(left: Long, light: Float): Pair<Int, Int> {
        val min = left / 60_000f
        val calm = DaySky.mix(0xFFEBDCB6.toInt(), 0xFFFFE3A3.toInt(), light) to DaySky.mix(0xFFA9ABE8.toInt(), 0xFFF5B83D.toInt(), light)
        val warm = 0xFFFFD08A.toInt() to 0xFFFF9A4A.toInt()
        val ember = 0xFFFFB07A.toInt() to 0xFFFF5F4E.toInt()
        val (a, b, k) = if (min > 10) Triple(calm, warm, 1 - (min - 10) / 50) else Triple(warm, ember, 1 - min / 10)
        return DaySky.mix(a.first, b.first, k) to DaySky.mix(a.second, b.second, k)
    }

    /** The countdown in the middle of [x], its foot at [y]: digits that change slide down, and the line below runs out
     *  with the seconds of the minute. */
    private fun counter(canvas: Canvas, x: Float, y: Float, at: Long, light: Float, soft: Int) {
        val parts = count(at, now)
        val was = count(at, now - 1000)
        val gone = if (turned == 0L) 1f else ((SystemClock.uptimeMillis() - turned) / 320f).coerceIn(0f, 1f)
        val p = 1 - (1 - gone) * (1 - gone) * (1 - gone)
        val z = 62f
        val pen = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply { typeface = fine; textAlign = Paint.Align.CENTER; textSize = z }
        val digit = "0123456789".maxOf { pen.measureText(it.toString()) }
        val gap = z * .42f
        val wide = parts.size * 2 * digit + (parts.size - 1) * gap
        val left = x - wide / 2
        val (from, to) = heat(at - now, light)
        // the shine wanders over the digits in the course of a minute
        val go = left + (now % 60_000) / 60_000f * wide * 1.6f - wide * .3f
        val shine = LinearGradient(go - 90, y - z, go + 90, y, intArrayOf(to, from, to), null, Shader.TileMode.CLAMP)
        val label = Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = regular; textAlign = Paint.Align.CENTER; textSize = 12.5f; color = soft }
        for ((i, part) in parts.withIndex()) {
            val at0 = left + i * (2 * digit + gap)
            pen.shader = shine
            canvas.save()
            canvas.clipRect(at0 - 4, y - z * .92f, at0 + 2 * digit + 4, y + z * .16f)
            for (k in 0..1) {
                fun put(ch: Char, dy: Float, a: Float) { pen.alpha = (a * 255).toInt().coerceIn(0, 255); canvas.drawText(ch.toString(), at0 + digit * (k + .5f), y + dy, pen) }
                val old = was[i][k]
                if (old != part[k] && p < 1) {
                    put(old, z * .8f * p, 1 - p)
                    put(part[k], -z * .8f * (1 - p), p)
                } else put(part[k], 0f, 1f)
            }
            canvas.restore()
            if (i > 0) {
                pen.shader = null
                pen.color = DaySky.fade(to, .75f)
                canvas.drawCircle(at0 - gap / 2, y - z * .46f, 2.4f, pen)
                canvas.drawCircle(at0 - gap / 2, y - z * .16f, 2.4f, pen)
            }
            canvas.drawText(listOf("hr", "min", "sec")[i], at0 + digit, y + 21, label)
        }
        // the line: full at the start of a minute (without seconds: of an hour), empty at its end
        val round = if (seconds) 60_000L else 3_600_000L
        fun rest(t: Long) = ((at - t).coerceAtLeast(0) + 999) / 1000 * 1000 % round / round.toFloat()
        val a = rest(now - 1000)
        val b = rest(now)
        val full = if (b > a) b else a + (b - a) * p
        val line = y + 35
        val rail = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 2.4f; strokeCap = Paint.Cap.ROUND; color = DaySky.fade(soft, .28f) }
        canvas.drawLine(left, line, left + wide, line, rail)
        val end = left + wide * full
        rail.shader = LinearGradient(left, 0f, maxOf(end, left + 1), 0f, DaySky.fade(to, .25f), from, Shader.TileMode.CLAMP)
        if (full > 0) canvas.drawLine(left, line, end, line, rail)
        rail.style = Paint.Style.FILL
        rail.shader = RadialGradient(end, line, 13f, DaySky.fade(to, .55f), DaySky.fade(to, 0f), Shader.TileMode.CLAMP)
        canvas.drawCircle(end, line, 13f, rail)
        rail.shader = null
        rail.color = from
        canvas.drawCircle(end, line, 3.4f, rail)
        if (gone < 1) postInvalidateDelayed(33)
    }

    private fun time(t: Long) = DateFormat.getTimeFormat(context).format(Date(t))
    private fun written(skeleton: String) = SimpleDateFormat(DateFormat.getBestDateTimePattern(Locale.getDefault(), skeleton), Locale.getDefault()).format(Date(now))

    /** The battery, 0 to 100, and whether it is charging. */
    /** The phone opens with a finger: its sign is shown, and [fingerAt] is how far down. */
    internal var finger = false
    private var fingerAt = 0f

    internal fun onFinger(x: Float, y: Float): Boolean {
        val d = resources.displayMetrics.density
        return finger && fingerAt > 0 && abs(x - width / 2f) < 64 * d && abs(y - fingerAt) < 56 * d
    }

    /**
     * The page stands still. Against burn-in it only creeps, one pixel at a time, twenty minutes apart, and never more than
     * three from its place, which the eye does not see.
     */
    internal fun nudge(minute: Long): Pair<Int, Int> {
        fun wave(k: Long) = (k % 12).toInt().let { if (it <= 6) it - 3 else 9 - it }
        return wave(minute / 20) to wave((minute + 10) / 20 / 12)
    }

    private fun battery(): Pair<Int, Boolean>? {
        val b = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return null
        val of = b.getIntExtra(BatteryManager.EXTRA_SCALE, 0)
        return if (of <= 0) null else b.getIntExtra(BatteryManager.EXTRA_LEVEL, 0) * 100 / of to (b.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0)
    }

    override fun onDraw(canvas: Canvas) {
        canvas.drawColor(Color.BLACK)
        val d = resources.displayMetrics.density
        // everything has its place on a page of this height; a lower screen shows it smaller
        val fit = d * minOf(1f, height / d / 650)
        val w = width / fit
        val h = height / fit
        val minute = now / 60_000
        val m = moment()
        val power = battery()
        seconds = power == null || power.second || power.first > 25
        val sky = m?.let { DaySky(it, now) }
        val said = lines()
        val room = minOf(w - 44, 340f)
        val weather = if (AlwaysOn.weather(context)) Weather.at(context, now) else null
        // by night the letters are dim, as everything is
        val light = sky?.light ?: 0f
        val white = DaySky.mix(0xFFCFC6B4.toInt(), Color.WHITE, light)
        val soft = DaySky.mix(0xFF8C877E.toInt(), 0xFFAEB9CD.toInt(), light)
        val gold = DaySky.mix(0xFFD8B777.toInt(), 0xFFF5B83D.toInt(), light)

        canvas.save()
        canvas.scale(fit, fit)
        nudge(minute).let { (x, y) -> canvas.translate(x / fit, y / fit) }

        /** Words side by side in the middle, each in its colour; smaller if there is no room. */
        fun row(y: Float, size: Float, vararg items: Triple<String, Int, Typeface>, icon: ((Canvas) -> Unit)? = null) {
            var z = size
            fun wide(i: Triple<String, Int, Typeface>): Float { ink.typeface = i.third; ink.textSize = z; return ink.measureText(i.first) }
            fun all() = items.sumOf { wide(it).toDouble() }.toFloat() + z * .5f * (items.size - 1) + if (icon == null) 0f else z * 1.6f
            while (all() > room && z > 9) z -= .5f
            var x = w / 2 - all() / 2
            if (icon != null) {
                canvas.save()
                canvas.translate(x, y - z * .95f)
                canvas.scale(z * 1.2f / 24, z * 1.2f / 24)
                icon(canvas)
                canvas.restore()
                x += z * 1.6f
            }
            ink.textAlign = Paint.Align.LEFT
            for (i in items) {
                val one = wide(i)
                ink.color = i.second
                canvas.drawText(i.first, x, y, ink)
                x += one + z * .5f
            }
        }

        // with the finger under it, all stands a little higher
        var y = h / 2 - (if (sky == null) 20 else 166) - if (finger) 30 else 0
        row(y, 88f, Triple(SimpleDateFormat(if (DateFormat.is24HourFormat(context)) "HH:mm" else "h:mm", Locale.getDefault()).format(Date(now)), white, regular))
        val islamic = PrayerWidget.islamic(context, now)
        row(y + 36, 15.5f, Triple(listOfNotNull(written("EEEdMMM"), islamic?.replace(Regex(" \\d+ AH$"), ""), weather?.let { "${it.degrees}°" }).joinToString("  ·  "), soft, regular))

        // breathes in and out in eight seconds
        val breath = if (still || !seconds) .5f else (.5f + .5f * sin(now % 8000 / 8000.0 * 2 * PI)).toFloat()
        if (sky != null) sky.curve(canvas, w / 2 - 136, w / 2 + 136, y + 84, 92f, soft, breath)
        y += if (sky == null) 84 else 224
        val next = m?.nextAt
        if (next == null) row(y, 16f, Triple(said[0], soft, regular))
        else {
            row(y, 17f, Triple(said[0], white, medium))
            counter(canvas, w / 2, y + 70, next, light, soft)
            row(y + 134, 15.5f, Triple("at ${said[2]}", soft, regular))
            y += 104
        }

        // only when there is something to say: the masjid the phone is quiet at, else rain on its way; and the battery
        val state = MasjidQuiet.sound(context)?.takeIf { it.name != null }
        val rain = weather?.rain?.let { "Rain about ${time(it)}" }
        y += 72
        if (state != null) row(y, 15f, Triple(state.text, gold, medium)) { it2 -> context.getDrawable(state.icon)?.run { setTint(gold); setBounds(0, 0, 24, 24); draw(it2) } }
        else if (rain != null) row(y, 15f, Triple(rain, soft, regular))
        if (state != null || rain != null) y += 28
        val charge = power?.takeIf { it.second || it.first <= 25 }?.let { if (it.second) "Charging ${it.first}%" else "Battery ${it.first}%" }
        if (charge != null) row(y, 14f, Triple(charge, soft, regular)) else y -= 28
        if (finger) {
            // about where phones have their sensor
            val at = maxOf(h * .86f, y + 38).coerceAtMost(h - 52)
            fingerAt = at * fit
            context.getDrawable(R.drawable.ic_finger)?.run {
                setTint(DaySky.fade(soft, .8f))
                setBounds((w / 2 - 21).toInt(), (at - 21).toInt(), (w / 2 + 21).toInt(), (at + 21).toInt())
                draw(canvas)
            }
        }
        if (System.currentTimeMillis() < hintUntil) row(h - if (finger) 14 else 40, 15f, Triple("Tap twice to open the phone", soft, regular))
        canvas.restore()
        contentDescription = listOfNotNull(time(now), written("EEEEdMMMM"), islamic, weather?.let { "${it.degrees}°C ${it.words}" }, said.joinToString(" "), state?.text, rain, charge).joinToString(", ")
    }
}
