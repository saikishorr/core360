package com.core360.core360

import android.content.Intent
import android.net.VpnService
import android.provider.Settings
import com.core360.core360.signals.SignalsChannel
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity is required by local_auth for the biometric prompt.
class MainActivity : FlutterFragmentActivity() {

    private var pendingStart: MethodChannel.Result? = null
    private var signals: SignalsChannel? = null
    private var workout: WorkoutChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        signals = SignalsChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        workout = WorkoutChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "core360/focus_shield").setMethodCallHandler { call, result ->
            val prefs = FocusShieldVpnService.prefs(this)
            when (call.method) {
                "status" -> result.success(
                    mapOf(
                        "active" to prefs.getBoolean(FocusShieldVpnService.KEY_ACTIVE, false),
                        "blockSocial" to prefs.getBoolean("blockSocial", true),
                        "customDomains" to prefs.getString("customDomains", ""),
                    )
                )
                "start" -> {
                    prefs.edit()
                        .putBoolean("blockSocial", call.argument<Boolean>("blockSocial") ?: true)
                        .putString("customDomains", call.argument<String>("customDomains") ?: "")
                        .apply()
                    val consent = VpnService.prepare(this)
                    if (consent == null) {
                        startShield()
                        result.success(true)
                    } else {
                        pendingStart?.success(false)
                        pendingStart = result
                        @Suppress("DEPRECATION")
                        startActivityForResult(consent, REQUEST_VPN)
                    }
                }
                "stop" -> {
                    startService(Intent(this, FocusShieldVpnService::class.java).setAction(FocusShieldVpnService.ACTION_STOP))
                    result.success(true)
                }
                "openVpnSettings" -> {
                    startActivity(Intent(Settings.ACTION_VPN_SETTINGS))
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        workout?.dispose()
        workout = null
        super.onDestroy()
    }

    private fun startShield() {
        startService(Intent(this, FocusShieldVpnService::class.java))
    }

    @Deprecated("Uses the platform result API for the VPN consent dialog")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_VPN) return
        val ok = resultCode == RESULT_OK
        if (ok) startShield()
        pendingStart?.success(ok)
        pendingStart = null
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        signals?.onPermissionResult(requestCode, grantResults)
    }

    companion object {
        private const val REQUEST_VPN = 7302
    }
}
