package com.bitmsg.bitmsg

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Native Android offline GNSS / GPS handler over `com.bitmsg/offline_gps`.
 * Uses `LocationManager.GPS_PROVIDER` directly (reads satellite signals without internet or SIM).
 */
class OfflineGpsHandler(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "com.bitmsg/offline_gps"
        private const val GPS_FIX_TIMEOUT_MS = 6000L
        private const val LAST_KNOWN_MAX_AGE_MS = 30 * 60 * 1000L
    }

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var activeCancellationSignal: CancellationSignal? = null
    private var activeListener: LocationListener? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getCurrentLocation" -> handleGetCurrentLocation(result)
            else -> result.notImplemented()
        }
    }

    private fun hasLocationPermission(): Boolean {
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

    @SuppressLint("MissingPermission")
    private fun handleGetCurrentLocation(result: MethodChannel.Result) {
        if (!hasLocationPermission()) {
            result.error(
                "PERMISSION_DENIED",
                "Location permission is required for satellite GPS tracking.",
                null,
            )
            return
        }

        val locationManager =
            context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (locationManager == null) {
            result.error("UNAVAILABLE", "Android LocationManager is unavailable.", null)
            return
        }

        val gpsEnabled = runCatching {
            locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER)
        }.getOrDefault(false)
        val networkEnabled = runCatching {
            locationManager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }.getOrDefault(false)

        if (!gpsEnabled && !networkEnabled) {
            result.error(
                "LOCATION_DISABLED",
                "Device Location / GPS is turned off. Enable Location in quick settings.",
                null,
            )
            return
        }

        cancelOngoingRequests(locationManager)

        val replied = AtomicBoolean(false)
        val targetProvider = if (gpsEnabled) {
            LocationManager.GPS_PROVIDER
        } else {
            LocationManager.NETWORK_PROVIDER
        }

        val timeoutRunnable = Runnable {
            if (replied.compareAndSet(false, true)) {
                cancelOngoingRequests(locationManager)
                val fallback = pickFreshEnoughLastKnown(locationManager)
                if (fallback != null) {
                    result.success(toPayload(fallback, isFresh = false))
                } else {
                    result.error(
                        "GPS_TIMEOUT",
                        "No satellite GPS fix yet. Move near a window or outdoors, or enter coordinates manually.",
                        null,
                    )
                }
            }
        }
        mainHandler.postDelayed(timeoutRunnable, GPS_FIX_TIMEOUT_MS)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val cancelSignal = CancellationSignal()
            activeCancellationSignal = cancelSignal
            try {
                locationManager.getCurrentLocation(
                    targetProvider,
                    cancelSignal,
                    context.mainExecutor,
                ) { location ->
                    if (replied.compareAndSet(false, true)) {
                        mainHandler.removeCallbacks(timeoutRunnable)
                        activeCancellationSignal = null
                        if (location != null) {
                            result.success(toPayload(location, isFresh = true))
                        } else {
                            val fallback = pickFreshEnoughLastKnown(locationManager)
                            if (fallback != null) {
                                result.success(toPayload(fallback, isFresh = false))
                            } else {
                                result.error(
                                    "GPS_UNAVAILABLE",
                                    "Satellite fix returned null. Try outdoors or enter coordinates manually.",
                                    null,
                                )
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                if (replied.compareAndSet(false, true)) {
                    mainHandler.removeCallbacks(timeoutRunnable)
                    result.error("GPS_ERROR", e.message ?: "GPS request failed.", null)
                }
            }
        } else {
            val listener = object : LocationListener {
                override fun onLocationChanged(location: Location) {
                    if (replied.compareAndSet(false, true)) {
                        mainHandler.removeCallbacks(timeoutRunnable)
                        runCatching { locationManager.removeUpdates(this) }
                        activeListener = null
                        result.success(toPayload(location, isFresh = true))
                    }
                }

                @Deprecated("Deprecated in Java")
                override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
                override fun onProviderEnabled(provider: String) {}
                override fun onProviderDisabled(provider: String) {}
            }
            activeListener = listener
            @Suppress("DEPRECATION")
            locationManager.requestSingleUpdate(targetProvider, listener, Looper.getMainLooper())
        }
    }

    @SuppressLint("MissingPermission")
    private fun pickFreshEnoughLastKnown(lm: LocationManager): Location? {
        val now = System.currentTimeMillis()
        val candidates = listOf(
            runCatching { lm.getLastKnownLocation(LocationManager.GPS_PROVIDER) }.getOrNull(),
            runCatching { lm.getLastKnownLocation(LocationManager.NETWORK_PROVIDER) }.getOrNull(),
        ).filterNotNull().filter { (now - it.time) <= LAST_KNOWN_MAX_AGE_MS }
        return candidates.maxByOrNull { it.time }
    }

    private fun toPayload(location: Location, isFresh: Boolean): Map<String, Any> {
        val source = when {
            location.provider == LocationManager.GPS_PROVIDER && isFresh -> "satellite_gps"
            location.provider == LocationManager.GPS_PROVIDER -> "last_known_gps"
            isFresh -> "device_location"
            else -> "last_known_location"
        }
        return mapOf(
            "latitude" to location.latitude,
            "longitude" to location.longitude,
            "accuracy" to (if (location.hasAccuracy()) location.accuracy.toDouble() else 0.0),
            "provider" to source,
            "timestamp" to location.time,
            "isFresh" to isFresh,
        )
    }

    private fun cancelOngoingRequests(lm: LocationManager) {
        activeCancellationSignal?.cancel()
        activeCancellationSignal = null
        activeListener?.let { listener ->
            runCatching { lm.removeUpdates(listener) }
        }
        activeListener = null
    }

    fun dispose() {
        mainHandler.removeCallbacksAndMessages(null)
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (lm != null) {
            cancelOngoingRequests(lm)
        }
        channel.setMethodCallHandler(null)
    }
}
