package com.example.pilinara

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Rect
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.view.WindowManager.LayoutParams
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.min
import kotlin.math.roundToInt

class AppActivity : AudioServiceActivity() {
    companion object {
        private const val APP_ICON_CHANNEL = "com.example.pilinara/app_icon"
        private val ICON_ALIASES = linkedMapOf(
            "default" to "com.example.pilinara.MainActivity",
            "tv_pink" to "com.example.pilinara.MainActivityTvPink",
            "tv_green" to "com.example.pilinara.MainActivityTvGreen",
            "wordmark_pink" to "com.example.pilinara.MainActivityWordmarkPink",
            "wordmark_green" to "com.example.pilinara.MainActivityWordmarkGreen",
        )
    }

    private lateinit var methodChannel: MethodChannel
    private lateinit var appIconChannel: MethodChannel

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "PiliNara")
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                else -> result.notImplemented()
            }
        }

        appIconChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_ICON_CHANNEL)
        appIconChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppIcon" -> result.success(getCurrentAppIcon())
                "setAppIcon" -> {
                    val iconId = call.argument<String>("icon") ?: "default"
                    result.success(setAppIcon(iconId))
                }
                "isPinShortcutSupported" -> result.success(isPinShortcutSupported())
                "createCustomShortcut" -> {
                    val label = call.argument<String>("label")?.trim().orEmpty()
                    val iconPath = call.argument<String>("iconPath").orEmpty()
                    val adaptive = call.argument<Boolean>("adaptive") ?: false
                    result.success(createCustomAppShortcut(label, iconPath, adaptive))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun getCurrentAppIcon(): String {
        val pm = packageManager
        for ((id, aliasClass) in ICON_ALIASES) {
            val state = pm.getComponentEnabledSetting(ComponentName(this, aliasClass))
            if (state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
                return id
            }
        }
        return "default"
    }

    private fun setAppIcon(targetId: String): Boolean {
        val targetAlias = ICON_ALIASES[targetId] ?: return false
        val pm = packageManager
        return try {
            // Enable target alias first so launcher never loses all entry points if process is killed.
            pm.setComponentEnabledSetting(
                ComponentName(this, targetAlias),
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
            for ((id, aliasClass) in ICON_ALIASES) {
                if (id == targetId) continue
                val comp = ComponentName(this, aliasClass)
                if (pm.getComponentEnabledSetting(comp) != PackageManager.COMPONENT_ENABLED_STATE_DISABLED) {
                    pm.setComponentEnabledSetting(
                        comp,
                        PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                        PackageManager.DONT_KILL_APP,
                    )
                }
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun isPinShortcutSupported(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val shortcutManager = getSystemService(ShortcutManager::class.java) ?: return false
        return shortcutManager.isRequestPinShortcutSupported
    }

    private fun createCustomAppShortcut(label: String, iconPath: String, adaptive: Boolean): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val shortcutManager = getSystemService(ShortcutManager::class.java) ?: return false
        if (!shortcutManager.isRequestPinShortcutSupported) return false
        if (iconPath.isEmpty() || !File(iconPath).exists()) return false

        val finalLabel = label.ifEmpty { getString(R.string.app_name) }
        val bitmap = decodeSafeShortcutBitmap(iconPath, 256) ?: return false

        return try {
            val icon = if (adaptive) {
                // Pad source image into 108dp adaptive canvas (72dp safe center) so edges are not cropped.
                val canvasSize = 288
                val safeSize = 192
                val padded = Bitmap.createBitmap(canvasSize, canvasSize, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(padded)
                canvas.drawColor(Color.WHITE)
                val offset = (canvasSize - safeSize) / 2
                canvas.drawBitmap(
                    bitmap,
                    null,
                    Rect(offset, offset, offset + safeSize, offset + safeSize),
                    null,
                )
                bitmap.recycle()
                Icon.createWithAdaptiveBitmap(padded)
            } else {
                Icon.createWithBitmap(bitmap)
            }

            // Target AppActivity directly so custom shortcuts remain valid even if the user later changes launcher alias.
            val launchIntent = Intent(this, AppActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }

            val shortcutId = "custom_app_icon_${System.currentTimeMillis()}"
            val shortcut = ShortcutInfo.Builder(this, shortcutId)
                .setShortLabel(finalLabel)
                .setLongLabel(finalLabel)
                .setIcon(icon)
                .setIntent(launchIntent)
                .build()

            val pinIntent = shortcutManager.createShortcutResultIntent(shortcut)
            val pendingIntent = PendingIntent.getBroadcast(
                this,
                shortcutId.hashCode(),
                pinIntent,
                PendingIntent.FLAG_IMMUTABLE,
            )
            shortcutManager.requestPinShortcut(shortcut, pendingIntent.getIntentSender())
        } catch (_: Exception) {
            false
        }
    }

    private fun decodeSafeShortcutBitmap(path: String, maxSize: Int): Bitmap? {
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, opts)
        if (opts.outWidth <= 0 || opts.outHeight <= 0) return null

        var sample = 1
        while (opts.outWidth / (sample * 2) >= maxSize && opts.outHeight / (sample * 2) >= maxSize) {
            sample *= 2
        }
        val decoded = BitmapFactory.decodeFile(
            path,
            BitmapFactory.Options().apply { inSampleSize = sample },
        ) ?: return null

        val side = min(decoded.width, decoded.height)
        val x = ((decoded.width - side) / 2f).roundToInt()
        val y = ((decoded.height - side) / 2f).roundToInt()
        val squared = if (decoded.width != decoded.height) {
            Bitmap.createBitmap(decoded, x, y, side, side).also { decoded.recycle() }
        } else {
            decoded
        }
        return if (squared.width != maxSize) {
            Bitmap.createScaledBitmap(squared, maxSize, maxSize, true).also { squared.recycle() }
        } else {
            squared
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (AndroidHelper.isFoldable) {
            AndroidHelper.ToDart.onConfigurationChanged?.run()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        AndroidHelper.ToDart.onUserLeaveHint?.run()
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration?
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        AndroidHelper.isPipMode = isInPictureInPictureMode
        methodChannel.invokeMethod("onPipChanged", isInPictureInPictureMode)
    }
}
