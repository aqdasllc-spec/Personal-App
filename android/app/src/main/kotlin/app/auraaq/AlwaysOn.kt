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
    )

    fun configure(c: Context, on: Boolean, charging: Boolean, night: Boolean, weather: Boolean) {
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
    fun wanted(c: Context, now: Long = System.currentTimeMillis()): Boolean {
        if (!enabled(c) || !allowed(c)) return false
        val b = c.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val plugged = (b?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0
        val full = b?.let { it.getIntExtra(BatteryManager.EXTRA_LEVEL, 100) * 100 / it.getIntExtra(BatteryManager.EXTRA_SCALE, 100).coerceAtLeast(1) } ?: 100
        if (!plugged && (prefs(c).getBoolean("charging", false) || full <= LOW)) return false
        val mode = (c.getSystemService(Context.AUDIO_SERVICE) as AudioManager).mode
        if (mode == AudioManager.MODE_IN_CALL || mode == AudioManager.MODE_IN_COMMUNICATION || mode == AudioManager.MODE_RINGTONE) return false
        return !(prefs(c).getBoolean("night", true) && night(c, now))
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
        if (!AlwaysOn.wanted(this)) return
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
            if (pm.isInteractive || !AlwaysOn.wanted(this@AlwaysOnService)) return rest()
            if (kg.isDeviceSecure && !kg.isKeyguardLocked) {
                if (++tries < 40) hand.postDelayed(this, 1000) else rest()
                return
            }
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
        if (!trial && (getSystemService(POWER_SERVICE) as PowerManager).isInteractive) return finish() // taken up again meanwhile
        shown = this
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

    override fun onSensorChanged(e: SensorEvent) = dim(e.values[0])
    override fun onAccuracyChanged(s: Sensor?, a: Int) {}

    override fun onStart() {
        super.onStart()
        started = true
        if (shown !== this) return
        hand.post(tick)
        val sm = getSystemService(SENSOR_SERVICE) as SensorManager
        sm.getDefaultSensor(Sensor.TYPE_LIGHT)?.let { sm.registerListener(this, it, 2_000_000) }
        // in a pocket, or face down: the screen goes dark
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        if (near == null && !trial && pm.isWakeLockLevelSupported(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK)) {
            near = pm.newWakeLock(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK, "auraaq:pocket").apply { setReferenceCounted(false) }
        }
        near?.acquire(24 * 3_600_000L)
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

    override fun onDraw(canvas: Canvas) {
        canvas.drawColor(Color.BLACK)
        val d = resources.displayMetrics.density
        // everything has its place on a page of this height; a lower screen shows it smaller
        val fit = d * minOf(1f, height / d / 700)
        val w = width / fit
        val h = height / fit
        val minute = now / 60_000
        canvas.save()
        canvas.scale(fit, fit)
        canvas.translate(((minute % 7) - 3) * 3f, ((minute / 7 % 9) - 4) * 4f)
        val k = PrayerWidget.colors(context, Color.BLACK)
        val m = PrayerWidget.moment(context, now)
        val said = lines()
        val room = minOf(w - 48, 340f)
        fun text(s: String, y: Float, size: Float, color: Int, face: Typeface) {
            ink.typeface = face
            ink.color = color
            ink.textSize = size
            val wide = ink.measureText(s)
            if (wide > room) ink.textSize = size * room / wide
            canvas.drawText(s, w / 2, y, ink)
        }

        /** Words with a small picture of [box] before them, together in the middle at [x]. */
        fun pictured(s: String, x: Float, y: Float, size: Float, color: Int, box: Float, picture: (Canvas) -> Unit) {
            ink.typeface = medium
            ink.color = color
            ink.textSize = size
            val gap = box + 8
            val wide = ink.measureText(s)
            if (wide > room - gap) ink.textSize = size * (room - gap) / wide
            val half = (ink.measureText(s) + gap) / 2
            canvas.drawText(s, x + gap / 2, y, ink)
            canvas.save()
            canvas.translate(x - half, y - size * .36f - box / 2)
            canvas.scale(box / 24, box / 24)
            picture(canvas)
            canvas.restore()
        }

        // the time, large, with a small AM or PM
        val weather = if (AlwaysOn.weather(context)) Weather.at(context, now) else null
        val state = MasjidQuiet.sound(context)
        val none = (if (weather == null) 48 else 0) + (if (state == null) 34 else 0) // lines that are not there leave no hole
        var y = (h - 568 + none) / 2 + 58
        val full = DateFormat.is24HourFormat(context)
        val digits = SimpleDateFormat(if (full) "HH:mm" else "h:mm", Locale.getDefault()).format(Date(now))
        val half = if (full) "" else SimpleDateFormat("a", Locale.getDefault()).format(Date(now))
        ink.typeface = medium
        ink.textSize = 20f
        val small = if (full) 0f else ink.measureText(half) + 7
        ink.typeface = regular
        ink.textSize = 78f
        ink.color = k.cream
        val big = ink.measureText(digits)
        canvas.drawText(digits, w / 2 - small / 2, y, ink)
        if (!full) {
            ink.typeface = medium
            ink.textSize = 20f
            ink.color = k.muted
            canvas.drawText(half, w / 2 + big / 2 + 3.5f, y, ink)
        }
        val date = written("EEEEdMMMM")
        val islamic = PrayerWidget.islamic(context, now)
        text(date, y + 36, 19f, k.cream, regular)
        if (islamic != null) text(islamic, y + 62, 16f, k.gold, medium)
        val sky = weather?.let { "${it.degrees}°C  ${it.words}" + (it.rain?.let { r -> " · rain about ${time(r)}" } ?: "") }
        if (weather != null) pictured(sky!!, w / 2, y + 102, 17f, k.cream, 24f) { Weather.draw(it, weather, k.gold, k.cream) }

        // the prayer
        val tall = room / 2
        val top = y + if (weather == null) 86 else 134
        if (m != null) {
            canvas.save()
            canvas.translate((w - room) / 2, top)
            val s = room / 190f
            canvas.scale(s, s)
            SunArc.draw(canvas, 190f, 95f, m.times, now, k)
            canvas.restore()
        }
        y = top + tall + 28
        text(said[0], y, 18f, k.muted, regular)
        if (said.size == 3) {
            y += 48
            text(said[1], y, 48f, k.cream, medium)
        }
        if (said.size > 1) text(said.last(), y + 32, 18f, k.gold, medium)

        // the masjid and the phone's sound
        if (state != null) pictured(state.text, w / 2, y + 70, 16f, k.goldLight, 18f) {
            context.getDrawable(state.icon)?.run { setBounds(0, 0, 24, 24); draw(it) }
        }

        // the battery and the next alarm
        val power = battery()
        val alarm = alarm()?.let { time(it) }
        val foot = y + if (state == null) 76 else 104
        if (power != null) {
            val (left, charging) = power
            pictured("$left%", if (alarm == null) w / 2 else w / 2 - 52, foot, 15f, if (left <= AlwaysOn.LOW && !charging) 0xFFE5806F.toInt() else k.muted, 18f) {
                line.color = if (left <= AlwaysOn.LOW && !charging) 0xFFE5806F.toInt() else k.muted
                line.style = Paint.Style.STROKE
                it.drawRoundRect(1f, 6f, 20f, 18f, 3.5f, 3.5f, line)
                line.style = Paint.Style.FILL
                it.drawRoundRect(21.6f, 9.8f, 23.6f, 14.2f, 1f, 1f, line)
                if (charging) line.color = k.gold
                it.drawRoundRect(3.6f, 8.6f, 3.6f + 13.8f * left.coerceIn(8, 100) / 100, 15.4f, 1.5f, 1.5f, line)
            }
        }
        if (alarm != null) pictured(alarm, if (power == null) w / 2 else w / 2 + 48, foot, 15f, k.muted, 18f) {
            line.color = k.muted
            line.style = Paint.Style.STROKE
            it.drawCircle(12f, 13f, 8f, line)
            it.drawLine(12f, 8.8f, 12f, 13f, line)
            it.drawLine(12f, 13f, 14.8f, 15f, line)
            it.drawLine(3f, 6f, 6.2f, 3.2f, line)
            it.drawLine(21f, 6f, 17.8f, 3.2f, line)
        }
        if (System.currentTimeMillis() < hintUntil) text("Tap twice to open the phone", h - 60, 15f, k.muted, regular)
        canvas.restore()
        contentDescription = listOfNotNull(time(now), date, islamic, sky, said.joinToString(", "), state?.text, power?.let { "Battery ${it.first}%" }, alarm?.let { "Alarm at $it" }).joinToString(", ")
    }
}
