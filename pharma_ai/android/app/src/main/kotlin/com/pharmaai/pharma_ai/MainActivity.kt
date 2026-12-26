package com.pharmaai.pharma_ai

import android.app.AlarmManager
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import java.io.File
import androidx.core.app.NotificationManagerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.pharmaai.pharma_ai/reliability"
        private const val ALARM_CHANNEL_ID = "pharma_ai_alarm_v3"
        private const val PUSH_CHANNEL_ID = "pharma_ai_push"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // One-time purge of poisoned Firestore SQLite mutation_queues left by the
        // old markCareThreadDelivered serverTimestamp echo loop. Deletes ONLY
        // `databases/firestore.*`, preserving Auth login, SharedPreferences,
        // OfflineOutboxService JSON files, and all cloud Firestore data.
        try {
            val prefs = getSharedPreferences("pharma_ai_migrations", Context.MODE_PRIVATE)
            if (!prefs.getBoolean("firestore_sqlite_purged_v1", false)) {
                val dbDir = File(applicationInfo.dataDir, "databases")
                var deleted = 0
                dbDir.listFiles()?.forEach { f ->
                    if (f.name.startsWith("firestore.") && f.delete()) {
                        deleted++
                    }
                }
                prefs.edit().putBoolean("firestore_sqlite_purged_v1", true).apply()
                android.util.Log.i("PharmaAI", "One-time Firestore SQLite purge deleted $deleted file(s)")
            }
        } catch (e: Exception) {
            android.util.Log.w("PharmaAI", "Firestore SQLite purge skipped: ${e.message}")
        }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getStatus" -> result.success(getReliabilityStatus())
                    "openNotificationSettings" -> {
                        result.success(openNotificationSettings())
                    }
                    "openExactAlarmSettings" -> {
                        result.success(openExactAlarmSettings())
                    }
                    "requestBatteryExemption" -> {
                        result.success(requestBatteryExemption())
                    }
                    "openBatterySettings" -> {
                        result.success(openBatterySettings())
                    }
                    "openAutoStartSettings" -> {
                        result.success(openAutoStartSettings())
                    }
                    "openAlarmChannelSettings" -> {
                        result.success(openAlarmChannelSettings())
                    }
                    "openPushChannelSettings" -> {
                        result.success(openPushChannelSettings())
                    }
                    "openAppDetails" -> {
                        result.success(openAppDetails())
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getReliabilityStatus(): Map<String, Any> {
        val notificationsEnabled =
            NotificationManagerCompat.from(this).areNotificationsEnabled()

        val exactAlarmsAllowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.canScheduleExactAlarms()
        } else {
            true
        }

        val batteryUnrestricted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            pm.isIgnoringBatteryOptimizations(packageName)
        } else {
            true
        }

        var channelExists = true
        var channelImportance = NotificationManager.IMPORTANCE_HIGH
        var channelHealthy = true
        var pushChannelHealthy = true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channel = nm.getNotificationChannel(ALARM_CHANNEL_ID)
            if (channel == null) {
                channelExists = false
                channelImportance = -1
                channelHealthy = false
            } else {
                channelExists = true
                channelImportance = channel.importance
                channelHealthy = channel.importance >= NotificationManager.IMPORTANCE_HIGH
            }
            val pushChannel = nm.getNotificationChannel(PUSH_CHANNEL_ID)
            pushChannelHealthy = pushChannel != null &&
                pushChannel.importance >= NotificationManager.IMPORTANCE_HIGH
        }

        return mapOf(
            "notificationsEnabled" to notificationsEnabled,
            "exactAlarmsAllowed" to exactAlarmsAllowed,
            "batteryUnrestricted" to batteryUnrestricted,
            "channelExists" to channelExists,
            "alarmChannelImportance" to channelImportance,
            "alarmChannelHealthy" to channelHealthy,
            "pushChannelHealthy" to pushChannelHealthy,
            "manufacturer" to Build.MANUFACTURER.lowercase(),
            "brand" to Build.BRAND.lowercase(),
            "sdkInt" to Build.VERSION.SDK_INT
        )
    }

    private fun tryStart(intent: Intent): Boolean {
        return try {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun openAppDetails(): Boolean {
        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = Uri.fromParts("package", packageName, null)
        }
        return tryStart(intent)
    }

    private fun openNotificationSettings(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            }
            if (tryStart(intent)) return true
        }
        return openAppDetails()
    }

    private fun openExactAlarmSettings(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                data = Uri.parse("package:$packageName")
            }
            if (tryStart(intent)) return true
        }
        return openAppDetails()
    }

    private fun requestBatteryExemption(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:$packageName")
            }
            if (tryStart(intent)) return true
            val listIntent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            if (tryStart(listIntent)) return true
        }
        return openAppDetails()
    }

    private fun openBatterySettings(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val listIntent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            if (tryStart(listIntent)) return true
        }
        return openAppDetails()
    }

    private fun openAlarmChannelSettings(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                putExtra(Settings.EXTRA_CHANNEL_ID, ALARM_CHANNEL_ID)
            }
            if (tryStart(intent)) return true
        }
        return openNotificationSettings()
    }

    private fun openPushChannelSettings(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                putExtra(Settings.EXTRA_CHANNEL_ID, PUSH_CHANNEL_ID)
            }
            if (tryStart(intent)) return true
        }
        return openNotificationSettings()
    }

    private fun openAutoStartSettings(): Map<String, Any> {
        val mfr = Build.MANUFACTURER.lowercase()
        val brand = Build.BRAND.lowercase()
        val candidates = mutableListOf<Intent>()

        fun addComponent(pkg: String, cls: String) {
            candidates.add(Intent().apply { component = ComponentName(pkg, cls) })
        }

        // Transsion (Infinix, Tecno, Itel)
        if (mfr.contains("infinix") || mfr.contains("tecno") || mfr.contains("itel") ||
            mfr.contains("transsion") || brand.contains("infinix") || brand.contains("tecno")
        ) {
            addComponent(
                "com.transsion.phonemaster",
                "com.cyin.himgr.autostart.AutoStartActivity"
            )
            addComponent(
                "com.transsion.phonemaster",
                "com.transsion.phonemaster.autostart.AutoStartActivity"
            )
            addComponent(
                "com.transsion.mobilebutler",
                "com.transsion.mobilebutler.MainActivity"
            )
            addComponent(
                "com.transsion.powermanager",
                "com.transsion.powermanager.ui.PowerManagerActivity"
            )
            candidates.add(
                Intent("com.transsion.phonemaster.AUTO_START")
            )
            packageManager.getLaunchIntentForPackage("com.transsion.phonemaster")?.let {
                candidates.add(it)
            }
        }

        // Xiaomi / Redmi / Poco
        if (mfr.contains("xiaomi") || mfr.contains("redmi") || mfr.contains("poco")) {
            addComponent(
                "com.miui.securitycenter",
                "com.miui.permcenter.autostart.AutoStartManagementActivity"
            )
        }

        // Oppo / Realme / OnePlus
        if (mfr.contains("oppo") || mfr.contains("realme") || mfr.contains("oneplus")) {
            addComponent(
                "com.coloros.safecenter",
                "com.coloros.safecenter.permission.startup.StartupAppListActivity"
            )
            addComponent(
                "com.coloros.safecenter",
                "com.coloros.safecenter.startupapp.StartupAppListActivity"
            )
            addComponent(
                "com.oplus.safecenter",
                "com.oplus.safecenter.permission.startup.StartupAppListActivity"
            )
        }

        // Vivo / iQOO
        if (mfr.contains("vivo") || mfr.contains("iqoo")) {
            addComponent(
                "com.vivo.permissionmanager",
                "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"
            )
            addComponent(
                "com.iqoo.secure",
                "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity"
            )
        }

        // Huawei / Honor
        if (mfr.contains("huawei") || mfr.contains("honor")) {
            addComponent(
                "com.huawei.systemmanager",
                "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"
            )
            addComponent(
                "com.huawei.systemmanager",
                "com.huawei.systemmanager.appcontrol.activity.StartupAppControlActivity"
            )
        }

        // Samsung (Battery & Sleeping apps)
        if (mfr.contains("samsung")) {
            addComponent(
                "com.samsung.android.lool",
                "com.samsung.android.sm.battery.ui.BatteryActivity"
            )
            addComponent(
                "com.samsung.android.sm",
                "com.samsung.android.sm.ui.battery.BatteryActivity"
            )
        }

        var openedOem = false
        for (intent in candidates) {
            if (tryStart(intent)) {
                openedOem = true
                break
            }
        }

        if (!openedOem) {
            openAppDetails()
        }

        return mapOf(
            "openedOem" to openedOem,
            "manufacturer" to mfr
        )
    }
}
