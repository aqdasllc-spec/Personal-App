package app.auraaq

import android.annotation.SuppressLint
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.Looper
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority

/**
 * Around prayer time: where is the phone, every 5 to 60 seconds (MasjidQuiet.pace). Android allows that only to a service with a notification.
 * It ends by itself when the hour is over and the masjid is left (MasjidQuiet decides). If Android does not let it start,
 * or stops it, MasjidQuiet still looks every few minutes and starts it again.
 */
class MasjidWatch : Service() {
    private var every = 0L
    private val places = object : LocationCallback() {
        override fun onLocationResult(r: LocationResult) {
            val c = applicationContext
            r.lastLocation?.let { MasjidQuiet.fix(c, it) }
            val ms = MasjidQuiet.pace(c)
            if (ms == null) {
                MasjidQuiet.register(c) // plans the next prayer
                stopSelf()
            } else if (ms != every) listen(ms)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            on = true
            val n = MasjidQuiet.watchNote(this)
            if (Build.VERSION.SDK_INT >= 29) startForeground(MasjidQuiet.NOTE, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION) else startForeground(MasjidQuiet.NOTE, n)
            val ms = MasjidQuiet.pace(this)
            if (ms == null) stopSelf() else if (ms != every) listen(ms)
        } catch (e: Exception) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    @SuppressLint("MissingPermission")
    private fun listen(ms: Long) {
        every = ms
        val client = LocationServices.getFusedLocationProviderClient(this)
        // the same callback again replaces the old request
        client.requestLocationUpdates(LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, ms).setMinUpdateIntervalMillis(ms).build(), places, Looper.getMainLooper())
    }

    override fun onDestroy() {
        LocationServices.getFusedLocationProviderClient(this).removeLocationUpdates(places)
        on = false
        super.onDestroy()
    }

    companion object {
        /** Running: its note is on the screen. */
        @Volatile var on = false
            private set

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
