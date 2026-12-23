package com.example.neo_ai

import android.app.Activity
import android.app.admin.DevicePolicyManager
import android.content.Intent
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.provider.CalendarContract
import android.provider.Settings
import android.text.TextUtils
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "neo.ai/phone_automation"
        private const val HEALTH_SCHEDULE_CHANNEL = "neo.ai/health_schedule"
        private const val REQUEST_CODE_ENABLE_DEVICE_ADMIN = 9401
    }

    private var activePlayer: MediaPlayer? = null
    private var pendingDeviceAdminResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAccessibilityEnabled" -> {
                        result.success(isNeoAccessibilityEnabled())
                    }

                    "openAccessibilitySettings" -> {
                        val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    }

                    "openApp" -> {
                        val pkg = call.argument<String>("packageName")?.trim().orEmpty()
                        val appName = call.argument<String>("appName")?.trim().orEmpty()
                        val launched = launchInstalledApp(pkg, appName)
                        result.success(launched)
                    }

                    "getInstalledApps" -> {
                        result.success(listInstalledLauncherApps())
                    }

                    "openCalendarEvent" -> {
                        val title = call.argument<String>("title")?.trim().orEmpty()
                        val description = call.argument<String>("description")?.trim().orEmpty()
                        val beginTime = call.argument<Number>("beginTime")?.toLong()
                        val endTime = call.argument<Number>("endTime")?.toLong()
                        val opened = launchCalendarInsert(title, description, beginTime, endTime)
                        result.success(opened)
                    }

                    "runAutomation" -> {
                        val service = NeoAccessibilityService.instance
                        if (service == null) {
                            result.success(
                                mapOf(
                                    "success" to false,
                                    "needsAccessibility" to true,
                                    "message" to "NEO AI Accessibility Service is disabled. Enable it in Android Accessibility Settings."
                                )
                            )
                            return@setMethodCallHandler
                        }

                        val packageName = call.argument<String>("packageName")?.trim().orEmpty()
                        val appName = call.argument<String>("appName")?.trim().orEmpty()
                        val rawSteps = call.argument<List<*>>("steps") ?: emptyList<Any?>()
                        val steps = mutableListOf<Map<String, Any?>>()

                        val effectiveTarget = if (packageName.isNotEmpty()) packageName else appName
                        if (effectiveTarget.isNotEmpty()) {
                            val hasOpenStep = rawSteps.any { item ->
                                item is Map<*, *> &&
                                    (item["action"] ?: item["type"])?.toString()?.equals("OPEN_APP", ignoreCase = true) == true
                            }
                            if (!hasOpenStep) {
                                steps.add(
                                    mapOf(
                                        "action" to "OPEN_APP",
                                        "package_name" to effectiveTarget
                                    )
                                )
                            }
                        }

                        for (item in rawSteps) {
                            if (item is Map<*, *>) {
                                val normalized = mutableMapOf<String, Any?>()
                                item.forEach { (k, v) ->
                                    if (k != null) {
                                        normalized[k.toString()] = v
                                    }
                                }
                                steps.add(normalized)
                            }
                        }

                        service.executeSteps(steps) { success, message ->
                            result.success(
                                mapOf(
                                    "success" to success,
                                    "needsAccessibility" to false,
                                    "message" to message
                                )
                            )
                        }
                    }

                    "playAudioBase64" -> {
                        val base64Audio = call.argument<String>("audioBase64")?.trim().orEmpty()
                        if (base64Audio.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        result.success(playBase64Clip(base64Audio))
                    }

                    "canDrawOverlays" -> {
                        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            Settings.canDrawOverlays(this)
                        } else {
                            true
                        }
                        result.success(allowed)
                    }

                    "openOverlaySettings" -> {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:$packageName")
                        ).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    }

                    "startBackgroundVoiceService" -> {
                        val baseUrl = call.argument<String>("baseUrl")?.trim().orEmpty()
                        val authToken = call.argument<String>("authToken")?.trim().orEmpty()
                        val language = call.argument<String>("language")?.trim().orEmpty()
                        val intent = Intent(this, NeoBackgroundVoiceService::class.java).apply {
                            action = NeoBackgroundVoiceService.ACTION_START
                            putExtra(NeoBackgroundVoiceService.EXTRA_BASE_URL, baseUrl)
                            putExtra(NeoBackgroundVoiceService.EXTRA_AUTH_TOKEN, authToken)
                            putExtra(NeoBackgroundVoiceService.EXTRA_LANGUAGE, language)
                        }
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    "stopBackgroundVoiceService" -> {
                        val intent = Intent(this, NeoBackgroundVoiceService::class.java).apply {
                            action = NeoBackgroundVoiceService.ACTION_STOP
                        }
                        try {
                            stopService(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    "isBackgroundVoiceRunning" -> {
                        result.success(NeoBackgroundVoiceService.isRunning)
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, HEALTH_SCHEDULE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDeviceTimezone" -> {
                        result.success(TimeZone.getDefault().id)
                    }

                    "getDiagnostics" -> {
                        result.success(SmartScheduleEngine.collectDiagnostics(this))
                    }

                    "openExactAlarmSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val intent = Intent(
                                Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            result.success(launchSettingsSafely(intent))
                        } else {
                            result.success(true)
                        }
                    }

                    "openAppNotificationSettings" -> {
                        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                        } else {
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                        }
                        result.success(launchSettingsSafely(intent))
                    }

                    "openBatteryOptimizationSettings" -> {
                        val intent = Intent(
                            Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS
                        ).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        result.success(launchSettingsSafely(intent))
                    }

                    "requestDeviceAdminActivation" -> {
                        if (SmartScheduleEngine.isDeviceAdminActive(this)) {
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        pendingDeviceAdminResult?.success(false)
                        pendingDeviceAdminResult = result
                        val intent = Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN).apply {
                            putExtra(
                                DevicePolicyManager.EXTRA_DEVICE_ADMIN,
                                SmartScheduleEngine.adminComponent(this@MainActivity)
                            )
                            putExtra(
                                DevicePolicyManager.EXTRA_ADD_EXPLANATION,
                                getString(R.string.device_admin_description)
                            )
                        }
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, REQUEST_CODE_ENABLE_DEVICE_ADMIN)
                        } catch (_: Exception) {
                            pendingDeviceAdminResult = null
                            result.success(false)
                        }
                    }

                    "disableDeviceAdmin" -> {
                        val dpm = getSystemService(DEVICE_POLICY_SERVICE) as? DevicePolicyManager
                        val comp = SmartScheduleEngine.adminComponent(this)
                        try {
                            if (dpm != null && dpm.isAdminActive(comp)) {
                                dpm.removeActiveAdmin(comp)
                            }
                            SmartScheduleEngine.cancelAllLockAlarms(this)
                            result.success(!SmartScheduleEngine.isDeviceAdminActive(this))
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    "syncNativeActionAlarms" -> {
                        val scopeKey = call.argument<String>("scopeKey")?.trim().orEmpty()
                        val schedulesJson = call.argument<String>("schedulesJson") ?: "[]"
                        SmartScheduleEngine.saveAndSync(this, scopeKey, schedulesJson)
                        result.success(true)
                    }

                    "cancelAllNativeAlarms" -> {
                        SmartScheduleEngine.clearAllAndCancel(this)
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun launchSettingsSafely(intent: Intent): Boolean {
        return try {
            startActivity(intent)
            true
        } catch (_: Exception) {
            try {
                val fallback = Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(fallback)
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_CODE_ENABLE_DEVICE_ADMIN) {
            val active = resultCode == Activity.RESULT_OK &&
                SmartScheduleEngine.isDeviceAdminActive(this)
            pendingDeviceAdminResult?.success(active)
            pendingDeviceAdminResult = null
        }
    }

    private fun resolveLaunchPackage(pkgOrEmpty: String, appName: String): String? {
        if (pkgOrEmpty.isNotEmpty() && packageManager.getLaunchIntentForPackage(pkgOrEmpty) != null) {
            return pkgOrEmpty
        }
        val query = (if (appName.isNotEmpty()) appName else pkgOrEmpty).trim().lowercase()
        if (query.isEmpty()) return null

        val mainIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val activities = packageManager.queryIntentActivities(mainIntent, 0)
        var startsWithPkg: String? = null
        var containsPkg: String? = null
        for (info in activities) {
            val pkg = info.activityInfo?.packageName ?: continue
            val label = info.loadLabel(packageManager)?.toString()?.trim()?.lowercase().orEmpty()
            if (label == query || pkg.lowercase() == query) {
                return pkg
            }
            if (startsWithPkg == null && label.startsWith(query)) {
                startsWithPkg = pkg
            } else if (containsPkg == null && (label.contains(query) || pkg.lowercase().contains(query))) {
                containsPkg = pkg
            }
        }
        return startsWithPkg ?: containsPkg
    }

    private fun launchInstalledApp(packageName: String, appName: String): Map<String, Any?> {
        val resolvedPkg = resolveLaunchPackage(packageName, appName)
            ?: return mapOf(
                "success" to false,
                "message" to "App '${if (appName.isNotEmpty()) appName else packageName}' is not installed on this phone."
            )
        return try {
            val launchIntent = packageManager.getLaunchIntentForPackage(resolvedPkg)
                ?: return mapOf("success" to false, "message" to "Cannot launch $resolvedPkg.")
            launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            startActivity(launchIntent)
            val appLabel = try {
                val appInfo = packageManager.getApplicationInfo(resolvedPkg, 0)
                packageManager.getApplicationLabel(appInfo).toString()
            } catch (_: Exception) {
                resolvedPkg
            }
            mapOf("success" to true, "packageName" to resolvedPkg, "message" to "Opened $appLabel.")
        } catch (e: Exception) {
            mapOf("success" to false, "message" to (e.message ?: "Failed to open app."))
        }
    }

    private fun listInstalledLauncherApps(): List<Map<String, String>> {
        val mainIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val activities = packageManager.queryIntentActivities(mainIntent, 0)
        val seen = HashSet<String>()
        val results = mutableListOf<Map<String, String>>()
        for (info in activities) {
            val pkg = info.activityInfo?.packageName ?: continue
            if (!seen.add(pkg)) continue
            val label = info.loadLabel(packageManager)?.toString()?.trim().orEmpty()
            if (label.isNotEmpty()) {
                results.add(mapOf("label" to label, "packageName" to pkg))
            }
        }
        return results.sortedBy { it["label"]?.lowercase() }
    }

    private fun launchCalendarInsert(
        title: String,
        description: String,
        beginTime: Long?,
        endTime: Long?
    ): Boolean {
        return try {
            val intent = Intent(Intent.ACTION_INSERT).apply {
                data = CalendarContract.Events.CONTENT_URI
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                if (title.isNotEmpty()) putExtra(CalendarContract.Events.TITLE, title)
                if (description.isNotEmpty()) putExtra(CalendarContract.Events.DESCRIPTION, description)
                if (beginTime != null) putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, beginTime)
                if (endTime != null) putExtra(CalendarContract.EXTRA_EVENT_END_TIME, endTime)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun isNeoAccessibilityEnabled(): Boolean {
        if (NeoAccessibilityService.instance != null) {
            return true
        }
        val enabledServices = Settings.Secure.getString(
            contentResolver,
            Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
        ) ?: return false

        val expectedShort = "$packageName/.NeoAccessibilityService"
        val expectedFull = "$packageName/${NeoAccessibilityService::class.java.name}"
        val splitter = TextUtils.SimpleStringSplitter(':')
        splitter.setString(enabledServices)
        while (splitter.hasNext()) {
            val component = splitter.next()
            if (component.equals(expectedShort, ignoreCase = true) ||
                component.equals(expectedFull, ignoreCase = true)
            ) {
                return true
            }
        }
        return false
    }

    private fun playBase64Clip(base64Audio: String): Boolean {
        return try {
            val cleaned = base64Audio.substringAfter("base64,", base64Audio)
            val bytes = Base64.decode(cleaned, Base64.DEFAULT)
            val tempFile = File(cacheDir, "neo_reply_audio.mp3")
            tempFile.writeBytes(bytes)

            activePlayer?.release()
            activePlayer = MediaPlayer().apply {
                setDataSource(tempFile.absolutePath)
                setOnCompletionListener { mp ->
                    mp.release()
                    if (activePlayer === mp) {
                        activePlayer = null
                    }
                }
                prepare()
                start()
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    override fun onDestroy() {
        activePlayer?.release()
        activePlayer = null
        super.onDestroy()
    }
}
