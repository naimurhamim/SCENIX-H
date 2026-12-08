package com.scenixh.scenix_h

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Parcelable
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.scenixh.app/external_player"
        private const val UPDATER_CHANNEL = "com.scenixh.app/app_updater"

        private val KNOWN_PLAYERS = mapOf(
            "mx_free" to "com.mxtech.videoplayer.ad",
            "mx_pro" to "com.mxtech.videoplayer.pro",
            "vlc" to "org.videolan.vlc",
            "mpv" to "is.xyz.mpv",
            "nova" to "org.courville.nova"
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInstalledPlayers" -> {
                        val installed = mutableMapOf<String, Boolean>()
                        for ((key, pkg) in KNOWN_PLAYERS) {
                            installed[key] = isPackageInstalled(pkg)
                        }
                        result.success(installed)
                    }
                    "launchPlayer" -> {
                        val url = call.argument<String>("url")
                        val title = call.argument<String>("title") ?: "SCENIX-H Stream"
                        val player = call.argument<String>("player") ?: "chooser"
                        val subtitleUrl = call.argument<String>("subtitleUrl")

                        if (url.isNullOrBlank()) {
                            result.error("INVALID_URL", "Stream URL is required.", null)
                            return@setMethodCallHandler
                        }

                        val launched = launchExternalVideoPlayer(
                            url = url,
                            title = title,
                            player = player,
                            subtitleUrl = subtitleUrl
                        )
                        if (launched) {
                            result.success(true)
                        } else {
                            result.error("PLAYER_NOT_FOUND", "No compatible video player found.", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSupportedAbis" -> {
                        result.success(Build.SUPPORTED_ABIS.toList())
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        result.success(installDownloadedApk(path))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun installDownloadedApk(rawPath: String?): String {
        val cleanPath = rawPath?.trim().orEmpty()
        if (cleanPath.isEmpty()) return "failed"
        val apkFile = File(cleanPath)
        if (!apkFile.exists() || !apkFile.isFile) return "failed"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            return try {
                val permIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(permIntent)
                "permission_required"
            } catch (_: Exception) {
                "failed"
            }
        }

        return try {
            val apkUri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                apkFile
            )
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(apkUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(installIntent)
            "launched"
        } catch (_: Exception) {
            "failed"
        }
    }

    private fun isPackageInstalled(packageName: String): Boolean {
        return packageManager.getLaunchIntentForPackage(packageName) != null
    }

    private fun launchExternalVideoPlayer(
        url: String,
        title: String,
        player: String,
        subtitleUrl: String?
    ): Boolean {
        val streamUri = Uri.parse(url)
        val cleanSub = subtitleUrl?.takeIf { it.isNotBlank() }

        fun buildBaseIntent(pkg: String?): Intent {
            return Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(streamUri, "video/*")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                if (!pkg.isNullOrBlank()) {
                    setPackage(pkg)
                }
                putExtra("title", title)
                if (cleanSub != null) {
                    val subUri = Uri.parse(cleanSub)
                    if (pkg == "org.videolan.vlc") {
                        putExtra("subtitles_location", cleanSub)
                    } else if (pkg == "com.mxtech.videoplayer.ad" || pkg == "com.mxtech.videoplayer.pro") {
                        putExtra("subs", arrayOf<Parcelable>(subUri))
                        putExtra("subs.enable", arrayOf<Parcelable>(subUri))
                    } else {
                        putExtra("subtitles_location", cleanSub)
                        putExtra("subs", arrayOf<Parcelable>(subUri))
                    }
                }
            }
        }

        val targetPackage = when (player) {
            "mx_free" -> KNOWN_PLAYERS["mx_free"]
            "mx_pro" -> KNOWN_PLAYERS["mx_pro"]
            "vlc" -> KNOWN_PLAYERS["vlc"]
            "mpv" -> KNOWN_PLAYERS["mpv"]
            "nova" -> KNOWN_PLAYERS["nova"]
            else -> null
        }

        if (targetPackage != null && isPackageInstalled(targetPackage)) {
            try {
                startActivity(buildBaseIntent(targetPackage))
                return true
            } catch (_: ActivityNotFoundException) {
                // Fall through to chooser
            }
        }

        // Try MX Pro -> MX Free fallback if user picked generic MX
        if (player == "mx_free" && isPackageInstalled("com.mxtech.videoplayer.pro")) {
            try {
                startActivity(buildBaseIntent("com.mxtech.videoplayer.pro"))
                return true
            } catch (_: ActivityNotFoundException) {
            }
        }

        return try {
            val chooser = Intent.createChooser(buildBaseIntent(null), "Play with")
            chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(chooser)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}
