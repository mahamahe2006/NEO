package com.example.neo_ai

import android.app.admin.DevicePolicyManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * AlarmReceiver triggered at the exact scheduled time (e.g. 11:00 PM).
 * Verifies live DevicePolicyManager authorization and active schedule state before calling lockNow().
 */
class SmartScheduleReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != SmartScheduleEngine.ACTION_EXECUTE_LOCK) {
            return
        }
        val scheduleId = intent.getStringExtra(SmartScheduleEngine.EXTRA_SCHEDULE_ID).orEmpty()
        if (scheduleId.isEmpty()) {
            return
        }

        val activeSchedule = SmartScheduleEngine.findActiveLockSchedule(context, scheduleId)
            ?: return

        if (SmartScheduleEngine.isDeviceAdminActive(context)) {
            val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
            try {
                dpm?.lockNow()
            } catch (_: SecurityException) {
                // Admin revoked concurrently — skip safely without crashing.
            }
        }

        if (activeSchedule.optString("repeat_mode") == "once") {
            SmartScheduleEngine.disableOneTimeSchedule(context, scheduleId)
        }
        SmartScheduleEngine.rescheduleAllFromDisk(context)
    }
}
