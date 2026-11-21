package com.sakaysaan.sakaysaan

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity(), SensorEventListener {
    companion object {
        private const val CHANNEL = "com.sakaysaan/location"
        private const val LOCATION_REQUEST_CODE = 1001
    }

    private var methodChannel: MethodChannel? = null
    private var pendingResult: MethodChannel.Result? = null
    private var navLocationListener: LocationListener? = null
    private var latestCompassHeading: Double? = null
    private var latestLocation: Location? = null
    private val rotationMatrix = FloatArray(9)
    private val orientationAngles = FloatArray(3)
    private var accelReadings: FloatArray? = null
    private var magReadings: FloatArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getCurrentLocation" -> handleGetCurrentLocation(result)
                "startNavigationUpdates" -> {
                    startNavigationStream()
                    result.success(null)
                }
                "stopNavigationUpdates" -> {
                    stopNavigationStream()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        stopNavigationStream()
        super.onDestroy()
    }

    @Suppress("MissingPermission")
    private fun startNavigationStream() {
        if (!hasLocationPermission()) return
        val locationManager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (locationManager != null && navLocationListener == null) {
            val listener = object : LocationListener {
                override fun onLocationChanged(location: Location) {
                    latestLocation = location
                    emitNavigationUpdate(location)
                }

                @Deprecated("Deprecated in Java")
                override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
            }
            navLocationListener = listener
            try {
                if (locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                    locationManager.requestLocationUpdates(
                        LocationManager.GPS_PROVIDER,
                        1000L,
                        1.0f,
                        listener,
                        Looper.getMainLooper()
                    )
                } else if (locationManager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                    locationManager.requestLocationUpdates(
                        LocationManager.NETWORK_PROVIDER,
                        1000L,
                        1.0f,
                        listener,
                        Looper.getMainLooper()
                    )
                }
            } catch (_: Exception) {}
        }

        val sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        if (sensorManager != null) {
            val rotationSensor = sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
            if (rotationSensor != null) {
                sensorManager.registerListener(
                    this,
                    rotationSensor,
                    SensorManager.SENSOR_DELAY_UI
                )
            } else {
                sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
                    sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
                }
                sensorManager.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)?.let {
                    sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
                }
            }
        }
    }

    private fun stopNavigationStream() {
        val locationManager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        navLocationListener?.let { listener ->
            try {
                locationManager?.removeUpdates(listener)
            } catch (_: Exception) {}
        }
        navLocationListener = null

        val sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        try {
            sensorManager?.unregisterListener(this)
        } catch (_: Exception) {}
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event == null) return
        var updated = false
        when (event.sensor.type) {
            Sensor.TYPE_ROTATION_VECTOR -> {
                SensorManager.getRotationMatrixFromVector(rotationMatrix, event.values)
                SensorManager.getOrientation(rotationMatrix, orientationAngles)
                updated = true
            }
            Sensor.TYPE_ACCELEROMETER -> {
                accelReadings = event.values.clone()
            }
            Sensor.TYPE_MAGNETIC_FIELD -> {
                magReadings = event.values.clone()
            }
        }
        val acc = accelReadings
        val mag = magReadings
        if (!updated && acc != null && mag != null) {
            if (SensorManager.getRotationMatrix(rotationMatrix, null, acc, mag)) {
                SensorManager.getOrientation(rotationMatrix, orientationAngles)
                updated = true
            }
        }
        if (updated) {
            val azimuthDeg = ((Math.toDegrees(orientationAngles[0].toDouble()) + 360.0) % 360.0)
            latestCompassHeading = azimuthDeg
            emitNavigationUpdate(latestLocation)
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    private fun emitNavigationUpdate(location: Location?) {
        val payload = mutableMapOf<String, Any?>(
            "status" to if (location != null) "ok" else "compass_only",
            "compassHeading" to latestCompassHeading
        )
        if (location != null) {
            payload["latitude"] = location.latitude
            payload["longitude"] = location.longitude
            if (location.hasSpeed()) {
                payload["speedMps"] = location.speed.toDouble()
            }
            if (location.hasBearing()) {
                payload["bearing"] = location.bearing.toDouble()
            }
            if (location.hasAccuracy()) {
                payload["accuracy"] = location.accuracy.toDouble()
            }
        }
        methodChannel?.invokeMethod("onNavigationUpdate", payload)
    }

    private fun hasLocationPermission(): Boolean {
        val fine = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    private fun handleGetCurrentLocation(result: MethodChannel.Result) {
        if (!hasLocationPermission()) {
            pendingResult?.error("CANCELLED", "Superseded by a newer location request.", null)
            pendingResult = result
            ActivityCompat.requestPermissions(
                this,
                arrayOf(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION
                ),
                LOCATION_REQUEST_CODE
            )
            return
        }
        fetchLocation(result)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == LOCATION_REQUEST_CODE) {
            val result = pendingResult ?: return
            pendingResult = null
            if (hasLocationPermission()) {
                fetchLocation(result)
            } else {
                result.success(mapOf("status" to "denied"))
            }
        }
    }

    @Suppress("MissingPermission")
    private fun fetchLocation(result: MethodChannel.Result) {
        val locationManager =
            getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (locationManager == null) {
            result.success(mapOf("status" to "unavailable"))
            return
        }

        val lastKnown = bestLastKnownLocation(locationManager)
        val activeProvider = when {
            locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER) ->
                LocationManager.GPS_PROVIDER
            locationManager.isProviderEnabled(LocationManager.NETWORK_PROVIDER) ->
                LocationManager.NETWORK_PROVIDER
            else -> null
        }

        if (activeProvider == null) {
            if (lastKnown != null) {
                result.success(
                    mapOf(
                        "status" to "ok",
                        "latitude" to lastKnown.latitude,
                        "longitude" to lastKnown.longitude
                    )
                )
            } else {
                result.success(mapOf("status" to "unavailable"))
            }
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val cancellationSignal = CancellationSignal()
            var completed = false
            val handler = Handler(Looper.getMainLooper())
            val timeoutRunnable = Runnable {
                if (!completed) {
                    completed = true
                    cancellationSignal.cancel()
                    if (lastKnown != null) {
                        result.success(
                            mapOf(
                                "status" to "ok",
                                "latitude" to lastKnown.latitude,
                                "longitude" to lastKnown.longitude
                            )
                        )
                    } else {
                        result.success(mapOf("status" to "unavailable"))
                    }
                }
            }
            handler.postDelayed(timeoutRunnable, 5000)

            try {
                locationManager.getCurrentLocation(
                    activeProvider,
                    cancellationSignal,
                    mainExecutor
                ) { location ->
                    if (!completed) {
                        completed = true
                        handler.removeCallbacks(timeoutRunnable)
                        val resolved = location ?: lastKnown
                        if (resolved != null) {
                            result.success(
                                mapOf(
                                    "status" to "ok",
                                    "latitude" to resolved.latitude,
                                    "longitude" to resolved.longitude
                                )
                            )
                        } else {
                            result.success(mapOf("status" to "unavailable"))
                        }
                    }
                }
            } catch (_: Exception) {
                if (!completed) {
                    completed = true
                    handler.removeCallbacks(timeoutRunnable)
                    if (lastKnown != null) {
                        result.success(
                            mapOf(
                                "status" to "ok",
                                "latitude" to lastKnown.latitude,
                                "longitude" to lastKnown.longitude
                            )
                        )
                    } else {
                        result.success(mapOf("status" to "unavailable"))
                    }
                }
            }
            return
        }

        // Legacy fallback (< Android 11)
        if (lastKnown != null) {
            result.success(
                mapOf(
                    "status" to "ok",
                    "latitude" to lastKnown.latitude,
                    "longitude" to lastKnown.longitude
                )
            )
            return
        }

        var completed = false
        val handler = Handler(Looper.getMainLooper())
        lateinit var listener: LocationListener
        val timeoutRunnable = Runnable {
            if (!completed) {
                completed = true
                locationManager.removeUpdates(listener)
                result.success(mapOf("status" to "unavailable"))
            }
        }
        listener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                if (!completed) {
                    completed = true
                    handler.removeCallbacks(timeoutRunnable)
                    locationManager.removeUpdates(this)
                    result.success(
                        mapOf(
                            "status" to "ok",
                            "latitude" to location.latitude,
                            "longitude" to location.longitude
                        )
                    )
                }
            }

            @Deprecated("Deprecated in Java")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        }
        handler.postDelayed(timeoutRunnable, 5000)
        @Suppress("DEPRECATION")
        locationManager.requestSingleUpdate(activeProvider, listener, Looper.getMainLooper())
    }

    @Suppress("MissingPermission")
    private fun bestLastKnownLocation(locationManager: LocationManager): Location? {
        val providers = listOf(
            LocationManager.GPS_PROVIDER,
            LocationManager.NETWORK_PROVIDER,
            LocationManager.PASSIVE_PROVIDER
        )
        var best: Location? = null
        for (provider in providers) {
            val loc = try {
                locationManager.getLastKnownLocation(provider)
            } catch (_: Exception) {
                null
            }
            if (loc != null && (best == null || loc.time > best.time)) {
                best = loc
            }
        }
        return best
    }
}
