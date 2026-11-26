package com.core360.core360

import android.content.Intent
import android.net.VpnService
import android.provider.Settings
import com.core360.core360.signals.SignalsChannel
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Retains FragmentActivity for local_auth and shares audio_service's playback engine.
class MainActivity : AudioServiceFragmentActivity() {

    private var pendingStart: MethodChannel.Result? = null
    private var signals: SignalsChannel? = null
    private var workout: WorkoutChannel? = null
    private var media: MediaChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        signals = SignalsChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        workout = WorkoutChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        media = MediaChannel(this, flutterEngine.dartExecutor.binaryMessenger)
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
        media?.dispose()
        media = null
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
        media?.onActivityResult(requestCode, resultCode)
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
