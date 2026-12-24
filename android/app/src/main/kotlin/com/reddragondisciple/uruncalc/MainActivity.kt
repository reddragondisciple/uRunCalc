package com.reddragondisciple.uruncalc

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofencingClient
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "uruncalc/live_start_zone"
        private const val REQUEST_BACKGROUND_LOCATION = 4317
    }

    private var backgroundPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        LiveGps.attach(flutterEngine, applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val lat = call.argument<Double>("centerLat")
                        val lon = call.argument<Double>("centerLon")
                        val radius = call.argument<Double>("radiusM")
                        val notBefore = call.argument<Number>("notBeforeMs")?.toLong()
                        val inside = call.argument<Boolean>("initiallyInside") ?: false
                        if (lat == null || lon == null || radius == null || notBefore == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        startGeofence(lat, lon, radius, notBefore, inside, result)
                    }
                    "stop" -> {
                        stopGeofence()
                        result.success(null)
                    }
                    "takePendingAnchor" -> result.success(takePendingAnchor())
                    "requestBackgroundPermission" -> requestBackgroundPermission(result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun startGeofence(
        lat: Double,
        lon: Double,
        radiusM: Double,
        notBeforeMs: Long,
        initiallyInside: Boolean,
        result: MethodChannel.Result,
    ) {
        val prefs = getSharedPreferences(LiveStartZone.PREFS, Context.MODE_PRIVATE)
        prefs.edit()
            .putBoolean(LiveStartZone.KEY_ACTIVE, true)
            .putBoolean(LiveStartZone.KEY_INSIDE, initiallyInside)
            .putLong(LiveStartZone.KEY_NOT_BEFORE, notBeforeMs)
            .putFloat(LiveStartZone.KEY_CENTER_LAT, lat.toFloat())
            .putFloat(LiveStartZone.KEY_CENTER_LON, lon.toFloat())
            .putFloat(LiveStartZone.KEY_RADIUS, radiusM.toFloat())
            .apply()

        val geofence = Geofence.Builder()
            .setRequestId(LiveStartZone.GEOFENCE_ID)
            .setCircularRegion(
                lat,
                lon,
                radiusM.toFloat().coerceAtLeast(100f),
            )
            .setExpirationDuration(Geofence.NEVER_EXPIRE)
            .setTransitionTypes(
                Geofence.GEOFENCE_TRANSITION_ENTER or Geofence.GEOFENCE_TRANSITION_EXIT,
            )
            .build()
        val request = GeofencingRequest.Builder()
            .setInitialTrigger(GeofencingRequest.INITIAL_TRIGGER_ENTER)
            .addGeofence(geofence)
            .build()
        val client: GeofencingClient = LocationServices.getGeofencingClient(this)
        val pendingIntent = LiveStartZone.pendingIntent(this)
        try {
            client.removeGeofences(pendingIntent).addOnCompleteListener {
                try {
                    client.addGeofences(request, pendingIntent).addOnCompleteListener { task ->
                        result.success(task.isSuccessful)
                    }
                } catch (error: SecurityException) {
                    result.success(false)
                }
            }
        } catch (error: SecurityException) {
            result.success(false)
        }
    }

    private fun stopGeofence() {
        try {
            LocationServices.getGeofencingClient(this)
                .removeGeofences(LiveStartZone.pendingIntent(this))
        } catch (_: SecurityException) {
        }
        getSharedPreferences(LiveStartZone.PREFS, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .apply()
    }

    private fun takePendingAnchor(): Map<String, Any>? {
        val prefs = getSharedPreferences(LiveStartZone.PREFS, Context.MODE_PRIVATE)
        if (!prefs.contains(LiveStartZone.KEY_PENDING_TIME)) return null
        val timeMs = prefs.getLong(LiveStartZone.KEY_PENDING_TIME, 0L)
        val lat = prefs.getFloat(LiveStartZone.KEY_PENDING_LAT, 0f).toDouble()
        val lon = prefs.getFloat(LiveStartZone.KEY_PENDING_LON, 0f).toDouble()
        prefs.edit()
            .remove(LiveStartZone.KEY_PENDING_TIME)
            .remove(LiveStartZone.KEY_PENDING_LAT)
            .remove(LiveStartZone.KEY_PENDING_LON)
            .apply()
        return mapOf("timeMs" to timeMs, "lat" to lat, "lon" to lon)
    }

    private fun requestBackgroundPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(true)
            return
        }
        if (ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.ACCESS_BACKGROUND_LOCATION,
            ) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        backgroundPermissionResult?.success(false)
        backgroundPermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION),
            REQUEST_BACKGROUND_LOCATION,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_BACKGROUND_LOCATION) return
        val result = backgroundPermissionResult ?: return
        backgroundPermissionResult = null
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        result.success(granted)
    }
}
