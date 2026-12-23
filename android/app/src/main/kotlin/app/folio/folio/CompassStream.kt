package app.folio.folio

import android.app.Activity
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.view.Surface
import io.flutter.plugin.common.EventChannel
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * The way the phone points, for the Qibla: [degrees from magnetic north, field in microtesla, accuracy 0-3 or -1].
 * Uses Android's own fusion of gyroscope, accelerometer and magnetometer where the phone has one; otherwise the last
 * two. Works held flat (the top edge points) or upright (the back points), in any screen rotation.
 */
class CompassStream(private val activity: Activity) : EventChannel.StreamHandler, SensorEventListener {
    private val sensors = activity.getSystemService(Activity.SENSOR_SERVICE) as SensorManager
    private var sink: EventChannel.EventSink? = null
    private val turn = FloatArray(9)
    private val shown = FloatArray(9)
    private val upright = FloatArray(9)
    private val angles = FloatArray(3)
    private var gravity: FloatArray? = null
    private var magnet: FloatArray? = null
    private var accuracy = -1
    private var fused = false
    private var held = false

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        val magnetometer = sensors.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)
        val rotation = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
            ?: sensors.getDefaultSensor(Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR)
        val accelerometer = sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        // without a magnetometer the rotation vector does not know where north is
        if (magnetometer == null || (rotation == null && accelerometer == null)) {
            events.error("none", "This phone has no compass", null)
            return
        }
        sink = events
        accuracy = -1
        magnet = null
        gravity = null
        fused = rotation != null && sensors.registerListener(this, rotation, SensorManager.SENSOR_DELAY_UI)
        if (!fused && accelerometer != null) sensors.registerListener(this, accelerometer, SensorManager.SENSOR_DELAY_UI)
        sensors.registerListener(this, magnetometer, SensorManager.SENSOR_DELAY_UI)
    }

    override fun onCancel(arguments: Any?) {
        sensors.unregisterListener(this)
        sink = null
    }

    override fun onAccuracyChanged(sensor: Sensor, value: Int) {
        if (sensor.type == Sensor.TYPE_MAGNETIC_FIELD) accuracy = value
    }

    override fun onSensorChanged(e: SensorEvent) {
        when (e.sensor.type) {
            Sensor.TYPE_MAGNETIC_FIELD -> {
                magnet = smooth(magnet, e.values)
                if (!fused) fromGravity()
            }
            Sensor.TYPE_ACCELEROMETER -> gravity = smooth(gravity, e.values)
            else -> {
                // some phones send more than the four values this function accepts
                SensorManager.getRotationMatrixFromVector(turn, if (e.values.size > 4) e.values.copyOf(4) else e.values)
                send()
            }
        }
    }

    private fun smooth(old: FloatArray?, v: FloatArray): FloatArray =
        if (old == null) v.copyOf(3) else FloatArray(3) { old[it] + (v[it] - old[it]) * .25f }

    private fun fromGravity() {
        val g = gravity ?: return
        val m = magnet ?: return
        if (SensorManager.getRotationMatrix(turn, null, g, m)) send()
    }

    private fun send() {
        @Suppress("DEPRECATION")
        val (x, y) = when (activity.windowManager.defaultDisplay.rotation) {
            Surface.ROTATION_90 -> SensorManager.AXIS_Y to SensorManager.AXIS_MINUS_X
            Surface.ROTATION_180 -> SensorManager.AXIS_MINUS_X to SensorManager.AXIS_MINUS_Y
            Surface.ROTATION_270 -> SensorManager.AXIS_MINUS_Y to SensorManager.AXIS_X
            else -> SensorManager.AXIS_X to SensorManager.AXIS_Y
        }
        SensorManager.remapCoordinateSystem(turn, x, y, shown)
        // how flat it lies: 1 flat, 0 upright (with some slack, so it does not flicker between the two)
        val flat = abs(shown[8])
        held = if (held) flat < .6f else flat < .45f
        if (held) {
            SensorManager.remapCoordinateSystem(shown, SensorManager.AXIS_X, SensorManager.AXIS_Z, upright)
            SensorManager.getOrientation(upright, angles)
        } else {
            SensorManager.getOrientation(shown, angles)
        }
        val degrees = (Math.toDegrees(angles[0].toDouble()) + 360) % 360
        val m = magnet
        val field = if (m == null) 45.0 else sqrt((m[0] * m[0] + m[1] * m[1] + m[2] * m[2]).toDouble())
        sink?.success(listOf(degrees, field, accuracy))
    }
}
