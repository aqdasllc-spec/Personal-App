package app.auraaq

import android.app.Activity
import android.app.AlarmManager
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
 * the phone has locked, a black, dim page comes over the lock screen: the time and both dates, the weather, the sun graph,
 * the time left and the next prayer, the masjid and the phone's sound, the battery and the next alarm.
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
            if (i.action == Intent.ACTION_SCREEN_OFF) off() else rest()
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
    private var checked = 0L
    private val hand = Handler(Looper.getMainLooper())
    private var near: PowerManager.WakeLock? = null
    private lateinit var face: AlwaysOnView

    private val tick = object : Runnable {
        override fun run() {
            val now = System.currentTimeMillis()
            val running = android.os.SystemClock.elapsedRealtime()
            face.now = now
            face.invalidate()
            if (!trial && !resting && running - checked >= 15_000 && !AlwaysOn.wanted(this@AlwaysOnActivity, now)) {
                // night, low battery or unplugged: let the screen go off by itself
                resting = true
                face.visibility = View.INVISIBLE
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
            if (checked == 0L || running - checked >= 15_000) {
                checked = running
                if (!resting && AlwaysOn.weather(this@AlwaysOnActivity)) Weather.refresh(applicationContext)
            }
            hand.postDelayed(this, 1000 - now % 1000)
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
                return true
            }
            override fun onDoubleTap(e: MotionEvent): Boolean { finish(); return true }
            override fun onFling(a: MotionEvent?, b: MotionEvent, vx: Float, vy: Float): Boolean {
                if (-vy > 900 * resources.displayMetrics.density && -vy > abs(vx)) finish()
                return true
            }
        })
        face.setOnTouchListener { _, e -> touch.onTouchEvent(e) }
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

    private fun font(name: String) = try {
        Typeface.createFromAsset(context.assets, "flutter_assets/assets/fonts/Outfit-$name.ttf")
    } catch (e: Exception) {
        Typeface.create("sans-serif-light", Typeface.NORMAL)
    }
    private val regular = font("Regular")
    private val medium = font("Medium")
    private val bold = font("SemiBold")
    private val ink = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply { textAlign = Paint.Align.CENTER; fontFeatureSettings = "tnum" }
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeWidth = 1.7f; strokeCap = Paint.Cap.ROUND }

    /** The lines from top to bottom, for tests and for people who have the screen read to them. */
    internal fun lines(): List<String> {
        val m = PrayerWidget.moment(context, now) ?: return listOf("Open Auraaq once for new prayer times")
        val at = m.nextAt ?: return listOf(m.title, "Open Auraaq once for new times")
        val s = ((at - now + 999) / 1000).coerceAtLeast(0)
        return listOf(m.title, String.format(Locale.US, "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60), "${m.nextName} at ${time(at)}")
    }

    private fun time(t: Long) = DateFormat.getTimeFormat(context).format(Date(t))
    private fun written(skeleton: String) = SimpleDateFormat(DateFormat.getBestDateTimePattern(Locale.getDefault(), skeleton), Locale.getDefault()).format(Date(now))

    /** The battery, 0 to 100, and whether it is charging. */
    private fun battery(): Pair<Int, Boolean>? {
        val b = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return null
        val of = b.getIntExtra(BatteryManager.EXTRA_SCALE, 0)
        return if (of <= 0) null else b.getIntExtra(BatteryManager.EXTRA_LEVEL, 0) * 100 / of to (b.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0)
    }

    /** The owner's next alarm within a day; not this app's own adhan. */
    private fun alarm(): Long? {
        val a = (context.getSystemService(Context.ALARM_SERVICE) as AlarmManager).nextAlarmClock ?: return null
        return a.triggerTime.takeIf { it - now in 0..86_400_000L && a.showIntent?.creatorPackage != context.packageName }
    }

    private val brush = Paint(Paint.ANTI_ALIAS_FLAG)

    override fun onDraw(canvas: Canvas) {
        canvas.drawColor(Color.BLACK)
        val d = resources.displayMetrics.density
        // everything has its place on a page of this height; a lower screen shows it smaller
        val fit = d * minOf(1f, height / d / 720)
        val w = width / fit
        val h = height / fit
        val minute = now / 60_000
        val m = PrayerWidget.moment(context, now)
        val sky = m?.let { DaySky(it, now) }
        val said = lines()
        val room = minOf(w - 44, 350f)
        val weather = if (AlwaysOn.weather(context)) Weather.at(context, now) else null
        val state = MasjidQuiet.sound(context)
        // by night the letters are dim, as everything is
        val white = DaySky.mix(0xFFC9C0AE.toInt(), Color.WHITE, sky?.light ?: 0f)
        val soft = DaySky.mix(0xFF98938A.toInt(), 0xFFC3CCDC.toInt(), sky?.light ?: 0f)
        val gold = DaySky.mix(0xFFD8B777.toInt(), 0xFFFFC552.toInt(), sky?.light ?: 0f)

        val none = (if (weather == null) 34 else 0) + (if (state == null) 26 else 0) + (if (m == null) 280 else 0) // what is not there leaves no hole
        var y = (h - 628 + none) / 2 + 62
        val foot = y + if (weather == null) 66 else 100 // the curve begins here

        canvas.save()
        canvas.scale(fit, fit)
        sky?.ground(canvas, w, h, foot + 176)
        canvas.translate(((minute % 7) - 3) * 3f, ((minute / 7 % 9) - 4) * 4f)

        fun text(s: String, y: Float, size: Float, color: Int, face: Typeface, x: Float = w / 2, most: Float = room) {
            ink.typeface = face
            ink.color = color
            ink.textSize = size
            val wide = ink.measureText(s)
            if (wide > most) ink.textSize = size * most / wide
            canvas.drawText(s, x, y, ink)
        }

        /** Things side by side in the middle: each a small picture, 24 wide, and words. */
        fun row(y: Float, size: Float, color: Int, vararg items: Pair<String, ((Canvas) -> Unit)?>) {
            ink.typeface = medium
            ink.color = color
            val apart = 18f
            var z = size
            fun box(i: Pair<String, ((Canvas) -> Unit)?>) = if (i.second == null) 0f else z * 1.15f + 6
            fun wide(): Float { ink.textSize = z; return items.sumOf { (ink.measureText(it.first) + box(it)).toDouble() }.toFloat() + apart * (items.size - 1) }
            while (wide() > room && z > 9) z -= .5f
            var x = w / 2 - wide() / 2
            ink.textAlign = Paint.Align.LEFT
            for (i in items) {
                i.second?.let { draw ->
                    canvas.save()
                    canvas.translate(x, y - z * .36f - z * .575f)
                    canvas.scale(z * 1.15f / 24, z * 1.15f / 24)
                    draw(canvas)
                    canvas.restore()
                }
                canvas.drawText(i.first, x + box(i), y, ink)
                x += box(i) + ink.measureText(i.first) + apart
            }
            ink.textAlign = Paint.Align.CENTER
        }

        // the time, large, with a small AM or PM
        val full = DateFormat.is24HourFormat(context)
        val digits = SimpleDateFormat(if (full) "HH:mm" else "h:mm", Locale.getDefault()).format(Date(now))
        val half = if (full) "" else SimpleDateFormat("a", Locale.getDefault()).format(Date(now))
        ink.typeface = medium
        ink.textSize = 22f
        val small = if (full) 0f else ink.measureText(half) + 7
        ink.typeface = regular
        ink.textSize = 80f
        ink.color = white
        val big = ink.measureText(digits)
        canvas.drawText(digits, w / 2 - small / 2, y, ink)
        if (!full) {
            ink.typeface = medium
            ink.textSize = 22f
            ink.color = soft
            canvas.drawText(half, w / 2 + big / 2 + 3.5f, y, ink)
        }
        val date = written("EEEEdMMMM")
        val islamic = PrayerWidget.islamic(context, now)
        text(listOfNotNull(date, islamic).joinToString("  ·  "), y + 34, 16.5f, white, regular)
        val air = weather?.let { "${it.degrees}°C  ${it.words}" + (it.rain?.let { r -> " · rain about ${time(r)}" } ?: "") }
        if (weather != null) row(y + 68, 16f, white, air!! to { it: Canvas -> Weather.draw(it, weather, gold, white) })

        if (m != null && sky != null) sky.curve(canvas, w, foot, 176f, m) { s, t, x, top, on ->
            // a name and its time by its dot, clear of the edges
            ink.typeface = medium
            ink.textSize = 14.5f
            val half2 = maxOf(ink.measureText(s), ink.measureText(time(t)) * .93f) / 2
            val at = x.coerceIn(half2 + 14, w - half2 - 14)
            text(s, top + 13, 14.5f, if (on) gold else white, medium, at)
            text(time(t), top + 29, 13.5f, soft, regular, at)
        }

        // how long the prayer lasts
        y = foot + if (m == null) 60 else 216
        if (said.size == 3 && sky != null && sky.warm > .05f) {
            brush.shader = null
            brush.style = Paint.Style.FILL
            brush.color = DaySky.fade(0xFF9FB2D8.toInt(), .13f * sky.warm)
            canvas.drawRoundRect(w / 2 - room / 2, y - 27, w / 2 + room / 2, y + 88, 18f, 18f, brush)
            brush.style = Paint.Style.STROKE
            brush.strokeWidth = 1f
            brush.color = DaySky.fade(0xFFC9D4EC.toInt(), .28f * sky.warm)
            canvas.drawRoundRect(w / 2 - room / 2, y - 27, w / 2 + room / 2, y + 88, 18f, 18f, brush)
        }
        text(said[0], y, 18f, white, regular)
        if (said.size == 3) {
            y += 46
            text(said[1], y, 46f, white, bold)
        }
        if (said.size > 1) text(said.last(), y + 27, 16f, soft, regular)

        // the five prayers
        if (m != null && sky != null) {
            y += 68
            val step = room / 5
            fun px(i: Int) = w / 2 + (i - 2) * step
            brush.shader = null
            brush.style = Paint.Style.FILL
            brush.color = DaySky.fade(soft, .35f)
            canvas.drawRect(px(0), y - .7f, px(4), y + .7f, brush)
            for (i in 0..4) {
                val on = i == m.lit
                val t = m.times[if (i == 0) 0 else i + 1]
                if (on && !sky.day) {
                    brush.color = Color.BLACK
                    canvas.drawCircle(px(i), y, 11f, brush)
                    sky.moon(canvas, px(i), y, 7.5f)
                } else {
                    if (on) {
                        brush.color = 0xFF101A30.toInt()
                        canvas.drawCircle(px(i), y, 9f, brush)
                        brush.style = Paint.Style.STROKE
                        brush.strokeWidth = 1.8f
                        brush.color = gold
                        canvas.drawCircle(px(i), y, 8.4f, brush)
                        brush.style = Paint.Style.FILL
                    }
                    brush.color = if (on) gold else DaySky.mix(Color.BLACK, soft, .55f)
                    canvas.drawCircle(px(i), y, 5f, brush)
                }
                // by night only the one whose time it is, as dark as can be
                if (!sky.day && !on) continue
                text(m.names[i], y + 28, 14.5f, if (on) gold else white, medium, px(i), step - 4)
                val short = SimpleDateFormat(if (full) "HH:mm" else "h:mm", Locale.getDefault()).format(Date(t)) + when (m.marks.getOrNull(i)) { true -> " ✓"; false -> " ✕"; null -> "" }
                text(short, y + 45, 13.5f, if (on) gold else soft, regular, px(i), step - 4)
            }
            y += 45
        } else y += 30

        // the masjid and the phone's sound; below it the Qibla, the battery and the next alarm
        if (state != null) {
            y += 34
            row(y, 15.5f, if (state.text == "Sound on") soft else gold, state.text to { it: Canvas -> context.getDrawable(state.icon)?.run { setTint(if (state.text == "Sound on") soft else gold); setBounds(0, 0, 24, 24); draw(it) } })
        }
        val power = battery()
        val alarm = alarm()?.let { time(it) }
        val qibla = PrayerWidget.place(context)?.let { "Qibla ${DaySky.qibla(it.first, it.second)}°" }
        val low = power != null && power.first <= AlwaysOn.LOW && !power.second
        val last = ArrayList<Pair<String, ((Canvas) -> Unit)?>>()
        if (qibla != null) last += qibla to null
        if (power != null) last += "${power.first}%" to { it: Canvas ->
            line.color = if (low) 0xFFE5806F.toInt() else soft
            line.style = Paint.Style.STROKE
            it.drawRoundRect(1f, 6f, 20f, 18f, 3.5f, 3.5f, line)
            line.style = Paint.Style.FILL
            it.drawRoundRect(21.6f, 9.8f, 23.6f, 14.2f, 1f, 1f, line)
            if (power.second) line.color = gold
            it.drawRoundRect(3.6f, 8.6f, 3.6f + 13.8f * power.first.coerceIn(8, 100) / 100, 15.4f, 1.5f, 1.5f, line)
        }
        if (alarm != null) last += alarm to { it: Canvas ->
            line.color = soft
            line.style = Paint.Style.STROKE
            it.drawCircle(12f, 13f, 8f, line)
            it.drawLine(12f, 8.8f, 12f, 13f, line)
            it.drawLine(12f, 13f, 14.8f, 15f, line)
            it.drawLine(3f, 6f, 6.2f, 3.2f, line)
            it.drawLine(21f, 6f, 17.8f, 3.2f, line)
        }
        if (last.isNotEmpty()) row(y + 27, 14.5f, if (low) 0xFFE5806F.toInt() else soft, *last.toTypedArray())
        if (System.currentTimeMillis() < hintUntil) text("Tap twice to open the phone", h - 40, 15f, soft, regular)
        canvas.restore()
        contentDescription = listOfNotNull(time(now), date, islamic, air, said.joinToString(", "), state?.text, qibla, power?.let { "Battery ${it.first}%" }, alarm?.let { "Alarm at $it" }).joinToString(", ")
    }
}
