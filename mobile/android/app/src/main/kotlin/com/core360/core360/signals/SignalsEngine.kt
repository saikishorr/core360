package com.core360.core360.signals

import android.Manifest
import android.app.AppOpsManager
import android.app.PendingIntent
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.Process
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequest
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import java.time.LocalDate
import java.time.ZoneId
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Reads the opt-in signals. Battery rules: no foreground service, no polling, no persistent receivers – data is read
 * when the app opens and in one periodic WorkManager job (every 4 h, battery not low, no network). Each run only
 * processes usage events after the stored checkpoint and finishes in seconds.
 */
object SignalsEngine {
    private const val WORK = "core360.signals"
    private const val MAX_LOOKBACK_MS = 7 * 24 * 60 * MINUTE
    private const val FIRST_LOOKBACK_MS = 3 * 24 * 60 * MINUTE
    private const val GEOFENCE_ID = "core360.workplace"

    fun zone(settings: SignalSettings): ZoneId = try {
        settings.zone?.let(ZoneId::of) ?: ZoneId.systemDefault()
    } catch (_: Exception) {
        ZoneId.systemDefault()
    }

    /** Folds everything new into the daily aggregates. Safe to call from any background thread. */
    fun run(ctx: Context) = SignalStore.locked {
        val settings = SignalStore.settings(ctx)
        val state = SignalStore.state(ctx)
        val plan = SignalStore.plan(ctx, settings)
        val zone = zone(settings)
        val now = System.currentTimeMillis()

        if (settings.usage && hasUsageAccess(ctx)) {
            val begin = if (state.checkpoint == 0L) now - FIRST_LOOKBACK_MS else maxOf(state.checkpoint, now - MAX_LOOKBACK_MS)
            val approximate = Build.VERSION.SDK_INT < Build.VERSION_CODES.P
            val keep = if (approximate) null else plan.distractionApps + plan.studyApps
            SignalMath.process(state, readUsage(ctx, begin, now, keep), plan, zone, now, approximate)
        }
        if (settings.steps && hasPermission(ctx, stepPermission())) {
            readStepCounter(ctx)?.let { SignalMath.applySteps(state, now, it, plan, zone) }
        }
        if (settings.location) registerGeofence(ctx)
        SignalMath.prune(state, LocalDate.now(zone))
        SignalStore.saveState(ctx, state)
    }

    // ------------------------------------------------------------ usage

    fun hasUsageAccess(ctx: Context): Boolean {
        val ops = ctx.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        @Suppress("DEPRECATION")
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ops.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), ctx.packageName)
        } else {
            ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), ctx.packageName)
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    /**
     * Maps OS usage events to the pure model. API 28+: screen interactive / non-interactive and keyguard hidden.
     * App events are only kept for the user's chosen packages ([keep]); null keeps all (API 24–27 fallback needs them).
     */
    fun readUsage(ctx: Context, begin: Long, end: Long, keep: Set<String>?): List<Evt> {
        val usm = ctx.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val events = usm.queryEvents(begin, end) ?: return emptyList()
        val out = ArrayList<Evt>()
        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            val kind = when (e.eventType) {
                SCREEN_INTERACTIVE -> EvtKind.SCREEN_ON
                SCREEN_NON_INTERACTIVE -> EvtKind.SCREEN_OFF
                KEYGUARD_HIDDEN -> EvtKind.UNLOCK
                @Suppress("DEPRECATION") UsageEvents.Event.MOVE_TO_FOREGROUND -> EvtKind.APP_FG
                @Suppress("DEPRECATION") UsageEvents.Event.MOVE_TO_BACKGROUND -> EvtKind.APP_BG
                else -> null
            } ?: continue
            val pkg = if (kind == EvtKind.APP_FG || kind == EvtKind.APP_BG) e.packageName else null
            if (pkg != null && keep != null && pkg !in keep) continue
            out += Evt(e.timeStamp, kind, pkg)
        }
        return out
    }

    /** Sleep disruptions: unlocks inside a confirmed sleep period (read on demand; nothing is stored). */
    fun countUnlocks(ctx: Context, start: Long, end: Long): Int? {
        if (!hasUsageAccess(ctx)) return null
        val events = readUsage(ctx, start, end, emptySet())
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            SignalMath.countUnlocks(events, start, end)
        } else {
            SignalMath.countUnlocks(SignalMath.approximateScreen(SignalState(), readUsage(ctx, start, end, null)), start, end)
        }
    }

    // Constants added in API 28; values are stable.
    private const val SCREEN_INTERACTIVE = 15
    private const val SCREEN_NON_INTERACTIVE = 16
    private const val KEYGUARD_HIDDEN = 18

    // ------------------------------------------------------------ steps

    fun stepPermission(): String? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) Manifest.permission.ACTIVITY_RECOGNITION else null

    fun hasStepSensor(ctx: Context) = (ctx.getSystemService(Context.SENSOR_SERVICE) as SensorManager).getDefaultSensor(Sensor.TYPE_STEP_COUNTER) != null

    /** One reading of the cumulative step counter (listener registered for at most 5 s, then removed). */
    private fun readStepCounter(ctx: Context): Long? {
        val sm = ctx.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val sensor = sm.getDefaultSensor(Sensor.TYPE_STEP_COUNTER) ?: return null
        val latch = CountDownLatch(1)
        var value: Long? = null
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                value = event.values[0].toLong()
                latch.countDown()
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
        }
        sm.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_NORMAL)
        latch.await(5, TimeUnit.SECONDS)
        sm.unregisterListener(listener)
        return value
    }

    // ------------------------------------------------------------ location

    fun hasPermission(ctx: Context, permission: String?) = permission == null || ctx.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    fun hasBackgroundLocation(ctx: Context) =
        hasPermission(ctx, Manifest.permission.ACCESS_FINE_LOCATION) &&
            (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || hasPermission(ctx, Manifest.permission.ACCESS_BACKGROUND_LOCATION))

    private fun geofenceIntent(ctx: Context): PendingIntent {
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
        return PendingIntent.getBroadcast(ctx, 7401, Intent(ctx, GeofenceReceiver::class.java), flags)
    }

    /** (Re-)registers the single workplace geofence; idempotent, and repeated by each job run because reboots clear geofences. */
    @Suppress("MissingPermission")
    fun registerGeofence(ctx: Context) {
        val (lat, lng, radius) = SignalStore.workplace(ctx) ?: return
        if (!hasBackgroundLocation(ctx)) return
        val fence = Geofence.Builder()
            .setRequestId(GEOFENCE_ID)
            .setCircularRegion(lat, lng, radius)
            .setExpirationDuration(Geofence.NEVER_EXPIRE)
            .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_ENTER or Geofence.GEOFENCE_TRANSITION_EXIT)
            .build()
        val request = GeofencingRequest.Builder().setInitialTrigger(0).addGeofence(fence).build()
        LocationServices.getGeofencingClient(ctx).addGeofences(request, geofenceIntent(ctx))
    }

    fun removeGeofence(ctx: Context) {
        LocationServices.getGeofencingClient(ctx).removeGeofences(listOf(GEOFENCE_ID))
    }

    /** Uses one current location fix as the workplace (only kept on this device). */
    @Suppress("MissingPermission")
    fun setWorkplaceHere(ctx: Context, done: (Boolean) -> Unit) {
        if (!hasPermission(ctx, Manifest.permission.ACCESS_FINE_LOCATION)) return done(false)
        LocationServices.getFusedLocationProviderClient(ctx)
            .getCurrentLocation(com.google.android.gms.location.Priority.PRIORITY_HIGH_ACCURACY, null)
            .addOnSuccessListener { loc ->
                if (loc == null) return@addOnSuccessListener done(false)
                SignalStore.saveWorkplace(ctx, loc.latitude, loc.longitude, 150f)
                registerGeofence(ctx)
                done(true)
            }
            .addOnFailureListener { done(false) }
    }

    // ------------------------------------------------------------ scheduling

    /** One periodic job for all signals, only while at least one periodic signal is on. */
    fun schedule(ctx: Context) {
        val wm = WorkManager.getInstance(ctx)
        if (!SignalStore.settings(ctx).anyPeriodic) {
            wm.cancelUniqueWork(WORK)
            return
        }
        val request = PeriodicWorkRequest.Builder(SignalsWorker::class.java, 4, TimeUnit.HOURS)
            .setConstraints(Constraints.Builder().setRequiresBatteryNotLow(true).build())
            .build()
        wm.enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, request)
    }
}

class SignalsWorker(ctx: Context, params: WorkerParameters) : Worker(ctx, params) {
    override fun doWork(): Result = try {
        SignalsEngine.run(applicationContext)
        Result.success()
    } catch (_: Exception) {
        Result.success() // never retry aggressively; the next run picks up from the checkpoint
    }
}

/** Workplace enter/exit: only the timestamp is kept (first arrival / last departure of the day). */
class GeofenceReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val event = GeofencingEvent.fromIntent(intent) ?: return
        if (event.hasError()) return
        val enter = when (event.geofenceTransition) {
            Geofence.GEOFENCE_TRANSITION_ENTER -> true
            Geofence.GEOFENCE_TRANSITION_EXIT -> false
            else -> return
        }
        val at = event.triggeringLocation?.time ?: System.currentTimeMillis()
        SignalStore.locked {
            val settings = SignalStore.settings(context)
            if (!settings.location) return@locked
            val state = SignalStore.state(context)
            SignalMath.applyGeofence(state, at, enter, SignalsEngine.zone(settings))
            SignalStore.saveState(context, state)
        }
    }
}
