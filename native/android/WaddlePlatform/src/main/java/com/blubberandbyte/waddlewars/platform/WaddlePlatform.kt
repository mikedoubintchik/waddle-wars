package com.blubberandbyte.waddlewars.platform

import android.Manifest
import android.content.Intent
import android.os.Build
import android.provider.Settings
import com.google.android.play.core.review.ReviewManagerFactory
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot

/** Native share chooser, Play review sheet, and opt-in local daily streak notifications. */
class WaddlePlatform(godot: Godot) : GodotPlugin(godot) {
    companion object {
        private const val REQUEST_CODE_NOTIFICATIONS = 4206
        private const val SIGNAL_NOTIFICATION_PERMISSION = "notification_permission_updated"
    }

    override fun getPluginName() = "WaddlePlatform"

    override fun getPluginSignals(): MutableSet<SignalInfo> = mutableSetOf(
        SignalInfo(SIGNAL_NOTIFICATION_PERMISSION, String::class.java)
    )

    @UsedByGodot
    fun reviewAvailable(): Boolean {
        val currentActivity = activity ?: return false
        @Suppress("DEPRECATION")
        val installer = currentActivity.packageManager.getInstallerPackageName(currentActivity.packageName)
        return installer == "com.android.vending"
    }

    @UsedByGodot
    fun shareText(text: String): Boolean {
        val currentActivity = activity ?: return false
        currentActivity.runOnUiThread {
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, text)
            }
            currentActivity.startActivity(Intent.createChooser(intent, "Challenge friends"))
        }
        return true
    }

    @UsedByGodot
    fun requestReview(): Boolean {
        if (!reviewAvailable()) return false
        val currentActivity = activity ?: return false
        currentActivity.runOnUiThread {
            val manager = ReviewManagerFactory.create(currentActivity)
            manager.requestReviewFlow().addOnCompleteListener { request ->
                if (request.isSuccessful) {
                    manager.launchReviewFlow(currentActivity, request.result)
                }
            }
        }
        return true
    }

    @UsedByGodot
    fun notificationsAvailable(): Boolean = true

    @UsedByGodot
    fun notificationPermissionStatus(): String {
        val currentContext = activity ?: context ?: return "not_determined"
        return StreakReminderScheduler.permissionStatus(currentContext)
    }

    @UsedByGodot
    fun requestNotificationPermission(): Boolean {
        val currentActivity = activity ?: return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            emitSignal(SIGNAL_NOTIFICATION_PERMISSION, StreakReminderScheduler.permissionStatus(currentActivity))
            return true
        }
        val currentStatus = StreakReminderScheduler.permissionStatus(currentActivity)
        if (currentStatus == "authorized") {
            emitSignal(SIGNAL_NOTIFICATION_PERMISSION, currentStatus)
            return true
        }
        StreakReminderScheduler.markPermissionRequested(currentActivity)
        currentActivity.runOnUiThread {
            currentActivity.requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQUEST_CODE_NOTIFICATIONS
            )
        }
        return true
    }

    override fun onMainRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray
    ) {
        super.onMainRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_CODE_NOTIFICATIONS) return
        val currentContext = activity ?: context ?: return
        emitSignal(SIGNAL_NOTIFICATION_PERMISSION, StreakReminderScheduler.permissionStatus(currentContext))
    }

    @UsedByGodot
    fun scheduleStreakReminder(
        hour: Int,
        minute: Int,
        skipToday: Boolean,
        title: String,
        body: String
    ): Boolean {
        val currentContext = activity ?: context ?: return false
        return StreakReminderScheduler.schedule(currentContext, hour, minute, skipToday, title, body)
    }

    @UsedByGodot
    fun cancelStreakReminder() {
        val currentContext = activity ?: context ?: return
        StreakReminderScheduler.cancel(currentContext)
    }

    @UsedByGodot
    fun isTestLab(): Boolean {
        val currentContext = activity ?: context ?: return false
        return try {
            Settings.System.getString(currentContext.contentResolver, "firebase.test.lab")
                ?.equals("true", ignoreCase = true) == true
        } catch (_: Exception) {
            false
        }
    }

    @UsedByGodot
    fun isEmulator(): Boolean {
        val fingerprint = Build.FINGERPRINT ?: ""
        val model = Build.MODEL ?: ""
        val manufacturer = Build.MANUFACTURER ?: ""
        val brand = Build.BRAND ?: ""
        val device = Build.DEVICE ?: ""
        val product = Build.PRODUCT ?: ""
        val hardware = Build.HARDWARE ?: ""
        return fingerprint.startsWith("generic")
            || fingerprint.startsWith("unknown")
            || model.contains("google_sdk")
            || model.contains("Emulator")
            || model.contains("Android SDK built for x86")
            || manufacturer.contains("Genymotion")
            || (brand.startsWith("generic") && device.startsWith("generic"))
            || product == "sdk"
            || product.startsWith("sdk_gphone")
            || product == "vbox86p"
            || product == "emulator"
            || product == "simulator"
            || hardware.contains("goldfish")
            || hardware.contains("ranchu")
    }
}
