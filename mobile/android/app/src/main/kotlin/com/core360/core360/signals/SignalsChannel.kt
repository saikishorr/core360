package com.core360.core360.signals

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * `core360/signals` platform channel. Only daily aggregates, counts and parsed payment fields cross into Flutter –
 * never raw events, app usage logs, URLs, locations or notification text.
 */
class SignalsChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "core360/signals")
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pendingPermission: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result ->
            val ctx = activity.applicationContext
            when (call.method) {
                "status" -> result.success(status())
                "configure" -> {
                    SignalStore.saveSettings(ctx, call.arguments as Map<*, *>)
                    SignalsEngine.schedule(ctx)
                    if (!SignalStore.settings(ctx).location) SignalsEngine.removeGeofence(ctx)
                    result.success(true)
                }
                "setPlan" -> {
                    SignalStore.savePlan(ctx, call.arguments as Map<*, *>)
                    result.success(true)
                }
                "refresh" -> background(result) {
                    SignalsEngine.run(ctx)
                    true
                }
                "getDays" -> background(result) {
                    SignalStore.locked {
                        val state = SignalStore.state(ctx)
                        DraftQueue.mergeCounts(ctx, state, java.time.LocalDate.now(SignalsEngine.zone(SignalStore.settings(ctx))))
                        state.days.values.map(SignalStore::dayMap)
                    }
                }
                "takeDrafts" -> background(result) { DraftQueue.take(ctx) }
                "countUnlocks" -> background(result) {
                    SignalsEngine.countUnlocks(ctx, (call.argument<Number>("start")!!).toLong(), (call.argument<Number>("end")!!).toLong())
                }
                "deleteAll" -> background(result) {
                    SignalStore.locked {
                        SignalStore.deleteAll(ctx)
                        DraftQueue.deleteCounts(ctx)
                    }
                    SignalsEngine.removeGeofence(ctx)
                    true
                }
                "listApps" -> background(result) { launcherApps() }
                "openUsageAccessSettings" -> open(result, Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
                "openNotificationAccessSettings" -> open(result, Intent("android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS"))
                "openAppSettings" -> open(result, Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${ctx.packageName}")))
                "requestPermission" -> requestPermission(call.argument<String>("name")!!, result)
                "setWorkplaceHere" -> SignalsEngine.setWorkplaceHere(ctx) { ok -> main.post { result.success(ok) } }
                "clearWorkplace" -> {
                    SignalStore.clearWorkplace(ctx)
                    SignalsEngine.removeGeofence(ctx)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun status(): Map<String, Any?> {
        val ctx = activity.applicationContext
        return mapOf(
            "sdk" to Build.VERSION.SDK_INT,
            "approximateScreen" to (Build.VERSION.SDK_INT < Build.VERSION_CODES.P),
            "usageAccess" to SignalsEngine.hasUsageAccess(ctx),
            "stepSensor" to SignalsEngine.hasStepSensor(ctx),
            "activityRecognition" to SignalsEngine.hasPermission(ctx, SignalsEngine.stepPermission()),
            "fineLocation" to SignalsEngine.hasPermission(ctx, Manifest.permission.ACCESS_FINE_LOCATION),
            "backgroundLocation" to SignalsEngine.hasBackgroundLocation(ctx),
            "workplaceSet" to (SignalStore.workplace(ctx) != null),
            "notificationAccess" to notificationAccess(),
        )
    }

    private fun notificationAccess(): Boolean {
        val enabled = Settings.Secure.getString(activity.contentResolver, "enabled_notification_listeners") ?: return false
        val me = ComponentName(activity, "com.core360.core360.signals.PaymentNotificationListener").flattenToString()
        return enabled.split(':').any { it == me }
    }

    private fun launcherApps(): List<Map<String, String>> {
        val pm = activity.packageManager
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        return pm.queryIntentActivities(intent, 0)
            .map { mapOf("package" to it.activityInfo.packageName, "label" to it.loadLabel(pm).toString()) }
            .filter { it["package"] != activity.packageName }
            .distinctBy { it["package"] }
            .sortedBy { it["label"]!!.lowercase() }
    }

    private fun open(result: MethodChannel.Result, intent: Intent) {
        try {
            activity.startActivity(intent)
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun requestPermission(name: String, result: MethodChannel.Result) {
        val permission = when (name) {
            "activityRecognition" -> SignalsEngine.stepPermission()
            "fineLocation" -> Manifest.permission.ACCESS_FINE_LOCATION
            "backgroundLocation" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) Manifest.permission.ACCESS_BACKGROUND_LOCATION else null
            else -> return result.error("unknown", "Unknown permission $name", null)
        }
        if (permission == null || SignalsEngine.hasPermission(activity, permission)) return result.success(true)
        pendingPermission?.success(false)
        pendingPermission = result
        val list = if (permission == Manifest.permission.ACCESS_FINE_LOCATION) arrayOf(permission, Manifest.permission.ACCESS_COARSE_LOCATION) else arrayOf(permission)
        activity.requestPermissions(list, REQUEST_CODE)
    }

    /** Forwarded from MainActivity.onRequestPermissionsResult. */
    fun onPermissionResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQUEST_CODE) return false
        pendingPermission?.success(grantResults.isNotEmpty() && grantResults[0] == android.content.pm.PackageManager.PERMISSION_GRANTED)
        pendingPermission = null
        return true
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("signals", e.message, null) }
            }
        }
    }

    companion object {
        private const val REQUEST_CODE = 7310
    }
}
