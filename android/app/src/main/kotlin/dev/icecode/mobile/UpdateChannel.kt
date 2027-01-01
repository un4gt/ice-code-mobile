package dev.icecode.mobile

import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.util.zip.ZipFile

class UpdateChannel(private val context: Context) : MethodChannel.MethodCallHandler {
    private val packages = context.packageManager
    private val directory = File(context.cacheDir, "updates")

    fun register(messenger: BinaryMessenger) {
        // Reading the APK and checking its signing certificates can involve disk I/O.
        MethodChannel(
            messenger,
            "dev.icecode.mobile/updates",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "appInfo" -> result.success(
                    mapOf(
                        "version" to packages.getPackageInfo(context.packageName, 0).versionName,
                        "abi" to installedAbi(),
                        "directory" to directory.absolutePath,
                    ),
                )
                "install" -> install(call.argument<String>("version").orEmpty(), result)
                "openSettings" -> {
                    launch(Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:${context.packageName}"),
                    ))
                    result.success(null)
                }
                "openReleases" -> {
                    launch(Intent(
                        Intent.ACTION_VIEW,
                        Uri.parse("https://github.com/un4gt/ice-code-mobile/releases"),
                    ))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            result.error("update_unavailable", null, null)
        }
    }

    // A 64-bit device can be running a 32-bit APK with a different versionCode offset.
    private fun installedAbi(): String? {
        val info = context.applicationInfo
        val paths = listOf(info.sourceDir) + info.splitSourceDirs.orEmpty()
        for (path in paths) {
            ZipFile(path).use { apk ->
                val abi = Build.SUPPORTED_ABIS.firstOrNull {
                    apk.getEntry("lib/$it/libflutter.so") != null
                }
                if (abi != null) return abi
            }
        }
        return null
    }

    @Suppress("DEPRECATION")
    private fun install(version: String, result: MethodChannel.Result) {
        val number = """(?:0|[1-9]\d{0,2})"""
        require(Regex("""$number\.$number\.$number(?:-nightly(?:\.[1-9]\d{0,8})?)?""").matches(version))
        val abi = requireNotNull(installedAbi())
        val apk = File(directory, "ICE-Code-Mobile-v$version-$abi.apk")
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        val current = packages.getPackageInfo(context.packageName, flags)
        val update = packages.getPackageArchiveInfo(apk.absolutePath, flags)
        if (update == null || update.packageName != context.packageName ||
            update.versionName != version ||
            ZipFile(apk).use { it.getEntry("lib/$abi/libflutter.so") == null }
        ) {
            result.error("invalid_apk", null, null)
            return
        }
        if (PackageInfoCompat.getLongVersionCode(update) <= PackageInfoCompat.getLongVersionCode(current)) {
            result.error("old_build", null, null)
            return
        }
        val updateSigners = signers(update)
        if (updateSigners.isEmpty() || updateSigners != signers(current)) {
            result.error("signature_mismatch", null, null)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packages.canRequestPackageInstalls()) {
            result.error("permission_required", null, null)
            return
        }

        val uri = FileProvider.getUriForFile(context, "${context.packageName}.updates", apk)
        launch(Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
        result.success(null)
    }

    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo) = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        info.signingInfo?.apkContentsSigners.orEmpty().toSet()
    } else {
        info.signatures.orEmpty().toSet()
    }

    private fun launch(intent: Intent) {
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}
