package dev.icecode.mobile

import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingSharedText: String? = null
    private var shareChannel: MethodChannel? = null
    private var stoppedAtMs: Long? = null

    override fun onStop() {
        if (stoppedAtMs == null) stoppedAtMs = SystemClock.elapsedRealtime()
        super.onStop()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        UpdateChannel(applicationContext).register(flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.icecode.mobile/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "deviceName") {
                    result.success(deviceName())
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.icecode.mobile/lifecycle")
            .setMethodCallHandler { call, result ->
                if (call.method == "consumeBackgroundDuration") {
                    val start = stoppedAtMs
                    stoppedAtMs = null
                    result.success(start?.let { SystemClock.elapsedRealtime() - it })
                } else {
                    result.notImplemented()
                }
            }
        pendingSharedText = extractSharedText(intent)
        shareChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.icecode.mobile/share"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumeInitialShare" -> {
                        val value = pendingSharedText
                        pendingSharedText = null
                        result.success(value)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val shared = extractSharedText(intent)
        if (!shared.isNullOrBlank()) {
            val channel = shareChannel
            if (channel != null) {
                channel.invokeMethod("onSharedText", shared)
            } else {
                pendingSharedText = shared
            }
        }
    }

    private fun deviceName(): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N_MR1) {
            try {
                val name = Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME)
                if (!name.isNullOrBlank()) return name
            } catch (_: SecurityException) {
                // Some vendors restrict access to the user-assigned name.
            }
        }
        return Build.MODEL
    }

    private fun extractSharedText(intent: Intent?): String? {
        if (intent == null) return null
        return when (intent.action) {
            Intent.ACTION_SEND -> if (intent.type == "text/plain") {
                intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
            } else null
            Intent.ACTION_VIEW -> intent.dataString?.trim()
            else -> null
        }
    }
}
