package app.auraaq

import android.annotation.SuppressLint
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.TriggerEvent
import android.hardware.TriggerEventListener
import android.os.Build
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority

/**
 * At prayer time, and during a visit: where is the phone, as often as MasjidQuiet.pace says. While the phone lies still it
 * only waits for the sensor that notices walking and driving, without any GPS. Android allows this only to a service with a
 * notification. If Android does not let it start, MasjidQuiet still looks every few minutes and tries again.
 */
class MasjidWatch : Service() {
    private var every = -1L
    private val places = object : LocationCallback() {
        override fun onLocationResult(r: LocationResult) {
            val c = applicationContext
            r.lastLocation?.let { MasjidQuiet.fix(c, it) }
            again()
        }
    }

    private val walks = object : TriggerEventListener() {
        override fun onTrigger(event: TriggerEvent?) {
            MasjidQuiet.carried()
            listenForSteps() // it speaks once each time it is asked
            again()
        }
    }

    /** Close to a masjid and inside it: the beat of walking. */
    private val beats = object : SensorEventListener {
        override fun onSensorChanged(e: SensorEvent) {
            if (!steps.add(e.timestamp / 1_000_000, e.values[0], e.values[1], e.values[2])) return
            MasjidQuiet.step()
            again()
        }

        override fun onAccuracyChanged(s: Sensor?, accuracy: Int) {}
    }
    private var steps = Steps()
    private var awake: PowerManager.WakeLock? = null // this sensor is silent while the phone sleeps

    private fun count(on: Boolean) {
        if (on == counting) return
        val m = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        if (on) {
            val s = m.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return
            steps = Steps()
            if (!m.registerListener(beats, s, 40_000)) return
            awake = (getSystemService(Context.POWER_SERVICE) as PowerManager).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "auraaq:steps").apply { setReferenceCounted(false); acquire(3 * 60 * 60_000L) }
        } else {
            m.unregisterListener(beats)
            awake?.let { if (it.isHeld) it.release() }
            awake = null
        }
        counting = on
    }

    private fun listenForSteps() {
        sensor(this)?.let { (getSystemService(Context.SENSOR_SERVICE) as SensorManager).requestTriggerSensor(walks, it) }
    }

    private fun again() {
        val ms = MasjidQuiet.pace(this)
        count(ms != null && ms > 0 && MasjidQuiet.close(this))
        if (ms == null) stopSelf() else if (ms != every) listen(ms)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            on = true
            val n = MasjidQuiet.watchNote(this)
            if (Build.VERSION.SDK_INT >= 29) startForeground(MasjidQuiet.NOTE, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION) else startForeground(MasjidQuiet.NOTE, n)
            if (every < 0) listenForSteps()
            again()
        } catch (e: Exception) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    @SuppressLint("MissingPermission")
    private fun listen(ms: Long) {
        every = ms
        val client = LocationServices.getFusedLocationProviderClient(this)
        if (ms == 0L) {
            client.removeLocationUpdates(places)
            return
        }
        // the same callback again replaces the old request
        client.requestLocationUpdates(LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, ms).setMinUpdateIntervalMillis(ms).build(), places, Looper.getMainLooper())
    }

    override fun onDestroy() {
        count(false)
        LocationServices.getFusedLocationProviderClient(this).removeLocationUpdates(places)
        sensor(this)?.let { (getSystemService(Context.SENSOR_SERVICE) as SensorManager).cancelTriggerSensor(walks, it) }
        on = false
        super.onDestroy()
    }

    companion object {
        /** Running: its note is on the screen. */
        @Volatile var on = false
            private set

        /** Steps are being listened to. */
        @Volatile var counting = false
            private set

        /** Notices walking and driving, wakes the phone for it, and needs next to no battery. Not every phone has it. */
        fun sensor(c: Context): Sensor? = (c.getSystemService(Context.SENSOR_SERVICE) as SensorManager).getDefaultSensor(Sensor.TYPE_SIGNIFICANT_MOTION)

        fun start(c: Context) = try {
            val i = Intent(c, MasjidWatch::class.java)
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
            Unit
        } catch (_: Exception) { // not allowed just now: the look every few minutes goes on
        }

        fun stop(c: Context) {
            c.stopService(Intent(c, MasjidWatch::class.java))
        }
    }
}
