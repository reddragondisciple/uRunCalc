package com.reddragondisciple.uruncalc

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.location.Location
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource

/// Общие ключи и настройки фоновой геозоны старта.
object LiveStartZone {
    const val PREFS = "uruncalc_live_start_zone"
    const val GEOFENCE_ID = "uruncalc_start_zone"
    const val ACTION = "com.reddragondisciple.uruncalc.START_ZONE"
    const val KEY_ACTIVE = "active"
    const val KEY_INSIDE = "inside"
    const val KEY_NOT_BEFORE = "notBeforeMs"
    const val KEY_CENTER_LAT = "centerLat"
    const val KEY_CENTER_LON = "centerLon"
    const val KEY_RADIUS = "radiusM"
    const val KEY_PENDING_TIME = "pendingTimeMs"
    const val KEY_PENDING_LAT = "pendingLat"
    const val KEY_PENDING_LON = "pendingLon"

    fun pendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, LiveStartZoneReceiver::class.java).apply {
            action = ACTION
        }
        return PendingIntent.getBroadcast(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}

/// Ловит вход и выход из стартовой зоны, пока приложение в фоне.
class LiveStartZoneReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val event = GeofencingEvent.fromIntent(intent) ?: return
        if (event.hasError()) return
        val prefs = context.getSharedPreferences(LiveStartZone.PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(LiveStartZone.KEY_ACTIVE, false)) return
        val triggersStartZone = event.triggeringGeofences?.any {
            it.requestId == LiveStartZone.GEOFENCE_ID
        } == true || event.triggeringGeofences == null
        if (!triggersStartZone) return

        val transition = event.geofenceTransition
        if ((transition and Geofence.GEOFENCE_TRANSITION_ENTER) != 0) {
            prefs.edit().putBoolean(LiveStartZone.KEY_INSIDE, true).apply()
        }
        if ((transition and Geofence.GEOFENCE_TRANSITION_EXIT) == 0) return

        val wasInside = prefs.getBoolean(LiveStartZone.KEY_INSIDE, false)
        prefs.edit().putBoolean(LiveStartZone.KEY_INSIDE, false).apply()
        val notBeforeMs = prefs.getLong(LiveStartZone.KEY_NOT_BEFORE, Long.MAX_VALUE)
        if (!wasInside || System.currentTimeMillis() < notBeforeMs) return

        val pendingResult = goAsync()
        val fused = LocationServices.getFusedLocationProviderClient(context)
        val cancel = CancellationTokenSource()
        try {
            fused.getCurrentLocation(
                Priority.PRIORITY_BALANCED_POWER_ACCURACY,
                cancel.token,
            ).addOnCompleteListener { task ->
                val location = if (task.isSuccessful) task.result else null
                finishWithLocation(context, prefs, location)
                pendingResult.finish()
            }
        } catch (error: SecurityException) {
            finishWithLocation(context, prefs, null)
            pendingResult.finish()
        }
    }

    private fun finishWithLocation(
        context: Context,
        prefs: android.content.SharedPreferences,
        location: Location?,
    ) {
        val notBeforeMs = prefs.getLong(LiveStartZone.KEY_NOT_BEFORE, Long.MAX_VALUE)
        val centerLat = prefs.getFloat(LiveStartZone.KEY_CENTER_LAT, 0f).toDouble()
        val centerLon = prefs.getFloat(LiveStartZone.KEY_CENTER_LON, 0f).toDouble()
        val nowMs = System.currentTimeMillis()
        val useLocation = location != null && location.time >= notBeforeMs
        val timeMs = if (useLocation) location!!.time else nowMs
        val lat = if (useLocation) location!!.latitude else centerLat
        val lon = if (useLocation) location!!.longitude else centerLon
        prefs.edit()
            .putBoolean(LiveStartZone.KEY_ACTIVE, false)
            .putLong(LiveStartZone.KEY_PENDING_TIME, timeMs)
            .putFloat(LiveStartZone.KEY_PENDING_LAT, lat.toFloat())
            .putFloat(LiveStartZone.KEY_PENDING_LON, lon.toFloat())
            .apply()
        val client = LocationServices.getGeofencingClient(context)
        client.removeGeofences(LiveStartZone.pendingIntent(context))
    }
}
