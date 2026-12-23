package com.example.neo_ai

import android.app.AlarmManager
import android.app.PendingIntent
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationManagerCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.TimeZone

/**
 * Native Android alarm engine & DevicePolicyManager helper persisting Smart Health Schedules
 * cleanly across app closure, swipe-from-recents, timezone changes, and device reboots.
 */
object SmartScheduleEngine {
    const val ACTION_EXECUTE_LOCK = "com.example.neo_ai.ACTION_EXECUTE_HEALTH_LOCK"
    const val EXTRA_SCHEDULE_ID = "schedule_id"

    private const val PREFS_NAME = "neo_smart_health_schedules"
    private const val KEY_SCHEDULES_JSON = "schedules_json"
    private const val KEY_ACTIVE_SCOPE = "active_scope"
    private const val KEY_REGISTERED_IDS = "registered_lock_request_ids"

    fun adminComponent(context: Context): ComponentName =
        ComponentName(context.applicationContext, SmartScheduleDeviceAdminReceiver::class.java)

    fun isDeviceAdminActive(context: Context): Boolean {
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
            ?: return false
        return dpm.isAdminActive(adminComponent(context))
    }

    fun canScheduleExactAlarms(context: Context): Boolean {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            am.canScheduleExactAlarms()
        } else {
            true
        }
    }

    fun collectDiagnostics(context: Context): Map<String, Any> {
        val appCtx = context.applicationContext
        val pm = appCtx.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val batteryIgnored = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && pm != null) {
            pm.isIgnoringBatteryOptimizations(appCtx.packageName)
        } else {
            true
        }
        return mapOf(
            "isAndroid" to true,
            "notificationsEnabled" to NotificationManagerCompat.from(appCtx).areNotificationsEnabled(),
            "canScheduleExactAlarms" to canScheduleExactAlarms(appCtx),
            "isDeviceAdminActive" to isDeviceAdminActive(appCtx),
            "isBatteryOptimizationIgnored" to batteryIgnored,
            "sdkInt" to Build.VERSION.SDK_INT,
            "manufacturer" to (Build.MANUFACTURER ?: ""),
            "timezone" to TimeZone.getDefault().id
        )
    }

    fun saveAndSync(context: Context, scopeKey: String, schedulesJson: String) {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putString(KEY_ACTIVE_SCOPE, scopeKey)
            .putString(KEY_SCHEDULES_JSON, schedulesJson)
            .apply()
        rescheduleAllFromDisk(context)
    }

    fun cancelAllLockAlarms(context: Context) {
        val appCtx = context.applicationContext
        val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val stored = prefs.getStringSet(KEY_REGISTERED_IDS, emptySet()) ?: emptySet()
        for (rawId in stored) {
            val code = rawId.toIntOrNull() ?: continue
            val intent = Intent(appCtx, SmartScheduleReceiver::class.java).apply {
                action = ACTION_EXECUTE_LOCK
            }
            val pi = PendingIntent.getBroadcast(
                appCtx,
                code,
                intent,
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
            )
            if (pi != null) {
                am?.cancel(pi)
                pi.cancel()
            }
        }
        prefs.edit().remove(KEY_REGISTERED_IDS).apply()
    }

    fun clearAllAndCancel(context: Context) {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        cancelAllLockAlarms(context)
        prefs.edit()
            .remove(KEY_SCHEDULES_JSON)
            .remove(KEY_ACTIVE_SCOPE)
            .apply()
    }

    fun loadSchedulesArray(context: Context): JSONArray {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_SCHEDULES_JSON, "[]") ?: "[]"
        return try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
    }

    fun disableOneTimeSchedule(context: Context, scheduleId: String) {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val array = loadSchedulesArray(context)
        var changed = false
        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            val id = obj.optString("id", obj.optString("client_id", ""))
            if (id == scheduleId && obj.optString("repeat_mode") == "once") {
                obj.put("enabled", false)
                changed = true
            }
        }
        if (changed) {
            prefs.edit().putString(KEY_SCHEDULES_JSON, array.toString()).apply()
        }
    }

    fun findActiveLockSchedule(context: Context, scheduleId: String): JSONObject? {
        val array = loadSchedulesArray(context)
        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            val id = obj.optString("id", obj.optString("client_id", ""))
            if (id == scheduleId &&
                obj.optBoolean("enabled", false) &&
                !obj.optBoolean("pending_delete", false) &&
                obj.optString("action_type") == "lock_screen"
            ) {
                return obj
            }
        }
        return null
    }

    fun rescheduleAllFromDisk(context: Context) {
        val appCtx = context.applicationContext
        cancelAllLockAlarms(appCtx)

        if (!isDeviceAdminActive(appCtx)) {
            return
        }

        val am = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val array = loadSchedulesArray(appCtx)
        val registered = mutableSetOf<String>()
        val nowMillis = System.currentTimeMillis()
        val exactAllowed = canScheduleExactAlarms(appCtx)

        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            val enabled = obj.optBoolean("enabled", false)
            val pendingDelete = obj.optBoolean("pending_delete", false)
            val actionType = obj.optString("action_type", "none")
            if (!enabled || pendingDelete || actionType != "lock_screen") {
                continue
            }

            val scheduleId = obj.optString("id", obj.optString("client_id", ""))
            if (scheduleId.isEmpty()) continue

            val triggerAt = computeNextTriggerMillis(obj, nowMillis) ?: continue
            val requestCode = stablePositiveCode("$scheduleId:action")
            val intent = Intent(appCtx, SmartScheduleReceiver::class.java).apply {
                action = ACTION_EXECUTE_LOCK
                putExtra(EXTRA_SCHEDULE_ID, scheduleId)
            }
            val pendingIntent = PendingIntent.getBroadcast(
                appCtx,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            try {
                if (exactAllowed) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
                    } else {
                        am.setExact(AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
                    }
                } else {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
                    } else {
                        am.set(AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
                    }
                }
                registered.add(requestCode.toString())
            } catch (_: SecurityException) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
                }
                registered.add(requestCode.toString())
            }
        }

        val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putStringSet(KEY_REGISTERED_IDS, registered).apply()
    }

    private fun computeNextTriggerMillis(obj: JSONObject, nowMillis: Long): Long? {
        val hour = obj.optInt("hour", 23).coerceIn(0, 23)
        val minute = obj.optInt("minute", 0).coerceIn(0, 59)
        val repeatMode = obj.optString("repeat_mode", "daily")
        val intervalHours = obj.optInt("interval_hours", 0)

        val base = Calendar.getInstance(TimeZone.getDefault())
        base.timeInMillis = nowMillis

        if (repeatMode == "interval" && intervalHours > 0) {
            val anchor = Calendar.getInstance(TimeZone.getDefault()).apply {
                timeInMillis = nowMillis
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            while (anchor.timeInMillis <= nowMillis + 1000L) {
                anchor.add(Calendar.HOUR_OF_DAY, intervalHours)
            }
            return anchor.timeInMillis
        }

        if (repeatMode == "once") {
            val cal = Calendar.getInstance(TimeZone.getDefault()).apply {
                timeInMillis = nowMillis
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            if (cal.timeInMillis <= nowMillis + 1000L) {
                cal.add(Calendar.DAY_OF_YEAR, 1)
            }
            return cal.timeInMillis
        }

        val allowedIsoDays = mutableSetOf<Int>()
        when (repeatMode) {
            "daily" -> allowedIsoDays.addAll(listOf(1, 2, 3, 4, 5, 6, 7))
            "weekdays" -> allowedIsoDays.addAll(listOf(1, 2, 3, 4, 5))
            "weekends" -> allowedIsoDays.addAll(listOf(6, 7))
            else -> {
                val daysArr = obj.optJSONArray("repeat_days")
                if (daysArr != null) {
                    for (j in 0 until daysArr.length()) {
                        val d = daysArr.optInt(j, -1)
                        if (d in 1..7) allowedIsoDays.add(d)
                    }
                }
                if (allowedIsoDays.isEmpty()) {
                    allowedIsoDays.addAll(listOf(1, 2, 3, 4, 5, 6, 7))
                }
            }
        }

        for (offset in 0..14) {
            val cal = Calendar.getInstance(TimeZone.getDefault()).apply {
                timeInMillis = nowMillis
                add(Calendar.DAY_OF_YEAR, offset)
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val isoDay = calendarDayToIso(cal.get(Calendar.DAY_OF_WEEK))
            if (allowedIsoDays.contains(isoDay) && cal.timeInMillis > nowMillis + 1000L) {
                return cal.timeInMillis
            }
        }
        return null
    }

    private fun calendarDayToIso(calDay: Int): Int = when (calDay) {
        Calendar.MONDAY -> 1
        Calendar.TUESDAY -> 2
        Calendar.WEDNESDAY -> 3
        Calendar.THURSDAY -> 4
        Calendar.FRIDAY -> 5
        Calendar.SATURDAY -> 6
        Calendar.SUNDAY -> 7
        else -> 1
    }

    private fun stablePositiveCode(value: String): Int {
        var hash = 0x811C9DC5L
        for (ch in value) {
            hash = hash xor ch.code.toLong()
            hash = (hash * 0x01000193L) and 0xFFFFFFFFL
        }
        return (hash and 0x7FFFFFFFL).toInt().coerceIn(2000, 0x7FFFFFFE)
    }
}
