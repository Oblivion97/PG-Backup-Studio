package io.github.oblivion97.pgbackupstudio

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import io.flutter.plugin.common.EventChannel

/** How the phone is tilted, for the light on the glass. The sensor runs only while the app is in front. */
class Tilt(context: Context) : EventChannel.StreamHandler, SensorEventListener {
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val sensor: Sensor? = sensors.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
    private var sink: EventChannel.EventSink? = null
    private var inFront = false
    private val matrix = FloatArray(9)
    private val angles = FloatArray(3)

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
        if (inFront && sink != null && sensor != null) sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI)
    }

    override fun onSensorChanged(event: SensorEvent) {
        SensorManager.getRotationMatrixFromVector(matrix, event.values)
        SensorManager.getOrientation(matrix, angles)
        sink?.success(doubleArrayOf(angles[1].toDouble(), angles[2].toDouble()))
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
