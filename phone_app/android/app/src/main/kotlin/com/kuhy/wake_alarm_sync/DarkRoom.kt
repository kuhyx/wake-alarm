package com.kuhy.wake_alarm_sync

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager

/** Says when the camera needs its light, from the phone's light sensor. */
class DarkRoom(context: Context) : SensorEventListener {
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager

    @Volatile
    private var lux: Float? = null

    fun start() {
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_LIGHT) ?: return
        sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_NORMAL)
    }

    fun stop() = sensors.unregisterListener(this)

    /** Whether the light should be on, given that it is [lit] now. */
    fun wantsLight(lit: Boolean): Boolean = wantsLight(lux, lit)

    override fun onSensorChanged(event: SensorEvent) {
        lux = event.values[0]
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    companion object {
        private const val DARK_LUX = 45f
        private const val BRIGHT_LUX = 450f

        /** Between the two levels the light stays as it is, so it cannot flicker. */
        fun wantsLight(lux: Float?, lit: Boolean): Boolean = when {
            lux == null -> false
            lux <= DARK_LUX -> true
            lux >= BRIGHT_LUX -> false
            else -> lit
        }
    }
}
