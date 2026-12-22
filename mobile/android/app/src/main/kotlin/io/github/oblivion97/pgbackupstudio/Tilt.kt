package io.github.oblivion97.pgbackupstudio

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.view.Surface
import android.view.WindowManager
import io.flutter.plugin.common.EventChannel
import kotlin.math.asin
import kotlin.math.atan2

/** How the phone is tilted, for the light on the glass. The sensor runs only while the app is in front. */
class Tilt(private val context: Context) : EventChannel.StreamHandler, SensorEventListener {
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val sensor: Sensor? = sensors.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
    private var sink: EventChannel.EventSink? = null
    private var inFront = false
    private val matrix = FloatArray(9)

    fun watch(on: Boolean) {
        inFront = on
        update()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        update()
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        update()
    }

    private fun update() {
        sensors.unregisterListener(this)
        if (inFront && sink != null && sensor != null) sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_GAME)
    }

    /**
     * Sends how far the right edge hangs down, and how far the top is raised (0 lying flat, a quarter
     * turn upright), in radians. Taken from where "up" is, so it also holds for an upright phone.
     */
    override fun onSensorChanged(event: SensorEvent) {
        SensorManager.getRotationMatrixFromVector(matrix, event.values)
        val x = matrix[6]
        val y = matrix[7]
        @Suppress("DEPRECATION")
        val turned = (context.getSystemService(Context.WINDOW_SERVICE) as WindowManager).defaultDisplay.rotation
        val (right, top) =
            when (turned) {
                Surface.ROTATION_90 -> -y to x
                Surface.ROTATION_180 -> -x to -y
                Surface.ROTATION_270 -> y to -x
                else -> x to y
            }
        sink?.success(doubleArrayOf(asin((-right).coerceIn(-1f, 1f)).toDouble(), atan2(top, matrix[8]).toDouble()))
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
