package com.reddragondisciple.uruncalc

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/// GPS-поток для live-режима на Android.
///
/// Не используем fused-провайдер из `geolocator`: при выключенном Wi-Fi он
/// запускает поиск сетей и показывает системный запрос о геолокации по
/// Wi-Fi. После отказа запрос возвращался бы при каждом переподключении
/// потока. Live-режиму нужен GPS-приёмник, поэтому читаем его напрямую.
object LiveGps {
    const val METHOD_CHANNEL = "uruncalc/live_gps"
    const val EVENT_CHANNEL = "uruncalc/live_gps_events"

    private const val INTERVAL_MS = 8000L
    private const val DISTANCE_M = 8f

    fun attach(engine: FlutterEngine, context: Context) {
        val appContext = context.applicationContext
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "lastKnownPosition" -> result.success(lastKnownPosition(appContext))
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(
            LiveGpsStreamHandler(appContext),
        )
    }

    private fun lastKnownPosition(context: Context): Map<String, Any?>? {
        if (!hasLocationPermission(context)) return null
        val manager = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
            ?: return null
        var best: Location? = null
        for (provider in listOf(
            LocationManager.GPS_PROVIDER,
            LocationManager.NETWORK_PROVIDER,
            LocationManager.PASSIVE_PROVIDER,
        )) {
            val candidate = try {
                manager.getLastKnownLocation(provider)
            } catch (_: SecurityException) {
                null
            } catch (_: IllegalArgumentException) {
                null
            } ?: continue
            if (best == null ||
                candidate.time > best.time ||
                (candidate.time == best.time && candidate.accuracy < best.accuracy)
            ) {
                best = candidate
            }
        }
        return best?.toPositionMap()
    }

    private fun hasLocationPermission(context: Context): Boolean {
        val fine = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    private class LiveGpsStreamHandler(
        private val context: Context,
    ) : EventChannel.StreamHandler, LocationListener {
        private val locationManager =
            context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        private var events: EventChannel.EventSink? = null
        private var activeProvider: String? = null

        override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
            events = sink
            val manager = locationManager
            if (manager == null) {
                sink.error("LOCATION_UNAVAILABLE", "Служба геолокации недоступна", null)
                return
            }
            if (!hasLocationPermission(context)) {
                sink.error("PERMISSION_DENIED", "Нет разрешения на геолокацию", null)
                return
            }
            val fine = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.ACCESS_FINE_LOCATION,
            ) == PackageManager.PERMISSION_GRANTED
            val provider = chooseProvider(manager, fine)
            if (provider == null) {
                sink.error("LOCATION_SERVICES_DISABLED", "Служба геолокации выключена", null)
                return
            }
            activeProvider = provider
            try {
                manager.requestLocationUpdates(
                    provider,
                    INTERVAL_MS,
                    DISTANCE_M,
                    this,
                    Looper.getMainLooper(),
                )
            } catch (error: SecurityException) {
                activeProvider = null
                events = null
                sink.error(
                    "PERMISSION_DENIED",
                    error.message ?: "Нет разрешения на геолокацию",
                    null,
                )
            } catch (error: Exception) {
                activeProvider = null
                events = null
                sink.error(
                    "LOCATION_UNAVAILABLE",
                    error.message ?: "Не удалось запустить GPS",
                    null,
                )
            }
        }

        private fun chooseProvider(manager: LocationManager, fine: Boolean): String? {
            val gpsEnabled = manager.isProviderEnabled(LocationManager.GPS_PROVIDER)
            val networkEnabled = manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
            return when {
                fine && gpsEnabled -> LocationManager.GPS_PROVIDER
                networkEnabled -> LocationManager.NETWORK_PROVIDER
                gpsEnabled -> LocationManager.GPS_PROVIDER
                else -> null
            }
        }

        override fun onCancel(arguments: Any?) {
            stop()
        }

        private fun stop() {
            activeProvider = null
            events = null
            try {
                locationManager?.removeUpdates(this)
            } catch (_: SecurityException) {
            }
        }

        override fun onLocationChanged(location: Location) {
            events?.success(location.toPositionMap())
        }

        override fun onProviderDisabled(provider: String) {
            if (provider != activeProvider) return
            val sink = events
            stop()
            sink?.error(
                "LOCATION_SERVICES_DISABLED",
                "Служба геолокации выключена",
                null,
            )
        }

        override fun onProviderEnabled(provider: String) {}

        @Deprecated("Deprecated in Java")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
    }

    private fun Location.toPositionMap(): Map<String, Any?> = buildMap {
        put("lat", latitude)
        put("lon", longitude)
        put("timeMs", if (time > 0) time else System.currentTimeMillis())
        if (hasAccuracy()) put("accuracy", accuracy)
        if (hasSpeed()) put("speed", speed)
    }
}
